import 'dart:async';

import 'package:drup/core/widgets/custom_button.dart';
import 'package:drup/data/services/location_service.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/theme/app_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:drup/utils/extension.dart';

/// Which settings screen can fix a location problem.
enum LocationSettingsTarget {
  /// The phone's location services switch.
  device,

  /// DRUP's own permissions in the phone's settings.
  app,
}

/// A location problem in plain words, and the settings screen that fixes it, if any.
class LocationProblem {
  /// Creates a problem with its [message] and optional [settings] screen.
  const LocationProblem(this.message, {this.settings});

  /// What happened and what to do next.
  final String message;

  /// The settings screen that fixes it; null when trying again is the fix.
  final LocationSettingsTarget? settings;
}

/// Picks the plain message for a failed location request from the permission [status].
LocationProblem locationProblemFor(LocationPermissionStatus status) {
  switch (status) {
    case LocationPermissionStatus.serviceDisabled:
      return const LocationProblem(
        'Location is turned off on your phone. Turn it on in Settings, then try again.',
        settings: LocationSettingsTarget.device,
      );
    case LocationPermissionStatus.deniedForever:
      return const LocationProblem(
        'Location access is blocked for DRUP. Allow it in Settings, then try again.',
        settings: LocationSettingsTarget.app,
      );
    case LocationPermissionStatus.denied:
    case LocationPermissionStatus.notDetermined:
      return const LocationProblem(
        'DRUP needs your location to find drivers near you. Tap Try again and choose Allow.',
      );
    case LocationPermissionStatus.granted:
      return const LocationProblem(
        "We couldn't find your location. Check your signal, then try again.",
      );
  }
}

/// Asks for the person's location before showing nearby drivers.
class LocationPermissionBottomSheet extends ConsumerStatefulWidget {
  /// Creates the sheet.
  const LocationPermissionBottomSheet({super.key});

  /// The longest the sheet waits for a location before saying it could not get one.
  static const requestTimeLimit = Duration(seconds: 20);

  @override
  ConsumerState<LocationPermissionBottomSheet> createState() =>
      _LocationPermissionBottomSheetState();
}

class _LocationPermissionBottomSheetState
    extends ConsumerState<LocationPermissionBottomSheet> {
  bool _isLoading = false;
  LocationProblem? _problem;

  Future<void> _requestLocation() async {
    setState(() {
      _isLoading = true;
      _problem = null;
    });

    try {
      await ref
          .read(userNotifierProvider.notifier)
          .updateUserLocation()
          .timeout(LocationPermissionBottomSheet.requestTimeLimit);
    } on TimeoutException {
      // Handled below: no location means a problem is shown.
    } catch (e) {
      debugPrint('Location request failed: $e');
    }

    if (!mounted) return;

    if (ref.read(userNotifierProvider).currentLocation != null) {
      if (Navigator.canPop(context)) Navigator.of(context).pop();
      return;
    }

    final status = await ref
        .read(locationServiceProvider)
        .checkPermissionStatus();
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _problem = locationProblemFor(status);
    });
  }

  Future<void> _openSettings(LocationSettingsTarget target) async {
    final service = ref.read(locationServiceProvider);
    if (target == LocationSettingsTarget.device) {
      await service.openLocationSettings();
    } else {
      await service.openAppSettings();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24.0),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle bar
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: context.colors.divider,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const Gap(24),

            // Location icon
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: context.colors.info.withValues(alpha: 0.1),
              ),
              child: Icon(
                Icons.location_on,
                size: 40,
                color: context.colors.info,
              ),
            ),

            const Gap(24),

            // Title
            Text(
              'Enable Location',
              style: TextStyles.h1.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),

            const Gap(12),

            // Description
            Text(
              'We need your location to show nearby drivers and provide accurate pickup services.',
              textAlign: TextAlign.center,
              style: TextStyles.h3.copyWith(
                color: context.colors.textSecondary,
                fontSize: 14,
                height: 1.5,
              ),
            ),

            _ProblemNotice(problem: _problem),

            const Gap(24),

            // Main action: open the settings that fix the problem, else ask again
            if (_problem?.settings != null) ...[
              CustomButton(
                text: 'Open Settings',
                onPressed: () => _openSettings(_problem!.settings!),
              ),
              const Gap(8),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: TextButton(
                  onPressed: _isLoading ? null : _requestLocation,
                  child: Text(
                    'Try again',
                    style: TextStyles.t1.copyWith(
                      color: context.colors.infoText,
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
            ] else
              CustomButton(
                text: _problem == null ? 'Enable Location' : 'Try again',
                isLoading: _isLoading,
                onPressed: _isLoading ? () {} : _requestLocation,
              ),

            const Gap(12),

            // Skip button
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _isLoading
                  ? null
                  : () {
                      Navigator.pop(context);
                    },
              child: Text(
                'Skip for now',
                style: TextStyles.t1.copyWith(
                  color: context.colors.textSecondary,
                  fontSize: 16,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The problem, if any, in colour, icon and words; fades in unless motion is reduced.
class _ProblemNotice extends StatelessWidget {
  const _ProblemNotice({required this.problem});

  final LocationProblem? problem;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final problem = this.problem;
    return AnimatedSwitcher(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 200),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: problem == null
          ? const SizedBox(key: ValueKey('none'), height: 8)
          : Semantics(
              key: ValueKey(problem.message),
              liveRegion: true,
              child: Container(
                margin: const EdgeInsets.only(top: 20),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: context.colors.error.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: context.colors.error.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.location_off_rounded,
                      color: context.colors.errorText,
                      size: 22,
                    ),
                    const Gap(10),
                    Expanded(
                      child: Text(
                        problem.message,
                        style: TextStyles.t2.copyWith(
                          color: context.colors.errorText,
                          fontSize: 16,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
