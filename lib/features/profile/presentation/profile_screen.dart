import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/auth/models/user_model.dart';
import '../../../core/auth/providers/auth_provider.dart';
import '../../travel_plan/presentation/providers/travel_plan_provider.dart';

/// 프로필 화면 (Profile Feature - Google 계정 연동 및 계정/보안 관리)
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  void _showAccountSecuritySheet(
    BuildContext context,
    User? firebaseUser,
    UserModel? userProfile,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isSignedIn = firebaseUser != null;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (bottomSheetContext) {
        return Container(
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: const EdgeInsets.all(24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Icon(Icons.shield_outlined, color: colorScheme.primary),
                    const SizedBox(width: 8),
                    Text(
                      '계정 및 보안 설정',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // 1. 연동된 계정 정보
                Text(
                  '연동된 계정 정보',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.g_mobiledata_rounded, size: 32),
                        title: const Text('Google 소셜 계정'),
                        subtitle: Text(
                          isSignedIn
                              ? (firebaseUser.email ?? '연동된 계정')
                              : '연동된 계정 없음 (로그인 필요)',
                        ),
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: isSignedIn
                                ? colorScheme.primaryContainer
                                : colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            isSignedIn ? '연동 완료' : '미연동',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: isSignedIn
                                  ? colorScheme.primary
                                  : colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // 2. 보안 및 데이터 동기화 옵션
                Text(
                  '보안 및 클라우드 동기화',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      SwitchListTile(
                        secondary: const Icon(Icons.cloud_sync_outlined),
                        title: const Text('클라우드 자동 동기화'),
                        subtitle: const Text('네트워크 연결 시 Firestore 백업'),
                        value: true,
                        onChanged: (val) {},
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        secondary: const Icon(Icons.security_rounded),
                        title: const Text('2단계 보안 인증'),
                        subtitle: const Text('계정 접근 시 추가 인증을 요구합니다.'),
                        value: false,
                        onChanged: (val) {},
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.devices_rounded),
                        title: const Text('로그인 기기 관리'),
                        subtitle: const Text('현재 기기: Android / Mobile'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () {},
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // 3. 계정 관리 액션 (탈퇴 안내)
                Text(
                  '계정 관리',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colorScheme.error,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: ListTile(
                    leading: Icon(Icons.delete_forever_outlined, color: colorScheme.error),
                    title: Text('계정 탈퇴', style: TextStyle(color: colorScheme.error)),
                    subtitle: const Text('탈퇴 시 동기화된 모든 클라우드 데이터가 삭제됩니다.'),
                    onTap: () {
                      Navigator.pop(bottomSheetContext);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('계정 탈퇴 시 로컬 및 동기화 데이터가 전량 삭제됩니다.'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final firebaseUser = ref.watch(authStateProvider).asData?.value;
    final userProfileAsync = ref.watch(currentUserProfileProvider);
    final userProfile = userProfileAsync.asData?.value;
    final authNotifierState = ref.watch(authNotifierProvider);

    final planState = ref.watch(travelPlanProvider);
    final completedPlans = planState.allPlans.where((p) => p.isCompleted).toList();
    final favoritePlans = planState.allPlans.where((p) => p.isFavorite).toList();
    final totalPlansCount = planState.allPlans.length;

    ref.listen(authNotifierProvider, (previous, next) {
      if (next.errorMessage != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(next.errorMessage!),
            backgroundColor: colorScheme.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else if (next.successMessage != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(next.successMessage!),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    });

    final isSignedIn = firebaseUser != null;

    return Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 12),

            // 1. 프로필 아바타 및 계정 상태 헤더
            Center(
              child: Stack(
                children: [
                  CircleAvatar(
                    radius: 46,
                    backgroundColor: colorScheme.primaryContainer,
                    backgroundImage: (firebaseUser?.photoURL != null)
                        ? NetworkImage(firebaseUser!.photoURL!)
                        : null,
                    child: (firebaseUser?.photoURL == null)
                        ? Icon(
                            isSignedIn ? Icons.person_rounded : Icons.person_outline_rounded,
                            size: 52,
                            color: colorScheme.onPrimaryContainer,
                          )
                        : null,
                  ),
                  if (isSignedIn)
                    Positioned(
                      bottom: 0,
                      right: 0,
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: colorScheme.primary,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: colorScheme.onPrimary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 닉네임 및 이메일 표출
            Center(
              child: Text(
                isSignedIn
                    ? (userProfile?.nickname ?? firebaseUser.displayName ?? '여행가 님')
                    : '소셜 계정을 연동해 보세요',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Center(
              child: Text(
                isSignedIn
                    ? (firebaseUser.email ?? 'traveler@moa.app')
                    : '로그인하면 기기 변경 시에도 일정이 자동 동기화됩니다.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 10),

            // 계정 연동 상태 배지 ("Google 계정 연동됨", UID 제거)
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: isSignedIn
                      ? colorScheme.primaryContainer.withValues(alpha: 0.6)
                      : colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSignedIn
                        ? colorScheme.primary.withValues(alpha: 0.4)
                        : colorScheme.outlineVariant,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isSignedIn ? Icons.verified_user_rounded : Icons.info_outline_rounded,
                      size: 14,
                      color: isSignedIn ? colorScheme.primary : colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isSignedIn ? 'Google 계정 연동됨' : '비로그인 (오프라인 캐시 모드)',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: isSignedIn ? colorScheme.primary : colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),

            // 비로그인 상태 시 소셜 로그인 연결 버튼
            if (!isSignedIn) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: authNotifierState.isLoading
                      ? null
                      : () async {
                          await ref
                              .read(authNotifierProvider.notifier)
                              .signInWithGoogle();
                        },
                  icon: authNotifierState.isLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.login_rounded),
                  label: Text(
                    authNotifierState.isLoading ? '로그인 처리 중...' : 'Google 계정 연동하기',
                  ),
                ),
              ),
              const SizedBox(height: 20),
            ],

            // 2. 내 활동 통계 (SQLite 데이터 연동)
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _buildStatItem(context, completedPlans.length.toString(), '완료된 여행'),
                    Container(height: 30, width: 1, color: colorScheme.outlineVariant),
                    _buildStatItem(context, totalPlansCount.toString(), '전체 일정'),
                    Container(height: 30, width: 1, color: colorScheme.outlineVariant),
                    _buildStatItem(context, favoritePlans.length.toString(), '즐겨찾기'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),

            // 3. 완료된 여행 아카이브 섹션
            Text(
              '완료된 여행 아카이브',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(height: 12),
            if (completedPlans.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: Center(
                    child: Text(
                      '아직 완료된 여행 기록이 없습니다.\n일정 메뉴에서 완료로 표시해 보세요!',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: completedPlans.length,
                separatorBuilder: (context, index) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final plan = completedPlans[index];
                  return Card(
                    child: ListTile(
                      leading: Icon(Icons.done_all_rounded, color: colorScheme.primary),
                      title: Text(
                        plan.title,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        '${plan.startDate.toString().substring(0, 10)} ~ ${plan.endDate.toString().substring(0, 10)}',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        context.push('/travel-plan/edit?travelId=${plan.travelId}');
                      },
                    ),
                  );
                },
              ),
            const SizedBox(height: 24),

            // 4. 계정 관리 옵션 (프로필 수정, 계정 및 보안 모달)
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.person_outline_rounded),
                    title: const Text('프로필 수정'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('프로필 수정 기능 준비 중입니다.')),
                      );
                    },
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.lock_outline_rounded),
                    title: const Text('계정 및 보안'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      _showAccountSecuritySheet(context, firebaseUser, userProfile);
                    },
                  ),
                  if (isSignedIn) ...[
                    const Divider(height: 1),
                    ListTile(
                      leading: Icon(Icons.logout_rounded, color: colorScheme.error),
                      title: Text('로그아웃', style: TextStyle(color: colorScheme.error)),
                      onTap: () async {
                        await ref.read(authNotifierProvider.notifier).signOut();
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatItem(BuildContext context, String count, String label) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Text(
          count,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.bold,
            color: theme.colorScheme.primary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
