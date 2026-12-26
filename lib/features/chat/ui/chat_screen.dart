import 'dart:async';
import 'package:drup/di/notifiers.dart';
import 'package:drup/features/calls/provider/call_notifier.dart';
import 'package:drup/features/calls/provider/group_call_notifier.dart';
import 'package:drup/features/app_config/app_config_repository.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/model/group_call.dart';
import 'package:drup/features/calls/ui/widgets/riding_with_card.dart';
import 'package:drup/features/calls/service/microphone_permission.dart';
import 'package:drup/features/calls/ui/widgets/call_button.dart';
import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/model/quick_replies.dart';
import 'package:drup/features/chat/provider/chat_view_notifier.dart';
import 'package:drup/features/chat/service/voice_player.dart';
import 'package:drup/features/chat/service/voice_recorder.dart';
import 'dart:io';

import 'package:drup/features/chat/ui/chat_attach.dart';
import 'package:drup/features/chat/ui/chat_format.dart';
import 'package:drup/features/chat/ui/chat_video.dart';
import 'package:drup/features/chat/ui/widgets/chat_bubble.dart';
import 'package:drup/features/chat/ui/widgets/chat_composer.dart';
import 'package:drup/features/chat/ui/widgets/chat_group_avatars.dart';
import 'package:drup/features/chat/ui/widgets/chat_reply.dart';
import 'package:drup/features/chat/ui/widgets/chat_report_sheet.dart';
import 'package:drup/features/chat/repository/chat_repository.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

/// One chat (drupapp spec 0012): the other person at the top, messages in
/// server order with date separators, and the composer, or the closed bar
/// once sending has closed (AC-31, AC-32).
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.chatId});

  final String chatId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _scroll = ScrollController();

  /// Messages already on screen when it opened; only later ones animate in.
  Set<String>? _initialKeys;

  /// Records voice notes while this chat is open (AC-15).
  late final VoiceNoteRecorder _voice;
  late final VoicePlayer _player;

  /// The composer's box, focused when a reply starts (AC-22).
  final _focus = FocusNode();

  /// Each message's place in the list, by its key, so a tap on a quote can
  /// scroll to the original (AC-22).
  final _places = <String, GlobalKey>{};

  /// The message a quote tap just scrolled to, marked for a moment.
  String? _highlighted;
  Timer? _highlightTimer;

  @override
  void initState() {
    super.initState();
    _voice = VoiceNoteRecorder(recorder: ref.read(voiceRecorderProvider));
    _player = ref.read(voicePlayerProvider);
    _scroll.addListener(_maybeLoadOlder);
  }

  @override
  void dispose() {
    // Leaving the chat throws away a recording and stops a playing note.
    _voice.dispose();
    unawaited(_player.pause());
    _highlightTimer?.cancel();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  ChatViewNotifier get _notifier =>
      ref.read(chatViewProvider(widget.chatId).notifier);

  /// The name a quote shows: "You", or the quoted person's first name.
  String _quoteName(ChatReplyTo quote) {
    final chat = ref.read(chatViewProvider(widget.chatId)).chat;
    String? fallback;
    for (final m in chat?.members ?? const <ChatMember>[]) {
      if (m.userId == quote.senderId) fallback = m.displayName;
    }
    return chatQuoteName(quote, _notifier.viewerId, fallback: fallback);
  }

  /// Quote a message above the composer and bring up the keyboard (AC-22).
  void _startReply(ChatMessage message) {
    _notifier.startReply(message);
    if (ref.read(chatViewProvider(widget.chatId)).replying != null) {
      _focus.requestFocus();
    }
  }

  /// The long press menu (AC-22, AC-23, AC-37): reactions and Reply while
  /// sending is open, Copy for a message with text, Report on someone
  /// else's saved message.
  Future<void> _showActions(ChatMessage message) async {
    final notifier = _notifier;
    final open = notifier.canSend;
    final words = message.text ?? '';
    final canReport =
        message.id != null &&
        !message.isSystem &&
        message.senderId != null &&
        message.senderId != notifier.viewerId;
    // The box gives up focus, so closing the menu doesn't bring the
    // keyboard back; Reply focuses it again.
    _focus.unfocus();
    final action = await showChatMessageActions(
      context,
      canReact: open,
      canReply: open,
      canCopy: words.trim().isNotEmpty,
      canReport: canReport,
      myReaction: message.reactionOf(notifier.viewerId),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case ChatReactAction(:final emoji):
        final error = await notifier.react(message, emoji);
        if (error != null && mounted) _say(error);
      case ChatReplyAction():
        _startReply(message);
      case ChatCopyAction():
        await Clipboard.setData(ClipboardData(text: words));
        if (mounted) _say('Copied.');
      case ChatReportAction():
        await _report(message);
    }
  }

  /// Report someone else's message (AC-37): reasons and a note in a sheet,
  /// then a thank you. Errors (already reported, the copy failed) show in
  /// the sheet in the server's plain words.
  Future<void> _report(ChatMessage message) async {
    final messageId = message.id;
    if (messageId == null) return;
    final repository = ref.read(chatRepositoryProvider);
    final sent = await showChatReportSheet(
      context,
      onSend: (reason, note) async {
        final response = await repository.reportMessage(
          widget.chatId,
          messageId,
          reason: reason,
          note: note,
        );
        return response.success
            ? null
            : (response.message ?? chatErrorFallback);
      },
    );
    if (sent && mounted) _say('Thanks. Our team will look into it.');
  }

  /// Scroll to the message a quote points at, when it is loaded on this
  /// phone, and mark it for a moment (AC-22). The list only builds what is
  /// near the screen, so it steps up towards older messages until the
  /// original is built, then brings it into view.
  Future<void> _showQuoted(String messageId) async {
    final messages = ref.read(chatViewProvider(widget.chatId)).messages;
    ChatMessage? target;
    for (final m in messages) {
      if (m.id == messageId) target = m;
    }
    if (target == null) {
      _say("That message isn't loaded. Scroll up to find it.");
      return;
    }
    final key = _places[target.key];
    for (var step = 0; step < 40 && key?.currentContext == null; step++) {
      if (!_scroll.hasClients) break;
      final position = _scroll.position;
      final next = (position.pixels + position.viewportDimension * 0.8).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if (next == position.pixels) break;
      _scroll.jumpTo(next);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    final place = key?.currentContext;
    if (place == null || !place.mounted) {
      _say("That message isn't loaded. Scroll up to find it.");
      return;
    }
    await Scrollable.ensureVisible(
      place,
      alignment: 0.5,
      duration: prefersLessMotion(context)
          ? Duration.zero
          : DurationsConfig.fast,
      curve: Curves.easeInOut,
    );
    if (!mounted) return;
    setState(() => _highlighted = target!.key);
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _highlighted = null);
    });
  }

  /// The voice note explainer (AC-42); the person holds the mic again once
  /// it is allowed.
  Future<void> _askMicrophone() async {
    await ensureMicrophoneFor(
      context,
      line: 'Drup needs your microphone to record voice notes.',
      blocked:
          "Drup can't use your microphone. Turn it on in Settings to record voice notes.",
    );
  }

  static bool _callOn(CallPhase p) =>
      p != CallPhase.idle && p != CallPhase.ended;
  static bool _groupCallOn(GroupCallPhase p) =>
      p != GroupCallPhase.idle && p != GroupCallPhase.ended;

  bool _callOnNow() =>
      _callOn(ref.read(callNotifierProvider).phase) ||
      _groupCallOn(ref.read(groupCallNotifierProvider).phase);

  /// A call owns the microphone while it is on, so no voice note then.
  String? _recordingBlocked() =>
      _callOnNow() ? "You can't record a voice note during a call." : null;

  /// A call coming in (or starting) mid hold throws the note away.
  void _callStarted(bool? before, bool on) {
    if (!on || before == true || !_voice.recording) return;
    unawaited(_voice.cancel());
    _recording(false);
  }

  void _recording(bool on) {
    if (!mounted) return;
    if (on) unawaited(_player.pause());
    ref.read(chatViewProvider(widget.chatId).notifier).recording(on);
  }

  /// Whether the microphone is already allowed; a failed check counts as
  /// not yet, so the explainer shows.
  Future<bool> _microphoneReady() async {
    try {
      return (await Permission.microphone.status).isGranted;
    } catch (_) {
      return false;
    }
  }

  /// The list is reversed, so its top is the far end of the scroll.
  void _maybeLoadOlder() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.pixels >= position.maxScrollExtent - 200) {
      ref.read(chatViewProvider(widget.chatId).notifier).loadOlder();
    }
  }

  /// The attach button: a photo or video from the camera or gallery,
  /// previewed with a caption, or the current location after a check
  /// (AC-14, AC-16, AC-17).
  Future<void> _attach() async {
    final notifier = ref.read(chatViewProvider(widget.chatId).notifier);
    final choice = await showChatAttachSheet(context);
    if (choice == null || !mounted) return;
    switch (choice) {
      case ChatAttachChoice.location:
        final location = await findChatLocation(context);
        if (location == null || !mounted) return;
        if (await confirmChatLocation(context, location)) {
          await notifier.sendLocation(location);
        }
      case ChatAttachChoice.camera:
        final photo = await pickChatPhoto(context);
        if (photo == null || !mounted) return;
        await _sendPhoto(
          ChatPickedPhotoFile(
            photo.path,
            width: photo.width,
            height: photo.height,
          ),
        );
      case ChatAttachChoice.video:
        // A call owns the microphone, so the camera couldn't record sound.
        if (_callOnNow()) {
          _say("You can't record a video during a call.");
          return;
        }
        final video = await recordChatVideo(
          context,
          tools: ref.read(chatVideoToolsProvider),
        );
        if (video != null && mounted) await _sendVideo(video);
      case ChatAttachChoice.gallery:
        final picked = await pickChatGallery(
          context,
          maxSide: chatPhotoMaxSide,
          tools: ref.read(chatVideoToolsProvider),
        );
        if (picked == null || !mounted) return;
        switch (picked) {
          case ChatPickedPhotoFile():
            await _sendPhoto(picked);
          case ChatPickedVideoFile():
            await _sendVideo(picked);
        }
    }
  }

  Future<void> _sendPhoto(ChatPickedPhotoFile photo) async {
    final notifier = ref.read(chatViewProvider(widget.chatId).notifier);
    final caption = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => ChatPhotoSendScreen(image: FileImage(File(photo.path))),
      ),
    );
    if (caption == null) return;
    await notifier.sendPhoto(
      path: photo.path,
      caption: caption,
      width: photo.width,
      height: photo.height,
    );
  }

  /// Shrink and preview the video with a caption, then send it (AC-16).
  Future<void> _sendVideo(ChatPickedVideoFile picked) async {
    final notifier = ref.read(chatViewProvider(widget.chatId).notifier);
    unawaited(_player.pause());
    final chosen = await Navigator.of(context).push<ChatVideoToSend>(
      MaterialPageRoute(builder: (_) => ChatVideoSendScreen(picked: picked)),
    );
    if (chosen == null) return;
    final video = chosen.video;
    await notifier.sendVideo(
      path: video.path,
      thumbPath: video.thumbPath,
      caption: chosen.caption,
      durationMs: video.durationMs,
      width: video.width,
      height: video.height,
    );
  }

  void _say(String words) {
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(words)));
  }

  Future<void> _showFailedActions(ChatMessage message) async {
    final clientId = message.clientId;
    if (clientId == null) return;
    final notifier = ref.read(chatViewProvider(widget.chatId).notifier);
    final colors = context.colors;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: colors.surface,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
              child: Text(
                message.error ?? chatErrorFallback,
                style: TextStyles.t2.copyWith(color: colors.textPrimary),
              ),
            ),
            ListTile(
              minTileHeight: 56,
              leading: Icon(Icons.refresh, color: colors.textPrimary),
              title: Text(
                'Retry',
                style: TextStyles.t2.copyWith(color: colors.textPrimary),
              ),
              onTap: () => Navigator.pop(context, 'retry'),
            ),
            ListTile(
              minTileHeight: 56,
              leading: Icon(Icons.delete_outline, color: colors.errorText),
              title: Text(
                'Delete',
                style: TextStyles.t2.copyWith(color: colors.errorText),
              ),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    switch (choice) {
      case 'retry':
        await notifier.retry(clientId);
      case 'delete':
        await notifier.discard(clientId);
    }
  }

  /// Mute or Unmute from the menu (AC-27), saying so either way.
  Future<void> _setMuted(bool muted) async {
    final error = await ref
        .read(chatViewProvider(widget.chatId).notifier)
        .setMuted(muted);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            error ??
                (muted
                    ? 'Chat muted. You won’t get notifications from it.'
                    : 'Chat unmuted.'),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    ref.listen<bool>(
      callNotifierProvider.select((s) => _callOn(s.phase)),
      _callStarted,
    );
    ref.listen<bool>(
      groupCallNotifierProvider.select((s) => _groupCallOn(s.phase)),
      _callStarted,
    );
    final state = ref.watch(chatViewProvider(widget.chatId));
    final notifier = ref.read(chatViewProvider(widget.chatId).notifier);
    final chat = state.chat;
    final viewerId = notifier.viewerId;
    final isGroup = chat?.isGroup == true;
    // A group has no one other person: its header shows the riders (AC-30).
    final other = isGroup ? null : chat?.otherMember(viewerId);

    if (state.messages.isNotEmpty && _initialKeys == null) {
      _initialKeys = {for (final m in state.messages) m.key};
    }

    final Widget body;
    if (chat == null && state.loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (chat == null) {
      body = _ErrorView(
        message: state.error ?? chatErrorFallback,
        onRetry: notifier.retryLoad,
      );
    } else {
      body = Column(
        children: [
          Expanded(
            child: state.messages.isEmpty
                ? _EmptyView(name: other?.displayName)
                : _MessageList(
                    controller: _scroll,
                    messages: state.messages,
                    chat: chat,
                    viewerId: viewerId,
                    initialKeys: _initialKeys ?? const {},
                    loadingOlder: state.loadingOlder,
                    onFailedTap: _showFailedActions,
                    loadMedia: notifier.mediaFile,
                    loadThumb: notifier.mediaThumb,
                    downloadProgress: notifier.downloadProgress,
                    uploadProgress: notifier.uploadProgress,
                    canReply: notifier.canSend,
                    places: _places,
                    highlighted: _highlighted,
                    quoteName: _quoteName,
                    onLongPress: _showActions,
                    onSwipeReply: _startReply,
                    onQuoteTap: _showQuoted,
                  ),
          ),
          if (notifier.canSend)
            ChatComposer(
              onSend: notifier.sendText,
              mentionable: isGroup ? chat.currentMembers : const [],
              mentionTint: (m) => chatMemberTint(context, chat, m.userId),
              viewerId: viewerId,
              onSendMentions: isGroup
                  ? (text, mentions) =>
                        notifier.sendText(text, mentions: mentions)
                  : null,
              onChanged: notifier.composing,
              onAttach: _attach,
              voice: _voice,
              microphoneReady: _microphoneReady,
              askMicrophone: _askMicrophone,
              onRecording: _recording,
              recordingBlocked: _recordingBlocked,
              onVoiceNote: (note) => notifier.sendVoice(
                path: note.path,
                durationMs: note.durationMs,
                waveform: note.waveform,
              ),
              focusNode: _focus,
              quote: state.replying == null
                  ? null
                  : ChatQuoteBar(
                      quote: state.replying!,
                      name: _quoteName(state.replying!),
                      onClose: notifier.cancelReply,
                    ),
              quickReplies: notifier.isDriver ? chatQuickReplies : const [],
              onQuickReply: notifier.sendText,
            )
          else
            ChatClosedBar(text: chatClosedText(chat.expiresAt, DateTime.now())),
        ],
      );
    }

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.surface,
        titleSpacing: 0,
        title: isGroup
            ? _GroupTitle(chat: chat!, viewerId: viewerId, typing: state.typing)
            : _ChatTitle(
                member: other,
                fallback: chat?.title,
                typing: state.typing,
              ),
        actions: [
          if (chat != null && other != null)
            _CallAction(chat: chat, other: other),
          if (chat != null && isGroup)
            _GroupCallAction(chat: chat, viewerId: viewerId),
          if (chat != null)
            PopupMenuButton<_MenuChoice>(
              tooltip: 'More',
              iconSize: 24,
              padding: const EdgeInsets.all(12),
              onSelected: (choice) => switch (choice) {
                _MenuChoice.mute => _setMuted(true),
                _MenuChoice.unmute => _setMuted(false),
                _MenuChoice.members => showChatMembers(
                  context,
                  chat: chat,
                  viewerId: viewerId,
                ),
              },
              itemBuilder: (context) => [
                if (isGroup)
                  PopupMenuItem(
                    value: _MenuChoice.members,
                    height: 48,
                    child: Row(
                      children: [
                        Icon(Icons.group_outlined, color: colors.textPrimary),
                        const SizedBox(width: 12),
                        Text(
                          'Members',
                          style: TextStyles.t2.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                PopupMenuItem(
                  value: chat.muted ? _MenuChoice.unmute : _MenuChoice.mute,
                  height: 48,
                  child: Row(
                    children: [
                      Icon(
                        chat.muted
                            ? Icons.notifications_active_outlined
                            : Icons.notifications_off_outlined,
                        color: colors.textPrimary,
                      ),
                      const SizedBox(width: 12),
                      Text(
                        chat.muted ? 'Unmute' : 'Mute',
                        style: TextStyles.t2.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
      body: body,
    );
  }
}

/// What the chat's menu can do (AC-27, AC-30).
enum _MenuChoice { mute, unmute, members }

/// "typing…" or "recording audio…", with the name in a group (AC-21).
String? _typingLine(ChatTyping? typing, {bool isGroup = false}) {
  final t = typing;
  if (t == null || t.isIdle) return null;
  final what = t.state == 'recording' ? 'recording audio…' : 'typing…';
  final name = t.firstName;
  return isGroup && name != null ? '$name is $what' : what;
}

class _ChatTitle extends StatelessWidget {
  const _ChatTitle({required this.member, required this.fallback, this.typing});

  final ChatMember? member;
  final String? fallback;
  final ChatTyping? typing;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final name = member?.displayName ?? fallback ?? 'Chat';
    final photo = member?.photo;
    final initial = name.isEmpty ? '' : name.substring(0, 1).toUpperCase();
    return Row(
      children: [
        CircleAvatar(
          radius: 20,
          backgroundColor: colors.accentSoft,
          foregroundImage: photo == null ? null : NetworkImage(photo),
          child: Text(
            initial,
            style: TextStyles.t2.copyWith(color: colors.accent),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyles.t2.copyWith(color: colors.textPrimary),
              ),
              if (_typingLine(typing) case final line?)
                Text(
                  line,
                  style: TextStyles.t3.copyWith(
                    fontWeight: FontWeight.w400,
                    color: colors.accent,
                  ),
                )
              else if (member != null)
                Text(
                  member!.roleLabel,
                  style: TextStyles.t3.copyWith(
                    fontWeight: FontWeight.w400,
                    color: colors.textSecondary,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A group chat's header (AC-30): the riders' stacked photos, "Shared ride",
/// and the riders still on the trip by first name, or who is typing (AC-21).
class _GroupTitle extends StatelessWidget {
  const _GroupTitle({required this.chat, required this.viewerId, this.typing});

  final ChatInfo chat;
  final String viewerId;
  final ChatTyping? typing;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final others = [
      for (final m in chat.currentMembers)
        if (m.userId != viewerId) m,
    ];
    final typingLine = _typingLine(typing, isGroup: true);
    final names = others.isEmpty
        ? 'Riders on this trip'
        : ['You', ...others.map((m) => m.displayName)].join(', ');
    return Row(
      children: [
        ChatGroupAvatars(
          members: others,
          size: 40,
          tintOf: (m) => chatMemberTint(context, chat, m.userId),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                chat.title ?? 'Shared ride',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyles.t2.copyWith(color: colors.textPrimary),
              ),
              // Each rider's name in their own colour, so two with the
              // same first name can be told apart.
              Text.rich(
                TextSpan(
                  children: typingLine != null || others.isEmpty
                      ? [TextSpan(text: typingLine ?? names)]
                      : [
                          const TextSpan(text: 'You'),
                          for (final m in others) ...[
                            const TextSpan(text: ', '),
                            TextSpan(
                              text: m.displayName,
                              style: TextStyle(
                                color: chatMemberTint(
                                  context,
                                  chat,
                                  m.userId,
                                )?.fg,
                              ),
                            ),
                          ],
                        ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyles.t3.copyWith(
                  fontWeight: FontWeight.w400,
                  color: typingLine != null
                      ? colors.accent
                      : colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The Call group icon in a group chat's top bar (AC-30): starts the spec
/// 0010 group call, the same one Call group on the "Riding with" card starts.
/// Shows only while that call is allowed right now: both group call switches
/// are on (read fresh) and the server named a group call, which it does only
/// while the window is open and the group has 2 or more riders.
class _GroupCallAction extends ConsumerWidget {
  const _GroupCallAction({required this.chat, required this.viewerId});

  final ChatInfo chat;
  final String viewerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final call = chat.call;
    final switchOn = ref.watch(groupCallsEnabledProvider).valueOrNull == true;
    if (call == null ||
        !call.isGroup ||
        !switchOn ||
        !chat.sendOpenAt(DateTime.now())) {
      return const SizedBox.shrink();
    }
    final group = RideGroup(
      id: chat.rideId,
      members: [
        for (final m in chat.currentMembers)
          GroupRider(
            userId: m.userId,
            firstName: m.firstName,
            photoUrl: m.photo,
            isYou: m.userId == viewerId,
          ),
      ],
    );
    return IconButton(
      tooltip: 'Call the group',
      iconSize: 24,
      padding: const EdgeInsets.all(12),
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      icon: Icon(Icons.call, color: context.colors.accent),
      onPressed: () => startGroupCall(context, ref, call.rideId, group),
    );
  }
}

/// In a group, the sender's first name goes above the first of their bubbles
/// in a row: after someone else's message, a notice or a new day (AC-32).
String? _groupSenderName(
  ChatInfo chat,
  List<ChatMessage> messages,
  int index,
  String viewerId,
) {
  if (!chat.isGroup) return null;
  final message = messages[index];
  if (message.isSystem || message.isMine(viewerId)) return null;
  if (index > 0) {
    final previous = messages[index - 1];
    if (!previous.isSystem &&
        previous.senderId == message.senderId &&
        !chatNewDay(previous.createdAt, message.createdAt)) {
      return null;
    }
  }
  return chat.memberById(message.senderId)?.displayName ?? 'Rider';
}

/// The first names a message's `mentions` hold, for the highlight (AC-35).
List<String> _mentionNames(ChatInfo chat, ChatMessage message) => [
  for (final id in message.mentions)
    if (chat.memberById(id)?.displayName case final name?) name,
];

/// Messages bottom up (a reversed list), with a date separator before the
/// first message of each day (AC-32).
class _MessageList extends StatelessWidget {
  const _MessageList({
    required this.controller,
    required this.messages,
    required this.chat,
    required this.viewerId,
    required this.initialKeys,
    required this.loadingOlder,
    required this.onFailedTap,
    required this.loadMedia,
    required this.loadThumb,
    required this.downloadProgress,
    required this.uploadProgress,
    required this.canReply,
    required this.places,
    required this.highlighted,
    required this.quoteName,
    required this.onLongPress,
    required this.onSwipeReply,
    required this.onQuoteTap,
  });

  /// Whether sending is open, so a swipe can start a reply (AC-22).
  final bool canReply;

  /// Each message's place in the list, by its key (AC-22).
  final Map<String, GlobalKey> places;
  final String? highlighted;
  final String Function(ChatReplyTo quote) quoteName;
  final ValueChanged<ChatMessage> onLongPress;
  final ValueChanged<ChatMessage> onSwipeReply;
  final ValueChanged<String> onQuoteTap;

  final Future<File?> Function(ChatMessage message) loadMedia;
  final Future<File?> Function(ChatMessage message) loadThumb;
  final ValueListenable<double?>? Function(ChatMessage message)
  downloadProgress;
  final ValueListenable<double?>? Function(String clientId) uploadProgress;

  final ScrollController controller;
  final List<ChatMessage> messages;
  final ChatInfo chat;
  final String viewerId;
  final Set<String> initialKeys;
  final bool loadingOlder;
  final ValueChanged<ChatMessage> onFailedTap;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final entries = <Widget>[];
    for (var i = 0; i < messages.length; i++) {
      final message = messages[i];
      if (i == 0 || chatNewDay(messages[i - 1].createdAt, message.createdAt)) {
        entries.add(
          ChatDaySeparator(
            key: ValueKey('day-${message.key}'),
            label: chatDayLabel(message.createdAt, now),
          ),
        );
      }
      final senderName = _groupSenderName(chat, messages, i, viewerId);
      final sender = chat.memberById(message.senderId);
      entries.add(
        message.isSystem
            ? ChatNotice(key: ValueKey(message.key), text: message.text ?? '')
            : ChatBubble(
                key: places.putIfAbsent(message.key, GlobalKey.new),
                message: message,
                viewerId: viewerId,
                senderName: senderName,
                senderColor: chatMemberTint(
                  context,
                  chat,
                  message.senderId,
                )?.fg,
                senderFace: senderName == null || sender == null
                    ? null
                    : ChatMemberFace(
                        member: sender,
                        radius: 16,
                        tint: chatMemberTint(context, chat, sender.userId),
                      ),
                faceSpace: chat.isGroup && !message.isMine(viewerId),
                mentionNames: _mentionNames(chat, message),
                highlighted: highlighted == message.key,
                quoteName: quoteName,
                // Only a saved message can be quoted or reacted to.
                onLongPress: message.id == null
                    ? null
                    : () => onLongPress(message),
                onSwipeReply: message.id == null || !canReply
                    ? null
                    : () => onSwipeReply(message),
                onQuoteTap: message.replyTo == null
                    ? null
                    : () => onQuoteTap(message.replyTo!.messageId),
                mine: message.isMine(viewerId),
                ticks: ticksFor(message, chat, viewerId),
                animate: !initialKeys.contains(message.key),
                onFailedTap: () => onFailedTap(message),
                loadMedia: loadMedia,
                loadThumb: loadThumb,
                downloadProgress: downloadProgress,
                uploadProgress:
                    message.status == ChatMessageStatus.waiting &&
                        message.clientId != null
                    ? uploadProgress(message.clientId!)
                    : null,
              ),
      );
    }
    final reversed = entries.reversed.toList();
    return ListView.builder(
      controller: controller,
      reverse: true,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: reversed.length + (loadingOlder ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == reversed.length) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        return reversed[index];
      },
    );
  }
}

class _EmptyView extends StatelessWidget {
  const _EmptyView({required this.name});

  final String? name;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.chat_bubble_outline,
              size: 40,
              color: colors.textSecondary,
            ),
            const SizedBox(height: 12),
            Text(
              name == null ? 'No messages yet.' : 'Say hello to $name.',
              textAlign: TextAlign.center,
              style: TextStyles.t2.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: 4),
            Text(
              'Messages are deleted after 30 days.',
              textAlign: TextAlign.center,
              style: TextStyles.t3.copyWith(
                fontWeight: FontWeight.w400,
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.wifi_off_rounded, size: 40, color: colors.textSecondary),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyles.t2.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.accent,
                foregroundColor: colors.onAccent,
                minimumSize: const Size(120, 48),
              ),
              onPressed: onRetry,
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The Call icon in the top bar (AC-30): starts the same spec 0009 call the
/// ride's own Call button starts. Shows only while that call is allowed right
/// now: the calls switch is on (read fresh) and the server named a call,
/// which it does only while calling is open. Group calls arrive with group
/// chat.
class _CallAction extends ConsumerWidget {
  const _CallAction({required this.chat, required this.other});

  final ChatInfo chat;
  final ChatMember other;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final call = chat.call;
    final switchOn = ref.watch(audioCallsEnabledProvider).valueOrNull == true;
    if (call == null ||
        call.isGroup ||
        !switchOn ||
        !chat.sendOpenAt(DateTime.now())) {
      return const SizedBox.shrink();
    }
    final roleLabel = switch (other.role) {
      'driver' => 'Your driver',
      'sender' => 'Sender',
      _ => 'Passenger',
    };
    final otherPerson = otherPersonFor(roleLabel);
    return IconButton(
      tooltip: 'Call ${other.displayName}',
      iconSize: 24,
      padding: const EdgeInsets.all(12),
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      icon: Icon(Icons.call, color: context.colors.accent),
      onPressed: () => placeCall(
        context,
        ref,
        rideId: call.rideId,
        calleeId: call.calleeId,
        peer: CallPeer(
          userId: other.userId,
          firstName: other.firstName,
          photoUrl: other.photo,
          roleLabel: roleLabel,
        ),
        otherPerson: otherPerson,
      ),
    );
  }
}
