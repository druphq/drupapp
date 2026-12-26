import 'dart:async';

import 'package:drup/di/notifiers.dart';
import 'package:drup/features/app_config/app_config_repository.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/model/group_call.dart';
import 'package:drup/features/calls/provider/group_call_notifier.dart';
import 'package:drup/features/calls/provider/live_group_call_notifier.dart';
import 'package:drup/features/calls/provider/missed_calls_notifier.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/features/calls/service/call_media.dart';
import 'package:drup/features/calls/ui/group_call_screen.dart';
import 'package:drup/features/calls/ui/widgets/riding_with_card.dart';
import 'package:dio/dio.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/provider/chat_list_notifier.dart';
import 'package:drup/features/chat/repository/chat_repository.dart';
import 'package:drup/network/socket_events.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// The "Riding with" card, its live call banner and the group call screen's
/// tiles (drupapp spec 0010, AC-4, AC-10, AC-12, AC-14).
void main() {
  const group = RideGroup(
    id: 'host-ride',
    members: [
      GroupRider(userId: 'u-me', firstName: 'Bola', isYou: true),
      GroupRider(userId: 'u-ada', firstName: 'Ada'),
      GroupRider(userId: 'u-chi', firstName: 'Chi'),
    ],
  );

  late StreamController<CallSocketEvent> events;
  setUp(() => events = StreamController<CallSocketEvent>.broadcast());
  tearDown(() => events.close());

  _TestNotifier groupNotifier() => _TestNotifier();

  Widget card({
    bool switches = true,
    bool chat = false,
    MissedCalls missed = MissedCalls.none,
    RideGroup ride = group,
  }) => ProviderScope(
    overrides: [
      groupCallsEnabledProvider.overrideWith((ref) async => switches),
      groupChatEnabledProvider.overrideWith((ref) async => chat),
      rideChatsProvider.overrideWith(
        (ref, rideId) => RideChatsNotifier(
          repository: _NoChats(),
          changes: const Stream.empty(),
          rideId: rideId,
        ),
      ),
      missedCallsProvider.overrideWith(
        (ref, rideId) => MissedCallsNotifier(
          repository: _Repo(missed),
          events: const Stream.empty(),
          rideId: rideId,
        ),
      ),
      liveGroupCallProvider.overrideWith(
        (ref, g) => LiveGroupCallNotifier(group: g, events: events.stream),
      ),
      groupCallNotifierProvider.overrideWith((ref) => groupNotifier()),
    ],
    child: MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: RidingWithCard(rideId: 'my-ride', group: ride),
      ),
    ),
  );

  testWidgets(
    'shows the other riders and Call group with its 48 px target (AC-4)',
    (tester) async {
      await tester.pumpWidget(card());
      await tester.pumpAndSettle();
      expect(find.text('Riding with'), findsOneWidget);
      expect(find.text('Ada, Chi'), findsOneWidget);
      expect(find.text('Bola'), findsNothing);
      final button = tester.getSize(
        find.widgetWithText(FilledButton, 'Call group'),
      );
      expect(button.height, greaterThanOrEqualTo(48));
    },
  );

  testWidgets('is hidden while a switch is off (AC-1)', (tester) async {
    await tester.pumpWidget(card(switches: false));
    await tester.pumpAndSettle();
    expect(find.text('Riding with'), findsNothing);
  });

  testWidgets('with group chat on and group calls off, shows Group chat '
      'without Call group (drupapp spec 0012, AC-29)', (tester) async {
    const live = RideGroup(
      id: 'host-ride',
      members: [
        GroupRider(userId: 'u-me', firstName: 'Bola', isYou: true),
        GroupRider(userId: 'u-ada', firstName: 'Ada'),
      ],
      liveCall: LiveGroupCall(id: 'call-1', inCall: ['u-ada']),
    );
    await tester.pumpWidget(card(switches: false, chat: true, ride: live));
    await tester.pumpAndSettle();
    expect(find.text('Riding with'), findsOneWidget);
    expect(find.text('Group chat'), findsOneWidget);
    expect(find.text('Call group'), findsNothing);
    expect(find.text('Group call · 1 in call'), findsNothing);
  });

  testWidgets('with both on, shows Call group and Group chat', (tester) async {
    await tester.pumpWidget(card(chat: true));
    await tester.pumpAndSettle();
    expect(find.text('Call group'), findsOneWidget);
    expect(find.text('Group chat'), findsOneWidget);
  });

  testWidgets('the Call group badge counts missed group calls (AC-10)', (
    tester,
  ) async {
    await tester.pumpWidget(card(missed: const MissedCalls({}, 2)));
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
    expect(find.bySemanticsLabel('2 missed group calls'), findsOneWidget);
  });

  testWidgets(
    'the banner shows a live call this rider is not in, and goes when it ends (AC-14)',
    (tester) async {
      const live = RideGroup(
        id: 'host-ride',
        members: [
          GroupRider(userId: 'u-me', firstName: 'Bola', isYou: true),
          GroupRider(userId: 'u-ada', firstName: 'Ada'),
          GroupRider(userId: 'u-chi', firstName: 'Chi'),
        ],
        liveCall: LiveGroupCall(id: 'call-1', inCall: ['u-ada', 'u-chi']),
      );
      await tester.pumpWidget(card(ride: live));
      await tester.pumpAndSettle();
      expect(find.text('Group call · 2 in call'), findsOneWidget);
      expect(
        tester.getSize(find.widgetWithText(FilledButton, 'Join')).height,
        greaterThanOrEqualTo(48),
      );

      events.add(
        const CallSocketEvent(SocketEvents.callGroup, {
          'callId': 'call-1',
          'groupId': 'host-ride',
          'status': 'ended',
          'inCall': <String>[],
          'members': <Map<String, dynamic>>[],
        }),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('in call'), findsNothing);
    },
  );

  testWidgets(
    'the group call screen shows a tile per rider with their state and the controls (AC-12)',
    (tester) async {
      final notifier = groupNotifier();
      notifier.set(
        GroupCallState(
          phase: GroupCallPhase.inCall,
          callId: 'call-1',
          answeredAt: DateTime.now().subtract(const Duration(seconds: 65)),
          tiles: const [
            GroupCallTile(
              member: GroupCallMember(
                userId: 'u-ada',
                firstName: 'Ada',
                state: GroupMemberState.joined,
              ),
              link: CallLinkState.connected,
              muted: true,
            ),
            GroupCallTile(
              member: GroupCallMember(
                userId: 'u-chi',
                firstName: 'Chi',
                state: GroupMemberState.declined,
              ),
            ),
          ],
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            groupCallNotifierProvider.overrideWith((ref) => notifier),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const GroupCallScreen(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Shared ride call'), findsOneWidget);
      expect(find.text('Ada'), findsOneWidget);
      expect(find.text('Muted'), findsOneWidget);
      expect(find.text('Declined'), findsOneWidget);
      expect(find.textContaining('01:0'), findsOneWidget);
      for (final label in ['Mute', 'Speaker', 'Hang up']) {
        expect(find.bySemanticsLabel(label), findsOneWidget);
      }
      // Hang up is the largest control (72 px, past 48)
      expect(
        tester.getSize(find.bySemanticsLabel('Hang up')).height,
        greaterThanOrEqualTo(72),
      );
    },
  );
}

class _TestNotifier extends GroupCallNotifier {
  _TestNotifier()
    : super(
        repository: _Repo(MissedCalls.none),
        events: const Stream.empty(),
        emit: (_, _) {},
        meshFactory: () => throw UnimplementedError(),
        myUserId: () => 'u-me',
      );

  void set(GroupCallState next) => state = next;
}

class _Repo implements CallsRepository {
  _Repo(this.result);

  final MissedCalls result;

  @override
  Future<MissedCalls> missed(String rideId) async => result;

  @override
  Stream<void> get missedChanges => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// No chats on any ride, so the Group chat badge stays empty.
class _NoChats extends ChatRepository {
  _NoChats() : super(apiService: ApiService.withDio(Dio()));

  @override
  Future<List<ChatInfo>?> forRides(List<String> rideIds) async => const [];
}
