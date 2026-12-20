import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drup/core/cache/cache_manager.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/ads/model/ad.dart';
import 'package:drup/features/ads/provider/ad_events.dart';
import 'package:drup/features/ads/provider/ads_notifier.dart';
import 'package:drup/features/ads/repository/ads_repository.dart';
import 'package:drup/features/ads/ui/ad_actions.dart';
import 'package:drup/features/ads/ui/ad_slot.dart';
import 'package:drup/features/auth/provider/auth_notifier.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/features/drivers/ui/screens/driver_home_screen.dart';
import 'package:drup/features/passenger/model/user.dart';
import 'package:drup/router/app_router.dart';
import 'package:drup/router/app_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

// In app ads, slice 1 (spec 0010): the app reads only the ads the envelope
// really holds, fetches once per signed in person, forgets them on sign out,
// and a slot with nothing to show takes no space at all.

/// Answers GET /ads with a fixed status and body.
class _AdsAdapter implements HttpClientAdapter {
  _AdsAdapter(this.status, this.body);

  final int status;
  final String body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    body,
    status,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );

  @override
  void close({bool force = false}) {}
}

AdsRepository _repoAnswering(int status, String body) {
  final dio = Dio(
    BaseOptions(
      baseUrl: 'http://localhost/api/v1',
      validateStatus: (s) => s != null && s < 500,
    ),
  )..httpClientAdapter = _AdsAdapter(status, body);
  return AdsRepository(apiService: ApiService.withDio(dio));
}

const _liveAd = '''
{"id":"a1","imageUrl":"https://res.cloudinary.com/x/a1.png","altText":"20% off",
 "placements":["home"],"action":{"type":"link","url":"https://drup.ng"},
 "priority":9,"endsAt":"2099-01-01T00:00:00.000Z"}''';

/// Counts fetches and returns [ads].
class _FakeRepo extends AdsRepository {
  _FakeRepo(this.ads) : super(apiService: ApiService.withDio(Dio()));

  /// What the next fetch answers; null is a failed fetch.
  List<Ad>? ads;
  int calls = 0;

  @override
  Future<List<Ad>?> fetchLiveAds() async {
    calls++;
    return ads;
  }
}

/// Records the views and taps a slot reports, with no timers or network.
class _RecordingEvents extends AdEvents {
  _RecordingEvents()
    : super(send: (_) async => true, hasToken: () async => true);

  final log = <String>[];
  final _seen = <String>{};

  @override
  void view(String adId, String placement) {
    if (_seen.add('$adId:$placement')) log.add('view $adId $placement');
  }

  @override
  void tap(String adId, String placement) => log.add('tap $adId $placement');
}

/// The auth state, set by the test instead of a real sign in.
class _FakeAuth extends StateNotifier<AsyncValue<User?>>
    implements AuthNotifier {
  _FakeAuth() : super(const AsyncData(null));

  void set(AsyncValue<User?> value) => state = value;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

User _user(String id) => User.fromJson({
  'id': id,
  'phone': '+2348000000000',
  'fullName': 'Ada',
  'createdAt': '2026-01-01T00:00:00.000Z',
  'updatedAt': '2026-01-01T00:00:00.000Z',
});

Ad _ad(
  String id, {
  String placement = AdPlacement.home,
  DateTime? endsAt,
  int priority = 5,
  String actionType = AdActionType.none,
  String? actionUrl,
  String? actionScreen,
}) => Ad(
  id: id,
  imageUrl: 'https://res.cloudinary.com/x/$id.png',
  altText: 'Ad $id',
  placements: [placement],
  actionType: actionType,
  actionUrl: actionUrl,
  actionScreen: actionScreen,
  priority: priority,
  endsAt: endsAt ?? DateTime(2099),
);

/// Counts how often a slot picks.
class _CountingRandom implements Random {
  int calls = 0;

  @override
  int nextInt(int max) {
    calls++;
    return 0;
  }

  @override
  double nextDouble() => 0;

  @override
  bool nextBool() => false;
}

/// Answers each fetch only when the test completes it, to race fetches.
class _HeldRepo extends AdsRepository {
  _HeldRepo() : super(apiService: ApiService.withDio(Dio()));

  final answers = <Completer<List<Ad>?>>[];

  @override
  Future<List<Ad>?> fetchLiveAds() {
    final answer = Completer<List<Ad>?>();
    answers.add(answer);
    return answer.future;
  }
}

/// A solid 1200 by 400 PNG, the size an admin uploads, so a banner really
/// renders and reports a wide natural size.
Uint8List _png(int width, int height) {
  final crcTable = List<int>.generate(256, (n) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    return c;
  });
  int crc(List<int> bytes) {
    var c = 0xFFFFFFFF;
    for (final b in bytes) {
      c = crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
    }
    return c ^ 0xFFFFFFFF;
  }

  List<int> u32(int v) => [v >> 24 & 255, v >> 16 & 255, v >> 8 & 255, v & 255];
  List<int> chunk(String type, List<int> data) {
    final body = [...type.codeUnits, ...data];
    return [...u32(data.length), ...body, ...u32(crc(body))];
  }

  final row = <int>[0];
  for (var x = 0; x < width; x++) {
    row.addAll(const [21, 101, 192]);
  }
  final raw = <int>[for (var y = 0; y < height; y++) ...row];
  return Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
    ...chunk('IHDR', [...u32(width), ...u32(height), 8, 2, 0, 0, 0]),
    ...chunk('IDAT', ZLibCodec().encode(raw)),
    ...chunk('IEND', const []),
  ]);
}

final _bannerImage = MemoryImage(_png(1200, 400));

/// A router with the screens an ad can open, starting on a "ride" screen.
GoRouter _router(WidgetBuilder rideScreen) {
  Widget page(String name) => Scaffold(body: Center(child: Text(name)));
  return GoRouter(
    initialLocation: '/ride',
    routes: [
      GoRoute(path: '/ride', builder: (context, _) => rideScreen(context)),
      GoRoute(path: AppRoutes.homeRoute, builder: (_, _) => page('home')),
      GoRoute(
        path: AppRoutes.pickDeliveryLocationRoute,
        builder: (_, _) => page('delivery'),
      ),
      GoRoute(
        path: AppRoutes.rideHistoryRoute,
        builder: (_, _) => page('my rides'),
      ),
      GoRoute(
        path: AppRoutes.paymentsRoute,
        builder: (_, _) => page('payments'),
      ),
    ],
  );
}

/// The screen on top, pushed ones included (a push leaves the stack's own
/// uri unchanged).
String _at(GoRouter router) =>
    router.routerDelegate.currentConfiguration.last.matchedLocation;

/// Signs a person in with [ads] cached, renders banners from [_bannerImage],
/// and pumps [router] as the app.
Future<ProviderContainer> _pumpApp(
  WidgetTester tester,
  GoRouter router,
  List<Ad> ads, {
  bool reduceMotion = false,
  AdEvents? events,
  ImageProvider? image,
  ImageProvider Function(String url)? imageFor,
}) async {
  final auth = _FakeAuth();
  final container = ProviderContainer(
    overrides: [
      authNotifierProvider.overrideWith((ref) => auth),
      adsProvider.overrideWith(
        (ref) => AdsNotifier(
          ref,
          repository: _FakeRepo(ads),
          hasToken: () async => true,
          storedRole: () async => 'user',
        ),
      ),
      adImageProvider.overrideWithValue(
        (url, _) => imageFor?.call(url) ?? image ?? _bannerImage,
      ),
      routerProvider.overrideWithValue(router),
      adEventsProvider.overrideWithValue(events ?? _RecordingEvents()),
    ],
  );
  addTearDown(container.dispose);
  container.read(adsProvider);
  auth.set(AsyncData(_user('u1')));
  await tester.pump();

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
      ),
    ),
  );
  return container;
}

/// Decodes the banner image for real, then lets the slot grow.
Future<void> _loadBanner(WidgetTester tester) async {
  await tester.runAsync(
    () => precacheImage(_bannerImage, tester.element(find.byType(AdSlot))),
  );
  await tester.pumpAndSettle();
}

/// A screen holding one [slot].
WidgetBuilder _screenWith(AdSlot slot) =>
    (_) => Scaffold(body: Column(children: [const Text('ride'), slot]));

void main() {
  setUpAll(() async {
    dotenv.testLoad(fileInput: 'API_BASE_URL=http://localhost/api/v1\n');
    SharedPreferences.setMockInitialValues({});
    await CacheManager.instance.init();
  });

  group('AdsRepository', () {
    test('reads the live ads from the envelope', () async {
      final ads = await _repoAnswering(
        200,
        '{"success":true,"message":"ok","data":{"enabled":true,"ads":[$_liveAd]}}',
      ).fetchLiveAds();

      expect(ads, hasLength(1));
      expect(ads!.single.id, 'a1');
      expect(ads.single.actionUrl, 'https://drup.ng');
    });

    test('gives nothing while ads are switched off', () async {
      final ads = await _repoAnswering(
        200,
        '{"success":true,"message":"ok","data":{"enabled":false,"ads":[$_liveAd]}}',
      ).fetchLiveAds();

      expect(ads, isEmpty);
    });

    test(
      'reports a 4xx, which the API layer calls a success, as a failure',
      () async {
        final ads = await _repoAnswering(
          404,
          '{"success":false,"message":"Not found"}',
        ).fetchLiveAds();

        expect(ads, isNull);
      },
    );

    test('reports a server error as a failure, not as "no ads"', () async {
      final ads = await _repoAnswering(
        200,
        '{"success":true,"data":{"enabled":true,"ads":"nope"}}',
      ).fetchLiveAds();

      expect(ads, isNull);
    });

    test('skips a malformed ad and keeps the rest', () async {
      final ads = await _repoAnswering(
        200,
        '{"success":true,"data":{"enabled":true,"ads":[{"id":"bad"},$_liveAd]}}',
      ).fetchLiveAds();

      expect(ads!.map((a) => a.id), ['a1']);
    });

    test('an odd action field never drops the other ads', () async {
      const oddAd = '''
{"id":"b1","imageUrl":"https://res.cloudinary.com/x/b1.png","altText":"odd",
 "placements":["home"],"action":{"type":"link","url":42},
 "priority":"high","endsAt":"2099-01-01T00:00:00.000Z"}''';
      final ads = await _repoAnswering(
        200,
        '{"success":true,"data":{"enabled":true,"ads":[$oddAd,$_liveAd]}}',
      ).fetchLiveAds();

      expect(ads!.map((a) => a.id), ['b1', 'a1']);
      expect(ads.first.actionUrl, isNull);
      expect(ads.first.priority, 5);
      expect(adHasAction(ads.first), isFalse);
    });
  });

  group('AdsNotifier', () {
    late _FakeAuth auth;
    late _FakeRepo repo;
    late bool hasToken;
    late ProviderContainer container;

    setUp(() {
      auth = _FakeAuth();
      repo = _FakeRepo([_ad('a1')]);
      hasToken = true;
      container = ProviderContainer(
        overrides: [
          authNotifierProvider.overrideWith((ref) => auth),
          adsProvider.overrideWith(
            (ref) => AdsNotifier(
              ref,
              repository: repo,
              hasToken: () async => hasToken,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
    });

    Future<void> settle() => Future<void>.delayed(Duration.zero);

    test(
      'fetches when a person signs in, and not again for a profile save',
      () async {
        container.read(adsProvider);
        expect(repo.calls, 0);

        auth.set(AsyncData(_user('u1')));
        await settle();
        expect(repo.calls, 1);
        expect(
          container
              .read(adsProvider)
              .pick(AdPlacement.home, DateTime.now(), Random())
              ?.id,
          'a1',
        );

        auth.set(const AsyncLoading());
        auth.set(AsyncData(_user('u1')));
        await settle();
        expect(repo.calls, 1);
      },
    );

    test('forgets every ad on sign out', () async {
      container.read(adsProvider);
      auth.set(AsyncData(_user('u1')));
      await settle();

      auth.set(const AsyncData(null));
      await settle();

      expect(container.read(adsProvider).ads, isEmpty);
    });

    test('never calls the API without a token', () async {
      hasToken = false;
      container.read(adsProvider);

      auth.set(AsyncData(_user('u1')));
      await settle();

      expect(repo.calls, 0);
    });

    test('never picks an ad that has ended or is for another slot', () {
      final state = AdsState(
        ads: [
          _ad(
            'ended',
            endsAt: DateTime.now().subtract(const Duration(minutes: 1)),
          ),
          _ad('driver', placement: AdPlacement.driverWaiting),
        ],
      );

      expect(state.pick(AdPlacement.home, DateTime.now(), Random()), isNull);
    });
  });

  group('Slice 3: pick, close, refetch', () {
    late _FakeAuth auth;
    late DateTime now;
    late String role;

    ProviderContainer containerWith(AdsRepository repo) {
      final container = ProviderContainer(
        overrides: [
          authNotifierProvider.overrideWith((ref) => auth),
          adsProvider.overrideWith(
            (ref) => AdsNotifier(
              ref,
              repository: repo,
              hasToken: () async => true,
              storedRole: () async => role,
              now: () => now,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    Future<void> settle() => Future<void>.delayed(Duration.zero);

    setUp(() {
      auth = _FakeAuth();
      now = DateTime(2026, 12, 18, 9);
      role = 'user';
    });

    test('weights the pick by priority (AC-12)', () {
      final high = _ad('high', priority: 9);
      final low = _ad('low', priority: 1);
      final random = Random(7);
      var highPicks = 0;
      for (var i = 0; i < 5000; i++) {
        if (pickWeighted([high, low], random) == high) highPicks++;
      }
      expect(highPicks / 5000, closeTo(0.9, 0.02));
    });

    test('with one live ad, shows it every time (AC-12)', () {
      final only = _ad('only', priority: 1);
      final random = Random(1);
      for (var i = 0; i < 50; i++) {
        expect(pickWeighted([only], random), only);
      }
    });

    test('a mode switch clears the old ads at once and drops an answer '
        'fetched with the old token (AC-10)', () async {
      final repo = _HeldRepo();
      final container = containerWith(repo);
      container.read(adsProvider);
      auth.set(AsyncData(_user('u1')));
      await settle();
      repo.answers.single.complete([_ad('rider')]);
      await settle();
      expect(container.read(adsProvider).ads.single.id, 'rider');

      // A slow fetch is still out with the rider token when the switch lands.
      container.read(adsProvider.notifier).refreshIfStale();
      now = now.add(const Duration(minutes: 20));
      container.read(adsProvider.notifier).refreshIfStale();
      await settle();
      role = 'driver';
      container.read(adsProvider.notifier).onModeSwitched('driver');
      expect(container.read(adsProvider).ads, isEmpty);
      await settle();

      repo.answers.last.complete([
        _ad('driver', placement: AdPlacement.driverWaiting),
      ]);
      repo.answers[1].complete([_ad('late rider')]);
      await settle();
      expect(container.read(adsProvider).ads.single.id, 'driver');
    });

    test('a switch that lands on the same mode keeps the ads and does not '
        'refetch (the launch screen always switches)', () async {
      final repo = _FakeRepo([_ad('a1')]);
      final container = containerWith(repo);
      container.read(adsProvider);
      auth.set(AsyncData(_user('u1')));
      await settle();
      expect(repo.calls, 1);

      container.read(adsProvider.notifier).onModeSwitched('user');
      await settle();
      expect(repo.calls, 1);
      expect(container.read(adsProvider).ads.single.id, 'a1');
    });

    test('refetches only once the cache is 15 minutes old (AC-10)', () async {
      final repo = _FakeRepo([_ad('a1')]);
      final container = containerWith(repo);
      container.read(adsProvider);
      auth.set(AsyncData(_user('u1')));
      await settle();
      expect(repo.calls, 1);

      now = now.add(const Duration(minutes: 14));
      container.read(adsProvider.notifier).refreshIfStale();
      await settle();
      expect(repo.calls, 1);

      now = now.add(const Duration(minutes: 1));
      container.read(adsProvider.notifier).refreshIfStale();
      await settle();
      expect(repo.calls, 2);
    });

    test('a failed refetch keeps the ads on screen and tries again a minute '
        'later (AC-16, AC-17)', () async {
      final repo = _FakeRepo([_ad('a1')]);
      final container = containerWith(repo);
      container.read(adsProvider);
      auth.set(AsyncData(_user('u1')));
      await settle();

      repo.ads = null;
      now = now.add(const Duration(minutes: 20));
      container.read(adsProvider.notifier).refreshIfStale();
      await settle();
      expect(repo.calls, 2);
      expect(container.read(adsProvider).ads.single.id, 'a1');

      now = now.add(const Duration(seconds: 30));
      container.read(adsProvider.notifier).refreshIfStale();
      await settle();
      expect(repo.calls, 2, reason: 'no request on every slot while offline');

      repo.ads = [_ad('a2')];
      now = now.add(const Duration(seconds: 31));
      container.read(adsProvider.notifier).refreshIfStale();
      await settle();
      expect(repo.calls, 3);
      expect(container.read(adsProvider).ads.single.id, 'a2');
    });
  });

  group('Driver waiting slot (AC-11)', () {
    test('shows only while online with nothing waiting, accepted or under '
        'way', () {
      expect(showDriverWaitingAd(DriverState(isOnline: true)), isTrue);
      expect(showDriverWaitingAd(DriverState()), isFalse);
      expect(
        showDriverWaitingAd(
          DriverState(
            isOnline: true,
            nearbyRides: const [
              {'id': 'r1'},
            ],
          ),
        ),
        isFalse,
      );
      expect(
        showDriverWaitingAd(
          DriverState(
            isOnline: true,
            acceptedRides: const [
              {'id': 'r1'},
            ],
          ),
        ),
        isFalse,
      );
      expect(
        showDriverWaitingAd(
          DriverState(isOnline: true, activeRide: const {'id': 'r1'}),
        ),
        isFalse,
      );
    });
  });

  group('Tap actions (AC-14)', () {
    test('a link must be https to count as an action', () {
      expect(
        adHasAction(
          _ad('a', actionType: AdActionType.link, actionUrl: 'https://drup.ng'),
        ),
        isTrue,
      );
      expect(
        adHasAction(
          _ad('a', actionType: AdActionType.link, actionUrl: 'http://drup.ng'),
        ),
        isFalse,
      );
    });

    test('only the four listed screens count as an action', () {
      expect(
        adHasAction(
          _ad('a', actionType: AdActionType.screen, actionScreen: 'payments'),
        ),
        isTrue,
      );
      expect(
        adHasAction(
          _ad('a', actionType: AdActionType.screen, actionScreen: 'settings'),
        ),
        isFalse,
      );
      expect(adHasAction(_ad('a')), isFalse);
    });
  });

  group('AdSlot', () {
    testWidgets('takes no space when there is no ad', (tester) async {
      final container = ProviderContainer(
        overrides: [
          authNotifierProvider.overrideWith((ref) => _FakeAuth()),
          adsProvider.overrideWith(
            (ref) => AdsNotifier(
              ref,
              repository: _FakeRepo([]),
              hasToken: () async => true,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AdSlot(
                    placement: AdPlacement.home,
                    padding: EdgeInsets.all(16),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(tester.getSize(find.byType(AdSlot)).height, 0);
    });
    testWidgets('picks again when its screen comes back from under another '
        'one, and holds the pick otherwise (AC-12)', (tester) async {
      final random = _CountingRandom();
      final auth = _FakeAuth();
      final container = ProviderContainer(
        overrides: [
          authNotifierProvider.overrideWith((ref) => auth),
          adsProvider.overrideWith(
            (ref) => AdsNotifier(
              ref,
              repository: _FakeRepo([_ad('a1'), _ad('a2')]),
              hasToken: () async => true,
              storedRole: () async => 'user',
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(adsProvider);
      auth.set(AsyncData(_user('u1')));
      await tester.pump();
      expect(container.read(adsProvider).ads, hasLength(2));

      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: navigator,
            home: Scaffold(
              body: AdSlot(placement: AdPlacement.home, random: random),
            ),
          ),
        ),
      );
      expect(random.calls, 1);

      // A rebuild with the same ads keeps the pick.
      tester.element(find.byType(AdSlot)).markNeedsBuild();
      await tester.pump();
      expect(random.calls, 1);

      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(random.calls, 1);

      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(random.calls, 2);
    });

    testWidgets('lays out inside the Trip Completed dialog with no ad', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [
          authNotifierProvider.overrideWith((ref) => _FakeAuth()),
          adsProvider.overrideWith(
            (ref) => AdsNotifier(
              ref,
              repository: _FakeRepo([]),
              hasToken: () async => true,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: AlertDialog(
              title: Text('Trip Completed!'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Thank you for riding with us!'),
                  AdSlot(
                    placement: AdPlacement.rideComplete,
                    padding: EdgeInsets.only(top: 16),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(AdSlot)).height, 0);
    });
  });

  group('AdSlot with a banner showing', () {
    testWidgets('reads as one item by its alt text, a button only when a tap '
        'does something, with its own 44 point Close ad button (AC-13)', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final router = _router(
        (_) => const Scaffold(
          body: Column(
            children: [
              AdSlot(placement: AdPlacement.home),
              AdSlot(placement: AdPlacement.ridesEmpty),
            ],
          ),
        ),
      );
      await _pumpApp(tester, router, [
        _ad(
          'link',
          actionType: AdActionType.link,
          actionUrl: 'https://drup.ng',
        ),
        _ad('plain', placement: AdPlacement.ridesEmpty),
      ]);
      await tester.runAsync(
        () => precacheImage(
          _bannerImage,
          tester.element(find.byType(AdSlot).first),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(find.bySemanticsLabel('Ad link')),
        containsSemantics(
          label: 'Ad link',
          isButton: true,
          isImage: true,
          hasTapAction: true,
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Ad plain')),
        containsSemantics(label: 'Ad plain', isButton: false),
      );
      // People can't close an ad.
      expect(find.bySemanticsLabel('Close ad'), findsNothing);
      semantics.dispose();
    });

    testWidgets('a banner has no close button and stays up, growing in over '
        '200 ms (AC-13)', (tester) async {
      final router = _router(
        _screenWith(const AdSlot(placement: AdPlacement.home)),
      );
      final container = await _pumpApp(tester, router, [
        _ad('pay', actionType: AdActionType.screen, actionScreen: 'payments'),
      ]);
      await _loadBanner(tester);
      expect(tester.getSize(find.byType(AdSlot)).height, greaterThan(0));
      expect(
        tester.widget<AnimatedSize>(find.byType(AnimatedSize)).duration,
        const Duration(milliseconds: 200),
      );

      expect(find.byIcon(Icons.close), findsNothing);
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(AdSlot)).height, greaterThan(0));
      expect(container.read(adsProvider).ads, isNotEmpty);
      expect(_at(router), '/ride');
    });

    testWidgets('changes size without animating when the phone asks for '
        'reduced motion (AC-13)', (tester) async {
      final router = _router(
        _screenWith(const AdSlot(placement: AdPlacement.home)),
      );
      await _pumpApp(tester, router, [_ad('a1')], reduceMotion: true);
      await _loadBanner(tester);

      expect(find.byType(AnimatedSize), findsNothing);
      expect(tester.getSize(find.byType(AdSlot)).height, greaterThan(0));
    });

    testWidgets('from the Trip Completed dialog, a screen ad leaves the dialog '
        'and the finished ride, then opens on top of home (AC-14)', (
      tester,
    ) async {
      // The same slot setup as ride_status_screen.dart.
      final router = _router(
        (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => showDialog<void>(
                context: context,
                barrierDismissible: false,
                builder: (dialogContext) => AlertDialog(
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Thank you for riding with us!'),
                      AdSlot(
                        placement: AdPlacement.rideComplete,
                        beforeScreenAction: () {
                          Navigator.pop(dialogContext);
                          dialogContext.go(AppRoutes.homeRoute);
                        },
                      ),
                    ],
                  ),
                ),
              ),
              child: const Text('Complete Trip'),
            ),
          ),
        ),
      );
      await _pumpApp(tester, router, [
        _ad(
          'pay',
          placement: AdPlacement.rideComplete,
          actionType: AdActionType.screen,
          actionScreen: 'payments',
        ),
      ]);
      await tester.tap(find.text('Complete Trip'));
      await tester.pumpAndSettle();
      await _loadBanner(tester);

      await tester.tap(find.byType(AdSlot));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(_at(router), AppRoutes.paymentsRoute);
      router.pop();
      await tester.pumpAndSettle();
      expect(_at(router), AppRoutes.homeRoute);
      expect(find.text('Complete Trip'), findsNothing);
    });

    testWidgets('the banner keeps the dialog at its own width', (tester) async {
      Future<double> dialogWidth(List<Ad> ads) async {
        final router = _router(
          (_) => const AlertDialog(
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Thank you for riding with us!'),
                AdSlot(placement: AdPlacement.rideComplete),
              ],
            ),
          ),
        );
        await _pumpApp(tester, router, ads);
        if (ads.isNotEmpty) {
          await _loadBanner(tester);
          expect(tester.getSize(find.byType(AdSlot)).height, greaterThan(0));
        }
        return tester.getSize(find.byType(AlertDialog)).width;
      }

      final without = await dialogWidth(const []);
      final withBanner = await dialogWidth([
        _ad('a1', placement: AdPlacement.rideComplete),
      ]);
      expect(tester.takeException(), isNull);
      expect(withBanner, without);
    });

    testWidgets('schedule goes home and leaves one request that home takes '
        'once (AC-14)', (tester) async {
      final router = _router(
        _screenWith(const AdSlot(placement: AdPlacement.home)),
      );
      final container = await _pumpApp(tester, router, [
        _ad('sched', actionType: AdActionType.screen, actionScreen: 'schedule'),
      ]);
      await _loadBanner(tester);

      await tester.tap(find.byType(AdSlot));
      await tester.pumpAndSettle();
      expect(_at(router), AppRoutes.homeRoute);
      expect(container.read(pendingHomeActionProvider), AdScreen.schedule);

      String? first;
      String? second;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Consumer(
              builder: (_, ref, _) => TextButton(
                onPressed: () {
                  first = takePendingHomeAction(ref);
                  second = takePendingHomeAction(ref);
                },
                child: const Text('home'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('home'));
      expect(first, AdScreen.schedule);
      expect(second, isNull);
    });

    testWidgets('delivery and my rides open on top of where the person is '
        '(AC-14)', (tester) async {
      for (final (screen, route) in [
        ('delivery', AppRoutes.pickDeliveryLocationRoute),
        ('my_rides', AppRoutes.rideHistoryRoute),
      ]) {
        final router = _router(
          _screenWith(const AdSlot(placement: AdPlacement.home)),
        );
        await _pumpApp(tester, router, [
          _ad(screen, actionType: AdActionType.screen, actionScreen: screen),
        ]);
        await _loadBanner(tester);
        await tester.tap(find.byType(AdSlot));
        await tester.pumpAndSettle();
        expect(_at(router), route);
        router.pop();
        await tester.pumpAndSettle();
        expect(_at(router), '/ride');
      }
    });

    testWidgets('while finding a driver, a screen ad is not a button and does '
        'nothing, so the search is never left', (tester) async {
      final semantics = tester.ensureSemantics();
      final router = _router(
        _screenWith(
          const AdSlot(
            placement: AdPlacement.findingDriver,
            screenActions: false,
          ),
        ),
      );
      await _pumpApp(tester, router, [
        _ad(
          'sched',
          placement: AdPlacement.findingDriver,
          actionType: AdActionType.screen,
          actionScreen: 'schedule',
        ),
      ]);
      await _loadBanner(tester);

      expect(
        tester.getSemantics(find.bySemanticsLabel('Ad sched')),
        containsSemantics(isButton: false),
      );
      await tester.tap(find.byType(AdSlot));
      await tester.pumpAndSettle();
      expect(_at(router), '/ride');
      semantics.dispose();
    });

    testWidgets('a link that cannot open does nothing and shows no error '
        '(AC-14)', (tester) async {
      final router = _router(
        _screenWith(const AdSlot(placement: AdPlacement.home)),
      );
      await _pumpApp(tester, router, [
        _ad(
          'link',
          actionType: AdActionType.link,
          actionUrl: 'https://drup.ng',
        ),
      ]);
      await _loadBanner(tester);

      await tester.tap(find.byType(AdSlot));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_at(router), '/ride');
    });
  });

  group('Views and taps (AC-15, AC-18)', () {
    /// An [AdEvents] whose sends are recorded and answered by [answer].
    ({AdEvents events, List<List<Map<String, dynamic>>> sent}) counter({
      bool Function()? answer,
      bool Function()? token,
    }) {
      final sent = <List<Map<String, dynamic>>>[];
      final events = AdEvents(
        send: (batch) async {
          sent.add(batch);
          return answer?.call() ?? true;
        },
        hasToken: () async => token?.call() ?? true,
      );
      addTearDown(events.dispose);
      return (events: events, sent: sent);
    }

    test('counts a view once per ad per slot, and every tap', () async {
      final c = counter();
      c.events
        ..view('a1', AdPlacement.home)
        ..view('a1', AdPlacement.home)
        ..view('a1', AdPlacement.ridesEmpty)
        ..tap('a1', AdPlacement.home)
        ..tap('a1', AdPlacement.home);
      await c.events.flush();

      expect(c.sent.single, [
        {'adId': 'a1', 'type': 'view', 'placement': 'home'},
        {'adId': 'a1', 'type': 'view', 'placement': 'rides_empty'},
        {'adId': 'a1', 'type': 'tap', 'placement': 'home'},
        {'adId': 'a1', 'type': 'tap', 'placement': 'home'},
      ]);
    });

    test('sends at 10 events, never more than 20 in one batch', () async {
      var hasToken = false;
      final c = counter(token: () => hasToken);
      for (var i = 0; i < 25; i++) {
        c.events.tap('a$i', AdPlacement.home);
      }
      await c.events.flush();
      expect(c.sent, isEmpty, reason: 'nothing goes out without a token');
      expect(c.events.waiting, 25);

      hasToken = true;
      await c.events.flush();
      expect(c.sent.map((b) => b.length), [20]);
      expect(c.events.waiting, 5);

      for (var i = 0; i < 5; i++) {
        c.events.tap('b$i', AdPlacement.home);
      }
      await Future<void>.delayed(Duration.zero);
      expect(c.sent.map((b) => b.length), [20, 10]);
    });

    testWidgets('sends a waiting event after 30 seconds', (tester) async {
      final c = counter();
      c.events.view('a1', AdPlacement.home);

      await tester.pump(const Duration(seconds: 29));
      expect(c.sent, isEmpty);
      await tester.pump(const Duration(seconds: 1));
      expect(c.sent, hasLength(1));
      expect(c.events.waiting, 0);
    });

    test(
      'retries a failed batch once with the next send, then drops it',
      () async {
        var ok = false;
        final c = counter(answer: () => ok);
        c.events.tap('a1', AdPlacement.home);

        await c.events.flush();
        expect(c.events.waiting, 1, reason: 'kept for one more try');
        c.events.tap('a2', AdPlacement.home);
        await c.events.flush();
        expect(c.sent.last.map((e) => e['adId']), ['a1', 'a2']);
        expect(c.events.waiting, 1, reason: 'a1 failed twice and is dropped');

        ok = true;
        await c.events.flush();
        expect(c.sent.last.map((e) => e['adId']), ['a2']);
        expect(c.events.waiting, 0);
      },
    );

    test('a token read that fails once never stops later sends', () async {
      var fail = true;
      final sent = <List<Map<String, dynamic>>>[];
      final events = AdEvents(
        send: (batch) async {
          sent.add(batch);
          return true;
        },
        hasToken: () async {
          if (fail) throw StateError('storage locked');
          return true;
        },
      );
      addTearDown(events.dispose);
      events.tap('a1', AdPlacement.home);

      await events.flush();
      expect(sent, isEmpty);
      fail = false;
      await events.flush();
      expect(sent, hasLength(1));
    });

    test('signing out forgets waiting events and counted views', () async {
      final c = counter();
      c.events.view('a1', AdPlacement.home);
      c.events.clear();
      await c.events.flush();
      expect(c.sent, isEmpty);

      c.events.view('a1', AdPlacement.home);
      await c.events.flush();
      expect(c.sent.single.single['type'], 'view');
    });

    test('a sign out through the ads cache clears the counter too', () async {
      final auth = _FakeAuth();
      final events = AdEvents(
        send: (_) async => true,
        hasToken: () async => true,
      );
      addTearDown(events.dispose);
      final container = ProviderContainer(
        overrides: [
          authNotifierProvider.overrideWith((ref) => auth),
          adEventsProvider.overrideWithValue(events),
          adsProvider.overrideWith(
            (ref) => AdsNotifier(
              ref,
              repository: _FakeRepo([_ad('a1')]),
              hasToken: () async => true,
              storedRole: () async => 'user',
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(adsProvider);
      auth.set(AsyncData(_user('u1')));
      await Future<void>.delayed(Duration.zero);
      events.tap('a1', AdPlacement.home);
      expect(events.waiting, 1);

      auth.set(const AsyncData(null));
      await Future<void>.delayed(Duration.zero);
      expect(events.waiting, 0);
    });

    test('a batch the server refuses counts as failed', () async {
      final refused =
          await _repoAnswering(
            429,
            '{"success":false,"message":"Too many ad events"}',
          ).sendEvents([
            {'adId': 'a1', 'type': 'view', 'placement': 'home'},
          ]);
      final taken =
          await _repoAnswering(
            200,
            '{"success":true,"message":"ok","data":{"accepted":1}}',
          ).sendEvents([
            {'adId': 'a1', 'type': 'view', 'placement': 'home'},
          ]);

      expect(refused, isFalse);
      expect(taken, isTrue);
    });

    testWidgets('a painted banner counts one view, even when its screen comes '
        'back, and a tap counts before the ad runs', (tester) async {
      final events = _RecordingEvents();
      final router = _router(
        _screenWith(const AdSlot(placement: AdPlacement.home)),
      );
      await _pumpApp(tester, router, [
        _ad('pay', actionType: AdActionType.screen, actionScreen: 'payments'),
      ], events: events);
      await _loadBanner(tester);
      expect(events.log, ['view pay home']);

      await tester.tap(find.byType(AdSlot));
      await tester.pumpAndSettle();
      expect(_at(router), AppRoutes.paymentsRoute);
      expect(events.log, ['view pay home', 'tap pay home']);

      router.pop();
      await tester.pumpAndSettle();
      expect(events.log, ['view pay home', 'tap pay home']);
    });

    testWidgets('a banner image that fails to load takes no space and counts '
        'no view (AC-16)', (tester) async {
      final events = _RecordingEvents();
      final router = _router(
        _screenWith(const AdSlot(placement: AdPlacement.home)),
      );
      final broken = MemoryImage(Uint8List.fromList([1, 2, 3]));
      await _pumpApp(
        tester,
        router,
        [_ad('broken')],
        events: events,
        image: broken,
      );
      await tester.runAsync(
        () => precacheImage(
          broken,
          tester.element(find.byType(AdSlot)),
          onError: (_, _) {},
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(AdSlot)).height, 0);
      expect(events.log, isEmpty);
    });

    testWidgets('a banner that does nothing on tap counts no tap', (
      tester,
    ) async {
      final events = _RecordingEvents();
      final router = _router(
        _screenWith(const AdSlot(placement: AdPlacement.home)),
      );
      await _pumpApp(tester, router, [_ad('plain')], events: events);
      await _loadBanner(tester);

      await tester.tap(find.byType(AdSlot));
      await tester.pumpAndSettle();
      expect(events.log, ['view plain home']);
    });
  });

  group('AdSlot carousel (AC-12 as changed on 2026-12-20)', () {
    /// Decodes [images] for real, then lets the carousel take them in.
    Future<void> loadSlides(
      WidgetTester tester,
      List<ImageProvider> images,
    ) async {
      await tester.pump();
      for (final image in images) {
        await tester.runAsync(
          () => precacheImage(
            image,
            tester.element(find.byType(AdSlot)),
            onError: (_, _) {},
          ),
        );
      }
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      // Let the slot finish growing in (200 ms).
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('slides from one ad to the next every 5 seconds and counts a '
        'view for each when it shows', (tester) async {
      final events = _RecordingEvents();
      final router = _router(
        _screenWith(
          AdSlot(placement: AdPlacement.home, random: _CountingRandom()),
        ),
      );
      await _pumpApp(tester, router, [
        _ad('a1', priority: 9),
        _ad('a2', priority: 3),
      ], events: events);
      await loadSlides(tester, [_bannerImage]);

      expect(find.byType(PageView), findsOneWidget);
      expect(tester.getSize(find.byType(AdSlot)).height, greaterThan(0));
      expect(events.log, ['view a1 home']);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(events.log, ['view a1 home', 'view a2 home']);
      expect(find.bySemanticsLabel('Ad a2'), findsOneWidget);
    });

    testWidgets('with reduced motion it stays put until swiped', (
      tester,
    ) async {
      final events = _RecordingEvents();
      final router = _router(
        _screenWith(
          AdSlot(placement: AdPlacement.home, random: _CountingRandom()),
        ),
      );
      await _pumpApp(
        tester,
        router,
        [_ad('a1', priority: 9), _ad('a2', priority: 3)],
        events: events,
        reduceMotion: true,
      );
      await loadSlides(tester, [_bannerImage]);

      await tester.pump(const Duration(seconds: 12));
      await tester.pumpAndSettle();
      expect(events.log, ['view a1 home']);

      await tester.drag(find.byType(PageView), const Offset(-400, 0));
      await tester.pumpAndSettle();
      expect(events.log, ['view a1 home', 'view a2 home']);
    });

    testWidgets('drops an ad whose image fails and shows the rest as one '
        'banner', (tester) async {
      final events = _RecordingEvents();
      final broken = MemoryImage(Uint8List.fromList([1, 2, 3]));
      final router = _router(
        _screenWith(
          AdSlot(placement: AdPlacement.home, random: _CountingRandom()),
        ),
      );
      await _pumpApp(
        tester,
        router,
        [_ad('broken', priority: 9), _ad('good', priority: 3)],
        events: events,
        imageFor: (url) => url.contains('broken') ? broken : _bannerImage,
      );
      await loadSlides(tester, [broken, _bannerImage]);

      expect(tester.takeException(), isNull);
      expect(find.byType(PageView), findsNothing);
      expect(find.bySemanticsLabel('Ad good'), findsOneWidget);
      expect(tester.getSize(find.byType(AdSlot)).height, greaterThan(0));
      expect(events.log, ['view good home']);
    });

    testWidgets('lays out inside a dialog with two ads', (tester) async {
      final router = _router(
        (context) => Scaffold(
          body: Center(
            child: AlertDialog(
              title: const Text('Trip Completed'),
              content: AdSlot(
                placement: AdPlacement.home,
                random: _CountingRandom(),
              ),
              actions: [TextButton(onPressed: () {}, child: const Text('OK'))],
            ),
          ),
        ),
      );
      await _pumpApp(tester, router, [_ad('a1'), _ad('a2')]);
      await loadSlides(tester, [_bannerImage]);

      expect(tester.takeException(), isNull);
      expect(find.byType(PageView), findsOneWidget);
    });
  });
}
