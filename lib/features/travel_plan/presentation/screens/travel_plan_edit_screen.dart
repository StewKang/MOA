import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/models/schedule_item_model.dart';
import '../providers/travel_plan_provider.dart';
import '../widgets/floating_palette_bar.dart';
import '../widgets/collab_status_bar.dart';
import '../widgets/google_login_required_sheet.dart';
import '../widgets/schedule_detail_dialog.dart';
import '../widgets/share_plan_sheet.dart';
import '../widgets/timetable_grid_view.dart';

/// 메인 타임테이블 편집 화면
class TravelPlanEditScreen extends ConsumerStatefulWidget {
  final String? travelId;

  const TravelPlanEditScreen({
    super.key,
    this.travelId,
  });

  @override
  ConsumerState<TravelPlanEditScreen> createState() =>
      _TravelPlanEditScreenState();
}

class _TravelPlanEditScreenState extends ConsumerState<TravelPlanEditScreen> {
  // dispose 에서 ref 를 쓰지 않도록 notifier 를 미리 보관
  late final TravelPlanNotifier _notifier;
  bool _remoteDeletedHandled = false;

  @override
  void initState() {
    super.initState();
    _notifier = ref.read(travelPlanProvider.notifier);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final id = widget.travelId;
      if (id == null || id.isEmpty) return;
      await _notifier.loadPlan(id);
      // 로드 완료 후 실시간 구독 시작 (화면 이탈 시 dispose 에서 해제)
      if (mounted) _notifier.startWatching(id);
    });
  }

  @override
  void dispose() {
    _notifier.stopWatching();
    super.dispose();
  }

  /// 동행자 변경/충돌 안내 1줄 스낙바 (본인 수정은 notice 가 발생하지 않는다)
  void _showNotice(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.group_rounded, size: 18, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(
              child: Text(message, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _handleRemoteDeleted() async {
    if (_remoteDeletedHandled) return;
    _remoteDeletedHandled = true;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('여행을 더 이상 볼 수 없어요'),
        content: const Text('소유자가 여행을 삭제했거나 멤버에서 제외되었습니다.'),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('확인'),
          ),
        ],
      ),
    );
    if (mounted) context.pop();
  }

  Future<void> _openShareSheet(String travelId) async {
    final ok = await ensureGoogleSignedIn(
      context,
      ref,
      reason: '여행 계획을 공유(초대 코드 발급)하려면 로그인이 필요해요.',
    );
    if (!ok || !mounted) return;
    await showSharePlanSheet(context, travelId);
  }

  void _openAddCustomDialog() {
    final state = ref.read(travelPlanProvider);
    if (state.currentPlan == null) return;

    final defaultItem = ScheduleItemModel(
      id: 'item_${DateTime.now().millisecondsSinceEpoch}',
      travelId: state.currentPlan!.travelId,
      date: state.currentPlan!.startDate,
      startSlotIndex: 18, // 09:00
      durationSlots: 2, // 1시간
      category: 'custom',
      title: '새 일정',
    );

    showDialog(
      context: context,
      builder: (context) {
        return ScheduleDetailDialog(
          item: defaultItem,
          onSave: (ScheduleItemModel newItem) {
            final success = ref
                .read(travelPlanProvider.notifier)
                .addOrUpdateItem(newItem);
            if (!success) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: const Text('동시간대 일정은 최대 3개까지만 겹칠 수 있습니다.'),
                  backgroundColor: Theme.of(context).colorScheme.error,
                  behavior: SnackBarBehavior.floating,
                ),
              );
            }
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final planState = ref.watch(travelPlanProvider);
    final currentPlan = planState.currentPlan;

    // 동행자 변경 안내 / 원격 삭제 감지 (리스너는 build 당 한 번만 등록됨)
    ref.listen<int>(travelPlanProvider.select((s) => s.noticeSeq), (prev, next) {
      final msg = ref.read(travelPlanProvider).noticeMessage;
      if (msg != null && mounted) _showNotice(msg);
    });
    ref.listen<bool>(travelPlanProvider.select((s) => s.remoteDeleted),
        (prev, next) {
      if (next && mounted) _handleRemoteDeleted();
    });

    if (planState.isLoading) {
      return Scaffold(
        body: Center(
          child: CircularProgressIndicator(color: colorScheme.primary),
        ),
      );
    }

    if (currentPlan == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('타임테이블 편집')),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: 48,
                color: colorScheme.error,
              ),
              const SizedBox(height: 12),
              Text(
                '여행 계획 정보를 찾을 수 없습니다.',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => context.pop(),
                child: const Text('돌아가기'),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.pop(),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              currentPlan.title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              '${currentPlan.startDate.toString().substring(0, 10)} ~ ${currentPlan.endDate.toString().substring(0, 10)} (${currentPlan.durationInDays}일간)',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.group_add_rounded),
            tooltip: '공유 및 멤버',
            onPressed: () => _openShareSheet(currentPlan.travelId),
          ),
          IconButton(
            icon: Icon(
              currentPlan.isFavorite
                  ? Icons.star_rounded
                  : Icons.star_border_rounded,
              color: currentPlan.isFavorite ? Colors.amber : null,
            ),
            tooltip: '즐겨찾기',
            onPressed: () {
              final updated = currentPlan.copyWith(
                isFavorite: !currentPlan.isFavorite,
              );
              ref.read(travelPlanProvider.notifier).updatePlanMetadata(updated);
            },
          ),
          FilledButton.tonalIcon(
            onPressed: () {
              // 공유 일정이면 구성원에게 "일정 저장" 알림(인앱 + push)을 1회 발행한다.
              // (변경이 없으면 발행하지 않으며, 화면 전환은 기다리지 않는다)
              unawaited(
                  ref.read(travelPlanProvider.notifier).completeEditing());
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('여행 일정 편집이 완료되었습니다!'),
                  behavior: SnackBarBehavior.floating,
                ),
              );
              context.pop();
            },
            icon: const Icon(Icons.check_rounded, size: 18),
            label: const Text('완료'),
          ),
          const SizedBox(width: 8),
        ],
        bottom: CollabStatusBar(travelId: currentPlan.travelId),
      ),
      body: Stack(
        children: [
          // 메인 2D 타임테이블 표
          TimetableGridView(
            plan: currentPlan,
            items: planState.items,
          ),

          // 화면 하단 반투명 팔레트 오버레이
          Positioned(
            left: 0,
            right: 0,
            bottom: 20,
            child: Center(
              child: FloatingPaletteBar(
                onAddCustomTap: _openAddCustomDialog,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
