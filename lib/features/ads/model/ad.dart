import 'package:equatable/equatable.dart';

/// The fixed places in the app an ad can show (spec 0010).
abstract final class AdPlacement {
  static const home = 'home';
  static const findingDriver = 'finding_driver';
  static const rideComplete = 'ride_complete';
  static const ridesEmpty = 'rides_empty';
  static const driverWaiting = 'driver_waiting';
}

/// What a tap on an ad does (spec 0010).
abstract final class AdActionType {
  static const none = 'none';
  static const link = 'link';
  static const screen = 'screen';
}

/// One live banner ad, as `GET /ads` returns it.
class Ad extends Equatable {
  const Ad({
    required this.id,
    required this.imageUrl,
    required this.altText,
    required this.placements,
    required this.actionType,
    required this.priority,
    required this.endsAt,
    this.actionUrl,
    this.actionScreen,
  });

  final String id;
  final String imageUrl;
  final String altText;
  final List<String> placements;
  final String actionType;
  final String? actionUrl;
  final String? actionScreen;
  final int priority;
  final DateTime endsAt;

  /// Reads one ad from the API, or null when a required field is missing or
  /// malformed, so one bad ad never breaks the others.
  static Ad? tryParse(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final id = json['id'];
    final imageUrl = json['imageUrl'];
    final altText = json['altText'];
    final placements = json['placements'];
    final endsAt = DateTime.tryParse(json['endsAt']?.toString() ?? '');
    if (id is! String ||
        imageUrl is! String ||
        !imageUrl.startsWith('https://') ||
        altText is! String ||
        placements is! List ||
        endsAt == null) {
      return null;
    }
    final action = json['action'] is Map<String, dynamic>
        ? json['action'] as Map<String, dynamic>
        : const <String, dynamic>{};
    return Ad(
      id: id,
      imageUrl: imageUrl,
      altText: altText,
      placements: placements.whereType<String>().toList(growable: false),
      // Checked, never cast: one odd field must not throw and empty the
      // whole list.
      actionType: _string(action['type']) ?? AdActionType.none,
      actionUrl: _string(action['url']),
      actionScreen: _string(action['screen']),
      priority: switch (json['priority']) {
        final num p => p.toInt(),
        _ => 5,
      },
      endsAt: endsAt,
    );
  }

  /// True when this ad may still be picked at [now]: it is in [placement]
  /// and has not ended (spec 0010, AC-17).
  bool fits(String placement, DateTime now) =>
      placements.contains(placement) && endsAt.isAfter(now);

  @override
  List<Object?> get props => [
    id,
    imageUrl,
    altText,
    placements,
    actionType,
    actionUrl,
    actionScreen,
    priority,
    endsAt,
  ];
}

String? _string(Object? value) => value is String ? value : null;
