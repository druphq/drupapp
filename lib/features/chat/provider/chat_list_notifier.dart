import 'dart:async';

import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/provider/chat_sync.dart';
import 'package:drup/features/chat/repository/chat_repository.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reads again shortly after a change, so a burst of messages costs one read.
const chatReadAgainDelay = Duration(milliseconds: 400);

/// The Chats screen (drupapp spec 0012, AC-28).
class ChatListState extends Equatable {
  const ChatListState({
    this.chats = const [],
    this.loading = true,
    this.loadingMore = false,
    this.failed = false,
    this.nextCursor,
  });

  final List<ChatInfo> chats;

  /// The first page is loading: placeholder rows.
  final bool loading;
  final bool loadingMore;

  /// The last load failed: plain words with Try again.
  final bool failed;

  /// Where the next page starts; null at the end.
  final String? nextCursor;

  bool get hasMore => nextCursor != null;

  ChatListState copyWith({
    List<ChatInfo>? chats,
    bool? loading,
    bool? loadingMore,
    bool? failed,
    String? Function()? nextCursor,
  }) => ChatListState(
    chats: chats ?? this.chats,
    loading: loading ?? this.loading,
    loadingMore: loadingMore ?? this.loadingMore,
    failed: failed ?? this.failed,
    nextCursor: nextCursor != null ? nextCursor() : this.nextCursor,
  );

  @override
  List<Object?> get props => [chats, loading, loadingMore, failed, nextCursor];
}

/// Loads the Chats list 20 at a time, newest first, and reads the first page
/// again when a message arrives or a chat is read (AC-12, AC-28).
class ChatListNotifier extends StateNotifier<ChatListState> {
  ChatListNotifier({
    required ChatRepository repository,
    required Stream<void>? changes,
  }) : _repository = repository,
       super(const ChatListState()) {
    // No feed means signed out: read nothing, or the server answers 401.
    if (changes == null) return;
    _changes = changes.listen((_) => _soon());
    refresh();
  }

  final ChatRepository _repository;
  StreamSubscription<void>? _changes;
  Timer? _timer;

  /// Only the newest load lands.
  int _loads = 0;

  void _soon() {
    _timer?.cancel();
    _timer = Timer(chatReadAgainDelay, _readFirstPageAgain);
  }

  /// A change: the first page is read again and laid over the rows already
  /// loaded, so someone who scrolled to older chats keeps them and their
  /// place. A chat that moved up leaves its old spot.
  Future<void> _readFirstPageAgain() async {
    if (state.loading || state.chats.isEmpty) return refresh();
    final load = ++_loads;
    final page = await _repository.list();
    if (!mounted || load != _loads || page == null) return;
    final fresh = {for (final c in page.chats) c.id};
    final older = [
      for (final c in state.chats)
        if (!fresh.contains(c.id)) c,
    ];
    final loadedMore = state.chats.length > page.chats.length;
    state = state.copyWith(
      chats: [...page.chats, if (loadedMore) ...older],
      failed: false,
      nextCursor: loadedMore ? null : () => page.nextCursor,
    );
  }

  /// Load the first page again (pull to refresh, Try again). The rows on
  /// screen stay while it loads; a failure keeps them.
  Future<void> refresh() async {
    if (_changes == null) return;
    final load = ++_loads;
    state = state.copyWith(loading: state.chats.isEmpty, failed: false);
    final page = await _repository.list();
    if (!mounted || load != _loads) return;
    if (page == null) {
      state = state.copyWith(loading: false, failed: true);
      return;
    }
    state = ChatListState(
      chats: page.chats,
      loading: false,
      nextCursor: page.nextCursor,
    );
  }

  /// The next 20, as the list nears its end.
  Future<void> loadMore() async {
    final before = state.nextCursor;
    if (before == null || state.loadingMore || state.loading) return;
    final load = _loads;
    state = state.copyWith(loadingMore: true);
    final page = await _repository.list(before: before);
    if (!mounted || load != _loads) return;
    if (page == null) {
      state = state.copyWith(loadingMore: false);
      return;
    }
    final seen = {for (final c in state.chats) c.id};
    state = state.copyWith(
      chats: [
        ...state.chats,
        for (final c in page.chats)
          if (!seen.contains(c.id)) c,
      ],
      loadingMore: false,
      nextCursor: () => page.nextCursor,
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _changes?.cancel();
    super.dispose();
  }
}

/// The Chats screen's list, while it shows.
final chatListProvider =
    StateNotifierProvider.autoDispose<ChatListNotifier, ChatListState>(
      (ref) => ChatListNotifier(
        repository: ref.watch(chatRepositoryProvider),
        changes: ref.watch(chatChangesProvider),
      ),
    );

/// The red count on the Chats menu item (AC-28): read when a menu opens, and
/// again on each change. Keeps the last count when a read fails.
class ChatUnreadTotalNotifier extends StateNotifier<int> {
  ChatUnreadTotalNotifier({
    required ChatRepository repository,
    required Stream<void>? changes,
  }) : _repository = repository,
       super(0) {
    // No feed means signed out: read nothing, or the server answers 401.
    if (changes == null) return;
    _changes = changes.listen((_) => _soon());
    refresh();
  }

  final ChatRepository _repository;
  StreamSubscription<void>? _changes;
  Timer? _timer;
  int _reads = 0;

  void _soon() {
    _timer?.cancel();
    _timer = Timer(chatReadAgainDelay, refresh);
  }

  Future<void> refresh() async {
    if (_changes == null) return;
    final read = ++_reads;
    final total = await _repository.unreadTotal();
    if (mounted && read == _reads && total != null) state = total;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _changes?.cancel();
    super.dispose();
  }
}

final chatUnreadTotalProvider =
    StateNotifierProvider.autoDispose<ChatUnreadTotalNotifier, int>(
      (ref) => ChatUnreadTotalNotifier(
        repository: ref.watch(chatRepositoryProvider),
        changes: ref.watch(chatChangesProvider),
      ),
    );

/// The chats on one ride that have this person in them, newest chat first,
/// for its Chat button (AC-29). Null until the first read lands.
class RideChatsNotifier extends StateNotifier<List<ChatInfo>?> {
  RideChatsNotifier({
    required ChatRepository repository,
    required Stream<void>? changes,
    required this.rideId,
  }) : _repository = repository,
       super(null) {
    // No feed means signed out: read nothing, or the server answers 401.
    if (changes == null) return;
    _changes = changes.listen((_) => _soon());
    refresh();
  }

  final ChatRepository _repository;
  final String rideId;
  StreamSubscription<void>? _changes;
  Timer? _timer;
  int _reads = 0;

  void _soon() {
    _timer?.cancel();
    _timer = Timer(chatReadAgainDelay, refresh);
  }

  Future<void> refresh() async {
    if (rideId.isEmpty || _changes == null) return;
    final read = ++_reads;
    final chats = await _repository.forRides([rideId]);
    if (!mounted || read != _reads || chats == null) return;
    state = [
      for (final c in chats)
        if (c.rideId == rideId) c,
    ];
  }

  @override
  void dispose() {
    _timer?.cancel();
    _changes?.cancel();
    super.dispose();
  }
}

/// Keyed by the ride the Chat button opens: the rider's own ride, or the
/// passenger's own ride for a driver.
final rideChatsProvider = StateNotifierProvider.autoDispose
    .family<RideChatsNotifier, List<ChatInfo>?, String>(
      (ref, rideId) => RideChatsNotifier(
        repository: ref.watch(chatRepositoryProvider),
        changes: ref.watch(chatChangesProvider),
        rideId: rideId,
      ),
    );
