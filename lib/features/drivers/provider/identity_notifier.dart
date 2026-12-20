import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../di/providers.dart';
import '../../../network/api_exceptions.dart' show plainErrorMessage;
import '../model/driver_identity.dart';

/// The server's code on an Accept refused at the free ride limit (spec 0005).
const identityRequiredCode = 'identity_required';

class IdentityState {
  const IdentityState({
    this.identity,
    this.isLoading = false,
    this.isSubmitting = false,
    this.errorMessage,
  });

  /// Null until the first load succeeds.
  final DriverIdentity? identity;
  final bool isLoading;
  final bool isSubmitting;
  final String? errorMessage;

  IdentityState copyWith({
    DriverIdentity? identity,
    bool? isLoading,
    bool? isSubmitting,
    String? errorMessage,
    bool clearError = false,
  }) => IdentityState(
    identity: identity ?? this.identity,
    isLoading: isLoading ?? this.isLoading,
    isSubmitting: isSubmitting ?? this.isSubmitting,
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
  );
}

/// The driver's BVN or NIN check (spec 0005): loads it for the home banner and
/// the Documents item, and sends a new one from the form.
class IdentityNotifier extends StateNotifier<IdentityState> {
  IdentityNotifier(this.ref) : super(const IdentityState());

  final Ref ref;

  /// Load the latest status and ride count. Keeps what it had on a failure.
  Future<bool> refresh() async {
    state = state.copyWith(isLoading: true);
    try {
      final response = await ref.read(driverRepositoryProvider).getIdentity();
      if (!mounted) return false;
      if (response.success && response.data != null) {
        state = state.copyWith(
          identity: DriverIdentity.fromJson(response.data!),
          isLoading: false,
        );
        return true;
      }
      state = state.copyWith(isLoading: false);
      return false;
    } catch (_) {
      if (mounted) state = state.copyWith(isLoading: false);
      return false;
    }
  }

  /// Send a BVN or NIN. [number] is cleaned to 11 digits by the form first.
  /// Returns true on success; on failure [IdentityState.errorMessage] says
  /// why in plain words.
  Future<bool> submit({
    required String idType,
    required String number,
    required File photo,
  }) async {
    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      final response = await ref
          .read(driverRepositoryProvider)
          .submitIdentity(idType: idType, number: number, photo: photo);
      if (!mounted) return false;
      if (response.success && response.data != null) {
        state = state.copyWith(
          identity: DriverIdentity.fromJson(response.data!),
          isSubmitting: false,
        );
        return true;
      }
      state = state.copyWith(
        isSubmitting: false,
        errorMessage:
            response.message ?? "We couldn't send your BVN or NIN. Try again.",
      );
      // Already pending or approved elsewhere: show the real status.
      if (response.statusCode == 409) await refresh();
      return false;
    } catch (e) {
      if (mounted) {
        state = state.copyWith(
          isSubmitting: false,
          errorMessage: plainErrorMessage(e),
        );
      }
      return false;
    }
  }
}

final identityNotifierProvider =
    StateNotifierProvider<IdentityNotifier, IdentityState>(
      (ref) => IdentityNotifier(ref),
    );
