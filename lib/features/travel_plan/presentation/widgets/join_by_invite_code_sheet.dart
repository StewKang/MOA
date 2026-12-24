import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/models/travel_member_model.dart';
import '../../data/repositories/sync_travel_plan_repository.dart';
import '../providers/travel_share_provider.dart';
import 'google_login_required_sheet.dart';

/// '초대 코드로 참여' 진입 함수: Google 로그인 보장 -> 코드 입력 시트 -> 성공 시 편집 화면 이동.
/// (과거 일정 복사 불러오기와 달리 원본 여행에 EDITOR로 합류한다.)
///
/// 참여에 성공하면 true. [resetToHome]이 true면 홈으로 go 한 뒤 편집 화면을 push한다(딥링크용).
Future<bool> startJoinByInviteCode(
  BuildContext context,
  WidgetRef ref, {
  String? initialCode,
  bool resetToHome = false,
}) async {
  final ok = await ensureGoogleSignedIn(
    context,
    ref,
    reason: '초대 코드로 여행에 참여하려면 로그인이 필요해요.',
  );
  if (!ok || !context.mounted) return false;

  final result = await showModalBottomSheet<JoinTravelResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => JoinByInviteCodeSheet(initialCode: initialCode),
  );
  if (result == null || !context.mounted) return false;

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(result.alreadyMember
          ? '이미 참여 중인 여행입니다. 일정으로 이동합니다.'
          : '\'${result.title}\' 여행에 EDITOR로 참여했어요!'),
      behavior: SnackBarBehavior.floating,
    ),
  );
  if (resetToHome) context.go('/home');
  context.push('/travel-plan/edit?travelId=${result.travelId}');
  return true;
}

class JoinByInviteCodeSheet extends ConsumerStatefulWidget {
  final String? initialCode;

  const JoinByInviteCodeSheet({super.key, this.initialCode});

  @override
  ConsumerState<JoinByInviteCodeSheet> createState() =>
      _JoinByInviteCodeSheetState();
}

class _JoinByInviteCodeSheetState extends ConsumerState<JoinByInviteCodeSheet> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialCode);
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final input = _controller.text;
    if (SyncTravelPlanRepository.extractInviteCode(input) == null) {
      setState(() => _error = '초대 코드(영문 대문자+숫자) 또는 공유 링크를 입력해 주세요.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final result = await ref.read(travelShareControllerProvider).join(input);
      if (mounted) Navigator.of(context).pop(result);
    } on TravelShareException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _submitting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '참여 중 오류가 발생했습니다: $e';
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(
          24, 0, 24, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.group_rounded, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Text('초대 코드로 공동 여행 참여',
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.bold)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '친구가 보낸 초대 코드나 공유 링크(moa://join?code=...)를 붙여넣으세요. '
            '원본 여행에 EDITOR로 참여하며, 복사본이 만들어지지 않습니다.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
            enabled: !_submitting,
            textCapitalization: TextCapitalization.characters,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: '초대 코드 또는 링크',
              hintText: '예) K7P2M9QX',
              errorText: _error,
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: const Icon(Icons.clear_rounded),
                onPressed: _submitting ? null : _controller.clear,
              ),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _submitting ? null : _submit,
              child: _submitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('참여하기'),
            ),
          ),
        ],
      ),
    );
  }
}
