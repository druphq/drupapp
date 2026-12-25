import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/repository/chat_repository.dart';
import 'package:drup/features/chat/service/chat_outbox.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

/// The outbox (drupapp spec 0012, AC-11): messages send in the order written
/// for each chat, tries come after 2, 5, 15 and 30 seconds then every 60
/// while online, right away when the connection comes back, and a refusal
/// turns one message red without holding up the rest.
void main() {
  late _MemoryStore store;
  late List<String> sent;
  late ChatSendResult Function(OutboxItem item) answer;
  late ChatOutbox outbox;

  ChatMessage saved(OutboxItem item) => ChatMessage(
    id: 'id-${item.clientId}',
    clientId: item.clientId,
    chatId: item.chatId,
    senderId: 'me',
    kind: 'text',
    text: item.body,
    createdAt: DateTime(2026),
  );

  setUp(() {
    store = _MemoryStore();
    sent = [];
    answer = (item) => ChatSendSaved(saved(item));
    outbox = ChatOutbox(
      store: store,
      ownerId: 'me',
      send: (item) async {
        sent.add(item.clientId);
        return answer(item);
      },
    );
  });

  tearDown(() => outbox.dispose());

  test('sends in the order written and clears the outbox', () {
    fakeAsync((async) {
      store.add('m1', 'c1');
      store.add('m2', 'c1');
      store.add('m3', 'c2');
      outbox.kick();
      async.flushMicrotasks();

      expect(sent, ['m1', 'm2', 'm3']);
      expect(store.items, isEmpty);
      expect(store.savedIds, ['m1', 'm2', 'm3']);
    });
  });

  test('a chat with no answer waits; later messages never overtake', () {
    fakeAsync((async) {
      store.add('m1', 'c1');
      store.add('m2', 'c1');
      store.add('m3', 'c2');
      answer = (item) => item.chatId == 'c1'
          ? const ChatSendRetryLater()
          : ChatSendSaved(saved(item));
      outbox.kick();
      async.flushMicrotasks();

      // m2 is never tried while m1 waits; the other chat still sends.
      expect(sent, ['m1', 'm3']);
      expect(store.items.map((i) => i.clientId), ['m1', 'm2']);
    });
  });

  test('tries again after 2, 5, 15 and 30 seconds, then every 60', () {
    fakeAsync((async) {
      store.add('m1', 'c1');
      answer = (_) => const ChatSendRetryLater();
      outbox.kick();
      async.flushMicrotasks();
      expect(sent, hasLength(1));

      for (final (seconds, tries) in [
        (2, 2),
        (5, 3),
        (15, 4),
        (30, 5),
        (60, 6),
        (60, 7),
      ]) {
        async.elapse(
          Duration(seconds: seconds) - const Duration(milliseconds: 1),
        );
        expect(sent, hasLength(tries - 1), reason: 'before $seconds s');
        async.elapse(const Duration(milliseconds: 1));
        expect(sent, hasLength(tries), reason: 'after $seconds s');
      }
    });
  });

  test('a refusal turns that message red and the next one still sends', () {
    fakeAsync((async) {
      store.add('m1', 'c1');
      store.add('m2', 'c1');
      answer = (item) => item.clientId == 'm1'
          ? const ChatSendRefused('This chat has closed.')
          : ChatSendSaved(saved(item));
      outbox.kick();
      async.flushMicrotasks();

      expect(store.refused, {'m1': 'This chat has closed.'});
      expect(store.savedIds, ['m2']);
      expect(outbox.retryScheduled, isFalse);
    });
  });

  test('offline stops timed tries; coming back sends at once', () {
    fakeAsync((async) {
      store.add('m1', 'c1');
      answer = (_) => const ChatSendRetryLater();
      outbox.kick();
      async.flushMicrotasks();
      outbox.setOnline(false);

      async.elapse(const Duration(minutes: 5));
      expect(sent, hasLength(1));

      answer = (item) => ChatSendSaved(saved(item));
      outbox.setOnline(true);
      async.flushMicrotasks();
      expect(sent, hasLength(2));
      expect(store.items, isEmpty);
    });
  });

  test('a message written during a send goes out in the same run', () {
    fakeAsync((async) {
      store.add('m1', 'c1');
      answer = (item) {
        if (item.clientId == 'm1') {
          store.add('m2', 'c1');
          outbox.kick();
        }
        return ChatSendSaved(saved(item));
      };
      outbox.kick();
      async.flushMicrotasks();

      expect(sent, ['m1', 'm2']);
    });
  });

  test("only the owner's messages send", () {
    fakeAsync((async) {
      store.add('m1', 'c1', owner: 'someone else');
      outbox.kick();
      async.flushMicrotasks();
      expect(sent, isEmpty);
    });
  });
}

class _MemoryStore implements OutboxStore {
  final items = <OutboxItem>[];
  final owners = <String, String>{};
  final savedIds = <String>[];
  final refused = <String, String>{};

  void add(String clientId, String chatId, {String owner = 'me'}) {
    items.add((
      clientId: clientId,
      chatId: chatId,
      body: 'text $clientId',
      kind: 'text',
      extra: null,
    ));
    owners[clientId] = owner;
  }

  @override
  Future<List<OutboxItem>> waiting(String ownerId) async => [
    for (final item in items)
      if (owners[item.clientId] == ownerId &&
          !refused.containsKey(item.clientId))
        item,
  ];

  @override
  Future<void> saved(String clientId, ChatMessage message) async {
    items.removeWhere((i) => i.clientId == clientId);
    savedIds.add(clientId);
  }

  @override
  Future<void> failed(String clientId, String error) async {
    refused[clientId] = error;
  }
}
