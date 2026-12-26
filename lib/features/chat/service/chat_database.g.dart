// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'chat_database.dart';

// ignore_for_file: type=lint
class $ChatRowsTable extends ChatRows with TableInfo<$ChatRowsTable, ChatRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ChatRowsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _jsonMeta = const VerificationMeta('json');
  @override
  late final GeneratedColumn<String> json = GeneratedColumn<String>(
    'json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, json];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'chats';
  @override
  VerificationContext validateIntegrity(
    Insertable<ChatRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('json')) {
      context.handle(
        _jsonMeta,
        json.isAcceptableOrUnknown(data['json']!, _jsonMeta),
      );
    } else if (isInserting) {
      context.missing(_jsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ChatRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ChatRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      json: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}json'],
      )!,
    );
  }

  @override
  $ChatRowsTable createAlias(String alias) {
    return $ChatRowsTable(attachedDatabase, alias);
  }
}

class ChatRow extends DataClass implements Insertable<ChatRow> {
  final String id;
  final String json;
  const ChatRow({required this.id, required this.json});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['json'] = Variable<String>(json);
    return map;
  }

  ChatRowsCompanion toCompanion(bool nullToAbsent) {
    return ChatRowsCompanion(id: Value(id), json: Value(json));
  }

  factory ChatRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ChatRow(
      id: serializer.fromJson<String>(json['id']),
      json: serializer.fromJson<String>(json['json']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'json': serializer.toJson<String>(json),
    };
  }

  ChatRow copyWith({String? id, String? json}) =>
      ChatRow(id: id ?? this.id, json: json ?? this.json);
  ChatRow copyWithCompanion(ChatRowsCompanion data) {
    return ChatRow(
      id: data.id.present ? data.id.value : this.id,
      json: data.json.present ? data.json.value : this.json,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ChatRow(')
          ..write('id: $id, ')
          ..write('json: $json')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, json);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ChatRow && other.id == this.id && other.json == this.json);
}

class ChatRowsCompanion extends UpdateCompanion<ChatRow> {
  final Value<String> id;
  final Value<String> json;
  final Value<int> rowid;
  const ChatRowsCompanion({
    this.id = const Value.absent(),
    this.json = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ChatRowsCompanion.insert({
    required String id,
    required String json,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       json = Value(json);
  static Insertable<ChatRow> custom({
    Expression<String>? id,
    Expression<String>? json,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (json != null) 'json': json,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ChatRowsCompanion copyWith({
    Value<String>? id,
    Value<String>? json,
    Value<int>? rowid,
  }) {
    return ChatRowsCompanion(
      id: id ?? this.id,
      json: json ?? this.json,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (json.present) {
      map['json'] = Variable<String>(json.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ChatRowsCompanion(')
          ..write('id: $id, ')
          ..write('json: $json, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MessageRowsTable extends MessageRows
    with TableInfo<$MessageRowsTable, MessageRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MessageRowsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _chatIdMeta = const VerificationMeta('chatId');
  @override
  late final GeneratedColumn<String> chatId = GeneratedColumn<String>(
    'chat_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _senderIdMeta = const VerificationMeta(
    'senderId',
  );
  @override
  late final GeneratedColumn<String> senderId = GeneratedColumn<String>(
    'sender_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  @override
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _clientIdMeta = const VerificationMeta(
    'clientId',
  );
  @override
  late final GeneratedColumn<String> clientId = GeneratedColumn<String>(
    'client_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _extraMeta = const VerificationMeta('extra');
  @override
  late final GeneratedColumn<String> extra = GeneratedColumn<String>(
    'extra',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _reactionsMeta = const VerificationMeta(
    'reactions',
  );
  @override
  late final GeneratedColumn<String> reactions = GeneratedColumn<String>(
    'reactions',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    chatId,
    senderId,
    kind,
    body,
    clientId,
    extra,
    reactions,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'messages';
  @override
  VerificationContext validateIntegrity(
    Insertable<MessageRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('chat_id')) {
      context.handle(
        _chatIdMeta,
        chatId.isAcceptableOrUnknown(data['chat_id']!, _chatIdMeta),
      );
    } else if (isInserting) {
      context.missing(_chatIdMeta);
    }
    if (data.containsKey('sender_id')) {
      context.handle(
        _senderIdMeta,
        senderId.isAcceptableOrUnknown(data['sender_id']!, _senderIdMeta),
      );
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    }
    if (data.containsKey('client_id')) {
      context.handle(
        _clientIdMeta,
        clientId.isAcceptableOrUnknown(data['client_id']!, _clientIdMeta),
      );
    }
    if (data.containsKey('extra')) {
      context.handle(
        _extraMeta,
        extra.isAcceptableOrUnknown(data['extra']!, _extraMeta),
      );
    }
    if (data.containsKey('reactions')) {
      context.handle(
        _reactionsMeta,
        reactions.isAcceptableOrUnknown(data['reactions']!, _reactionsMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  MessageRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MessageRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      chatId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}chat_id'],
      )!,
      senderId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sender_id'],
      ),
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      ),
      clientId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}client_id'],
      ),
      extra: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}extra'],
      ),
      reactions: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reactions'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $MessageRowsTable createAlias(String alias) {
    return $MessageRowsTable(attachedDatabase, alias);
  }
}

class MessageRow extends DataClass implements Insertable<MessageRow> {
  final String id;
  final String chatId;
  final String? senderId;
  final String kind;
  final String? body;
  final String? clientId;

  /// A photo's file facts and links, a location pin, and a reply's quote,
  /// as JSON (AC-17, AC-19, AC-22); null for plain text. Added in version 2.
  final String? extra;

  /// Each person's reaction as JSON (AC-23). Overwritten whenever the server
  /// sends the message again or a `chat:reaction` arrives. Added in
  /// version 3.
  final String? reactions;

  /// The server's `createdAt`, used for the 30 day cleanup (AC-7).
  final DateTime createdAt;
  const MessageRow({
    required this.id,
    required this.chatId,
    this.senderId,
    required this.kind,
    this.body,
    this.clientId,
    this.extra,
    this.reactions,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['chat_id'] = Variable<String>(chatId);
    if (!nullToAbsent || senderId != null) {
      map['sender_id'] = Variable<String>(senderId);
    }
    map['kind'] = Variable<String>(kind);
    if (!nullToAbsent || body != null) {
      map['body'] = Variable<String>(body);
    }
    if (!nullToAbsent || clientId != null) {
      map['client_id'] = Variable<String>(clientId);
    }
    if (!nullToAbsent || extra != null) {
      map['extra'] = Variable<String>(extra);
    }
    if (!nullToAbsent || reactions != null) {
      map['reactions'] = Variable<String>(reactions);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  MessageRowsCompanion toCompanion(bool nullToAbsent) {
    return MessageRowsCompanion(
      id: Value(id),
      chatId: Value(chatId),
      senderId: senderId == null && nullToAbsent
          ? const Value.absent()
          : Value(senderId),
      kind: Value(kind),
      body: body == null && nullToAbsent ? const Value.absent() : Value(body),
      clientId: clientId == null && nullToAbsent
          ? const Value.absent()
          : Value(clientId),
      extra: extra == null && nullToAbsent
          ? const Value.absent()
          : Value(extra),
      reactions: reactions == null && nullToAbsent
          ? const Value.absent()
          : Value(reactions),
      createdAt: Value(createdAt),
    );
  }

  factory MessageRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MessageRow(
      id: serializer.fromJson<String>(json['id']),
      chatId: serializer.fromJson<String>(json['chatId']),
      senderId: serializer.fromJson<String?>(json['senderId']),
      kind: serializer.fromJson<String>(json['kind']),
      body: serializer.fromJson<String?>(json['body']),
      clientId: serializer.fromJson<String?>(json['clientId']),
      extra: serializer.fromJson<String?>(json['extra']),
      reactions: serializer.fromJson<String?>(json['reactions']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'chatId': serializer.toJson<String>(chatId),
      'senderId': serializer.toJson<String?>(senderId),
      'kind': serializer.toJson<String>(kind),
      'body': serializer.toJson<String?>(body),
      'clientId': serializer.toJson<String?>(clientId),
      'extra': serializer.toJson<String?>(extra),
      'reactions': serializer.toJson<String?>(reactions),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  MessageRow copyWith({
    String? id,
    String? chatId,
    Value<String?> senderId = const Value.absent(),
    String? kind,
    Value<String?> body = const Value.absent(),
    Value<String?> clientId = const Value.absent(),
    Value<String?> extra = const Value.absent(),
    Value<String?> reactions = const Value.absent(),
    DateTime? createdAt,
  }) => MessageRow(
    id: id ?? this.id,
    chatId: chatId ?? this.chatId,
    senderId: senderId.present ? senderId.value : this.senderId,
    kind: kind ?? this.kind,
    body: body.present ? body.value : this.body,
    clientId: clientId.present ? clientId.value : this.clientId,
    extra: extra.present ? extra.value : this.extra,
    reactions: reactions.present ? reactions.value : this.reactions,
    createdAt: createdAt ?? this.createdAt,
  );
  MessageRow copyWithCompanion(MessageRowsCompanion data) {
    return MessageRow(
      id: data.id.present ? data.id.value : this.id,
      chatId: data.chatId.present ? data.chatId.value : this.chatId,
      senderId: data.senderId.present ? data.senderId.value : this.senderId,
      kind: data.kind.present ? data.kind.value : this.kind,
      body: data.body.present ? data.body.value : this.body,
      clientId: data.clientId.present ? data.clientId.value : this.clientId,
      extra: data.extra.present ? data.extra.value : this.extra,
      reactions: data.reactions.present ? data.reactions.value : this.reactions,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MessageRow(')
          ..write('id: $id, ')
          ..write('chatId: $chatId, ')
          ..write('senderId: $senderId, ')
          ..write('kind: $kind, ')
          ..write('body: $body, ')
          ..write('clientId: $clientId, ')
          ..write('extra: $extra, ')
          ..write('reactions: $reactions, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    chatId,
    senderId,
    kind,
    body,
    clientId,
    extra,
    reactions,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MessageRow &&
          other.id == this.id &&
          other.chatId == this.chatId &&
          other.senderId == this.senderId &&
          other.kind == this.kind &&
          other.body == this.body &&
          other.clientId == this.clientId &&
          other.extra == this.extra &&
          other.reactions == this.reactions &&
          other.createdAt == this.createdAt);
}

class MessageRowsCompanion extends UpdateCompanion<MessageRow> {
  final Value<String> id;
  final Value<String> chatId;
  final Value<String?> senderId;
  final Value<String> kind;
  final Value<String?> body;
  final Value<String?> clientId;
  final Value<String?> extra;
  final Value<String?> reactions;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const MessageRowsCompanion({
    this.id = const Value.absent(),
    this.chatId = const Value.absent(),
    this.senderId = const Value.absent(),
    this.kind = const Value.absent(),
    this.body = const Value.absent(),
    this.clientId = const Value.absent(),
    this.extra = const Value.absent(),
    this.reactions = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MessageRowsCompanion.insert({
    required String id,
    required String chatId,
    this.senderId = const Value.absent(),
    required String kind,
    this.body = const Value.absent(),
    this.clientId = const Value.absent(),
    this.extra = const Value.absent(),
    this.reactions = const Value.absent(),
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       chatId = Value(chatId),
       kind = Value(kind),
       createdAt = Value(createdAt);
  static Insertable<MessageRow> custom({
    Expression<String>? id,
    Expression<String>? chatId,
    Expression<String>? senderId,
    Expression<String>? kind,
    Expression<String>? body,
    Expression<String>? clientId,
    Expression<String>? extra,
    Expression<String>? reactions,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (chatId != null) 'chat_id': chatId,
      if (senderId != null) 'sender_id': senderId,
      if (kind != null) 'kind': kind,
      if (body != null) 'body': body,
      if (clientId != null) 'client_id': clientId,
      if (extra != null) 'extra': extra,
      if (reactions != null) 'reactions': reactions,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MessageRowsCompanion copyWith({
    Value<String>? id,
    Value<String>? chatId,
    Value<String?>? senderId,
    Value<String>? kind,
    Value<String?>? body,
    Value<String?>? clientId,
    Value<String?>? extra,
    Value<String?>? reactions,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return MessageRowsCompanion(
      id: id ?? this.id,
      chatId: chatId ?? this.chatId,
      senderId: senderId ?? this.senderId,
      kind: kind ?? this.kind,
      body: body ?? this.body,
      clientId: clientId ?? this.clientId,
      extra: extra ?? this.extra,
      reactions: reactions ?? this.reactions,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (chatId.present) {
      map['chat_id'] = Variable<String>(chatId.value);
    }
    if (senderId.present) {
      map['sender_id'] = Variable<String>(senderId.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    if (clientId.present) {
      map['client_id'] = Variable<String>(clientId.value);
    }
    if (extra.present) {
      map['extra'] = Variable<String>(extra.value);
    }
    if (reactions.present) {
      map['reactions'] = Variable<String>(reactions.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MessageRowsCompanion(')
          ..write('id: $id, ')
          ..write('chatId: $chatId, ')
          ..write('senderId: $senderId, ')
          ..write('kind: $kind, ')
          ..write('body: $body, ')
          ..write('clientId: $clientId, ')
          ..write('extra: $extra, ')
          ..write('reactions: $reactions, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OutboxRowsTable extends OutboxRows
    with TableInfo<$OutboxRowsTable, OutboxRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OutboxRowsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _seqMeta = const VerificationMeta('seq');
  @override
  late final GeneratedColumn<int> seq = GeneratedColumn<int>(
    'seq',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _clientIdMeta = const VerificationMeta(
    'clientId',
  );
  @override
  late final GeneratedColumn<String> clientId = GeneratedColumn<String>(
    'client_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _chatIdMeta = const VerificationMeta('chatId');
  @override
  late final GeneratedColumn<String> chatId = GeneratedColumn<String>(
    'chat_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  @override
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _extraMeta = const VerificationMeta('extra');
  @override
  late final GeneratedColumn<String> extra = GeneratedColumn<String>(
    'extra',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _writtenAtMeta = const VerificationMeta(
    'writtenAt',
  );
  @override
  late final GeneratedColumn<DateTime> writtenAt = GeneratedColumn<DateTime>(
    'written_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _failedMeta = const VerificationMeta('failed');
  @override
  late final GeneratedColumn<bool> failed = GeneratedColumn<bool>(
    'failed',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("failed" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _errorMeta = const VerificationMeta('error');
  @override
  late final GeneratedColumn<String> error = GeneratedColumn<String>(
    'error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    seq,
    clientId,
    chatId,
    ownerId,
    kind,
    body,
    extra,
    writtenAt,
    failed,
    error,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'outbox';
  @override
  VerificationContext validateIntegrity(
    Insertable<OutboxRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('seq')) {
      context.handle(
        _seqMeta,
        seq.isAcceptableOrUnknown(data['seq']!, _seqMeta),
      );
    }
    if (data.containsKey('client_id')) {
      context.handle(
        _clientIdMeta,
        clientId.isAcceptableOrUnknown(data['client_id']!, _clientIdMeta),
      );
    } else if (isInserting) {
      context.missing(_clientIdMeta);
    }
    if (data.containsKey('chat_id')) {
      context.handle(
        _chatIdMeta,
        chatId.isAcceptableOrUnknown(data['chat_id']!, _chatIdMeta),
      );
    } else if (isInserting) {
      context.missing(_chatIdMeta);
    }
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    } else if (isInserting) {
      context.missing(_bodyMeta);
    }
    if (data.containsKey('extra')) {
      context.handle(
        _extraMeta,
        extra.isAcceptableOrUnknown(data['extra']!, _extraMeta),
      );
    }
    if (data.containsKey('written_at')) {
      context.handle(
        _writtenAtMeta,
        writtenAt.isAcceptableOrUnknown(data['written_at']!, _writtenAtMeta),
      );
    } else if (isInserting) {
      context.missing(_writtenAtMeta);
    }
    if (data.containsKey('failed')) {
      context.handle(
        _failedMeta,
        failed.isAcceptableOrUnknown(data['failed']!, _failedMeta),
      );
    }
    if (data.containsKey('error')) {
      context.handle(
        _errorMeta,
        error.isAcceptableOrUnknown(data['error']!, _errorMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {seq};
  @override
  OutboxRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OutboxRow(
      seq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}seq'],
      )!,
      clientId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}client_id'],
      )!,
      chatId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}chat_id'],
      )!,
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      )!,
      extra: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}extra'],
      ),
      writtenAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}written_at'],
      )!,
      failed: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}failed'],
      )!,
      error: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}error'],
      ),
    );
  }

  @override
  $OutboxRowsTable createAlias(String alias) {
    return $OutboxRowsTable(attachedDatabase, alias);
  }
}

class OutboxRow extends DataClass implements Insertable<OutboxRow> {
  final int seq;
  final String clientId;
  final String chatId;

  /// Who wrote it, so one account's waiting messages never send under the
  /// next account's login.
  final String ownerId;
  final String kind;

  /// The text, or a photo's caption (empty for none).
  final String body;

  /// What else the send needs, as JSON: a photo's file on this phone, its
  /// size and, once uploaded, its media token; or a location pin. Added in
  /// version 2.
  final String? extra;
  final DateTime writtenAt;
  final bool failed;
  final String? error;
  const OutboxRow({
    required this.seq,
    required this.clientId,
    required this.chatId,
    required this.ownerId,
    required this.kind,
    required this.body,
    this.extra,
    required this.writtenAt,
    required this.failed,
    this.error,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['seq'] = Variable<int>(seq);
    map['client_id'] = Variable<String>(clientId);
    map['chat_id'] = Variable<String>(chatId);
    map['owner_id'] = Variable<String>(ownerId);
    map['kind'] = Variable<String>(kind);
    map['body'] = Variable<String>(body);
    if (!nullToAbsent || extra != null) {
      map['extra'] = Variable<String>(extra);
    }
    map['written_at'] = Variable<DateTime>(writtenAt);
    map['failed'] = Variable<bool>(failed);
    if (!nullToAbsent || error != null) {
      map['error'] = Variable<String>(error);
    }
    return map;
  }

  OutboxRowsCompanion toCompanion(bool nullToAbsent) {
    return OutboxRowsCompanion(
      seq: Value(seq),
      clientId: Value(clientId),
      chatId: Value(chatId),
      ownerId: Value(ownerId),
      kind: Value(kind),
      body: Value(body),
      extra: extra == null && nullToAbsent
          ? const Value.absent()
          : Value(extra),
      writtenAt: Value(writtenAt),
      failed: Value(failed),
      error: error == null && nullToAbsent
          ? const Value.absent()
          : Value(error),
    );
  }

  factory OutboxRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OutboxRow(
      seq: serializer.fromJson<int>(json['seq']),
      clientId: serializer.fromJson<String>(json['clientId']),
      chatId: serializer.fromJson<String>(json['chatId']),
      ownerId: serializer.fromJson<String>(json['ownerId']),
      kind: serializer.fromJson<String>(json['kind']),
      body: serializer.fromJson<String>(json['body']),
      extra: serializer.fromJson<String?>(json['extra']),
      writtenAt: serializer.fromJson<DateTime>(json['writtenAt']),
      failed: serializer.fromJson<bool>(json['failed']),
      error: serializer.fromJson<String?>(json['error']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'seq': serializer.toJson<int>(seq),
      'clientId': serializer.toJson<String>(clientId),
      'chatId': serializer.toJson<String>(chatId),
      'ownerId': serializer.toJson<String>(ownerId),
      'kind': serializer.toJson<String>(kind),
      'body': serializer.toJson<String>(body),
      'extra': serializer.toJson<String?>(extra),
      'writtenAt': serializer.toJson<DateTime>(writtenAt),
      'failed': serializer.toJson<bool>(failed),
      'error': serializer.toJson<String?>(error),
    };
  }

  OutboxRow copyWith({
    int? seq,
    String? clientId,
    String? chatId,
    String? ownerId,
    String? kind,
    String? body,
    Value<String?> extra = const Value.absent(),
    DateTime? writtenAt,
    bool? failed,
    Value<String?> error = const Value.absent(),
  }) => OutboxRow(
    seq: seq ?? this.seq,
    clientId: clientId ?? this.clientId,
    chatId: chatId ?? this.chatId,
    ownerId: ownerId ?? this.ownerId,
    kind: kind ?? this.kind,
    body: body ?? this.body,
    extra: extra.present ? extra.value : this.extra,
    writtenAt: writtenAt ?? this.writtenAt,
    failed: failed ?? this.failed,
    error: error.present ? error.value : this.error,
  );
  OutboxRow copyWithCompanion(OutboxRowsCompanion data) {
    return OutboxRow(
      seq: data.seq.present ? data.seq.value : this.seq,
      clientId: data.clientId.present ? data.clientId.value : this.clientId,
      chatId: data.chatId.present ? data.chatId.value : this.chatId,
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      kind: data.kind.present ? data.kind.value : this.kind,
      body: data.body.present ? data.body.value : this.body,
      extra: data.extra.present ? data.extra.value : this.extra,
      writtenAt: data.writtenAt.present ? data.writtenAt.value : this.writtenAt,
      failed: data.failed.present ? data.failed.value : this.failed,
      error: data.error.present ? data.error.value : this.error,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OutboxRow(')
          ..write('seq: $seq, ')
          ..write('clientId: $clientId, ')
          ..write('chatId: $chatId, ')
          ..write('ownerId: $ownerId, ')
          ..write('kind: $kind, ')
          ..write('body: $body, ')
          ..write('extra: $extra, ')
          ..write('writtenAt: $writtenAt, ')
          ..write('failed: $failed, ')
          ..write('error: $error')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    seq,
    clientId,
    chatId,
    ownerId,
    kind,
    body,
    extra,
    writtenAt,
    failed,
    error,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OutboxRow &&
          other.seq == this.seq &&
          other.clientId == this.clientId &&
          other.chatId == this.chatId &&
          other.ownerId == this.ownerId &&
          other.kind == this.kind &&
          other.body == this.body &&
          other.extra == this.extra &&
          other.writtenAt == this.writtenAt &&
          other.failed == this.failed &&
          other.error == this.error);
}

class OutboxRowsCompanion extends UpdateCompanion<OutboxRow> {
  final Value<int> seq;
  final Value<String> clientId;
  final Value<String> chatId;
  final Value<String> ownerId;
  final Value<String> kind;
  final Value<String> body;
  final Value<String?> extra;
  final Value<DateTime> writtenAt;
  final Value<bool> failed;
  final Value<String?> error;
  const OutboxRowsCompanion({
    this.seq = const Value.absent(),
    this.clientId = const Value.absent(),
    this.chatId = const Value.absent(),
    this.ownerId = const Value.absent(),
    this.kind = const Value.absent(),
    this.body = const Value.absent(),
    this.extra = const Value.absent(),
    this.writtenAt = const Value.absent(),
    this.failed = const Value.absent(),
    this.error = const Value.absent(),
  });
  OutboxRowsCompanion.insert({
    this.seq = const Value.absent(),
    required String clientId,
    required String chatId,
    required String ownerId,
    required String kind,
    required String body,
    this.extra = const Value.absent(),
    required DateTime writtenAt,
    this.failed = const Value.absent(),
    this.error = const Value.absent(),
  }) : clientId = Value(clientId),
       chatId = Value(chatId),
       ownerId = Value(ownerId),
       kind = Value(kind),
       body = Value(body),
       writtenAt = Value(writtenAt);
  static Insertable<OutboxRow> custom({
    Expression<int>? seq,
    Expression<String>? clientId,
    Expression<String>? chatId,
    Expression<String>? ownerId,
    Expression<String>? kind,
    Expression<String>? body,
    Expression<String>? extra,
    Expression<DateTime>? writtenAt,
    Expression<bool>? failed,
    Expression<String>? error,
  }) {
    return RawValuesInsertable({
      if (seq != null) 'seq': seq,
      if (clientId != null) 'client_id': clientId,
      if (chatId != null) 'chat_id': chatId,
      if (ownerId != null) 'owner_id': ownerId,
      if (kind != null) 'kind': kind,
      if (body != null) 'body': body,
      if (extra != null) 'extra': extra,
      if (writtenAt != null) 'written_at': writtenAt,
      if (failed != null) 'failed': failed,
      if (error != null) 'error': error,
    });
  }

  OutboxRowsCompanion copyWith({
    Value<int>? seq,
    Value<String>? clientId,
    Value<String>? chatId,
    Value<String>? ownerId,
    Value<String>? kind,
    Value<String>? body,
    Value<String?>? extra,
    Value<DateTime>? writtenAt,
    Value<bool>? failed,
    Value<String?>? error,
  }) {
    return OutboxRowsCompanion(
      seq: seq ?? this.seq,
      clientId: clientId ?? this.clientId,
      chatId: chatId ?? this.chatId,
      ownerId: ownerId ?? this.ownerId,
      kind: kind ?? this.kind,
      body: body ?? this.body,
      extra: extra ?? this.extra,
      writtenAt: writtenAt ?? this.writtenAt,
      failed: failed ?? this.failed,
      error: error ?? this.error,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (seq.present) {
      map['seq'] = Variable<int>(seq.value);
    }
    if (clientId.present) {
      map['client_id'] = Variable<String>(clientId.value);
    }
    if (chatId.present) {
      map['chat_id'] = Variable<String>(chatId.value);
    }
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    if (extra.present) {
      map['extra'] = Variable<String>(extra.value);
    }
    if (writtenAt.present) {
      map['written_at'] = Variable<DateTime>(writtenAt.value);
    }
    if (failed.present) {
      map['failed'] = Variable<bool>(failed.value);
    }
    if (error.present) {
      map['error'] = Variable<String>(error.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OutboxRowsCompanion(')
          ..write('seq: $seq, ')
          ..write('clientId: $clientId, ')
          ..write('chatId: $chatId, ')
          ..write('ownerId: $ownerId, ')
          ..write('kind: $kind, ')
          ..write('body: $body, ')
          ..write('extra: $extra, ')
          ..write('writtenAt: $writtenAt, ')
          ..write('failed: $failed, ')
          ..write('error: $error')
          ..write(')'))
        .toString();
  }
}

class $ChatSyncRowsTable extends ChatSyncRows
    with TableInfo<$ChatSyncRowsTable, ChatSyncRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ChatSyncRowsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _chatIdMeta = const VerificationMeta('chatId');
  @override
  late final GeneratedColumn<String> chatId = GeneratedColumn<String>(
    'chat_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _syncedUpToMeta = const VerificationMeta(
    'syncedUpTo',
  );
  @override
  late final GeneratedColumn<String> syncedUpTo = GeneratedColumn<String>(
    'synced_up_to',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [chatId, syncedUpTo];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'chat_sync';
  @override
  VerificationContext validateIntegrity(
    Insertable<ChatSyncRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('chat_id')) {
      context.handle(
        _chatIdMeta,
        chatId.isAcceptableOrUnknown(data['chat_id']!, _chatIdMeta),
      );
    } else if (isInserting) {
      context.missing(_chatIdMeta);
    }
    if (data.containsKey('synced_up_to')) {
      context.handle(
        _syncedUpToMeta,
        syncedUpTo.isAcceptableOrUnknown(
          data['synced_up_to']!,
          _syncedUpToMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_syncedUpToMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {chatId};
  @override
  ChatSyncRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ChatSyncRow(
      chatId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}chat_id'],
      )!,
      syncedUpTo: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}synced_up_to'],
      )!,
    );
  }

  @override
  $ChatSyncRowsTable createAlias(String alias) {
    return $ChatSyncRowsTable(attachedDatabase, alias);
  }
}

class ChatSyncRow extends DataClass implements Insertable<ChatSyncRow> {
  final String chatId;
  final String syncedUpTo;
  const ChatSyncRow({required this.chatId, required this.syncedUpTo});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['chat_id'] = Variable<String>(chatId);
    map['synced_up_to'] = Variable<String>(syncedUpTo);
    return map;
  }

  ChatSyncRowsCompanion toCompanion(bool nullToAbsent) {
    return ChatSyncRowsCompanion(
      chatId: Value(chatId),
      syncedUpTo: Value(syncedUpTo),
    );
  }

  factory ChatSyncRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ChatSyncRow(
      chatId: serializer.fromJson<String>(json['chatId']),
      syncedUpTo: serializer.fromJson<String>(json['syncedUpTo']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'chatId': serializer.toJson<String>(chatId),
      'syncedUpTo': serializer.toJson<String>(syncedUpTo),
    };
  }

  ChatSyncRow copyWith({String? chatId, String? syncedUpTo}) => ChatSyncRow(
    chatId: chatId ?? this.chatId,
    syncedUpTo: syncedUpTo ?? this.syncedUpTo,
  );
  ChatSyncRow copyWithCompanion(ChatSyncRowsCompanion data) {
    return ChatSyncRow(
      chatId: data.chatId.present ? data.chatId.value : this.chatId,
      syncedUpTo: data.syncedUpTo.present
          ? data.syncedUpTo.value
          : this.syncedUpTo,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ChatSyncRow(')
          ..write('chatId: $chatId, ')
          ..write('syncedUpTo: $syncedUpTo')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(chatId, syncedUpTo);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ChatSyncRow &&
          other.chatId == this.chatId &&
          other.syncedUpTo == this.syncedUpTo);
}

class ChatSyncRowsCompanion extends UpdateCompanion<ChatSyncRow> {
  final Value<String> chatId;
  final Value<String> syncedUpTo;
  final Value<int> rowid;
  const ChatSyncRowsCompanion({
    this.chatId = const Value.absent(),
    this.syncedUpTo = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ChatSyncRowsCompanion.insert({
    required String chatId,
    required String syncedUpTo,
    this.rowid = const Value.absent(),
  }) : chatId = Value(chatId),
       syncedUpTo = Value(syncedUpTo);
  static Insertable<ChatSyncRow> custom({
    Expression<String>? chatId,
    Expression<String>? syncedUpTo,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (chatId != null) 'chat_id': chatId,
      if (syncedUpTo != null) 'synced_up_to': syncedUpTo,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ChatSyncRowsCompanion copyWith({
    Value<String>? chatId,
    Value<String>? syncedUpTo,
    Value<int>? rowid,
  }) {
    return ChatSyncRowsCompanion(
      chatId: chatId ?? this.chatId,
      syncedUpTo: syncedUpTo ?? this.syncedUpTo,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (chatId.present) {
      map['chat_id'] = Variable<String>(chatId.value);
    }
    if (syncedUpTo.present) {
      map['synced_up_to'] = Variable<String>(syncedUpTo.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ChatSyncRowsCompanion(')
          ..write('chatId: $chatId, ')
          ..write('syncedUpTo: $syncedUpTo, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$ChatDatabase extends GeneratedDatabase {
  _$ChatDatabase(QueryExecutor e) : super(e);
  $ChatDatabaseManager get managers => $ChatDatabaseManager(this);
  late final $ChatRowsTable chatRows = $ChatRowsTable(this);
  late final $MessageRowsTable messageRows = $MessageRowsTable(this);
  late final $OutboxRowsTable outboxRows = $OutboxRowsTable(this);
  late final $ChatSyncRowsTable chatSyncRows = $ChatSyncRowsTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    chatRows,
    messageRows,
    outboxRows,
    chatSyncRows,
  ];
}

typedef $$ChatRowsTableCreateCompanionBuilder =
    ChatRowsCompanion Function({
      required String id,
      required String json,
      Value<int> rowid,
    });
typedef $$ChatRowsTableUpdateCompanionBuilder =
    ChatRowsCompanion Function({
      Value<String> id,
      Value<String> json,
      Value<int> rowid,
    });

class $$ChatRowsTableFilterComposer
    extends Composer<_$ChatDatabase, $ChatRowsTable> {
  $$ChatRowsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ChatRowsTableOrderingComposer
    extends Composer<_$ChatDatabase, $ChatRowsTable> {
  $$ChatRowsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ChatRowsTableAnnotationComposer
    extends Composer<_$ChatDatabase, $ChatRowsTable> {
  $$ChatRowsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get json =>
      $composableBuilder(column: $table.json, builder: (column) => column);
}

class $$ChatRowsTableTableManager
    extends
        RootTableManager<
          _$ChatDatabase,
          $ChatRowsTable,
          ChatRow,
          $$ChatRowsTableFilterComposer,
          $$ChatRowsTableOrderingComposer,
          $$ChatRowsTableAnnotationComposer,
          $$ChatRowsTableCreateCompanionBuilder,
          $$ChatRowsTableUpdateCompanionBuilder,
          (ChatRow, BaseReferences<_$ChatDatabase, $ChatRowsTable, ChatRow>),
          ChatRow,
          PrefetchHooks Function()
        > {
  $$ChatRowsTableTableManager(_$ChatDatabase db, $ChatRowsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ChatRowsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ChatRowsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ChatRowsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ChatRowsCompanion(id: id, json: json, rowid: rowid),
          createCompanionCallback:
              ({
                required String id,
                required String json,
                Value<int> rowid = const Value.absent(),
              }) => ChatRowsCompanion.insert(id: id, json: json, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ChatRowsTable, ChatRow>(table),
                  BaseReferences<_$ChatDatabase, $ChatRowsTable, ChatRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ChatRowsTableProcessedTableManager =
    ProcessedTableManager<
      _$ChatDatabase,
      $ChatRowsTable,
      ChatRow,
      $$ChatRowsTableFilterComposer,
      $$ChatRowsTableOrderingComposer,
      $$ChatRowsTableAnnotationComposer,
      $$ChatRowsTableCreateCompanionBuilder,
      $$ChatRowsTableUpdateCompanionBuilder,
      (ChatRow, BaseReferences<_$ChatDatabase, $ChatRowsTable, ChatRow>),
      ChatRow,
      PrefetchHooks Function()
    >;
typedef $$MessageRowsTableCreateCompanionBuilder =
    MessageRowsCompanion Function({
      required String id,
      required String chatId,
      Value<String?> senderId,
      required String kind,
      Value<String?> body,
      Value<String?> clientId,
      Value<String?> extra,
      Value<String?> reactions,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$MessageRowsTableUpdateCompanionBuilder =
    MessageRowsCompanion Function({
      Value<String> id,
      Value<String> chatId,
      Value<String?> senderId,
      Value<String> kind,
      Value<String?> body,
      Value<String?> clientId,
      Value<String?> extra,
      Value<String?> reactions,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$MessageRowsTableFilterComposer
    extends Composer<_$ChatDatabase, $MessageRowsTable> {
  $$MessageRowsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get chatId => $composableBuilder(
    column: $table.chatId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get senderId => $composableBuilder(
    column: $table.senderId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get clientId => $composableBuilder(
    column: $table.clientId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get extra => $composableBuilder(
    column: $table.extra,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reactions => $composableBuilder(
    column: $table.reactions,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$MessageRowsTableOrderingComposer
    extends Composer<_$ChatDatabase, $MessageRowsTable> {
  $$MessageRowsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get chatId => $composableBuilder(
    column: $table.chatId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get senderId => $composableBuilder(
    column: $table.senderId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get clientId => $composableBuilder(
    column: $table.clientId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get extra => $composableBuilder(
    column: $table.extra,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reactions => $composableBuilder(
    column: $table.reactions,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$MessageRowsTableAnnotationComposer
    extends Composer<_$ChatDatabase, $MessageRowsTable> {
  $$MessageRowsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get chatId =>
      $composableBuilder(column: $table.chatId, builder: (column) => column);

  GeneratedColumn<String> get senderId =>
      $composableBuilder(column: $table.senderId, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);

  GeneratedColumn<String> get clientId =>
      $composableBuilder(column: $table.clientId, builder: (column) => column);

  GeneratedColumn<String> get extra =>
      $composableBuilder(column: $table.extra, builder: (column) => column);

  GeneratedColumn<String> get reactions =>
      $composableBuilder(column: $table.reactions, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$MessageRowsTableTableManager
    extends
        RootTableManager<
          _$ChatDatabase,
          $MessageRowsTable,
          MessageRow,
          $$MessageRowsTableFilterComposer,
          $$MessageRowsTableOrderingComposer,
          $$MessageRowsTableAnnotationComposer,
          $$MessageRowsTableCreateCompanionBuilder,
          $$MessageRowsTableUpdateCompanionBuilder,
          (
            MessageRow,
            BaseReferences<_$ChatDatabase, $MessageRowsTable, MessageRow>,
          ),
          MessageRow,
          PrefetchHooks Function()
        > {
  $$MessageRowsTableTableManager(_$ChatDatabase db, $MessageRowsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MessageRowsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MessageRowsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MessageRowsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> chatId = const Value.absent(),
                Value<String?> senderId = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String?> body = const Value.absent(),
                Value<String?> clientId = const Value.absent(),
                Value<String?> extra = const Value.absent(),
                Value<String?> reactions = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MessageRowsCompanion(
                id: id,
                chatId: chatId,
                senderId: senderId,
                kind: kind,
                body: body,
                clientId: clientId,
                extra: extra,
                reactions: reactions,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String chatId,
                Value<String?> senderId = const Value.absent(),
                required String kind,
                Value<String?> body = const Value.absent(),
                Value<String?> clientId = const Value.absent(),
                Value<String?> extra = const Value.absent(),
                Value<String?> reactions = const Value.absent(),
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => MessageRowsCompanion.insert(
                id: id,
                chatId: chatId,
                senderId: senderId,
                kind: kind,
                body: body,
                clientId: clientId,
                extra: extra,
                reactions: reactions,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$MessageRowsTable, MessageRow>(table),
                  BaseReferences<_$ChatDatabase, $MessageRowsTable, MessageRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$MessageRowsTableProcessedTableManager =
    ProcessedTableManager<
      _$ChatDatabase,
      $MessageRowsTable,
      MessageRow,
      $$MessageRowsTableFilterComposer,
      $$MessageRowsTableOrderingComposer,
      $$MessageRowsTableAnnotationComposer,
      $$MessageRowsTableCreateCompanionBuilder,
      $$MessageRowsTableUpdateCompanionBuilder,
      (
        MessageRow,
        BaseReferences<_$ChatDatabase, $MessageRowsTable, MessageRow>,
      ),
      MessageRow,
      PrefetchHooks Function()
    >;
typedef $$OutboxRowsTableCreateCompanionBuilder =
    OutboxRowsCompanion Function({
      Value<int> seq,
      required String clientId,
      required String chatId,
      required String ownerId,
      required String kind,
      required String body,
      Value<String?> extra,
      required DateTime writtenAt,
      Value<bool> failed,
      Value<String?> error,
    });
typedef $$OutboxRowsTableUpdateCompanionBuilder =
    OutboxRowsCompanion Function({
      Value<int> seq,
      Value<String> clientId,
      Value<String> chatId,
      Value<String> ownerId,
      Value<String> kind,
      Value<String> body,
      Value<String?> extra,
      Value<DateTime> writtenAt,
      Value<bool> failed,
      Value<String?> error,
    });

class $$OutboxRowsTableFilterComposer
    extends Composer<_$ChatDatabase, $OutboxRowsTable> {
  $$OutboxRowsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get seq => $composableBuilder(
    column: $table.seq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get clientId => $composableBuilder(
    column: $table.clientId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get chatId => $composableBuilder(
    column: $table.chatId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get extra => $composableBuilder(
    column: $table.extra,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get writtenAt => $composableBuilder(
    column: $table.writtenAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get failed => $composableBuilder(
    column: $table.failed,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get error => $composableBuilder(
    column: $table.error,
    builder: (column) => ColumnFilters(column),
  );
}

class $$OutboxRowsTableOrderingComposer
    extends Composer<_$ChatDatabase, $OutboxRowsTable> {
  $$OutboxRowsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get seq => $composableBuilder(
    column: $table.seq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get clientId => $composableBuilder(
    column: $table.clientId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get chatId => $composableBuilder(
    column: $table.chatId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get extra => $composableBuilder(
    column: $table.extra,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get writtenAt => $composableBuilder(
    column: $table.writtenAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get failed => $composableBuilder(
    column: $table.failed,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get error => $composableBuilder(
    column: $table.error,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$OutboxRowsTableAnnotationComposer
    extends Composer<_$ChatDatabase, $OutboxRowsTable> {
  $$OutboxRowsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get seq =>
      $composableBuilder(column: $table.seq, builder: (column) => column);

  GeneratedColumn<String> get clientId =>
      $composableBuilder(column: $table.clientId, builder: (column) => column);

  GeneratedColumn<String> get chatId =>
      $composableBuilder(column: $table.chatId, builder: (column) => column);

  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);

  GeneratedColumn<String> get extra =>
      $composableBuilder(column: $table.extra, builder: (column) => column);

  GeneratedColumn<DateTime> get writtenAt =>
      $composableBuilder(column: $table.writtenAt, builder: (column) => column);

  GeneratedColumn<bool> get failed =>
      $composableBuilder(column: $table.failed, builder: (column) => column);

  GeneratedColumn<String> get error =>
      $composableBuilder(column: $table.error, builder: (column) => column);
}

class $$OutboxRowsTableTableManager
    extends
        RootTableManager<
          _$ChatDatabase,
          $OutboxRowsTable,
          OutboxRow,
          $$OutboxRowsTableFilterComposer,
          $$OutboxRowsTableOrderingComposer,
          $$OutboxRowsTableAnnotationComposer,
          $$OutboxRowsTableCreateCompanionBuilder,
          $$OutboxRowsTableUpdateCompanionBuilder,
          (
            OutboxRow,
            BaseReferences<_$ChatDatabase, $OutboxRowsTable, OutboxRow>,
          ),
          OutboxRow,
          PrefetchHooks Function()
        > {
  $$OutboxRowsTableTableManager(_$ChatDatabase db, $OutboxRowsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OutboxRowsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OutboxRowsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OutboxRowsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> seq = const Value.absent(),
                Value<String> clientId = const Value.absent(),
                Value<String> chatId = const Value.absent(),
                Value<String> ownerId = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> body = const Value.absent(),
                Value<String?> extra = const Value.absent(),
                Value<DateTime> writtenAt = const Value.absent(),
                Value<bool> failed = const Value.absent(),
                Value<String?> error = const Value.absent(),
              }) => OutboxRowsCompanion(
                seq: seq,
                clientId: clientId,
                chatId: chatId,
                ownerId: ownerId,
                kind: kind,
                body: body,
                extra: extra,
                writtenAt: writtenAt,
                failed: failed,
                error: error,
              ),
          createCompanionCallback:
              ({
                Value<int> seq = const Value.absent(),
                required String clientId,
                required String chatId,
                required String ownerId,
                required String kind,
                required String body,
                Value<String?> extra = const Value.absent(),
                required DateTime writtenAt,
                Value<bool> failed = const Value.absent(),
                Value<String?> error = const Value.absent(),
              }) => OutboxRowsCompanion.insert(
                seq: seq,
                clientId: clientId,
                chatId: chatId,
                ownerId: ownerId,
                kind: kind,
                body: body,
                extra: extra,
                writtenAt: writtenAt,
                failed: failed,
                error: error,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$OutboxRowsTable, OutboxRow>(table),
                  BaseReferences<_$ChatDatabase, $OutboxRowsTable, OutboxRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$OutboxRowsTableProcessedTableManager =
    ProcessedTableManager<
      _$ChatDatabase,
      $OutboxRowsTable,
      OutboxRow,
      $$OutboxRowsTableFilterComposer,
      $$OutboxRowsTableOrderingComposer,
      $$OutboxRowsTableAnnotationComposer,
      $$OutboxRowsTableCreateCompanionBuilder,
      $$OutboxRowsTableUpdateCompanionBuilder,
      (OutboxRow, BaseReferences<_$ChatDatabase, $OutboxRowsTable, OutboxRow>),
      OutboxRow,
      PrefetchHooks Function()
    >;
typedef $$ChatSyncRowsTableCreateCompanionBuilder =
    ChatSyncRowsCompanion Function({
      required String chatId,
      required String syncedUpTo,
      Value<int> rowid,
    });
typedef $$ChatSyncRowsTableUpdateCompanionBuilder =
    ChatSyncRowsCompanion Function({
      Value<String> chatId,
      Value<String> syncedUpTo,
      Value<int> rowid,
    });

class $$ChatSyncRowsTableFilterComposer
    extends Composer<_$ChatDatabase, $ChatSyncRowsTable> {
  $$ChatSyncRowsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get chatId => $composableBuilder(
    column: $table.chatId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get syncedUpTo => $composableBuilder(
    column: $table.syncedUpTo,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ChatSyncRowsTableOrderingComposer
    extends Composer<_$ChatDatabase, $ChatSyncRowsTable> {
  $$ChatSyncRowsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get chatId => $composableBuilder(
    column: $table.chatId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get syncedUpTo => $composableBuilder(
    column: $table.syncedUpTo,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ChatSyncRowsTableAnnotationComposer
    extends Composer<_$ChatDatabase, $ChatSyncRowsTable> {
  $$ChatSyncRowsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get chatId =>
      $composableBuilder(column: $table.chatId, builder: (column) => column);

  GeneratedColumn<String> get syncedUpTo => $composableBuilder(
    column: $table.syncedUpTo,
    builder: (column) => column,
  );
}

class $$ChatSyncRowsTableTableManager
    extends
        RootTableManager<
          _$ChatDatabase,
          $ChatSyncRowsTable,
          ChatSyncRow,
          $$ChatSyncRowsTableFilterComposer,
          $$ChatSyncRowsTableOrderingComposer,
          $$ChatSyncRowsTableAnnotationComposer,
          $$ChatSyncRowsTableCreateCompanionBuilder,
          $$ChatSyncRowsTableUpdateCompanionBuilder,
          (
            ChatSyncRow,
            BaseReferences<_$ChatDatabase, $ChatSyncRowsTable, ChatSyncRow>,
          ),
          ChatSyncRow,
          PrefetchHooks Function()
        > {
  $$ChatSyncRowsTableTableManager(_$ChatDatabase db, $ChatSyncRowsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ChatSyncRowsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ChatSyncRowsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ChatSyncRowsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> chatId = const Value.absent(),
                Value<String> syncedUpTo = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ChatSyncRowsCompanion(
                chatId: chatId,
                syncedUpTo: syncedUpTo,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String chatId,
                required String syncedUpTo,
                Value<int> rowid = const Value.absent(),
              }) => ChatSyncRowsCompanion.insert(
                chatId: chatId,
                syncedUpTo: syncedUpTo,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ChatSyncRowsTable, ChatSyncRow>(table),
                  BaseReferences<
                    _$ChatDatabase,
                    $ChatSyncRowsTable,
                    ChatSyncRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ChatSyncRowsTableProcessedTableManager =
    ProcessedTableManager<
      _$ChatDatabase,
      $ChatSyncRowsTable,
      ChatSyncRow,
      $$ChatSyncRowsTableFilterComposer,
      $$ChatSyncRowsTableOrderingComposer,
      $$ChatSyncRowsTableAnnotationComposer,
      $$ChatSyncRowsTableCreateCompanionBuilder,
      $$ChatSyncRowsTableUpdateCompanionBuilder,
      (
        ChatSyncRow,
        BaseReferences<_$ChatDatabase, $ChatSyncRowsTable, ChatSyncRow>,
      ),
      ChatSyncRow,
      PrefetchHooks Function()
    >;

class $ChatDatabaseManager {
  final _$ChatDatabase _db;
  $ChatDatabaseManager(this._db);
  $$ChatRowsTableTableManager get chatRows =>
      $$ChatRowsTableTableManager(_db, _db.chatRows);
  $$MessageRowsTableTableManager get messageRows =>
      $$MessageRowsTableTableManager(_db, _db.messageRows);
  $$OutboxRowsTableTableManager get outboxRows =>
      $$OutboxRowsTableTableManager(_db, _db.outboxRows);
  $$ChatSyncRowsTableTableManager get chatSyncRows =>
      $$ChatSyncRowsTableTableManager(_db, _db.chatSyncRows);
}
