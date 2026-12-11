import 'package:flutter/foundation.dart';

/// 장소 검색 결과 및 지도 마커 후보 모델
@immutable
class PlaceCandidate {
  final String id;
  final String placeName;
  final String categoryName;
  final String addressName;
  final String roadAddressName;
  final double latitude; // Y 좌표
  final double longitude; // X 좌표
  final String placeUrl;
  final String phone;

  const PlaceCandidate({
    required this.id,
    required this.placeName,
    this.categoryName = '',
    this.addressName = '',
    this.roadAddressName = '',
    required this.latitude,
    required this.longitude,
    this.placeUrl = '',
    this.phone = '',
  });

  /// 대표 주소 (도로명 우선, 없으면 지번)
  String get displayAddress {
    if (roadAddressName.isNotEmpty) return roadAddressName;
    if (addressName.isNotEmpty) return addressName;
    return '주소 정보 없음';
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'placeName': placeName,
      'categoryName': categoryName,
      'addressName': addressName,
      'roadAddressName': roadAddressName,
      'latitude': latitude,
      'longitude': longitude,
      'placeUrl': placeUrl,
      'phone': phone,
    };
  }

  factory PlaceCandidate.fromJson(Map<String, dynamic> json) {
    return PlaceCandidate(
      id: json['id'] as String? ?? json['id']?.toString() ?? '',
      placeName: json['place_name'] as String? ?? json['placeName'] as String? ?? '알 수 없는 장소',
      categoryName: json['category_name'] as String? ?? json['categoryName'] as String? ?? '',
      addressName: json['address_name'] as String? ?? json['addressName'] as String? ?? '',
      roadAddressName: json['road_address_name'] as String? ?? json['roadAddressName'] as String? ?? '',
      latitude: double.tryParse(json['y']?.toString() ?? json['latitude']?.toString() ?? '0') ?? 0.0,
      longitude: double.tryParse(json['x']?.toString() ?? json['longitude']?.toString() ?? '0') ?? 0.0,
      placeUrl: json['place_url'] as String? ?? json['placeUrl'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
    );
  }
}
