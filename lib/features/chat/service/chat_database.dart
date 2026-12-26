import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'chat_database.g.dart';

/// Chats as the server last described them. The whole chat is kept as the
/// server's JSON, so a new chat field never needs a database migration
/// (drupapp spec 0012).
@DataClassName('ChatRow')
class ChatRows extends Table {
  @override
  String get tableName => 'chats';

  TextColumn get id => text()();
  TextColumn get json => text()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Messages the server has saved. They are ordered by [id], the server's
/// message id, never by the phone's clock (AC-10).
@DataClassName('MessageRow')
class MessageRows extends Table {
  @override
  String get tableName => 'messages';

  TextColumn get id => text()();
  TextColumn get chatId => text()();
  TextColumn get senderId => text().nullable()();
  TextColumn get kind => text()();
  TextColumn get body => text().nullable()();
  TextColumn get clientId => text().nullable()();

  /// A photo's file facts and links, a location pin, and a reply's quote,
  /// as JSON (AC-17, AC-19, AC-22); null for plain text. Added in version 2.
  TextColumn get extra => text().nullable()();

  /// Each person's reaction as JSON (AC-23). Overwritten whenever the server
  /// sends the message again or a `chat:reaction` arrives. Added in
  /// version 3.
  TextColumn get reactions => text().nullable()();

  /// The server's `createdAt`, used for the 30 day cleanup (AC-7).
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Messages written on this phone that the server has not saved yet (AC-11).
/// They wait here, in the order written, until a send succeeds; a refused one
/// stays with [failed] set until the person taps Retry or Delete.
@DataClassName('OutboxRow')
class OutboxRows extends Table {
  @override
  String get tableName => 'outbox';

  IntColumn get seq => integer().autoIncrement()();
  TextColumn get clientId => text().unique()();
  TextColumn get chatId => text()();

  /// Who wrote it, so one account's waiting messages never send under the
  /// next account's login.
  TextColumn get ownerId => text()();
  TextColumn get kind => text()();

  /// The text, or a photo's caption (empty for none).
  TextColumn get body => text()();

  /// What else the send needs, as JSON: a photo's file on this phone, its
  /// size and, once uploaded, its media token; or a location pin. Added in
  /// version 2.
  TextColumn get extra => text().nullable()();
  DateTimeColumn get writtenAt => dateTime()();
  BoolColumn get failed => boolean().withDefault(const Constant(false))();
  TextColumn get error => text().nullable()();
}

/// How far each chat's messages are known to be complete (AC-12): every
/// message up to [syncedUpTo] is on the phone. It moves only along an unbroken
/// run (a catch up, or a live message while the chat is caught up), so a
/// message saved on its own never hides older ones the phone missed.
@DataClassName('ChatSyncRow')
class ChatSyncRows extends Table {
  @override
  String get tableName => 'chat_sync';

  TextColumn get chatId => text()();
  TextColumn get syncedUpTo => text()();

  @override
  Set<Column> get primaryKey => {chatId};
}

/// The phone's own copy of its chats (drupapp spec 0012). Opened only by the
/// main app, never by push background code.
@DriftDatabase(tables: [ChatRows, MessageRows, OutboxRows, ChatSyncRows])
class ChatDatabase extends _$ChatDatabase {
  ChatDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'drup_chat'));

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      // Version 2: photos and location pins (drupapp spec 0012, slice 4).
      if (from < 2) {
        await m.addColumn(messageRows, messageRows.extra);
        await m.addColumn(outboxRows, outboxRows.extra);
      }
      // Version 3: reactions (drupapp spec 0012, slice 7).
      if (from < 3) await m.addColumn(messageRows, messageRows.reactions);
    },
  );

  // ── Chats ──────────────────────────────────────────────────

  Future<void> saveChat(String id, String json) => into(
    chatRows,
  ).insertOnConflictUpdate(ChatRowsCompanion.insert(id: id, json: json));

  Future<ChatRow?> chat(String id) =>
      (select(chatRows)..where((c) => c.id.equals(id))).getSingleOrNull();

  Stream<ChatRow?> watchChat(String id) =>
      (select(chatRows)..where((c) => c.id.equals(id))).watchSingleOrNull();

  // ── Messages ───────────────────────────────────────────────

  /// Saves server messages, skipping any the phone already has (AC-10), and
  /// drops the waiting copy of any that this phone wrote, in one step so the
  /// bubble never shows twice. Every message the server sent again gets its
  /// reactions overwritten, an empty list included, so a change missed
  /// offline shows once that message is read again (AC-23).
  Future<void> saveMessages(List<MessageRowsCompanion> messages) async {
    if (messages.isEmpty) return;
    await transaction(() async {
      await batch((b) {
        b.insertAll(messageRows, messages, mode: InsertMode.insertOrIgnore);
        for (final m in messages) {
          if (!m.reactions.present) continue;
          b.update(
            messageRows,
            MessageRowsCompanion(reactions: m.reactions),
            where: (r) => r.id.equals(m.id.value),
          );
        }
      });
      final clientIds = [
        for (final m in messages)
          if (m.clientId.present && m.clientId.value != null) m.clientId.value!,
      ];
      if (clientIds.isNotEmpty) {
        await (delete(
          outboxRows,
        )..where((o) => o.clientId.isIn(clientIds))).go();
      }
    });
  }

  Stream<List<MessageRow>> watchMessages(String chatId) =>
      (select(messageRows)
            ..where((m) => m.chatId.equals(chatId))
            ..orderBy([(m) => OrderingTerm.asc(m.id)]))
          .watch();

  /// Every message up to this id is on the phone; null before the first
  /// catch up (AC-12).
  Future<String?> syncedUpTo(String chatId) async => (await (select(
    chatSyncRows,
  )..where((r) => r.chatId.equals(chatId))).getSingleOrNull())?.syncedUpTo;

  /// Move the cursor forward to [messageId]; never back.
  Future<void> advanceSyncedUpTo(String chatId, String messageId) =>
      transaction(() async {
        final current = await syncedUpTo(chatId);
        if (current != null && current.compareTo(messageId) >= 0) return;
        await into(chatSyncRows).insertOnConflictUpdate(
          ChatSyncRowsCompanion.insert(chatId: chatId, syncedUpTo: messageId),
        );
      });

  /// Overwrite one message's reactions (AC-23). Does nothing for a message
  /// the phone doesn't have (AC-10): the next read of the chat brings it.
  Future<void> setReactions(String messageId, String? reactions) =>
      (update(messageRows)..where((m) => m.id.equals(messageId))).write(
        MessageRowsCompanion(reactions: Value(reactions)),
      );

  /// One message's stored reactions, or null when the phone doesn't have it.
  Future<String?> reactionsOf(String messageId) async => (await (select(
    messageRows,
  )..where((m) => m.id.equals(messageId))).getSingleOrNull())?.reactions;

  /// Whether the phone has message [id].
  Future<bool> hasMessage(String id) async =>
      await (select(
        messageRows,
      )..where((m) => m.id.equals(id))).getSingleOrNull() !=
      null;

  /// The oldest saved message id in a chat, for loading earlier messages.
  Future<String?> oldestMessageId(String chatId) async {
    final row =
        await (select(messageRows)
              ..where((m) => m.chatId.equals(chatId))
              ..orderBy([(m) => OrderingTerm.asc(m.id)])
              ..limit(1))
            .getSingleOrNull();
    return row?.id;
  }

  // ── Outbox ─────────────────────────────────────────────────

  Future<void> enqueue({
    required String clientId,
    required String chatId,
    required String ownerId,
    required String body,
    required DateTime writtenAt,
    String kind = 'text',
    String? extra,
  }) => into(outboxRows).insert(
    OutboxRowsCompanion.insert(
      clientId: clientId,
      chatId: chatId,
      ownerId: ownerId,
      kind: kind,
      body: body,
      extra: Value(extra),
      writtenAt: writtenAt,
    ),
  );

  /// Keep what a send learned on the way, such as a photo's media token.
  Future<void> setOutboxExtra(String clientId, String? extra) =>
      (update(outboxRows)..where((o) => o.clientId.equals(clientId))).write(
        OutboxRowsCompanion(extra: Value(extra)),
      );

  /// Every message id and waiting message on the phone, so files that
  /// belong to neither can go (AC-7).
  Future<({Set<String> messageIds, Set<String> clientIds})> fileOwners() async {
    final ids = await (selectOnly(
      messageRows,
    )..addColumns([messageRows.id])).map((r) => r.read(messageRows.id)!).get();
    final clientIds =
        await (selectOnly(outboxRows)..addColumns([outboxRows.clientId]))
            .map((r) => r.read(outboxRows.clientId)!)
            .get();
    return (messageIds: ids.toSet(), clientIds: clientIds.toSet());
  }

  Stream<List<OutboxRow>> watchOutbox(String chatId) =>
      (select(outboxRows)
            ..where((o) => o.chatId.equals(chatId))
            ..orderBy([(o) => OrderingTerm.asc(o.seq)]))
          .watch();

  /// Messages still waiting to send for [ownerId], oldest first.
  Future<List<OutboxRow>> waiting(String ownerId) =>
      (select(outboxRows)
            ..where((o) => o.ownerId.equals(ownerId) & o.failed.equals(false))
            ..orderBy([(o) => OrderingTerm.asc(o.seq)]))
          .get();

  Future<OutboxRow?> outboxRow(String clientId) => (select(
    outboxRows,
  )..where((o) => o.clientId.equals(clientId))).getSingleOrNull();

  Future<void> markFailed(String clientId, String error) =>
      (update(outboxRows)..where((o) => o.clientId.equals(clientId))).write(
        OutboxRowsCompanion(failed: const Value(true), error: Value(error)),
      );

  /// Retry: the message waits again. It keeps its place in the order written.
  Future<void> markWaiting(String clientId) =>
      (update(outboxRows)..where((o) => o.clientId.equals(clientId))).write(
        const OutboxRowsCompanion(failed: Value(false), error: Value(null)),
      );

  Future<void> removeFromOutbox(String clientId) =>
      (delete(outboxRows)..where((o) => o.clientId.equals(clientId))).go();

  // ── Retention ──────────────────────────────────────────────

  /// The 30 day rule on the phone (AC-7): messages whose server `createdAt`
  /// is before [cutoff] go, and so does every chat past its `expiresAt`
  /// (read from the server's JSON), with its messages, sync cursor and
  /// anything still in its outbox. Returns the ids of the chats removed.
  Future<List<String>> deleteExpired({
    required DateTime now,
    required DateTime cutoff,
  }) => transaction(() async {
    await (delete(
      messageRows,
    )..where((m) => m.createdAt.isSmallerThanValue(cutoff))).go();
    final gone = <String>[];
    for (final row in await select(chatRows).get()) {
      DateTime? expiresAt;
      try {
        final json = jsonDecode(row.json);
        if (json is Map) {
          expiresAt = DateTime.tryParse(json['expiresAt']?.toString() ?? '');
        }
      } catch (_) {
        // A copy that can't be read is kept; the next read of the chat
        // replaces it.
      }
      if (expiresAt != null && !expiresAt.isAfter(now)) gone.add(row.id);
    }
    if (gone.isNotEmpty) {
      await (delete(chatRows)..where((c) => c.id.isIn(gone))).go();
      await (delete(messageRows)..where((m) => m.chatId.isIn(gone))).go();
      await (delete(chatSyncRows)..where((r) => r.chatId.isIn(gone))).go();
      await (delete(outboxRows)..where((o) => o.chatId.isIn(gone))).go();
    }
    return gone;
  });

  /// Signing out wipes every chat and message from the phone (AC-7).
  Future<void> wipe() => transaction(() async {
    await delete(chatRows).go();
    await delete(messageRows).go();
    await delete(outboxRows).go();
    await delete(chatSyncRows).go();
  });
}
