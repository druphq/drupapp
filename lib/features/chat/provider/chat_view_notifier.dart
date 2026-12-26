import 'dart:async';
import 'dart:io';

import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/provider/chat_sync.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One open chat as its screen shows it (drupapp spec 0012).
class ChatViewState extends Equatable {
  const ChatViewState({
    this.chat,
    this.messages = const [],
    this.loading = true,
    this.error,
    this.hasOlder = true,
    this.loadingOlder = false,
    this.revision = 0,
    this.typing,
    this.replying,
  });

  final ChatInfo? chat;
  final List<ChatMessage> messages;

  /// True until the phone's copy or the server's answer is in.
  final bool loading;

  /// Plain words when the chat can't be read and the phone has no copy.
  final String? error;
  final bool hasOlder;
  final bool loadingOlder;

  /// Moves on when the closing time passes, so the screen checks again
  /// whether sending is still open (AC-31).
  final int revision;

  /// Someone else typing or recording right now (AC-21).
  final ChatTyping? typing;

  /// The message the next send replies to, shown above the composer
  /// (AC-22).
  final ChatReplyTo? replying;

  ChatViewState copyWith({
    ChatInfo? chat,
    List<ChatMessage>? messages,
    bool? loading,
    String? error,
    bool clearError = false,
    bool? hasOlder,
    bool? loadingOlder,
    int? revision,
    ChatTyping? typing,
    bool clearTyping = false,
    ChatReplyTo? replying,
    bool clearReplying = false,
  }) => ChatViewState(
    chat: chat ?? this.chat,
    messages: messages ?? this.messages,
    loading: loading ?? this.loading,
    error: clearError ? null : (error ?? this.error),
    hasOlder: hasOlder ?? this.hasOlder,
    loadingOlder: loadingOlder ?? this.loadingOlder,
    revision: revision ?? this.revision,
    typing: clearTyping ? null : (typing ?? this.typing),
    replying: clearReplying ? null : (replying ?? this.replying),
  );

  @override
  List<Object?> get props => [
    chat,
    messages,
    loading,
    error,
    hasOlder,
    loadingOlder,
    revision,
    typing?.userId,
    typing?.state,
    replying,
  ];
}

/// Runs one chat screen: shows the phone's copy at once, reads the chat and
/// any missed messages from the server (AC-12), and sets a timer for
/// `closesAt` so the composer swaps to the closed bar on its own (AC-31).
class ChatViewNotifier extends StateNotifier<ChatViewState> {
  ChatViewNotifier(
    this._source,
    this.chatId, {
    DateTime Function()? clock,
    bool Function()? inFront,
  }) : _clock = clock ?? DateTime.now,
       _inFront = inFront ?? _appInFront,
       super(const ChatViewState()) {
    final source = _source;
    if (source == null) {
      state = state.copyWith(loading: false, error: chatErrorFallback);
      return;
    }
    source.opened(chatId);
    _chatSub = source.watchChat(chatId).listen(_onChat);
    _messagesSub = source.watchMessages(chatId).listen((messages) {
      if (!mounted) return;
      final typing = state.typing;
      final typedOne =
          typing != null &&
          messages.length > state.messages.length &&
          messages.last.senderId == typing.userId;
      state = state.copyWith(messages: messages, clearTyping: typedOne);
      _reportRead();
    });
    _typingSub = source.typingIn(chatId).listen(_onTyping);
    _lifecycle = AppLifecycleListener(onResume: _reportRead);
    unawaited(refresh());
    unawaited(source.catchUp(chatId));
  }

  final ChatSource? _source;
  final String chatId;
  final DateTime Function() _clock;
  final bool Function() _inFront;
  StreamSubscription<ChatTyping>? _typingSub;
  AppLifecycleListener? _lifecycle;
  Timer? _typingTimer;
  String _sentTyping = 'idle';
  DateTime? _sentTypingAt;

  /// "typing…" clears this long after the last signal (AC-21).
  static const typingTimeout = Duration(seconds: 5);

  /// A phone repeats "typing" at most this often (AC-21).
  static const typingRepeat = Duration(seconds: 3);

  /// While recording, "recording" is repeated this often: past the server's
  /// 3 second limit for one state, so none is dropped, and inside the other
  /// phone's 5 seconds, so the line never blinks out (AC-15, AC-21).
  static const recordingRepeat = Duration(seconds: 4);

  Timer? _recordingTimer;

  static bool _appInFront() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return lifecycle == null || lifecycle == AppLifecycleState.resumed;
  }

  StreamSubscription<ChatInfo?>? _chatSub;
  StreamSubscription<List<ChatMessage>>? _messagesSub;
  Timer? _closeTimer;

  /// The signed in person, to tell their own bubbles apart.
  String get viewerId => _source?.viewerId ?? '';

  void _onChat(ChatInfo? chat) {
    if (!mounted || chat == null) return;
    state = state.copyWith(
      chat: chat,
      loading: false,
      clearError: true,
      // Nothing can be sent once the chat closes, so a pending reply goes.
      clearReplying: !chat.sendOpenAt(_clock()),
    );
    _scheduleClose(chat);
  }

  /// When sending closes at a known time, read the chat again then (AC-31).
  void _scheduleClose(ChatInfo chat) {
    _closeTimer?.cancel();
    _closeTimer = null;
    final closesAt = chat.closesAt;
    if (!chat.sendOpen || closesAt == null) return;
    final wait = closesAt.difference(_clock());
    _closeTimer = Timer(wait.isNegative ? Duration.zero : wait, () {
      if (!mounted) return;
      state = state.copyWith(revision: state.revision + 1);
      unawaited(refresh());
    });
  }

  void _onTyping(ChatTyping typing) {
    if (!mounted) return;
    _typingTimer?.cancel();
    if (typing.isIdle) {
      state = state.copyWith(clearTyping: true);
      return;
    }
    state = state.copyWith(typing: typing);
    _typingTimer = Timer(typingTimeout, () {
      if (mounted) state = state.copyWith(clearTyping: true);
    });
  }

  /// Messages on screen in the open chat count as read (AC-20): the newest
  /// from someone else, while the app is in front.
  void _reportRead() {
    final source = _source;
    if (source == null || !mounted || !_inFront()) return;
    final viewer = source.viewerId;
    String? newest;
    for (final m in state.messages) {
      final id = m.id;
      if (id == null || m.senderId == null || m.senderId == viewer) continue;
      if (newest == null || id.compareTo(newest) > 0) newest = id;
    }
    if (newest != null) unawaited(source.markRead(chatId, newest));
  }

  /// The composer's text changed: tell the others "typing…", at most every
  /// 3 seconds, and "idle" once it is empty (AC-21).
  void composing(String text) {
    final source = _source;
    if (source == null || !canSend) return;
    final now = _clock();
    if (text.trim().isEmpty) {
      if (_sentTyping != 'idle') _sendTyping('idle', now);
      return;
    }
    final last = _sentTypingAt;
    if (_sentTyping != 'typing' ||
        last == null ||
        now.difference(last) >= typingRepeat) {
      _sendTyping('typing', now);
    }
  }

  /// A voice note started or stopped recording: tell the others
  /// "recording audio…" until it stops, then "idle" (AC-15, AC-21).
  void recording(bool on) {
    _recordingTimer?.cancel();
    _recordingTimer = null;
    final source = _source;
    if (source == null) return;
    if (!on) {
      if (_sentTyping != 'idle') _sendTyping('idle', _clock());
      return;
    }
    if (!canSend) return;
    _sendTyping('recording', _clock());
    _recordingTimer = Timer.periodic(recordingRepeat, (_) {
      if (mounted) _sendTyping('recording', _clock());
    });
  }

  void _sendTyping(String typingState, DateTime now) {
    _sentTyping = typingState;
    _sentTypingAt = now;
    _source?.sendTyping(chatId, typingState);
  }

  /// Mute or unmute this chat's pushes (AC-27). Plain words on failure.
  Future<String?> setMuted(bool muted) async {
    final source = _source;
    if (source == null) return chatErrorFallback;
    return source.setMuted(chatId, muted);
  }

  /// Read the chat again from the server.
  Future<void> refresh() async {
    final source = _source;
    if (source == null) return;
    final error = await source.refreshChat(chatId);
    if (!mounted) return;
    if (error != null && state.chat == null) {
      state = state.copyWith(loading: false, error: error);
    }
  }

  /// Try again after the chat couldn't be read.
  Future<void> retryLoad() async {
    state = state.copyWith(loading: true, clearError: true);
    await refresh();
    final source = _source;
    if (source != null) unawaited(source.catchUp(chatId));
  }

  /// Whether the person may send right now (AC-4, AC-31).
  bool get canSend => state.chat?.sendOpenAt(_clock()) ?? false;

  /// Whether this person is the driver in this chat: driver mode shows the
  /// one tap replies (AC-24).
  bool get isDriver {
    for (final m in state.chat?.members ?? const <ChatMember>[]) {
      if (m.userId == viewerId) return m.role == 'driver';
    }
    return false;
  }

  /// Quote [message] above the composer; the next send replies to it
  /// (AC-22). Only a saved message that isn't a system notice, while
  /// sending is open.
  void startReply(ChatMessage message) {
    if (!canSend || message.senderId == null) return;
    String? name;
    for (final m in state.chat?.members ?? const <ChatMember>[]) {
      if (m.userId == message.senderId) name = m.firstName;
    }
    final quote = ChatReplyTo.of(message, senderName: name);
    if (quote != null) state = state.copyWith(replying: quote);
  }

  void cancelReply() => state = state.copyWith(clearReplying: true);

  /// The pending quote, taken for one send.
  ChatReplyTo? _takeReply() {
    final quote = state.replying;
    if (quote != null) state = state.copyWith(clearReplying: true);
    return quote;
  }

  /// Pick or take off a reaction on a saved message (AC-23). Plain words
  /// when it didn't work.
  Future<String?> react(ChatMessage message, String emoji) async {
    final source = _source;
    if (source == null || !canSend || message.id == null) {
      return chatErrorFallback;
    }
    return source.react(chatId, message, emoji);
  }

  /// Send a text, with the members it names with @ in a group (AC-35).
  Future<void> sendText(String text, {List<String> mentions = const []}) async {
    if (text.trim().isEmpty || !canSend) return;
    if (_sentTyping != 'idle') _sendTyping('idle', _clock());
    await _source?.sendText(
      chatId,
      text,
      replyTo: _takeReply(),
      mentions: state.chat?.isGroup == true ? mentions : const [],
    );
  }

  /// Send a photo already shrunk on this phone, with an optional caption
  /// (AC-14).
  Future<void> sendPhoto({
    required String path,
    String caption = '',
    int? width,
    int? height,
  }) async {
    if (!canSend) return;
    await _source?.sendPhoto(
      chatId,
      path: path,
      caption: caption,
      width: width,
      height: height,
      replyTo: _takeReply(),
    );
  }

  /// Send a location pin (AC-17).
  Future<void> sendLocation(ChatLocation location) async {
    if (!canSend) return;
    await _source?.sendLocation(chatId, location, replyTo: _takeReply());
  }

  /// Send a voice note recorded on this phone (AC-15).
  Future<void> sendVoice({
    required String path,
    required int durationMs,
    List<double> waveform = const [],
  }) async {
    if (!canSend) return;
    await _source?.sendVoice(
      chatId,
      path: path,
      durationMs: durationMs,
      waveform: waveform,
      replyTo: _takeReply(),
    );
  }

  /// Send a video already shrunk on this phone, with its preview image and
  /// an optional caption (AC-16).
  Future<void> sendVideo({
    required String path,
    String? thumbPath,
    String caption = '',
    int? durationMs,
    int? width,
    int? height,
  }) async {
    if (!canSend) return;
    await _source?.sendVideo(
      chatId,
      path: path,
      thumbPath: thumbPath,
      caption: caption,
      durationMs: durationMs,
      width: width,
      height: height,
      replyTo: _takeReply(),
    );
  }

  /// A message's file on this phone, downloading it the first time (AC-19).
  Future<File?> mediaFile(ChatMessage message) async =>
      await _source?.mediaFile(message);

  /// A video's preview image on this phone (AC-16).
  Future<File?> mediaThumb(ChatMessage message) async =>
      await _source?.mediaThumb(message);

  /// How far a message's file has downloaded (AC-19).
  ValueListenable<double?>? downloadProgress(ChatMessage message) =>
      _source?.downloadProgress(message);

  /// A waiting photo's upload progress (AC-14).
  ValueListenable<double?>? uploadProgress(String clientId) =>
      _source?.uploadProgress(clientId);

  Future<void> retry(String clientId) async => _source?.retry(clientId);

  Future<void> discard(String clientId) async => _source?.discard(clientId);

  /// Load earlier messages when the person scrolls to the top.
  Future<void> loadOlder() async {
    final source = _source;
    if (source == null || state.loadingOlder || !state.hasOlder) return;
    state = state.copyWith(loadingOlder: true);
    final more = await source.loadOlder(chatId);
    if (!mounted) return;
    state = state.copyWith(loadingOlder: false, hasOlder: more);
  }

  @override
  void dispose() {
    _recordingTimer?.cancel();
    if (_sentTyping != 'idle') _source?.sendTyping(chatId, 'idle');
    _typingTimer?.cancel();
    _lifecycle?.dispose();
    unawaited(_typingSub?.cancel());
    _closeTimer?.cancel();
    unawaited(_chatSub?.cancel());
    unawaited(_messagesSub?.cancel());
    _source?.closed(chatId);
    super.dispose();
  }
}

final chatViewProvider = StateNotifierProvider.autoDispose
    .family<ChatViewNotifier, ChatViewState, String>(
      (ref, chatId) => ChatViewNotifier(ref.watch(chatSourceProvider), chatId),
    );
