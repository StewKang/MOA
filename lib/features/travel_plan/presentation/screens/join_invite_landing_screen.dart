import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../widgets/join_by_invite_code_sheet.dart';

/// 딥링크(moa://join?code=...) 진입 화면: 코드가 채워진 참여 시트를 연다.
/// 참여 성공 시 홈을 스택 바닥에 두고 편집 화면으로 이동하며, 취소하면 홈으로 이동한다.
class JoinInviteLandingScreen extends ConsumerStatefulWidget {
  final String? code;

  const JoinInviteLandingScreen({super.key, this.code});

  @override
  ConsumerState<JoinInviteLandingScreen> createState() =>
      _JoinInviteLandingScreenState();
}

class _JoinInviteLandingScreenState
    extends ConsumerState<JoinInviteLandingScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final joined = await startJoinByInviteCode(
        context,
        ref,
        initialCode: widget.code,
        resetToHome: true,
      );
      if (!joined && mounted) context.go('/home');
    });
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}
