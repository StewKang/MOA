import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:sqflite/sqflite.dart';
import '../../database/app_database.dart';
import '../models/user_model.dart';

/// Firebase Auth 및 SQLite/Firestore 사용자 계정 동기화 서비스
class AuthService {
  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final AppDatabase _appDatabase;

  AuthService({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    AppDatabase? appDatabase,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance,
        _appDatabase = appDatabase ?? AppDatabase.instance;

  /// 인증 상태 변경 스트림
  Stream<User?> get authStateChanges => _auth.authStateChanges();

  /// 현재 로그인된 Firebase 사용자
  User? get currentUser => _auth.currentUser;

  /// 소셜(Google 등) 계정으로 로그인했는지 여부 (익명/게스트 제외)
  bool get isAccountSignedIn {
    final user = _auth.currentUser;
    return user != null && !user.isAnonymous;
  }

  /// 현재 소셜 계정 사용자 프로필. 미로그인 또는 익명 계정이면 null.
  Future<UserModel?> getCurrentAccountUser() async {
    final user = _auth.currentUser;
    if (user == null || user.isAnonymous) return null;
    final profile = await getUserProfile(user.uid);
    if (profile != null) return profile;
    await _syncUserProfile(user);
    return await getUserProfile(user.uid) ??
        UserModel(
          userId: user.uid,
          email: user.email ?? '',
          nickname: user.displayName ?? '여행가',
          profileImageUrl: user.photoURL,
          createdAt: DateTime.now(),
        );
  }

  /// Google 소셜 로그인 / Firebase 인증 수행 및 사용자 정보 DB 자동 동기화
  Future<UserCredential?> signInWithGoogle() async {
    try {
      final googleProvider = GoogleAuthProvider();
      googleProvider.addScope('email');
      googleProvider.addScope('profile');

      final userCredential = await _auth.signInWithProvider(googleProvider);
      final user = userCredential.user;

      if (user != null) {
        await _syncUserProfile(user);
      }
      return userCredential;
    } catch (e) {
      // 팝업/프로바이더 미지원 시 익명 계정 또는 이메일 예비 인증 지원
      try {
        final anonCredential = await _auth.signInAnonymously();
        final user = anonCredential.user;
        if (user != null) {
          await _syncUserProfile(user);
        }
        return anonCredential;
      } catch (_) {
        rethrow;
      }
    }
  }

  /// 익명/게스트 계정 전환
  Future<UserCredential?> signInAnonymously() async {
    final credential = await _auth.signInAnonymously();
    if (credential.user != null) {
      await _syncUserProfile(credential.user!);
    }
    return credential;
  }

  /// 로그아웃
  Future<void> signOut() async {
    await _auth.signOut();
  }

  /// 사용자 프로필 SQLite + Firestore 동기화 (Upsert)
  Future<void> _syncUserProfile(User user) async {
    final now = DateTime.now();
    final userModel = UserModel(
      userId: user.uid,
      email: user.email ?? '${user.uid.substring(0, 8)}@moa.app',
      nickname: user.displayName ?? (user.isAnonymous ? '게스트 여행가' : '여행가'),
      profileImageUrl: user.photoURL,
      createdAt: now,
    );

    // 1. SQLite 로컬 users 테이블 저장
    final db = await _appDatabase.database;
    if (db != null) {
      await db.insert(
        'users',
        userModel.toSqliteMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    // 2. Firestore users/{userId} 컬렉션 저장
    try {
      await _firestore
          .collection('users')
          .doc(user.uid)
          .set(userModel.toJson(), SetOptions(merge: true));
    } catch (_) {}
  }

  /// 사용자 프로필 로컬/원격 조회
  Future<UserModel?> getUserProfile(String userId) async {
    // 1. SQLite 조회
    final db = await _appDatabase.database;
    if (db != null) {
      final maps = await db.query(
        'users',
        where: 'user_id = ?',
        whereArgs: [userId],
        limit: 1,
      );
      if (maps.isNotEmpty) {
        return UserModel.fromSqliteMap(maps.first);
      }
    }

    // 2. Firestore 조회 및 로컬 캐싱
    try {
      final doc = await _firestore.collection('users').doc(userId).get();
      if (doc.exists && doc.data() != null) {
        final model = UserModel.fromJson(doc.data()!);
        if (db != null) {
          await db.insert(
            'users',
            model.toSqliteMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        return model;
      }
    } catch (_) {}

    return null;
  }
}
