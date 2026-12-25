import 'package:drup/data/api/api_routes.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What happened to one send (drupapp spec 0012, AC-11).
sealed class ChatSendResult {
  const ChatSendResult();
}

/// The server saved it (201), or had already saved it (200, AC-9).
class ChatSendSaved extends ChatSendResult {
  const ChatSendSaved(this.message);
  final ChatMessage message;
}

/// The server refused it for good (chat closed, invalid): it turns red with
/// the server's plain words.
class ChatSendRefused extends ChatSendResult {
  const ChatSendRefused(this.message);
  final String message;
}

/// No answer, too fast (429) or a server fault: it keeps waiting and tries
/// again later.
class ChatSendRetryLater extends ChatSendResult {
  const ChatSendRetryLater();
}

/// Talks to drup-api's chat endpoints (drupapp spec 0012). Failures come back
/// as a failed [ApiResponse] whose message is already plain words (AC-41).
class ChatRepository {
  ChatRepository({ApiService? apiService})
    : _apiService = apiService ?? ApiService();

  final ApiService _apiService;

  /// Statuses that mean the server will never take this message as it is.
  static const _refusedStatuses = {400, 403, 404, 413, 422};

  /// Open the one to one chat on [rideId], creating it if needed (AC-2).
  Future<ApiResponse<ChatInfo>> openRideChat(String rideId) =>
      _chat(_apiService.post<Map<String, dynamic>>(ApiRoutes.rideChat(rideId)));

  /// The chat as the server has it now (AC-31).
  Future<ApiResponse<ChatInfo>> chat(String chatId) => _chat(
    _apiService.get<Map<String, dynamic>>(
      ApiRoutes.chat(chatId),
      noCache: true,
    ),
  );

  /// Messages after [after] (oldest first), before [before] (newest first),
  /// or the newest ones when neither is given (newest first) (AC-12).
  Future<ApiResponse<List<ChatMessage>>> messages(
    String chatId, {
    String? after,
    String? before,
    int limit = 50,
  }) async {
    try {
      final response = await _apiService.get<Map<String, dynamic>>(
        ApiRoutes.chatMessages(chatId),
        noCache: true,
        queryParameters: {'after': ?after, 'before': ?before, 'limit': limit},
      );
      final list = _data(response)?['messages'];
      if (list is! List) return _failure(response);
      return ApiResponse.success(
        data: [
          for (final item in list)
            if (item is Map)
              ChatMessage.fromJson({
                'chatId': chatId,
                ...Map<String, dynamic>.from(item),
              }),
        ],
        statusCode: response.statusCode,
      );
    } catch (e) {
      debugPrint('ChatRepository: messages: $e');
      return ApiResponse.failure(message: chatErrorFallback);
    }
  }

  /// Send a text message. Sending the same [clientId] again returns the
  /// message already saved (AC-9), so a retry never makes a second copy.
  Future<ChatSendResult> sendText(
    String chatId, {
    required String clientId,
    required String text,
  }) async {
    try {
      final response = await _apiService.post<Map<String, dynamic>>(
        ApiRoutes.chatMessages(chatId),
        data: {'clientId': clientId, 'kind': 'text', 'text': text},
      );
      final message = _data(response)?['message'];
      if (message is Map) {
        return ChatSendSaved(
          ChatMessage.fromJson({
            'chatId': chatId,
            ...Map<String, dynamic>.from(message),
          }),
        );
      }
      if (!response.success && _refusedStatuses.contains(response.statusCode)) {
        return ChatSendRefused(
          plainServerMessage(response.message, chatErrorFallback),
        );
      }
      return const ChatSendRetryLater();
    } catch (e) {
      debugPrint('ChatRepository: send: $e');
      return const ChatSendRetryLater();
    }
  }

  /// This phone has every message up to [upTo] (AC-20). Best effort: a
  /// failure is only logged, and the next report carries it.
  Future<bool> markDelivered(String chatId, String upTo) =>
      _position(ApiRoutes.chatDelivered(chatId), upTo);

  /// The person has seen every message up to [upTo] (AC-20).
  Future<bool> markRead(String chatId, String upTo) =>
      _position(ApiRoutes.chatRead(chatId), upTo);

  Future<bool> _position(String path, String upTo) async {
    try {
      final response = await _apiService.post<Map<String, dynamic>>(
        path,
        data: {'upTo': upTo},
      );
      return response.success;
    } catch (e) {
      debugPrint('ChatRepository: position: $e');
      return false;
    }
  }

  /// Mute or unmute this chat's pushes (AC-27). Failure comes back as plain
  /// words in [ApiResponse.message].
  Future<ApiResponse<bool>> setMuted(String chatId, bool muted) async {
    try {
      final response = await _apiService.put<Map<String, dynamic>>(
        ApiRoutes.chatMute(chatId),
        data: {'muted': muted},
      );
      final data = _data(response);
      if (data == null) return _failure(response);
      return ApiResponse.success(data: data['muted'] == true);
    } catch (e) {
      debugPrint('ChatRepository: mute: $e');
      return ApiResponse.failure(message: chatErrorFallback);
    }
  }

  Future<ApiResponse<ChatInfo>> _chat(
    Future<ApiResponse<Map<String, dynamic>>> request,
  ) async {
    try {
      final response = await request;
      final chat = _data(response)?['chat'];
      if (chat is! Map) return _failure(response);
      return ApiResponse.success(
        data: ChatInfo.fromJson(Map<String, dynamic>.from(chat)),
        message: response.message,
        statusCode: response.statusCode,
      );
    } catch (e) {
      debugPrint('ChatRepository: $e');
      return ApiResponse.failure(message: chatErrorFallback);
    }
  }

  Map<String, dynamic>? _data(ApiResponse<Map<String, dynamic>> response) {
    if (!response.success || response.data == null) return null;
    final data = response.data!['data'];
    return data is Map ? Map<String, dynamic>.from(data) : null;
  }

  /// A refusal keeps the server's own sentence when it reads like one; raw
  /// text and a success we couldn't read both become [chatErrorFallback].
  ApiResponse<T> _failure<T>(ApiResponse<Map<String, dynamic>> response) =>
      ApiResponse.failure(
        message: response.success
            ? chatErrorFallback
            : plainServerMessage(response.message, chatErrorFallback),
        statusCode: response.statusCode,
        errorCode: response.errorCode,
      );
}

final chatRepositoryProvider = Provider<ChatRepository>(
  (ref) => ChatRepository(),
);
