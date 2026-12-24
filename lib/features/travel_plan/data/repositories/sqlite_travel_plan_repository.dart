import 'package:sqflite/sqflite.dart';
import 'package:moa/core/database/app_database.dart';
import 'package:moa/features/travel_plan/data/models/schedule_item_model.dart';
import 'package:moa/features/travel_plan/data/models/travel_member_model.dart';
import 'package:moa/features/travel_plan/data/models/travel_plan_model.dart';
import 'package:moa/features/travel_plan/data/models/travel_sync_events.dart';
import 'package:moa/features/travel_plan/data/repositories/travel_plan_repository.dart';

/// SQLite 기반 영구 로컬 저장소 Repository 구현체
class SqliteTravelPlanRepository implements TravelPlanRepository {
  final AppDatabase _appDatabase;
  final LocalTravelPlanRepository _fallbackRepository = LocalTravelPlanRepository();

  SqliteTravelPlanRepository(this._appDatabase);

  @override
  Future<List<TravelPlanModel>> getAllTravelPlans() async {
    final db = await _appDatabase.database;
    if (db == null) {
      return _fallbackRepository.getAllTravelPlans();
    }

    final maps = await db.query(
      'travel_plans',
      orderBy: 'start_date DESC',
    );
    return maps.map((m) => TravelPlanModel.fromSqliteMap(m)).toList();
  }

  @override
  Future<List<TravelPlanModel>> getPastTravelPlans() async {
    final db = await _appDatabase.database;
    if (db == null) {
      return _fallbackRepository.getPastTravelPlans();
    }

    final maps = await db.query(
      'travel_plans',
      where: 'is_completed = 1 OR is_favorite = 1',
      orderBy: 'start_date DESC',
    );
    return maps.map((m) => TravelPlanModel.fromSqliteMap(m)).toList();
  }

  @override
  Future<TravelPlanModel?> getTravelPlanById(String travelId) async {
    final db = await _appDatabase.database;
    if (db == null) {
      return _fallbackRepository.getTravelPlanById(travelId);
    }

    final maps = await db.query(
      'travel_plans',
      where: 'travel_id = ?',
      whereArgs: [travelId],
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return TravelPlanModel.fromSqliteMap(maps.first);
  }

  @override
  Future<void> saveTravelPlan(TravelPlanModel plan) async {
    final db = await _appDatabase.database;
    if (db == null) {
      await _fallbackRepository.saveTravelPlan(plan);
      return;
    }

    await db.insert(
      'travel_plans',
      plan.toSqliteMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<ScheduleItemModel>> getScheduleItems(String travelId) async {
    final db = await _appDatabase.database;
    if (db == null) {
      return _fallbackRepository.getScheduleItems(travelId);
    }

    final maps = await db.query(
      'schedule_items',
      where: 'travel_id = ?',
      whereArgs: [travelId],
      orderBy: 'date ASC, start_slot_index ASC',
    );
    return maps.map((m) => ScheduleItemModel.fromSqliteMap(m)).toList();
  }

  @override
  Future<void> saveScheduleItems(
      String travelId, List<ScheduleItemModel> items) async {
    final db = await _appDatabase.database;
    if (db == null) {
      await _fallbackRepository.saveScheduleItems(travelId, items);
      return;
    }

    // DB 트랜잭션: 기존 항목 삭제 후 신규 항목 일괄 원자적 저장
    await db.transaction((txn) async {
      await txn.delete(
        'schedule_items',
        where: 'travel_id = ?',
        whereArgs: [travelId],
      );

      for (final item in items) {
        await txn.insert(
          'schedule_items',
          item.toSqliteMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  // ─────────────────────── 항목 단위 쓰기 / 원격 병합 ───────────────────────

  @override
  Future<void> upsertScheduleItem(
      String travelId, ScheduleItemModel item) async {
    final db = await _appDatabase.database;
    if (db == null) {
      await _fallbackRepository.upsertScheduleItem(travelId, item);
      return;
    }
    await db.insert('schedule_items', item.toSqliteMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<void> deleteScheduleItem(String travelId, String itemId) async {
    final db = await _appDatabase.database;
    if (db == null) {
      await _fallbackRepository.deleteScheduleItem(travelId, itemId);
      return;
    }
    await db.delete('schedule_items',
        where: 'id = ? AND travel_id = ?', whereArgs: [itemId, travelId]);
  }

  /// 원격 스냅샷 변경분을 diff 방식으로 병합(업서트/삭제)한다.
  /// [retainOnlyIds]가 주어지면 그 목록에 없는 로컬 항목도 삭제한다(오프라인 중 삭제 반영).
  Future<void> mergeRemoteSchedule(
    String travelId, {
    required List<ScheduleItemModel> upserts,
    required List<String> deleteIds,
    Set<String>? retainOnlyIds,
  }) async {
    final db = await _appDatabase.database;
    if (db == null) {
      final current = await _fallbackRepository.getScheduleItems(travelId);
      final map = {for (final i in current) i.id: i};
      for (final id in deleteIds) {
        map.remove(id);
      }
      for (final i in upserts) {
        map[i.id] = i;
      }
      if (retainOnlyIds != null) {
        map.removeWhere((id, _) => !retainOnlyIds.contains(id));
      }
      await _fallbackRepository.saveScheduleItems(travelId, map.values.toList());
      return;
    }

    await db.transaction((txn) async {
      for (final id in deleteIds) {
        await txn.delete('schedule_items',
            where: 'id = ? AND travel_id = ?', whereArgs: [id, travelId]);
      }
      for (final item in upserts) {
        await txn.insert('schedule_items', item.toSqliteMap(),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      if (retainOnlyIds != null) {
        final rows = await txn.query('schedule_items',
            columns: ['id'], where: 'travel_id = ?', whereArgs: [travelId]);
        for (final row in rows) {
          final id = row['id'] as String;
          if (!retainOnlyIds.contains(id)) {
            await txn.delete('schedule_items', where: 'id = ?', whereArgs: [id]);
          }
        }
      }
    });
  }

  @override
  Stream<PlanSyncUpdate> watchTravelPlan(String travelId) => const Stream.empty();

  @override
  Stream<ScheduleSyncUpdate> watchScheduleItems(String travelId) =>
      const Stream.empty();

  // ─────────────────────── travel_members ───────────────────────

  /// SQLite 미지원(Web) 환경용 인메모리 멤버 캐시
  final Map<String, List<TravelMemberModel>> _memoryMembers = {};

  /// 여행 멤버 전체 교체 저장. travel_plans 행이 먼저 존재해야 한다(FK).
  /// 프로필 정보가 있으면 users 테이블도 함께 upsert한다.
  Future<void> replaceMembers(
      String travelId, List<TravelMemberModel> members) async {
    final db = await _appDatabase.database;
    if (db == null) {
      _memoryMembers[travelId] = List.of(members);
      return;
    }

    await db.transaction((txn) async {
      await txn.delete('travel_members',
          where: 'plan_id = ?', whereArgs: [travelId]);
      for (final m in members) {
        await txn.insert('travel_members', m.toSqliteMap(),
            conflictAlgorithm: ConflictAlgorithm.replace);
        if (m.nickname != null) {
          // 기존 created_at을 보존하기 위해 없을 때만 삽입
          await txn.insert(
            'users',
            {
              'user_id': m.userId,
              'email': m.email ?? '',
              'nickname': m.nickname,
              'profile_image_url': m.profileImageUrl,
              'created_at': DateTime.now().toIso8601String(),
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
      }
    });
  }

  Future<List<TravelMemberModel>> getMembers(String travelId) async {
    final db = await _appDatabase.database;
    if (db == null) return List.of(_memoryMembers[travelId] ?? const []);

    final rows = await db.rawQuery('''
      SELECT m.plan_id, m.user_id, m.role, m.joined_at,
             u.nickname, u.email, u.profile_image_url
      FROM travel_members m
      LEFT JOIN users u ON u.user_id = m.user_id
      WHERE m.plan_id = ?
      ORDER BY CASE m.role WHEN 'OWNER' THEN 0 ELSE 1 END, m.joined_at ASC
    ''', [travelId]);
    return rows.map(TravelMemberModel.fromSqliteMap).toList();
  }

  @override
  Future<void> deleteTravelPlan(String travelId) async {
    _memoryMembers.remove(travelId);
    final db = await _appDatabase.database;
    if (db == null) {
      await _fallbackRepository.deleteTravelPlan(travelId);
      return;
    }

    // DB 트랜잭션: 하위 일정 및 여행 메타데이터 원자적 삭제
    await db.transaction((txn) async {
      await txn.delete(
        'schedule_items',
        where: 'travel_id = ?',
        whereArgs: [travelId],
      );
      await txn.delete(
        'travel_plans',
        where: 'travel_id = ?',
        whereArgs: [travelId],
      );
    });
  }
}
