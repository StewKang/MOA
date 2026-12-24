import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/notification_inbox_service.dart';
import '../services/push_notification_service.dart';

/// 앱 전역 SnackBar(포그라운드 push 배너)용 키. MaterialApp.router 의 scaffoldMessengerKey 로 연결한다.
final GlobalKey<ScaffoldMessengerState> appScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>(debugLabel: 'appMessenger');

final pushNotificationServiceProvider = Provider<PushNotificationService>(
  (ref) => PushNotificationService(),
);

final notificationInboxServiceProvider = Provider<NotificationInboxService>(
  (ref) => NotificationInboxService(),
);
