import 'dart:async';

import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/core/widgets/custom_shimmer_widget.dart';
import 'package:drup/features/app_config/app_config_repository.dart';
import 'package:drup/features/auth/provider/auth_notifier.dart';
import 'package:drup/features/calls/model/group_call.dart';
import 'package:drup/features/calls/ui/widgets/group_rider_avatar.dart';
import 'package:drup/features/chat/ui/widgets/chat_group_avatars.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/provider/chat_list_notifier.dart';
import 'package:drup/features/chat/provider/chat_sync.dart';
import 'package:drup/features/chat/ui/chat_format.dart';
import 'package:drup/features/chat/ui/widgets/chat_bubble.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';

/// The Chats screen (drupapp spec 0012, AC-28): this person's chats in the
/// mode they signed in with, newest last message first, 20 at a time as they
/// scroll, with pull to refresh.
class ChatsScreen extends ConsumerWidget {
  const ChatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    // Read fresh each time the screen opens (AC-1).
    final enabled = ref.watch(chatEnabledProvider);
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        title: Text(
          'Chats',
          style: TextStyles.h3.copyWith(color: colors.textPrimary),
        ),
      ),
      body: switch (enabled) {
        AsyncData(value: true) => const _ChatList(),
        AsyncData() || AsyncError() => _Message(
          icon: Icons.chat_bubble_outline,
          text: "Chat isn't available right now.",
        ),
        _ => const _Placeholders(),
      },
    );
  }
}

class _ChatList extends ConsumerWidget {
  const _ChatList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(chatListProvider);
    final notifier = ref.read(chatListProvider.notifier);
    final colors = context.colors;
    final driverMode =
        ref.watch(currentUserProvider.select((u) => u?.activeRole)) == 'driver';

    if (state.loading) return const _Placeholders();

    if (state.failed && state.chats.isEmpty) {
      return RefreshIndicator(
        onRefresh: notifier.refresh,
        child: _Message(
          icon: Icons.wifi_off,
          text:
              "We couldn't load your chats. Check your connection and try "
              'again.',
          action: SizedBox(
            height: 48,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.accent,
                foregroundColor: colors.onAccent,
                minimumSize: const Size(120, 48),
              ),
              onPressed: notifier.refresh,
              child: Text(
                'Try again',
                style: TextStyles.t2.copyWith(color: colors.onAccent),
              ),
            ),
          ),
        ),
      );
    }

    if (state.chats.isEmpty) {
      return RefreshIndicator(
        onRefresh: notifier.refresh,
        child: _Message(
          icon: Icons.chat_bubble_outline,
          text: driverMode
              ? 'No chats yet. Chats with your riders show up here.'
              : 'No chats yet. Chats with your driver show up here.',
        ),
      );
    }

    final viewerId = ref.watch(chatSourceProvider)?.viewerId ?? '';
    final now = DateTime.now();
    return RefreshIndicator(
      onRefresh: notifier.refresh,
      child: NotificationListener<ScrollNotification>(
        // The next 20 load as the list nears its end (AC-28).
        onNotification: (n) {
          if (n.metrics.extentAfter < 400) unawaited(notifier.loadMore());
          return false;
        },
        child: ListView.separated(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: state.chats.length + (state.loadingMore ? 1 : 0),
          separatorBuilder: (_, _) =>
              Divider(height: 1, indent: 80, color: colors.divider),
          itemBuilder: (context, i) {
            if (i >= state.chats.length) {
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return ChatRow(chat: state.chats[i], viewerId: viewerId, now: now);
          },
        ),
      ),
    );
  }
}

/// One chat in the list (AC-28): avatar, title, the last message (with ticks
/// when it is yours), its time, the unread count, a muted icon and a "Chat
/// closed" tag.
class ChatRow extends ConsumerWidget {
  const ChatRow({
    super.key,
    required this.chat,
    required this.viewerId,
    required this.now,
  });

  final ChatInfo chat;
  final String viewerId;
  final DateTime now;

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    // The chat opens from the phone's copy at once, then reads itself again.
    await ref.read(chatSourceProvider)?.saveChat(chat);
    if (!context.mounted) return;
    unawaited(
      context.push(
        Uri(
          path: AppRoutes.chatRoute,
          queryParameters: {'chatId': chat.id},
        ).toString(),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    // A group shows its riders' stacked photos and "Shared ride" (AC-28).
    final other = chat.isGroup ? null : chat.otherMember(viewerId);
    final title = chat.title ?? other?.displayName ?? 'Chat';
    final last = chat.lastMessage;
    final mine = last?.senderId != null && last?.senderId == viewerId;
    final unread = chat.unreadCount;
    final closed = !chat.sendOpenAt(now);
    final at = chat.lastMessageAt;
    final line = last == null ? null : chatPreviewLine(last.kind, last.text);
    // In a group, someone else's message says who wrote it: "Ada: On my way".
    final preview =
        chat.isGroup &&
            !mine &&
            last?.kind != 'system' &&
            last?.senderName != null &&
            line != null
        ? '${last!.senderName}: $line'
        : line;
    final use24Hour = MediaQuery.alwaysUse24HourFormatOf(context);
    final ticks = mine && last?.id != null && at != null
        ? ticksFor(
            ChatMessage(
              id: last!.id,
              clientId: null,
              chatId: chat.id,
              senderId: viewerId,
              kind: last.kind,
              text: last.text,
              createdAt: at,
            ),
            chat,
            viewerId,
          )
        : null;

    final semantics = [
      title,
      if (preview != null && preview.isNotEmpty)
        chat.isGroup && !mine ? preview : '${mine ? 'You' : title}: $preview',
      if (at != null) chatRowTime(at, now, use24Hour: use24Hour),
      if (unread > 0) '$unread unread ${unread == 1 ? 'message' : 'messages'}',
      if (chat.muted) 'Muted',
      if (closed) 'Chat closed',
    ].join(', ');

    return Semantics(
      button: true,
      label: semantics,
      excludeSemantics: true,
      child: InkWell(
        onTap: () => _open(context, ref),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Row(
              children: [
                if (chat.isGroup)
                  ChatGroupAvatars(
                    members: [
                      for (final m in chat.members)
                        if (m.userId != viewerId) m,
                    ],
                    // As wide as a single photo with its ring, so titles line up.
                    size: 56,
                    tintOf: (m) => chatMemberTint(context, chat, m.userId),
                  )
                else
                  GroupRiderAvatar(
                    rider: GroupRider(
                      userId: other?.userId ?? '',
                      firstName: other?.firstName ?? title,
                      photoUrl: chat.photo ?? other?.photo,
                    ),
                    radius: 22,
                  ),
                const Gap(12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyles.t1.copyWith(
                                color: colors.textPrimary,
                                fontWeight: unread > 0
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                          if (at != null) ...[
                            const Gap(8),
                            Text(
                              chatRowTime(at, now, use24Hour: use24Hour),
                              style: TextStyles.t3.copyWith(
                                fontWeight: FontWeight.w400,
                                color: unread > 0
                                    ? colors.accent
                                    : colors.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const Gap(4),
                      Row(
                        children: [
                          if (ticks != null) ...[
                            ChatTickIcon(
                              ticks: ticks,
                              color: colors.textSecondary,
                            ),
                            const Gap(4),
                          ],
                          Expanded(
                            child: Text(
                              preview ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyles.t2.copyWith(
                                fontSize: 16,
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                          if (chat.muted) ...[
                            const Gap(6),
                            Icon(
                              Icons.notifications_off_outlined,
                              size: 18,
                              color: colors.textSecondary,
                            ),
                          ],
                          if (unread > 0) ...[
                            const Gap(6),
                            _UnreadCount(count: unread),
                          ],
                        ],
                      ),
                      if (closed) ...[const Gap(6), _ClosedTag()],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _UnreadCount extends StatelessWidget {
  const _UnreadCount({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      constraints: const BoxConstraints(minWidth: 24),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: colors.accent,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        textAlign: TextAlign.center,
        style: TextStyles.t2.copyWith(fontSize: 13, color: colors.onAccent),
      ),
    );
  }
}

class _ClosedTag extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: colors.surfaceMuted,
        borderRadius: BorderRadius.circular(Corners.c10),
      ),
      child: Text(
        'Chat closed',
        style: TextStyles.t3.copyWith(
          fontWeight: FontWeight.w400,
          color: colors.textSecondary,
        ),
      ),
    );
  }
}

/// An empty, error or switched off message, scrollable so pull to refresh
/// still works.
class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(24),
      children: [
        const Gap(48),
        Icon(icon, size: 40, color: colors.textSecondary),
        const Gap(16),
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyles.t1.copyWith(color: colors.textSecondary),
        ),
        if (action case final action?) ...[
          const Gap(16),
          Center(child: action),
        ],
      ],
    );
  }
}

/// Placeholder rows while the first page loads (AC-28).
class _Placeholders extends StatelessWidget {
  const _Placeholders();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final rows = ListView(
      physics: const NeverScrollableScrollPhysics(),
      children: [
        for (var i = 0; i < 7; i++)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Row(
              children: [
                CircleAvatar(radius: 25, backgroundColor: colors.surfaceMuted),
                const Gap(12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: 14,
                        width: 140,
                        color: colors.surfaceMuted,
                      ),
                      const Gap(8),
                      Container(
                        height: 12,
                        width: 200,
                        color: colors.surfaceMuted,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    return Semantics(
      label: 'Loading your chats',
      child: ExcludeSemantics(
        child: prefersLessMotion(context)
            ? rows
            : CustomShimmerWidget(child: rows),
      ),
    );
  }
}
