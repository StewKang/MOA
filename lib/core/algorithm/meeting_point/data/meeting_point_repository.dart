
import 'dart:convert';

import '../../../database/app_database.dart';
import '../meeting_point_model.dart';

/// SQLite 저장소. travelId가 없으면 독립 집결지 기록으로 저장한다.
class MeetingPointRepository {
  final AppDatabase _appDatabase;

  MeetingPointRepository({AppDatabase? appDatabase})
      : _appDatabase = appDatabase ?? AppDatabase.instance;

  Future<String> save({
    required List<DeparturePoint> departures,
    required List<RecommendedMeetingPoint> recommendations,
    required int selectedIndex,
    String? travelId,
  }) async {
    if (departures.isEmpty || recommendations.isEmpty) {
      throw ArgumentError('저장할 참여자 또는 추천 결과가 없습니다.');
    }

    final db = await _appDatabase.database;
    if (db == null) {
      throw UnsupportedError('현재 플랫폼에서는 SQLite 저장을 지원하지 않습니다.');
    }

    final id = DateTime.now().microsecondsSinceEpoch.toString();

    await db.insert('meeting_point_results', {
      'result_id': id,
      'travel_id': travelId,
      'created_at': DateTime.now().toIso8601String(),
      'selected_index':
          selectedIndex.clamp(0, recommendations.length - 1).toInt(),
      'departures_json':
          jsonEncode(departures.map((e) => e.toJson()).toList()),
      'recommendations_json':
          jsonEncode(recommendations.map((e) => e.toJson()).toList()),
    });

    return id;
  }

  Future<List<Map<String, Object?>>> list({String? travelId}) async {
    final db = await _appDatabase.database;
    if (db == null) return const [];

    return db.query(
      'meeting_point_results',
      where: travelId == null ? 'travel_id IS NULL' : 'travel_id = ?',
      whereArgs: travelId == null ? null : [travelId],
      orderBy: 'created_at DESC',
    );
  }

  Future<MeetingPointSavedResult?> getById(String id) async {
    final db = await _appDatabase.database;
    if (db == null) return null;

    final rows = await db.query(
      'meeting_point_results',
      where: 'result_id = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (rows.isEmpty) return null;

    final row = rows.first;

    final departures =
        (jsonDecode(row['departures_json']! as String) as List)
            .map((e) => DeparturePoint.fromJson(
                  Map<String, dynamic>.from(e as Map),
                ))
            .toList();

    final recommendations =
        (jsonDecode(row['recommendations_json']! as String) as List)
            .map((e) => RecommendedMeetingPoint.fromJson(
                  Map<String, dynamic>.from(e as Map),
                ))
            .toList();

    return MeetingPointSavedResult(
      id: id,
      travelId: row['travel_id'] as String?,
      createdAt: DateTime.parse(row['created_at']! as String),
      selectedIndex: (row['selected_index'] as int?) ?? 0,
      departures: departures,
      recommendations: recommendations,
    );
  }

  Future<void> delete(String id) async {
    final db = await _appDatabase.database;
    if (db == null) return;

    await db.delete(
      'meeting_point_results',
      where: 'result_id = ?',
      whereArgs: [id],
    );
  }
}

class MeetingPointSavedResult {
  final String id;
  final String? travelId;
  final DateTime createdAt;
  final int selectedIndex;
  final List<DeparturePoint> departures;
  final List<RecommendedMeetingPoint> recommendations;

  const MeetingPointSavedResult({
    required this.id,
    required this.travelId,
    required this.createdAt,
    required this.selectedIndex,
    required this.departures,
    required this.recommendations,
  });
}
