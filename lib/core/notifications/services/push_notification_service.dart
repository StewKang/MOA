import 'dart:async';
import 'dart:io' show Platform;

import 'package:app_settings/app_settings.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 기기 알림 권한 상태
enum PushPermission { granted, denied, notDetermined }

/// FCM push 구독 설정 / 권한 / 기기 토큰 등록을 담당한다.
///
/// 기기 토큰은 users/{uid}/devices/{token} 문서로 저장하며, `pushEnabled`가 false인 기기에는
/// Cloud Function이 push를 보내지 않는다. (인앱 알림은 이 값과 무관하게 항상 유지된다.)
class PushNotificationService {
  static const String _prefsKey = 'push_schedule_enabled';
  static const String _promptedKey = 'push_permission_prompted';

  final FirebaseMessaging _fcm;
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  PushNotificationService({
    FirebaseMessaging? messaging,
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  })  : _fcm = messaging ?? FirebaseMessaging.instance,
        _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  String? _registeredToken;

  // ───────── 설정 값 (기기별, 기본 켜짐) ─────────

  Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefsKey) ?? true;
  }

  Future<void> setEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefsKey, value);
    await syncDeviceRegistration();
  }

  // ───────── 권한 ─────────

  Future<PushPermission> permission() async {
    final settings = await _fcm.getNotificationSettings();
    switch (settings.authorizationStatus) {
      case AuthorizationStatus.authorized:
      case AuthorizationStatus.provisional:
        return PushPermission.granted;
      case AuthorizationStatus.denied:
        return PushPermission.denied;
      case AuthorizationStatus.notDetermined:
        return PushPermission.notDetermined;
    }
  }

  /// 시스템 권한 요청(Android 13+ POST_NOTIFICATIONS / iOS). 허용 여부를 반환한다.
  Future<bool> requestPermission() async {
    final settings = await _fcm.requestPermission();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_promptedKey, true);
    final granted =
        settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional;
    await syncDeviceRegistration();
    return granted;
  }

  /// 공유/참여처럼 알림이 의미 있는 시점에 권한을 한 번만 자연스럽게 요청한다.
  Future<void> promptPermissionOnce() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_promptedKey) == true) return;
    if (!await isEnabled()) return;
    if (await permission() == PushPermission.notDetermined) {
      await requestPermission();
    }
  }

  /// 시스템 설정의 앱 알림 화면 열기 (권한을 영구 거부한 경우)
  Future<void> openSystemSettings() {
    return AppSettings.openAppSettings(type: AppSettingsType.notification);
  }

  // ───────── 기기 토큰 등록 ─────────

  CollectionReference<Map<String, dynamic>>? _devices() {
    final user = _auth.currentUser;
    if (user == null || user.isAnonymous) return null;
    return _firestore.collection('users').doc(user.uid).collection('devices');
  }

  /// 로그인 계정에 이 기기 토큰을 등록/갱신한다.
  /// pushEnabled = (앱 내 설정 켜짐) && (시스템 권한 허용)
  Future<void> syncDeviceRegistration() async {
    final devices = _devices();
    if (devices == null) return;
    try {
      final token = await _fcm.getToken();
      if (token == null) return;
      final enabled =
          await isEnabled() && await permission() == PushPermission.granted;
      _registeredToken = token;
      await devices.doc(token).set({
        'token': token,
        'platform': kIsWeb ? 'web' : Platform.operatingSystem,
        'pushEnabled': enabled,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('FCM 기기 등록 실패: $e');
    }
  }

  /// 로그아웃 전에 호출: 이 기기로 이전 계정의 push가 계속 오지 않도록 토큰 문서 삭제
  Future<void> unregisterDevice() async {
    final devices = _devices();
    if (devices == null) return;
    try {
      final token = _registeredToken ?? await _fcm.getToken();
      if (token != null) await devices.doc(token).delete();
      _registeredToken = null;
    } catch (e) {
      debugPrint('FCM 기기 해제 실패: $e');
    }
  }

  Stream<String> get onTokenRefresh => _fcm.onTokenRefresh;

  Stream<RemoteMessage> get onForegroundMessage => FirebaseMessaging.onMessage;

  Stream<RemoteMessage> get onMessageOpenedApp =>
      FirebaseMessaging.onMessageOpenedApp;

  Future<RemoteMessage?> getInitialMessage() => _fcm.getInitialMessage();
}
