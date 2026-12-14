import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/algorithm/meeting_point/meeting_point_model.dart';
import '../../../core/map/models/place_candidate.dart';

/// 중간 집결지 참여자 추가/수정 바텀시트.
/// 출발지는 여행 계획에서 쓰는 지도 장소 선택 화면(`/travel-plan/map-picker`)을 재사용한다.
/// 저장하면 [DeparturePoint]를 pop 결과로 반환한다.
Future<DeparturePoint?> showParticipantSheet(
  BuildContext context, {
  DeparturePoint? initial,
  String? suggestedName,
}) {
  return showModalBottomSheet<DeparturePoint>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ParticipantSheet(
      initial: initial,
      suggestedName: suggestedName,
    ),
  );
}

class _ParticipantSheet extends StatefulWidget {
  final DeparturePoint? initial;
  final String? suggestedName;

  const _ParticipantSheet({this.initial, this.suggestedName});

  @override
  State<_ParticipantSheet> createState() => _ParticipantSheetState();
}

class _ParticipantSheetState extends State<_ParticipantSheet> {
  static const _modes = <(String, IconData)>[
    ('대중교통', Icons.directions_transit_rounded),
    ('버스', Icons.directions_bus_rounded),
    ('지하철', Icons.subway_rounded),
    ('자동차', Icons.directions_car_rounded),
    ('자전거', Icons.directions_bike_rounded),
    ('도보', Icons.directions_walk_rounded),
  ];

  late final TextEditingController _name = TextEditingController(
      text: widget.initial?.userName ?? widget.suggestedName ?? '');
  late String _mode = widget.initial?.transportMode ?? '대중교통';
  PlaceCandidate? _place;
  String? _error;

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    if (i != null) {
      _place = PlaceCandidate(
        id: i.userId,
        placeName: i.locationName,
        latitude: i.latitude,
        longitude: i.longitude,
      );
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickPlace() async {
    final picked =
        await context.push<PlaceCandidate>('/travel-plan/map-picker');
    if (picked != null && mounted) {
      setState(() {
        _place = picked;
        _error = null;
      });
    }
  }

  void _submit() {
    final name = _name.text.trim();
    final place = _place;
    if (name.isEmpty) {
      setState(() => _error = '참여자 이름을 입력해 주세요.');
      return;
    }
    if (place == null) {
      setState(() => _error = '출발 장소를 선택해 주세요.');
      return;
    }
    Navigator.of(context).pop(DeparturePoint(
      userId: widget.initial?.userId ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      userName: name,
      locationName: place.placeName,
      latitude: place.latitude,
      longitude: place.longitude,
      transportMode: _mode,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.initial == null ? '참여자 추가' : '참여자 수정',
                style: theme.textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: '참여자 이름',
                prefixIcon: Icon(Icons.person_outline),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            Text('출발 장소', style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _pickPlace,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  border: Border.all(color: colorScheme.outline),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      _place == null
                          ? Icons.add_location_alt_outlined
                          : Icons.location_on_rounded,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _place?.placeName ?? '지도에서 출발 장소 검색·선택',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: _place == null
                                  ? colorScheme.onSurfaceVariant
                                  : null,
                            ),
                          ),
                          if (_place != null &&
                              _place!.displayAddress != '주소 정보 없음')
                            Text(
                              _place!.displayAddress,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant),
                            ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text('이동수단', style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in _modes)
                  ChoiceChip(
                    avatar: Icon(m.$2, size: 18),
                    label: Text(m.$1),
                    selected: _mode == m.$1,
                    onSelected: (_) => setState(() => _mode = m.$1),
                  ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: TextStyle(color: colorScheme.error)),
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _submit,
                icon: const Icon(Icons.check_rounded),
                label: Text(widget.initial == null ? '추가' : '저장'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
