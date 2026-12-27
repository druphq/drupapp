import 'package:dio/dio.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/provider/chat_list_notifier.dart';
import 'package:drup/features/chat/repository/chat_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Signing out rebuilds the chat counters with no change feed. They used to
/// read straight away anyway, and the server answered 401 with no session.
class _CountingRepo extends ChatRepository {
  _CountingRepo() : super(apiService: ApiService.withDio(Dio()));

  int reads = 0;

  @override
  Future<int?> unreadTotal() async {
    reads++;
    return 2;
  }

  @override
  Future<ChatListPage?> list({String? before, int limit = 20}) async {
    reads++;
    return const ChatListPage([], null);
  }

  @override
  Future<List<ChatInfo>?> forRides(List<String> rideIds) async {
    reads++;
    return const [];
  }
}

void main() {
  test('signed out, the counters read nothing, even when asked', () async {
    final repo = _CountingRepo();
    final unread = ChatUnreadTotalNotifier(repository: repo, changes: null);
    final list = ChatListNotifier(repository: repo, changes: null);
    final ride = RideChatsNotifier(
      repository: repo,
      changes: null,
      rideId: 'r1',
    );

    await unread.refresh();
    await list.refresh();
    await ride.refresh();

    expect(repo.reads, 0);
    expect(unread.state, 0);
    unread.dispose();
    list.dispose();
    ride.dispose();
  });

  test('signed in, the unread count is read at once', () async {
    final repo = _CountingRepo();
    final unread = ChatUnreadTotalNotifier(
      repository: repo,
      changes: const Stream.empty(),
    );
    await Future<void>.delayed(Duration.zero);

    expect(repo.reads, 1);
    expect(unread.state, 2);
    unread.dispose();
  });
}
