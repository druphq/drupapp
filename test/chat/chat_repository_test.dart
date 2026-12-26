import 'package:dio/dio.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/repository/chat_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// What a send's answer means for the outbox (drupapp spec 0012, AC-11), and
/// plain words for every error (AC-41).
void main() {
  late _FakeApi api;
  late ChatRepository repo;

  setUp(() {
    api = _FakeApi();
    repo = ChatRepository(apiService: api);
  });

  Future<ChatSendResult> send() =>
      repo.sendText('c1', clientId: 'u1', text: 'hello');

  test('a saved message comes back with its server id', () async {
    api.reply = ApiResponse.success(
      statusCode: 201,
      data: {
        'success': true,
        'data': {
          'message': {
            'id': 'm1',
            'clientId': 'u1',
            'senderId': 'me',
            'kind': 'text',
            'text': 'hello',
            'createdAt': '2026-12-25T10:00:00.000Z',
          },
        },
      },
    );

    final result = await send();

    expect(result, isA<ChatSendSaved>());
    final message = (result as ChatSendSaved).message;
    expect(message.id, 'm1');
    expect(message.chatId, 'c1');
    expect(message.clientId, 'u1');
    expect(api.lastBody, {'clientId': 'u1', 'kind': 'text', 'text': 'hello'});
  });

  for (final status in [403, 422]) {
    test('$status is refused with the server\'s plain words', () async {
      api.reply = ApiResponse.failure(
        message: 'This chat has closed.',
        statusCode: status,
      );
      final result = await send();
      expect(result, isA<ChatSendRefused>());
      expect((result as ChatSendRefused).message, 'This chat has closed.');
    });
  }

  test('a refusal in raw text becomes the chat fallback', () async {
    api.reply = ApiResponse.failure(message: 'chat_closed', statusCode: 403);
    final result = await send();
    expect((result as ChatSendRefused).message, chatErrorFallback);
  });

  for (final status in [null, 429, 500, 503]) {
    test('$status keeps the message waiting', () async {
      api.reply = ApiResponse.failure(
        message: 'No internet connection.',
        statusCode: status,
      );
      expect(await send(), isA<ChatSendRetryLater>());
    });
  }

  test('a thrown error keeps the message waiting', () async {
    api.error = Exception('socket closed');
    expect(await send(), isA<ChatSendRetryLater>());
  });

  test('opening a chat reads its members and window', () async {
    api.reply = ApiResponse.success(
      data: {
        'success': true,
        'data': {
          'chat': {
            'chatId': 'c1',
            'kind': 'direct',
            'rideId': 'r1',
            'members': [
              {'userId': 'me', 'firstName': 'Ada', 'role': 'rider'},
              {'userId': 'd1', 'firstName': 'Tunde', 'role': 'driver'},
            ],
            'sendOpen': true,
            'closesAt': null,
            'expiresAt': '2027-01-24T10:00:00.000Z',
          },
        },
      },
    );

    final response = await repo.openRideChat('r1');

    expect(api.lastPath, '/rides/r1/chat');
    final chat = response.data!;
    expect(chat.id, 'c1');
    expect(chat.sendOpen, isTrue);
    expect(chat.otherMember('me')?.displayName, 'Tunde');
    expect(chat.otherMember('me')?.roleLabel, 'Driver');
    expect(ChatInfo.fromJson(chat.toJson()), chat);
  });

  test("a refused open keeps the server's plain words", () async {
    api.reply = ApiResponse.failure(
      message: "Chat isn't available right now.",
      statusCode: 403,
    );
    final response = await repo.openRideChat('r1');
    expect(response.success, isFalse);
    expect(response.message, "Chat isn't available right now.");
  });

  test('messages ask with the cursor given', () async {
    api.reply = ApiResponse.success(
      data: {
        'success': true,
        'data': {
          'messages': [
            {'id': 'm2', 'kind': 'text', 'text': 'hi', 'createdAt': null},
          ],
        },
      },
    );
    final response = await repo.messages('c1', after: 'm1');
    expect(api.lastQuery, {'after': 'm1', 'limit': 50});
    expect(response.data!.single.id, 'm2');
  });

  group('the Chats list (AC-28, AC-29)', () {
    final row = {
      'chatId': 'c1',
      'kind': 'direct',
      'rideId': 'r1',
      'title': 'Tunde',
      'members': [
        {'userId': 'me', 'role': 'rider'},
        {'userId': 'd1', 'firstName': 'Tunde', 'role': 'driver'},
      ],
      'sendOpen': true,
      'unreadCount': 3,
      'muted': true,
      'lastMessage': {
        'id': 'm9',
        'kind': 'text',
        'text': 'On my way',
        'senderId': 'd1',
        'senderName': 'Tunde',
      },
      'lastMessageAt': '2026-12-25T10:00:00.000Z',
      'call': {'kind': 'direct', 'rideId': 'r1', 'calleeId': 'd1'},
    };

    test(
      'reads a page with its cursor, and asks with before and limit',
      () async {
        api.reply = ApiResponse.success(
          data: {
            'success': true,
            'data': {
              'chats': [row],
              'nextCursor': '1766656800000_c1',
            },
          },
        );

        final page = await repo.list(before: 'x');

        expect(api.lastQuery, {'before': 'x', 'limit': '20'});
        expect(page!.nextCursor, '1766656800000_c1');
        final chat = page.chats.single;
        expect(chat.unreadCount, 3);
        expect(chat.muted, isTrue);
        expect(chat.lastMessage?.id, 'm9');
        expect(chat.lastMessage?.text, 'On my way');
        expect(
          chat.call,
          const ChatCall(kind: 'direct', rideId: 'r1', calleeId: 'd1'),
        );
        // The phone's copy keeps every field, and a receipt or mute keeps them.
        expect(ChatInfo.fromJson(chat.toJson()), chat);
        expect(chat.copyWith(muted: false).call, chat.call);
      },
    );

    test('rideIds asks for those rides only', () async {
      api.reply = ApiResponse.success(
        data: {
          'success': true,
          'data': {
            'chats': [row],
            'nextCursor': null,
          },
        },
      );
      final chats = await repo.forRides(['r1', 'r2']);
      expect(api.lastQuery, {'rideIds': 'r1,r2'});
      expect(chats!.single.id, 'c1');
    });

    test('a failure is null, so the screen says so in plain words', () async {
      api.reply = ApiResponse.failure(message: 'down', statusCode: 500);
      expect(await repo.list(), isNull);
      expect(await repo.unreadTotal(), isNull);
    });

    test('reads the unread total', () async {
      api.reply = ApiResponse.success(
        data: {
          'success': true,
          'data': {'total': 7},
        },
      );
      expect(await repo.unreadTotal(), 7);
    });
  });
  group('reporting a message (slice 10, AC-37)', () {
    test('posts the reason and note to the message', () async {
      api.reply = ApiResponse.success(statusCode: 201, data: {'success': true});
      final res = await repo.reportMessage(
        'c1',
        'm1',
        reason: 'scam',
        note: 'Cash',
      );
      expect(res.success, isTrue);
      expect(api.lastPath, '/chats/c1/messages/m1/report');
      expect(api.lastBody, {'reason': 'scam', 'note': 'Cash'});
    });

    test('leaves out an empty note', () async {
      api.reply = ApiResponse.success(statusCode: 201, data: {'success': true});
      await repo.reportMessage('c1', 'm1', reason: 'other');
      expect(api.lastBody, {'reason': 'other'});
    });

    test(
      'a refusal keeps the server words; a crash gets the fallback',
      () async {
        api.reply = ApiResponse.failure(
          message: "We couldn't send your report. Please try again.",
          statusCode: 503,
        );
        expect(
          (await repo.reportMessage('c1', 'm1', reason: 'scam')).message,
          "We couldn't send your report. Please try again.",
        );
        api.error = Exception('socket');
        expect(
          (await repo.reportMessage('c1', 'm1', reason: 'scam')).message,
          chatErrorFallback,
        );
      },
    );
  });
}

class _FakeApi implements ApiService {
  ApiResponse<Map<String, dynamic>> reply = ApiResponse.failure(message: '');
  Object? error;
  String? lastPath;
  Object? lastBody;
  Map<String, dynamic>? lastQuery;

  Future<ApiResponse<T>> _answer<T>() async {
    if (error != null) throw error!;
    return reply as ApiResponse<T>;
  }

  @override
  Future<ApiResponse<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    bool forceRefresh = false,
    bool noCache = false,
    CancelToken? cancelToken,
  }) {
    lastPath = path;
    lastQuery = queryParameters;
    return _answer<T>();
  }

  @override
  Future<ApiResponse<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    CancelToken? cancelToken,
  }) {
    lastPath = path;
    lastBody = data;
    return _answer<T>();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
