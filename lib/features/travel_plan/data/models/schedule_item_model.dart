import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// 이동 수단 5종 보장 정규화 함수
String normalizeTransportMode(String rawMode) {
  final mode = rawMode.trim();
  if (mode == '지하철' || mode.contains('지하철') || mode == '기차' || mode.contains('KTX') || mode.contains('SRT')) {
    return '지하철';
  }
  if (mode == '버스' || mode.contains('버스')) {
    return '버스';
  }
  if (mode == '자동차' || mode.contains('자가용') || mode.contains('렌터카') || mode.contains('택시') || mode.contains('차량')) {
    return '자동차';
  }
  if (mode == '도보' || mode.contains('보행') || mode.contains('걷기') || mode.contains('걸어서')) {
    return '도보';
  }
  return '기타';
}

/// 개별 일정 블록 모델
@immutable
class ScheduleItemModel {
  final String id;
  final String travelId;
  final DateTime date;
  final int startSlotIndex; // 00:00 = 0, 00:30 = 1, ..., 23:30 = 47
  final int durationSlots; // 1슬롯 = 30분
  final String category; // 'activity', 'transport', 'meal', 'custom'
  final String title;
  final String location;
  final double? latitude;
  final double? longitude;
  final String memo;

  // 이동 카테고리 전용 상세 정보
  final String origin; // 출발지
  final String destination; // 목적지
  final String transportMode; // 이동 수단 5종 ('지하철', '버스', '자동차', '도보', '기타')

  // 1분 단위 정확한 예상 이동시간 및 거리 정보
  final int? estimatedDurationMinutes;
  final int? estimatedDistanceMeters;

  const ScheduleItemModel({
    required this.id,
    required this.travelId,
    required this.date,
    required this.startSlotIndex,
    required this.durationSlots,
    required this.category,
    required this.title,
    this.location = '',
    this.latitude,
    this.longitude,
    this.memo = '',
    this.origin = '',
    this.destination = '',
    this.transportMode = '',
    this.estimatedDurationMinutes,
    this.estimatedDistanceMeters,
  });

  /// 종료 슬롯 인덱스 (non-inclusive)
  int get endSlotIndex => startSlotIndex + durationSlots;

  /// 시작 시간 포맷 (예: "09:00")
  String get startTimeFormatted {
    final hour = startSlotIndex ~/ 2;
    final minute = (startSlotIndex % 2) * 30;
    return '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
  }

  /// 종료 시간 포맷 (예: "10:30")
  String get endTimeFormatted {
    final hour = endSlotIndex ~/ 2;
    final minute = (endSlotIndex % 2) * 30;
    return '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
  }

  /// 30분 그리드 기반 소요 시간 포맷 (예: "1시간 30분")
  String get durationFormatted {
    final totalMinutes = durationSlots * 30;
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;

    if (hours > 0 && minutes > 0) {
      return '$hours시간 $minutes분';
    } else if (hours > 0) {
      return '$hours시간';
    } else {
      return '$minutes분';
    }
  }

  /// 1분 단위 정확한 소요시간 표시 텍스트 (예: "예상 37분" 또는 "예상 1시간 14분")
  String get formattedEstimatedDuration {
    if (estimatedDurationMinutes == null || estimatedDurationMinutes! <= 0) {
      return durationFormatted;
    }
    final mins = estimatedDurationMinutes!;
    final hours = mins ~/ 60;
    final remMins = mins % 60;
    if (hours > 0 && remMins > 0) {
      return '예상 $hours시간 $remMins분';
    } else if (hours > 0) {
      return '예상 $hours시간';
    } else {
      return '예상 $mins분';
    }
  }

  /// 카테고리 표시 한글 라벨
  String get categoryLabel {
    switch (category) {
      case 'activity':
        return '일정';
      case 'transport':
        return '이동';
      case 'meal':
        return '식사';
      case 'custom':
      default:
        return '직접추가';
    }
  }

  /// 장소/위치 또는 출발지->목적지 대표 표시 텍스트
  String get displayLocation {
    if (category == 'transport') {
      final List<String> parts = [];
      if (origin.isNotEmpty && destination.isNotEmpty) {
        parts.add('$origin ➔ $destination');
      } else if (origin.isNotEmpty) {
        parts.add('출발: $origin');
      } else if (destination.isNotEmpty) {
        parts.add('도착: $destination');
      }

      final normalizedMode = normalizeTransportMode(transportMode);
      if (normalizedMode.isNotEmpty) {
        parts.add('($normalizedMode)');
      }

      if (parts.isNotEmpty) {
        return parts.join(' ');
      }
    }
    return location;
  }

  ScheduleItemModel copyWith({
    String? id,
    String? travelId,
    DateTime? date,
    int? startSlotIndex,
    int? durationSlots,
    String? category,
    String? title,
    String? location,
    double? latitude,
    double? longitude,
    String? memo,
    String? origin,
    String? destination,
    String? transportMode,
    int? estimatedDurationMinutes,
    int? estimatedDistanceMeters,
  }) {
    return ScheduleItemModel(
      id: id ?? this.id,
      travelId: travelId ?? this.travelId,
      date: date ?? this.date,
      startSlotIndex: startSlotIndex ?? this.startSlotIndex,
      durationSlots: durationSlots ?? this.durationSlots,
      category: category ?? this.category,
      title: title ?? this.title,
      location: location ?? this.location,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      memo: memo ?? this.memo,
      origin: origin ?? this.origin,
      destination: destination ?? this.destination,
      transportMode: transportMode != null ? normalizeTransportMode(transportMode) : this.transportMode,
      estimatedDurationMinutes: estimatedDurationMinutes ?? this.estimatedDurationMinutes,
      estimatedDistanceMeters: estimatedDistanceMeters ?? this.estimatedDistanceMeters,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'travelId': travelId,
      'date': date.toIso8601String(),
      'startSlotIndex': startSlotIndex,
      'durationSlots': durationSlots,
      'category': category,
      'title': title,
      'location': location,
      'latitude': latitude,
      'longitude': longitude,
      'memo': memo,
      'origin': origin,
      'destination': destination,
      'transportMode': normalizeTransportMode(transportMode),
      'estimatedDurationMinutes': estimatedDurationMinutes,
      'estimatedDistanceMeters': estimatedDistanceMeters,
    };
  }

  factory ScheduleItemModel.fromJson(Map<String, dynamic> json) {
    DateTime parseDate(dynamic value) {
      if (value is String) return DateTime.parse(value);
      if (value is Timestamp) return value.toDate();
      return DateTime.now();
    }

    final rawMode = json['transportMode'] as String? ?? '';

    return ScheduleItemModel(
      id: json['id'] as String,
      travelId: json['travelId'] as String,
      date: parseDate(json['date']),
      startSlotIndex: json['startSlotIndex'] as int,
      durationSlots: json['durationSlots'] as int,
      category: json['category'] as String,
      title: json['title'] as String,
      location: json['location'] as String? ?? '',
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      memo: json['memo'] as String? ?? '',
      origin: json['origin'] as String? ?? '',
      destination: json['destination'] as String? ?? '',
      transportMode: normalizeTransportMode(rawMode),
      estimatedDurationMinutes: json['estimatedDurationMinutes'] as int?,
      estimatedDistanceMeters: json['estimatedDistanceMeters'] as int?,
    );
  }

  /// SQLite DB 전용 Map 직렬화
  Map<String, dynamic> toSqliteMap() {
    return {
      'id': id,
      'travel_id': travelId,
      'date': date.toIso8601String(),
      'start_slot_index': startSlotIndex,
      'duration_slots': durationSlots,
      'category': category,
      'title': title,
      'location': location,
      'latitude': latitude,
      'longitude': longitude,
      'memo': memo,
      'origin': origin,
      'destination': destination,
      'transport_mode': normalizeTransportMode(transportMode),
      'estimated_duration_minutes': estimatedDurationMinutes,
      'estimated_distance_meters': estimatedDistanceMeters,
    };
  }

  /// SQLite DB 전용 Map 역직렬화
  factory ScheduleItemModel.fromSqliteMap(Map<String, dynamic> map) {
    final rawMode = map['transport_mode'] as String? ?? '';

    return ScheduleItemModel(
      id: map['id'] as String,
      travelId: map['travel_id'] as String,
      date: DateTime.parse(map['date'] as String),
      startSlotIndex: map['start_slot_index'] as int,
      durationSlots: map['duration_slots'] as int,
      category: map['category'] as String,
      title: map['title'] as String,
      location: map['location'] as String? ?? '',
      latitude: (map['latitude'] as num?)?.toDouble(),
      longitude: (map['longitude'] as num?)?.toDouble(),
      memo: map['memo'] as String? ?? '',
      origin: map['origin'] as String? ?? '',
      destination: map['destination'] as String? ?? '',
      transportMode: normalizeTransportMode(rawMode),
      estimatedDurationMinutes: map['estimated_duration_minutes'] as int?,
      estimatedDistanceMeters: map['estimated_distance_meters'] as int?,
    );
  }
}
