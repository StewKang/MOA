import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/models/travel_member_model.dart';
import '../../data/models/travel_plan_model.dart';
import '../providers/travel_share_provider.dart';

/// 여행 공유 바텀시트: 초대 코드(복사), 초대 메시지(복사/공유), 멤버 목록.
/// 호출 전에 [ensureGoogleSignedIn]으로 로그인 상태를 보장해야 한다.
Future<void> showSharePlanSheet(BuildContext context, String travelId) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => SharePlanSheet(travelId: travelId),
  );
}

class SharePlanSheet extends ConsumerStatefulWidget {
  final String travelId;

  const SharePlanSheet({super.key, required this.travelId});

  @override
  ConsumerState<SharePlanSheet> createState() => _SharePlanSheetState();
}

class _SharePlanSheetState extends ConsumerState<SharePlanSheet> {
  TravelPlanModel? _plan;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _issue();
  }

  Future<void> _issue() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final plan =
          await ref.read(travelShareControllerProvider).share(widget.travelId);
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _loading = false;
      });
    } on TravelShareException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '공유 준비 중 오류가 발생했습니다: $e';
        _loading = false;
      });
    }
  }

  String _inviteMessage(TravelPlanModel plan) {
    final code = plan.inviteCode!;
    return '[MOA] \'${plan.title}\' 여행 일정을 함께 편집해요!\n'
        '초대 코드: $code\n'
        '앱에서 링크 열기: moa://join?code=$code\n'
        '(MOA 앱 > 홈 > 초대 코드로 참여 에서 코드를 입력해도 됩니다)';
  }

  void _copy(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label이(가) 복사되었습니다.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final plan = _plan;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            24, 0, 24, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.group_add_rounded, color: colorScheme.primary),
                const SizedBox(width: 8),
                Text('여행 함께 편집하기',
                    style: theme.textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '초대 코드로 참여한 친구는 EDITOR 권한으로 일정을 함께 추가·수정·삭제할 수 있어요.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              _buildError(theme)
            else if (plan != null) ...[
              _buildCodeCard(theme, plan),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          _copy(_inviteMessage(plan), '초대 메시지'),
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('초대 메시지 복사'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => SharePlus.instance.share(
                        ShareParams(
                          text: _inviteMessage(plan),
                          subject: '[MOA] ${plan.title} 초대',
                        ),
                      ),
                      icon: const Icon(Icons.ios_share_rounded, size: 18),
                      label: const Text('공유하기'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              _buildMembers(theme),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildError(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
        const SizedBox(height: 12),
        FilledButton.tonal(onPressed: _issue, child: const Text('다시 시도')),
      ],
    );
  }

  Widget _buildCodeCard(ThemeData theme, TravelPlanModel plan) {
    final colorScheme = theme.colorScheme;
    final code = plan.inviteCode!;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('초대 코드', style: theme.textTheme.labelMedium),
                const SizedBox(height: 4),
                SelectableText(
                  code,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 4,
                    color: colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
          IconButton.filledTonal(
            tooltip: '코드 복사',
            icon: const Icon(Icons.copy_rounded),
            onPressed: () => _copy(code, '초대 코드'),
          ),
        ],
      ),
    );
  }

  Widget _buildMembers(ThemeData theme) {
    final membersAsync = ref.watch(travelMembersProvider(widget.travelId));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('참여 중인 멤버',
            style: theme.textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        membersAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Text('멤버 목록을 불러오지 못했습니다.',
              style: TextStyle(color: theme.colorScheme.error)),
          data: (members) => members.isEmpty
              ? Text('아직 멤버 정보가 없습니다.',
                  style: theme.textTheme.bodySmall)
              : Column(
                  children: [
                    for (final m in members) _MemberTile(member: m),
                  ],
                ),
        ),
      ],
    );
  }
}

class _MemberTile extends StatelessWidget {
  final TravelMemberModel member;

  const _MemberTile({required this.member});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isOwner = member.isOwner;

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundImage: member.profileImageUrl != null
            ? NetworkImage(member.profileImageUrl!)
            : null,
        child: member.profileImageUrl == null
            ? Text(member.displayName.characters.first)
            : null,
      ),
      title: Text(member.displayName),
      subtitle: member.email != null && member.email!.isNotEmpty
          ? Text(member.email!)
          : null,
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: isOwner
              ? colorScheme.primary
              : colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          isOwner ? 'OWNER' : 'EDITOR',
          style: theme.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.bold,
            color: isOwner
                ? colorScheme.onPrimary
                : colorScheme.onSecondaryContainer,
          ),
        ),
      ),
    );
  }
}
