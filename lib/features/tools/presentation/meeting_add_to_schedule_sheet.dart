import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/algorithm/meeting_point/meeting_point_model.dart';
import 'package:moa/features/travel_plan/presentation/providers/travel_plan_provider.dart';

/// 집결지를 여행 일정에 추가하는 시트: 시간 선택 -> 기존 일정에 등록 또는 새 일정 생성.
/// 성공하면 대상 여행의 travelId 를 pop 결과로 반환한다(호출 측이 편집 화면으로 이동).
Future<String?> showAddMeetingPointToSchedule(
  BuildContext context,
  RecommendedMeetingPoint point,
) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _AddToScheduleSheet(point: point),
  );
}

class _AddToScheduleSheet extends ConsumerStatefulWidget {
  final RecommendedMeetingPoint point;

  const _AddToScheduleSheet({required this.point});

  @override
  ConsumerState<_AddToScheduleSheet> createState() =>
      _AddToScheduleSheetState();
}

class _AddToScheduleSheetState extends ConsumerState<_AddToScheduleSheet> {
  static const _durations = <(String, int)>[
    ('30분', 1),
    ('1시간', 2),
    ('1시간 30분', 3),
    ('2시간', 4),
  ];

  bool _createNew = false;
  String? _planId;
  int _dayIndex = 1; // 1부터
  TimeOfDay _time = const TimeOfDay(hour: 12, minute: 0);
  int _durationSlots = 2;
  late final TextEditingController _title =
      TextEditingController(text: '${widget.point.locationName} 모임');
  late DateTimeRange _range = DateTimeRange(
    start: DateTime.now(),
    end: DateTime.now().add(const Duration(days: 1)),
  );
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final plans = ref.read(travelPlanProvider).allPlans;
    if (plans.isEmpty) {
      _createNew = true;
    } else {
      _planId = plans.first.travelId;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  String _two(int v) => v.toString().padLeft(2, '0');

  String _fmtDate(DateTime d) => '${d.month}/${d.day}';

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null) {
      // 타임테이블은 30분 단위이므로 가까운 30분 단위로 맞춘다.
      setState(() => _time = TimeOfDay(
          hour: picked.hour, minute: picked.minute >= 30 ? 30 : 0));
    }
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 3),
      initialDateRange: _range,
    );
    if (picked != null) setState(() => _range = picked);
  }

  Future<void> _submit() async {
    final notifier = ref.read(travelPlanProvider.notifier);
    final slot = _time.hour * 2 + (_time.minute >= 30 ? 1 : 0);
    if (slot + _durationSlots > 48) {
      setState(() => _error = '자정을 넘기는 시간은 선택할 수 없습니다. 시작 시간이나 소요 시간을 줄여 주세요.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final String travelId;
      final DateTime date;

      if (_createNew) {
        final title = _title.text.trim();
        if (title.isEmpty) {
          throw ArgumentError('새 일정 제목을 입력해 주세요.');
        }
        travelId = await notifier.initNewPlan(
          title: title,
          startDate: _range.start,
          endDate: _range.end,
          destination: widget.point.locationName,
        );
        date = _range.start;
      } else {
        final plan = ref
            .read(travelPlanProvider)
            .allPlans
            .where((p) => p.travelId == _planId)
            .firstOrNull;
        if (plan == null) throw ArgumentError('일정을 선택해 주세요.');
        travelId = plan.travelId;
        final day = _dayIndex.clamp(1, plan.durationInDays);
        date = plan.getDateForDayIndex(day);
      }

      await notifier.saveMeetingPointToSchedule(
        travelId: travelId,
        point: widget.point,
        date: date,
        startSlotIndex: slot,
        durationSlots: _durationSlots,
      );
      if (mounted) Navigator.of(context).pop(travelId);
    } on StateError catch (e) {
      _fail(e.message);
    } on ArgumentError catch (e) {
      _fail('${e.message}');
    } catch (e) {
      _fail('일정 추가에 실패했습니다: $e');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final plans = ref.watch(travelPlanProvider).allPlans;
    final selectedPlan =
        plans.where((p) => p.travelId == _planId).firstOrNull;
    final dayCount = selectedPlan?.durationInDays ?? 1;
    final dayIndex = _dayIndex.clamp(1, dayCount);

    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('집결지를 일정에 추가',
                style: theme.textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 2),
            Text(widget.point.locationName,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: colorScheme.onSurfaceVariant)),
            const SizedBox(height: 14),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                  value: false,
                  enabled: plans.isNotEmpty,
                  icon: const Icon(Icons.event_note_rounded),
                  label: const Text('기존 일정'),
                ),
                const ButtonSegment(
                  value: true,
                  icon: Icon(Icons.add_circle_outline_rounded),
                  label: Text('새 일정'),
                ),
              ],
              selected: {_createNew},
              onSelectionChanged: (s) => setState(() {
                _createNew = s.first;
                _error = null;
              }),
            ),
            const SizedBox(height: 14),

            if (_createNew) ...[
              TextField(
                controller: _title,
                decoration: const InputDecoration(
                  labelText: '새 일정 제목',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _pickRange,
                icon: const Icon(Icons.date_range_rounded),
                label: Text(
                    '여행 기간  ${_fmtDate(_range.start)} ~ ${_fmtDate(_range.end)}'),
              ),
              const SizedBox(height: 4),
              Text('집결지는 첫째 날(${_fmtDate(_range.start)})에 등록됩니다.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: colorScheme.onSurfaceVariant)),
            ] else ...[
              DropdownButtonFormField<String>(
                initialValue: _planId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '등록할 일정',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final plan in plans)
                    DropdownMenuItem(
                      value: plan.travelId,
                      child: Text(plan.title, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setState(() {
                  _planId = v;
                  _dayIndex = 1;
                }),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                key: ValueKey('day-$_planId'),
                initialValue: dayIndex,
                decoration: const InputDecoration(
                  labelText: '날짜',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (var d = 1; d <= dayCount; d++)
                    DropdownMenuItem(
                      value: d,
                      child: Text(selectedPlan == null
                          ? 'Day $d'
                          : 'Day $d · ${_fmtDate(selectedPlan.getDateForDayIndex(d))}'),
                    ),
                ],
                onChanged: (v) => setState(() => _dayIndex = v ?? 1),
              ),
            ],

            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _pickTime,
              icon: const Icon(Icons.schedule_rounded),
              label: Text('시작 시간  ${_two(_time.hour)}:${_two(_time.minute)}'),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                for (final d in _durations)
                  ChoiceChip(
                    label: Text(d.$1),
                    selected: _durationSlots == d.$2,
                    onSelected: (_) => setState(() => _durationSlots = d.$2),
                  ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: TextStyle(color: colorScheme.error)),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving ? null : _submit,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.event_available_rounded),
                label: Text(_createNew ? '새 일정 만들고 추가' : '일정에 추가하고 이동'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
