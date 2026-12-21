import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:equatable/equatable.dart';

class LocationModel extends Equatable {
  final double latitude;
  final double longitude;
  final String? name;
  final String? address;
  final String? placeId;

  /// From GPS fixes only (spec 0006): direction of travel in degrees, speed in
  /// m/s and accuracy in metres. Null for places picked from search.
  final double? heading;
  final double? speed;
  final double? accuracy;

  const LocationModel({
    required this.latitude,
    required this.longitude,
    this.placeId,
    this.name,
    this.address,
    this.heading,
    this.speed,
    this.accuracy,
  });

  LatLng get latLng => LatLng(latitude, longitude);

  Map<String, dynamic> toJson() {
    return {
      'latitude': latitude,
      'longitude': longitude,
      'placeId': placeId,
      'name': name,
      'address': address,
    };
  }

  factory LocationModel.fromJson(Map<String, dynamic> json) {
    return LocationModel(
      latitude: json['latitude'] as double,
      longitude: json['longitude'] as double,
      placeId: json['placeId'] as String?,
      name: json['name'] as String?,
      address: json['address'] as String?,
    );
  }

  LocationModel copyWith({
    double? latitude,
    double? longitude,
    String? address,
    String? placeId,
    String? name,
    double? heading,
    double? speed,
    double? accuracy,
  }) {
    return LocationModel(
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      address: address ?? this.address,
      placeId: placeId ?? this.placeId,
      name: name ?? this.name,
      heading: heading ?? this.heading,
      speed: speed ?? this.speed,
      accuracy: accuracy ?? this.accuracy,
    );
  }

  @override
  List<Object?> get props => [
    latitude,
    longitude,
    name,
    address,
    placeId,
    heading,
    speed,
    accuracy,
  ];
}
