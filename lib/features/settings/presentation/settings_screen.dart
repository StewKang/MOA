import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/notifications/providers/notification_providers.dart';
import '../../../core/theme/theme_provider.dart';

/// 설정 화면 (Settings Feature - 다크 모드 토글 및 앱 설정 제공)
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 시스템 설정에서 알림 권한을 바꾸고 돌아왔을 때 상태를 다시 반영한다.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(notificationSettingsProvider.notifier).refresh();
    }
  }

  Future<void> _onTogglePush(bool value) async {
    final notifier = ref.read(notificationSettingsProvider.notifier);
    final result = await notifier.setPushEnabled(value);
    if (!mounted) return;
    if (result == PushToggleResult.needsSystemSettings) {
      final open = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('기기 알림 권한이 필요해요'),
          content: const Text(
            '시스템 설정에서 MOA의 알림을 허용해야 동행자가 일정을 저장했을 때 '
            'push 알림을 받을 수 있습니다.\n\n(앱 내 알림 목록은 권한과 상관없이 항상 표시됩니다.)',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('나중에'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('설정 열기'),
            ),
          ],
        ),
      );
      if (open == true) await notifier.openSystemSettings();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final currentThemeMode = ref.watch(themeModeProvider);
    final isDarkMode = currentThemeMode == ThemeMode.dark;
    final push = ref.watch(notificationSettingsProvider);

    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            '앱 설정',
            style: theme.textTheme.titleMedium?.copyWith(
              color: colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_outlined),
                  title: const Text('실시간 일정 알림'),
                  subtitle: const Text(
                    '동행자가 공유 일정을 저장하면 push 알림을 받습니다.\n'
                    '끄더라도 앱 우측 상단 알림 목록에는 계속 표시됩니다.',
                  ),
                  isThreeLine: true,
                  value: push.pushEnabled,
                  onChanged: push.loaded ? _onTogglePush : null,
                ),
                if (push.blockedByPermission)
                  ListTile(
                    dense: true,
                    leading: Icon(Icons.info_outline_rounded,
                        color: colorScheme.error),
                    title: Text(
                      '기기 알림 권한이 꺼져 있어 push 알림이 오지 않습니다.',
                      style: TextStyle(color: colorScheme.error),
                    ),
                    trailing: TextButton(
                      onPressed: () => ref
                          .read(notificationSettingsProvider.notifier)
                          .openSystemSettings(),
                      child: const Text('설정에서 허용'),
                    ),
                  ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.dark_mode_outlined),
                  title: const Text('다크 모드'),
                  subtitle: const Text('어두운 화면 테마를 적용합니다.'),
                  value: isDarkMode,
                  onChanged: (val) {
                    final newMode = val ? ThemeMode.dark : ThemeMode.light;
                    ref.read(themeModeProvider.notifier).setThemeMode(newMode);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(
            '정보 및 지원',
            style: theme.textTheme.titleMedium?.copyWith(
              color: colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                const ListTile(
                  leading: Icon(Icons.info_outline_rounded),
                  title: Text('앱 버전 정보'),
                  trailing: Text('v1.0.0'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: const Text('서비스 이용약관'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {},
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.privacy_tip_outlined),
                  title: const Text('개인정보 처리방침'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {},
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
