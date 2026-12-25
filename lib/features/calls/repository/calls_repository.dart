import 'dart:async';

import 'package:drup/data/api/api_routes.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/model/group_call.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What a person sees when the server gives no usable answer (AC-25).
const callErrorFallback =
    'Something went wrong with the call. Try again, or call by phone.';

/// The same for a group call: riders have no phone numbers for each other,
/// so it never offers calling by phone (drupapp spec 0010, AC-24).
const groupCallErrorFallback = 'Something went wrong with the call. Try again.';

/// Talks to drup-api's call endpoints (spec 0009). Failures come back as a
/// failed [ApiResponse] whose message is already plain words.
class CallsRepository {
  CallsRepository({ApiService? apiService})
    : _apiService = apiService ?? ApiService();

  final ApiService _apiService;

  /// Start a call to the other person on [rideId] (AC-6).
  Future<ApiResponse<CallSession>> start(String rideId, {String? calleeId}) =>
      _session(
        _apiService.post<Map<String, dynamic>>(
          ApiRoutes.startCall(rideId),
          data: {'calleeId': ?calleeId},
        ),
      );

  /// The call and the other person (AC-9: the caller checks while it rings).
  Future<ApiResponse<CallSession>> get(String callId) =>
      _session(_apiService.get<Map<String, dynamic>>(ApiRoutes.call(callId)));

  /// Answer a ringing call (AC-9).
  Future<ApiResponse<CallSession>> accept(String callId) => _session(
    _apiService.post<Map<String, dynamic>>(ApiRoutes.acceptCall(callId)),
  );

  /// This phone shows the ring: the caller's screen moves to "Ringing…"
  /// (AC-6). Repeats and late reports are harmless on the server.
  Future<ApiResponse<CallInfo>> markReached(String callId) => _call(
    _apiService.post<Map<String, dynamic>>(ApiRoutes.callRinging(callId)),
  );

  /// Decline a ringing call (AC-10).
  Future<ApiResponse<CallInfo>> decline(String callId) => _call(
    _apiService.post<Map<String, dynamic>>(ApiRoutes.declineCall(callId)),
  );

  /// Hang up, or report that the connection failed or dropped (AC-18).
  /// [reason] is `hangup`, `failed` or `dropped`.
  Future<ApiResponse<CallInfo>> end(
    String callId, {
    String reason = 'hangup',
  }) => _call(
    _apiService.post<Map<String, dynamic>>(
      ApiRoutes.endCall(callId),
      data: {'reason': reason},
    ),
  );

  /// Start the shared trip's group call from the rider's own [rideId], or
  /// join the live one; [callId] joins that call (drupapp spec 0010, AC-5,
  /// AC-8).
  Future<ApiResponse<GroupCallSession>> startGroup(
    String rideId, {
    String? callId,
  }) => _groupSession(
    _apiService.post<Map<String, dynamic>>(
      ApiRoutes.groupCalls(rideId),
      data: {'callId': ?callId},
    ),
  );

  /// Answer a group call's ring (drupapp spec 0010, AC-8).
  Future<ApiResponse<GroupCallSession>> acceptGroup(String callId) =>
      _groupSession(
        _apiService.post<Map<String, dynamic>>(ApiRoutes.acceptCall(callId)),
      );

  /// A group call accepted from the ring while the app was closed, as the
  /// server has it now; null when [callId] is not a group call or can't be
  /// read (drupapp spec 0010).
  Future<GroupCallSession?> groupCall(String callId) async {
    try {
      final response = await _apiService.get<Map<String, dynamic>>(
        ApiRoutes.call(callId),
        noCache: true,
      );
      final data = _data(response);
      final call = data?['call'];
      if (data == null || call is! Map || call['kind'] != 'group') return null;
      return GroupCallSession.fromJson(data);
    } catch (e) {
      debugPrint('CallsRepository: group call: $e');
      return null;
    }
  }

  /// Clear the Call group badge for this rider's trip (drupapp spec 0010,
  /// AC-10). Every badge reloads afterwards.
  Future<void> markGroupMissedSeen(String rideId) async {
    if (rideId.isEmpty) return;
    try {
      await _apiService.post<Map<String, dynamic>>(
        ApiRoutes.missedCallsSeen(rideId),
        data: {'group': true},
      );
    } catch (e) {
      debugPrint('CallsRepository: clearing missed group calls: $e');
    }
    missedChanged();
  }

  /// Unseen missed calls on [rideId], per caller (AC-12). None on any
  /// failure: a badge that doesn't show is better than a wrong one.
  Future<MissedCalls> missed(String rideId) async {
    if (rideId.isEmpty) return MissedCalls.none;
    try {
      final response = await _apiService.get<Map<String, dynamic>>(
        ApiRoutes.missedCalls(rideId),
        noCache: true,
      );
      return MissedCalls.fromJson(_data(response));
    } catch (e) {
      debugPrint('CallsRepository: missed calls: $e');
      return MissedCalls.none;
    }
  }

  /// Clear the badge for [callerId]'s calls on [rideId] (AC-12). Every badge
  /// reloads afterwards, so screens below the current one catch up too.
  Future<void> markMissedSeen(String rideId, String callerId) async {
    if (rideId.isEmpty || callerId.isEmpty) return;
    try {
      await _apiService.post<Map<String, dynamic>>(
        ApiRoutes.missedCallsSeen(rideId),
        data: {'callerId': callerId},
      );
    } catch (e) {
      debugPrint('CallsRepository: clearing missed calls: $e');
    }
    missedChanged();
  }

  final _missedChanges = StreamController<void>.broadcast();

  /// Fires when missed calls may have changed: a badge was cleared, a
  /// `missed_call` push came in, or the app came back to the front.
  Stream<void> get missedChanges => _missedChanges.stream;

  void missedChanged() => _missedChanges.add(null);

  /// A ride's calling window, read fresh from the ride, for a screen whose
  /// ride came from a list without it (AC-3). Closed on any failure, so the
  /// Call button stays hidden rather than offering a call the server refuses.
  Future<CallingWindow> callingFor(String rideId) async {
    if (rideId.isEmpty) return CallingWindow.closed;
    try {
      final response = await _apiService.get<Map<String, dynamic>>(
        ApiRoutes.ride(rideId),
        noCache: true,
      );
      final ride = _data(response)?['ride'];
      return ride is Map
          ? CallingWindow.fromJson(ride['calling'])
          : CallingWindow.closed;
    } catch (e) {
      debugPrint('CallsRepository: calling window: $e');
      return CallingWindow.closed;
    }
  }

  Future<ApiResponse<CallSession>> _session(
    Future<ApiResponse<Map<String, dynamic>>> request,
  ) async {
    try {
      final response = await request;
      final data = _data(response);
      if (data == null) return _failure(response);
      return ApiResponse.success(
        data: CallSession.fromJson(data),
        message: response.message,
        statusCode: response.statusCode,
      );
    } catch (e) {
      debugPrint('CallsRepository: $e');
      return ApiResponse.failure(message: callErrorFallback);
    }
  }

  Future<ApiResponse<GroupCallSession>> _groupSession(
    Future<ApiResponse<Map<String, dynamic>>> request,
  ) async {
    try {
      final response = await request;
      final data = _data(response);
      if (data == null) return _failure(response, groupCallErrorFallback);
      return ApiResponse.success(
        data: GroupCallSession.fromJson(data),
        message: response.message,
        statusCode: response.statusCode,
      );
    } catch (e) {
      debugPrint('CallsRepository: $e');
      return ApiResponse.failure(message: groupCallErrorFallback);
    }
  }

  Future<ApiResponse<CallInfo>> _call(
    Future<ApiResponse<Map<String, dynamic>>> request,
  ) async {
    try {
      final response = await request;
      final call = _data(response)?['call'];
      if (call is! Map) return _failure(response);
      return ApiResponse.success(
        data: CallInfo.fromJson(Map<String, dynamic>.from(call)),
        message: response.message,
        statusCode: response.statusCode,
      );
    } catch (e) {
      debugPrint('CallsRepository: $e');
      return ApiResponse.failure(message: callErrorFallback);
    }
  }

  Map<String, dynamic>? _data(ApiResponse<Map<String, dynamic>> response) {
    if (!response.success || response.data == null) return null;
    final data = response.data!['data'];
    return data is Map ? Map<String, dynamic>.from(data) : null;
  }

  /// A refusal keeps the server's own sentence when it reads like one; raw
  /// text (a Dart error, a code word) and a success whose body we couldn't
  /// read both become [callErrorFallback] (AC-25).
  ApiResponse<T> _failure<T>(
    ApiResponse<Map<String, dynamic>> response, [
    String fallback = callErrorFallback,
  ]) {
    return ApiResponse.failure(
      message: response.success
          ? fallback
          : plainServerMessage(response.message, fallback),
      statusCode: response.statusCode,
      errorCode: response.errorCode,
    );
  }
}

final callsRepositoryProvider = Provider<CallsRepository>(
  (ref) => CallsRepository(),
);
