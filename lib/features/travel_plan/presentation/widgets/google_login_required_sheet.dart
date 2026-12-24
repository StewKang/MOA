import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/auth/providers/auth_provider.dart';

/// Google 계정 로그인 상태를 보장한다.
/// 이미 로그인(익명 제외)돼 있으면 즉시 true, 아니면 안내 시트를 띄워 로그인 후 결과를 반환한다.
Future<bool> ensureGoogleSignedIn(
  BuildContext context,
  WidgetRef ref, {
  required String reason,
}) async {
  if (ref.read(authServiceProvider).isAccountSignedIn) return true;

  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _GoogleLoginRequiredSheet(reason: reason),
  );
  return result == true && ref.read(authServiceProvider).isAccountSignedIn;
}

class _GoogleLoginRequiredSheet extends ConsumerWidget {
  final String reason;

  const _GoogleLoginRequiredSheet({required this.reason});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final auth = ref.watch(authNotifierProvider);

    return Padding(
      padding: EdgeInsets.fromLTRB(
          24, 0, 24, 24 + MediaQuery.of(context).viewPadding.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.lock_person_rounded, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Text('Google 로그인이 필요해요',
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.bold)),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '$reason\n공동 편집 멤버를 구분하려면 Google 계정으로 로그인해야 합니다.',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          if (auth.errorMessage != null) ...[
            const SizedBox(height: 8),
            Text(auth.errorMessage!,
                style: TextStyle(color: theme.colorScheme.error)),
          ],
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: auth.isLoading
                  ? null
                  : () async {
                      final navigator = Navigator.of(context);
                      final ok = await ref
                          .read(authNotifierProvider.notifier)
                          .signInWithGoogle();
                      // signInWithGoogle은 실패 시 익명 계정으로 폴백하므로 계정 로그인 여부를 재확인
                      final signedIn =
                          ref.read(authServiceProvider).isAccountSignedIn;
                      if (ok && signedIn) navigator.pop(true);
                    },
              icon: auth.isLoading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.login_rounded),
              label: const Text('Google 계정으로 로그인'),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('나중에'),
            ),
          ),
        ],
      ),
    );
  }
}
