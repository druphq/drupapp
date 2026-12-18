import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/provider/auth_notifier.dart';
import '../../auth/repository/auth_repository.dart';
import '../../passenger/model/user.dart';
import '../model/ad.dart';
import '../repository/ads_repository.dart';
import 'ad_events.dart';

/// The ads this app session holds, and whose session fetched them.
class AdsState {
  const AdsState({
    this.ads = const [],
    this.ownerId,
    this.fetchedAt,
    this.closed = const {},
  });

  /// The live ads from the last fetch, highest priority first.
  final List<Ad> ads;

  /// The signed in person these ads were fetched for.
  final String? ownerId;

  /// When the last fetch finished, for the 15 minute refetch rule.
  final DateTime? fetchedAt;

  /// Slots the person closed this app session (spec 0010, AC-13). Survives
  /// refetches and mode switches; only sign out or a new launch clears it.
  final Set<String> closed;

  /// The ads [placement] may show at [now]: in that slot and not ended
  /// (spec 0010, AC-17).
  List<Ad> candidatesFor(String placement, DateTime now) =>
      ads.where((ad) => ad.fits(placement, now)).toList(growable: false);

  /// One ad for [placement], picked at random weighted by priority, or null
  /// when there is none (spec 0010, AC-12).
  Ad? pick(String placement, DateTime now, Random random) =>
      pickWeighted(candidatesFor(placement, now), random);

  /// True when [ad] is still in this cache (a refetch may have dropped it).
  bool holds(Ad ad) => ads.any((a) => a.id == ad.id);

  AdsState copyWith({
    List<Ad>? ads,
    String? ownerId,
    DateTime? fetchedAt,
    Set<String>? closed,
  }) => AdsState(
    ads: ads ?? this.ads,
    ownerId: ownerId ?? this.ownerId,
    fetchedAt: fetchedAt ?? this.fetchedAt,
    closed: closed ?? this.closed,
  );
}

/// Picks one of [ads] at random, each as likely as its priority (1 to 10), so
/// a priority 9 ad beside a priority 1 ad shows about 90% of the time.
Ad? pickWeighted(List<Ad> ads, Random random) {
  if (ads.isEmpty) return null;
  if (ads.length == 1) return ads.single;
  int weight(Ad ad) => ad.priority.clamp(1, 10);
  final total = ads.fold<int>(0, (sum, ad) => sum + weight(ad));
  var roll = random.nextInt(total);
  for (final ad in ads) {
    roll -= weight(ad);
    if (roll < 0) return ad;
  }
  return ads.last;
}

/// Keeps the live ads for the signed in session (spec 0010, AC-10).
///
/// It fetches when a signed in session becomes available (launch with a
/// stored token, or right after sign in), after a mode switch, and when the
/// cache is 15 minutes old and the app returns to the foreground or a slot
/// appears. It reacts only when the signed in person changes, so a profile
/// save (which flips the auth state to loading and back) does not refetch.
/// Signing out clears everything. Slots render from this state with no
/// loading indicator.
class AdsNotifier extends StateNotifier<AdsState> {
  AdsNotifier(
    this.ref, {
    AdsRepository? repository,
    Future<bool> Function()? hasToken,
    Future<String?> Function()? storedRole,
    DateTime Function()? now,
  }) : _repository = repository ?? AdsRepository(),
       _hasToken = hasToken ?? AuthRepository().isAuthenticated,
       _storedRole =
           storedRole ??
           (() async => (await AuthRepository().getCurrentUser())?.activeRole),
       _now = now ?? DateTime.now,
       super(const AdsState()) {
    ref.listen<AsyncValue<User?>>(
      authNotifierProvider,
      (_, next) => _onAuthChanged(next),
      fireImmediately: true,
    );
  }

  /// How old the cache may get before the next foreground or slot refetches.
  static const staleAfter = Duration(minutes: 15);

  /// How long after a failed fetch the next foreground or slot may try again.
  static const retryAfter = Duration(minutes: 1);

  final Ref ref;
  final AdsRepository _repository;
  final Future<bool> Function() _hasToken;
  final Future<String?> Function() _storedRole;
  final DateTime Function() _now;

  /// The stored mode (`activeRole`) the last fetch ran under, so a switch
  /// that lands on the same mode (the launch screen always switches) changes
  /// nothing.
  String? _fetchedRole;

  /// The person signed in now, as far as ads know. Loading states keep it.
  String? _signedInId;

  /// Bumped by every fetch and every clear, so only the newest answer lands.
  /// An answer fetched with the old mode's token is dropped after a switch.
  int _generation = 0;

  /// The fetch running now, so slots appearing together fetch only once.
  Future<void>? _inFlight;

  /// When the last fetch failed, so a flaky network retries soon without a
  /// request on every slot that appears.
  DateTime? _failedAt;

  void _onAuthChanged(AsyncValue<User?> auth) {
    if (auth is! AsyncData<User?>) return;
    final id = auth.value?.id;
    if (id == _signedInId) return;
    _signedInId = id;
    if (id == null) {
      clear();
    } else {
      // A different person (or the first one this launch): never show the
      // previous person's ads while the new ones load, nor count for them.
      _generation++;
      state = const AdsState();
      ref.read(adEventsProvider).clear();
      refresh();
    }
  }

  /// Fetch the live ads for the signed in person. Never calls the API without
  /// a token, and drops an answer that a newer fetch, a mode switch or a sign
  /// out has overtaken.
  Future<void> refresh() {
    final generation = ++_generation;
    final fetch = _fetch(generation);
    _inFlight = fetch;
    return fetch.whenComplete(() {
      if (identical(_inFlight, fetch)) _inFlight = null;
    });
  }

  Future<void> _fetch(int generation) async {
    final owner = _signedInId;
    if (owner == null || !await _hasToken()) return;
    _fetchedRole = await _storedRole();
    final ads = await _repository.fetchLiveAds();
    if (!mounted || generation != _generation || _signedInId != owner) return;
    if (ads == null) {
      // Keep the ads we have, so a banner on screen stays put, and leave the
      // fetch time alone, so the next chance retries (spec 0010, AC-16).
      _failedAt = _now();
      return;
    }
    _failedAt = null;
    state = state.copyWith(ads: ads, ownerId: owner, fetchedAt: _now());
  }

  /// Refetch in the background when the cache is [staleAfter] old, for a
  /// return to the foreground or a slot appearing (spec 0010, AC-10).
  void refreshIfStale() {
    if (!mounted || _signedInId == null || _inFlight != null) return;
    final failedAt = _failedAt;
    if (failedAt != null && _now().isBefore(failedAt.add(retryAfter))) return;
    final fetchedAt = state.fetchedAt;
    if (fetchedAt == null || !_now().isBefore(fetchedAt.add(staleAfter))) {
      refresh();
    }
  }

  /// After a successful switch to [activeRole] (the stored mode the server
  /// returned): when it differs from the mode the ads were fetched in, drop
  /// the old mode's ads at once, so a rider ad never shows in driver mode,
  /// then fetch with the new mode's token. Closed slots stay closed.
  void onModeSwitched(String? activeRole) {
    if (!mounted || _signedInId == null) return;
    if (activeRole != null && activeRole == _fetchedRole) return;
    _generation++;
    state = AdsState(closed: state.closed);
    refresh();
  }

  /// Hide [placement] until the app is next opened (spec 0010, AC-13).
  void close(String placement) {
    if (!mounted || state.closed.contains(placement)) return;
    state = state.copyWith(closed: {...state.closed, placement});
  }

  /// Forget every ad, every closed slot and every uncounted view or tap
  /// (sign out, account deleted).
  void clear() {
    if (!mounted) return;
    _generation++;
    _fetchedRole = null;
    _failedAt = null;
    state = const AdsState();
    ref.read(adEventsProvider).clear();
  }

  /// Forget the signed in person too, for sign out paths that skip the auth
  /// state, so the next sign in always fetches again.
  void forgetSession() {
    _signedInId = null;
    clear();
  }
}

/// The ads for this app session.
final adsProvider = StateNotifierProvider<AdsNotifier, AdsState>(
  (ref) => AdsNotifier(ref),
);
