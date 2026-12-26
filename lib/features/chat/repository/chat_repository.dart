import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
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
/// What happened to one photo upload (AC-18).
sealed class ChatUploadResult {
  const ChatUploadResult();
}

/// Uploaded: the token the send carries, good for one hour.
class ChatUploaded extends ChatUploadResult {
  const ChatUploaded(this.mediaToken);
  final String mediaToken;
}

/// Refused for good (too big, wrong type, chat closed): plain words.
class ChatUploadRefused extends ChatUploadResult {
  const ChatUploadRefused(this.message);
  final String message;
}

/// No answer or a server fault: try again later.
class ChatUploadRetryLater extends ChatUploadResult {
  const ChatUploadRetryLater();
}

class ChatSendRetryLater extends ChatSendResult {
  const ChatSendRetryLater();
}

/// One page of the Chats list (AC-28).
class ChatListPage {
  const ChatListPage(this.chats, this.nextCursor);

  final List<ChatInfo> chats;

  /// Where the next page starts; null at the end.
  final String? nextCursor;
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

  /// Open (or create) the group chat of the rider's shared trip, from their
  /// own ride (host or joiner) (AC-3).
  Future<ApiResponse<ChatInfo>> openGroupChat(String rideId) => _chat(
    _apiService.post<Map<String, dynamic>>(ApiRoutes.rideGroupChat(rideId)),
  );

  /// One page of this person's chats in their mode, newest first (AC-28).
  /// Null when it could not be read, so the screen says so in plain words.
  Future<ChatListPage?> list({String? before, int limit = 20}) =>
      _list({'before': ?before, 'limit': '$limit'});

  /// Every chat on [rideIds] that has this person in it, newest chat first,
  /// closed and empty ones included, for the Chat buttons (AC-29).
  Future<List<ChatInfo>?> forRides(List<String> rideIds) async {
    if (rideIds.isEmpty) return const [];
    return (await _list({'rideIds': rideIds.join(',')}))?.chats;
  }

  Future<ChatListPage?> _list(Map<String, dynamic> query) async {
    try {
      final response = await _apiService.get<Map<String, dynamic>>(
        ApiRoutes.chats,
        noCache: true,
        queryParameters: query,
      );
      final data = _data(response);
      final list = data?['chats'];
      if (list is! List) return null;
      return ChatListPage([
        for (final item in list)
          if (item is Map) ChatInfo.fromJson(Map<String, dynamic>.from(item)),
      ], data?['nextCursor']?.toString());
    } catch (e) {
      debugPrint('ChatRepository: list: $e');
      return null;
    }
  }

  /// Unread messages across this person's chats in their mode, for the
  /// menu badge (AC-28). Null when it could not be read.
  Future<int?> unreadTotal() async {
    try {
      final response = await _apiService.get<Map<String, dynamic>>(
        ApiRoutes.chatsUnread,
        noCache: true,
      );
      return (_data(response)?['total'] as num?)?.toInt();
    } catch (e) {
      debugPrint('ChatRepository: unread: $e');
      return null;
    }
  }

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
    String? replyTo,
    List<String> mentions = const [],
  }) => send(
    chatId,
    clientId: clientId,
    kind: 'text',
    text: text,
    replyTo: replyTo,
    mentions: mentions,
  );

  /// Send any message: text, a photo with its [mediaToken] and an optional
  /// caption in [text], or a [location] pin (AC-9, AC-14, AC-17). [replyTo]
  /// is the id of the message it quotes (AC-22).
  Future<ChatSendResult> send(
    String chatId, {
    required String clientId,
    required String kind,
    String? text,
    String? mediaToken,
    ChatLocation? location,
    String? replyTo,
    List<String> mentions = const [],
  }) async {
    try {
      final response = await _apiService.post<Map<String, dynamic>>(
        ApiRoutes.chatMessages(chatId),
        data: {
          'clientId': clientId,
          'kind': kind,
          if (text != null && text.isNotEmpty) 'text': text,
          'mediaToken': ?mediaToken,
          if (location != null) 'location': location.toJson(),
          'replyTo': ?replyTo,
          if (mentions.isNotEmpty) 'mentions': mentions,
        },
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

  /// Upload a photo as a private file and get the token its message carries
  /// (AC-18). [onProgress] hears from 0 to 1 as the bytes go.
  Future<ChatUploadResult> uploadPhoto(
    String chatId, {
    required File file,
    int? width,
    int? height,
    void Function(double progress)? onProgress,
  }) => _upload(
    chatId,
    file: file,
    contentType: DioMediaType('image', 'jpeg'),
    fields: {
      'kind': 'photo',
      'width': ?width?.toString(),
      'height': ?height?.toString(),
    },
    onProgress: onProgress,
  );

  /// Upload a voice note (an `.m4a` file; the server checks the name) and get
  /// the token its message carries (AC-15, AC-18). The server takes the
  /// length from Cloudinary; [durationMs] is only a hint.
  Future<ChatUploadResult> uploadVoice(
    String chatId, {
    required File file,
    required int durationMs,
    List<double> waveform = const [],
    void Function(double progress)? onProgress,
  }) => _upload(
    chatId,
    file: file,
    contentType: DioMediaType('audio', 'mp4'),
    fields: {
      'kind': 'voice',
      'durationMs': durationMs.toString(),
      if (waveform.isNotEmpty) 'waveform': jsonEncode(waveform),
    },
    onProgress: onProgress,
  );

  /// Upload a video (an `.mp4` already shrunk on this phone) with its JPEG
  /// preview, and get the token its message carries (AC-16, AC-18). The
  /// server takes the length from Cloudinary; [durationMs] is only a hint.
  Future<ChatUploadResult> uploadVideo(
    String chatId, {
    required File file,
    File? thumb,
    int? durationMs,
    int? width,
    int? height,
    void Function(double progress)? onProgress,
  }) async => _upload(
    chatId,
    file: file,
    contentType: DioMediaType('video', 'mp4'),
    fields: {
      'kind': 'video',
      'durationMs': ?durationMs?.toString(),
      'width': ?width?.toString(),
      'height': ?height?.toString(),
      if (thumb != null)
        'thumb': await MultipartFile.fromFile(
          thumb.path,
          filename: 'thumb.jpg',
          contentType: DioMediaType('image', 'jpeg'),
        ),
    },
    onProgress: onProgress,
  );

  /// How long a chat file may take to go up, and for the server to answer
  /// once it has (it uploads to Cloudinary before it replies). A 25 MB video
  /// on a slow line needs minutes, not the client's 30 seconds.
  static const _uploadSendTimeout = Duration(minutes: 5);
  static const _uploadReplyTimeout = Duration(minutes: 2);

  Future<ChatUploadResult> _upload(
    String chatId, {
    required File file,
    required DioMediaType contentType,
    required Map<String, Object> fields,
    void Function(double progress)? onProgress,
  }) async {
    try {
      final response = await _apiService.uploadFile<Map<String, dynamic>>(
        ApiRoutes.chatMedia(chatId),
        file: file,
        contentType: contentType,
        additionalFields: fields,
        sendTimeout: _uploadSendTimeout,
        receiveTimeout: _uploadReplyTimeout,
        onSendProgress: (sent, total) {
          if (total > 0) onProgress?.call(sent / total);
        },
      );
      final token = _data(response)?['mediaToken'];
      if (token is String && token.isNotEmpty) return ChatUploaded(token);
      if (!response.success && _refusedStatuses.contains(response.statusCode)) {
        return ChatUploadRefused(
          plainServerMessage(response.message, chatErrorFallback),
        );
      }
      return const ChatUploadRetryLater();
    } catch (e) {
      debugPrint('ChatRepository: upload: $e');
      return const ChatUploadRetryLater();
    }
  }

  /// Fresh one hour links for a message's file and a video's preview, when
  /// the stored ones ran out before the download (AC-19). Null when they
  /// can't be had.
  Future<ChatMediaLinks?> mediaLinks(String chatId, String messageId) async {
    try {
      final response = await _apiService.get<Map<String, dynamic>>(
        ApiRoutes.chatMessageMedia(chatId, messageId),
        noCache: true,
      );
      final data = _data(response);
      String? link(Object? value) =>
          value is String && value.isNotEmpty ? value : null;
      final url = link(data?['url']);
      if (url == null) return null;
      return (url: url, thumbUrl: link(data?['thumbUrl']));
    } catch (e) {
      debugPrint('ChatRepository: media link: $e');
      return null;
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

  /// Set this person's reaction on a message, or take it off with a null
  /// [emoji] (AC-23). The answer is everyone's reactions on it.
  Future<ApiResponse<List<ChatReaction>>> setReaction(
    String chatId,
    String messageId,
    String? emoji,
  ) async {
    try {
      final response = await _apiService.put<Map<String, dynamic>>(
        ApiRoutes.chatReaction(chatId, messageId),
        data: {'emoji': emoji},
      );
      final data = _data(response);
      if (data == null) return _failure(response);
      return ApiResponse.success(data: chatReactionsFrom(data['reactions']));
    } catch (e) {
      debugPrint('ChatRepository: reaction: $e');
      return ApiResponse.failure(message: chatErrorFallback);
    }
  }

  /// Report someone else's message (AC-37) with one of [chatReportReasons]
  /// and an optional note. Success is the thanks; failure comes back as the
  /// server's plain words (409 already reported, 503 copy failed, AC-8).
  Future<ApiResponse<void>> reportMessage(
    String chatId,
    String messageId, {
    required String reason,
    String? note,
  }) async {
    try {
      final response = await _apiService.post<Map<String, dynamic>>(
        ApiRoutes.chatReport(chatId, messageId),
        data: {'reason': reason, if (note != null) 'note': note},
      );
      if (!response.success) return _failure(response);
      return ApiResponse.success(data: null);
    } catch (e) {
      debugPrint('ChatRepository: report: $e');
      return ApiResponse.failure(message: chatErrorFallback);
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
