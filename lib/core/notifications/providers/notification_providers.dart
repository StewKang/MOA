import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/providers/auth_provider.dart';
import '../../routing/app_router.dart';
import '../models/app_notification.dart';
import '../services/push_notification_service.dart';
import 'notification_service_providers.dart';

// ───────────────────────── 푸시 설정 / 권한 ─────────────────────────

class NotificationSettingsState {
  final bool loaded;

  /// 앱 내 "실시간 일정 알림" 스위치 (push 만 제어, 인앱 알림은 항상 유지)
  final bool pushEnabled;

  /// 기기(OS) 알림 권한
  final PushPermission permission;

  const NotificationSettingsState({
    this.loaded = false,
    this.pushEnabled = true,
    this.permission = PushPermission.notDetermined,
  });

  /// 스위치는 켜졌지만 OS 권한이 거부되어 실제로는 push 가 오지 않는 상태
  bool get blockedByPermission =>
      pushEnabled && permission == PushPermission.denied;

  NotificationSettingsState copyWith({
    bool? loaded,
    bool? pushEnabled,
    PushPermission? permission,
  }) =>
      NotificationSettingsState(
        loaded: loaded ?? this.loaded,
        pushEnabled: pushEnabled ?? this.pushEnabled,
        permission: permission ?? this.permission,
      );
}

enum PushToggleResult {
  /// 정상 반영
  ok,

  /// OS 권한이 거부되어 있어 시스템 설정에서 직접 허용해야 함
  needsSystemSettings,
}

class NotificationSettingsNotifier
    extends StateNotifier<NotificationSettingsState> {
  final PushNotificationService _service;

  NotificationSettingsNotifier(this._service)
      : super(const NotificationSettingsState()) {
    refresh();
  }

  /// 저장된 설정 + 현재 OS 권한 상태를 다시 읽고, 로그인 계정의 기기 등록도 맞춘다.
  /// (시스템 설정에서 권한을 바꾸고 돌아왔을 때도 호출)
  Future<void> refresh() async {
    final enabled = await _service.isEnabled();
    final permission = await _service.permission();
    if (!mounted) return;
    state = state.copyWith(
      loaded: true,
      pushEnabled: enabled,
      permission: permission,
    );
    await _service.syncDeviceRegistration();
  }

  /// 스위치 변경. 켤 때 OS 권한이 필요하면 요청하고, 영구 거부 상태면 [needsSystemSettings] 반환.
  Future<PushToggleResult> setPushEnabled(bool value) async {
    var result = PushToggleResult.ok;
    if (value) {
      var permission = await _service.permission();
      if (permission == PushPermission.notDetermined) {
        await _service.requestPermission();
        permission = await _service.permission();
      }
      if (permission == PushPermission.denied) {
        result = PushToggleResult.needsSystemSettings;
      }
    }
    await _service.setEnabled(value);
    final permission = await _service.permission();
    if (mounted) {
      state = state.copyWith(
        loaded: true,
        pushEnabled: value,
        permission: permission,
      );
    }
    return result;
  }

  Future<void> openSystemSettings() => _service.openSystemSettings();
}

final notificationSettingsProvider = StateNotifierProvider<
    NotificationSettingsNotifier, NotificationSettingsState>((ref) {
  return NotificationSettingsNotifier(
      ref.watch(pushNotificationServiceProvider));
});

// ───────────────────────── 인앱 알림 목록 ─────────────────────────

String? _accountUid(AsyncValue<User?> auth) {
  final user = auth.asData?.value;
  if (user == null || user.isAnonymous) return null;
  return user.uid;
}

/// 내가 속한 공유 여행의 일정 저장 알림 (최신순). push 설정과 무관하게 항상 수신된다.
final notificationsProvider = StreamProvider<List<AppNotification>>((ref) {
  final uid = _accountUid(ref.watch(authStateProvider));
  if (uid == null) return Stream.value(const <AppNotification>[]);
  return ref.watch(notificationInboxServiceProvider).watch(uid);
});

/// 마지막으로 "모두 읽음" 처리한 시각 (기기 로컬 저장). 로딩 전에는 null.
class LastReadNotifier extends StateNotifier<DateTime?> {
  final Future<DateTime> Function()? _load;
  final Future<void> Function()? _mark;

  LastReadNotifier({
    Future<DateTime> Function()? load,
    Future<void> Function()? mark,
  })  : _load = load,
        _mark = mark,
        super(null) {
    _init();
  }

  Future<void> _init() async {
    final loaded = await _load?.call();
    if (mounted) state = loaded;
  }

  Future<void> markAllRead() async {
    if (_mark == null) return;
    state = DateTime.now();
    await _mark();
  }
}

final lastReadProvider =
    StateNotifierProvider<LastReadNotifier, DateTime?>((ref) {
  final uid = _accountUid(ref.watch(authStateProvider));
  if (uid == null) return LastReadNotifier();
  final inbox = ref.watch(notificationInboxServiceProvider);
  return LastReadNotifier(
    load: () => inbox.lastReadAt(uid),
    mark: () => inbox.markAllRead(uid),
  );
});

/// 앱바 알림 아이콘의 읽지 않은 알림 수
final unreadNotificationCountProvider = Provider<int>((ref) {
  final lastRead = ref.watch(lastReadProvider);
  final list = ref.watch(notificationsProvider).asData?.value;
  if (lastRead == null || list == null) return 0;
  return list.where((n) => n.createdAt.isAfter(lastRead)).length;
});

// ───────────────────────── push 수신 / 기기 등록 부트스트랩 ─────────────────────────

/// MoaApp 에서 한 번 watch 한다.
/// - 로그인(구글 계정) 시 이 기기의 FCM 토큰 등록 / 토큰 갱신 반영
/// - 앱이 포그라운드일 때 도착한 push → 상단 SnackBar 배너
/// - 알림을 눌러 앱을 열었을 때(백그라운드/종료 상태) 해당 여행 일정으로 이동
final pushBootstrapProvider = Provider<void>((ref) {
  final push = ref.watch(pushNotificationServiceProvider);
  final router = ref.read(routerProvider);
  final subs = <StreamSubscription<dynamic>>[];

  void openTravel(RemoteMessage message) {
    final travelId = message.data['travelId'] as String?;
    if (travelId == null || travelId.isEmpty) {
      router.push('/notifications');
      return;
    }
    // 콜드 스타트 시 라우터/네비게이터가 준비된 뒤 이동
    WidgetsBinding.instance.addPostFrameCallback((_) {
      router.push('/travel-plan/edit?travelId=$travelId');
    });
  }

  ref.listen<AsyncValue<User?>>(authStateProvider, (_, next) {
    if (_accountUid(next) != null) push.syncDeviceRegistration();
  }, fireImmediately: true);

  try {
    subs.add(push.onTokenRefresh.listen((_) => push.syncDeviceRegistration()));

    subs.add(push.onForegroundMessage.listen((message) {
      final notification = message.notification;
      final messenger = appScaffoldMessengerKey.currentState;
      if (notification == null || messenger == null) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 5),
            content: Text(
              [notification.title, notification.body]
                  .where((s) => s != null && s.isNotEmpty)
                  .join('\n'),
            ),
            action: SnackBarAction(
              label: '보기',
              onPressed: () => openTravel(message),
            ),
          ),
        );
    }));

    subs.add(push.onMessageOpenedApp.listen(openTravel));

    push.getInitialMessage().then((message) {
      if (message != null) openTravel(message);
    }).catchError((Object _) {});
  } catch (_) {
    // Firebase Messaging 을 지원하지 않는 환경(예: 일부 데스크톱/웹)에서는 push 없이 동작
  }

  ref.onDispose(() {
    for (final s in subs) {
      s.cancel();
    }
  });
});
