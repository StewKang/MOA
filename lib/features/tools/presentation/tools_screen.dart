import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// 도구 화면 (Tools Feature)
class ToolsScreen extends StatelessWidget {
  const ToolsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final tools = [
      {
        'title': '이동시간 기반 중간 집결지 산정',
        'subtitle': '팀원들의 출발 위치를 기반으로 최적의 중간 집결지를 추천합니다.',
        'icon': Icons.location_searching_rounded,
        'color': colorScheme.primary,
        'tag': 'meeting_point',
        'route': null,
      },
      {
        'title': '실시간 환율 변환기',
        'subtitle': '해외 여행 시 각국 통화를 빠르게 계산합니다.',
        'icon': Icons.currency_exchange_rounded,
        'color': colorScheme.tertiary,
        'tag': 'exchange',
        'route': null,
      },
      {
        'title': '오프라인 지도 및 메모',
        'subtitle': '네트워크 없이도 일정과 주요 위치를 확인하세요.',
        'icon': Icons.map_outlined,
        'color': colorScheme.secondary,
        'tag': 'offline_map',
        'route': null,
      },
    ];

    return Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '유용한 여행 도구',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(height: 12),

            // 유용한 여행 도구 목록
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: tools.length,
              separatorBuilder: (context, index) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final tool = tools[index];
                return Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.all(16),
                    leading: CircleAvatar(
                      radius: 24,
                      backgroundColor:
                          (tool['color'] as Color).withValues(alpha: 0.15),
                      child: Icon(
                        tool['icon'] as IconData,
                        color: tool['color'] as Color,
                      ),
                    ),
                    title: Text(
                      tool['title'] as String,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 4.0),
                      child: Text(
                        tool['subtitle'] as String,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      final tag = tool['tag'];
                      if (tag == 'offline_map') {
                        context.push('/tools/offline-map');
                      } else if (tag == 'meeting_point') {
                        context.push('/tools/meeting-point');
                      } else if (tag == 'exchange') {
                        context.push('/tools/currency-converter');
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('${tool['title']} 기능 준비 중입니다.')),
                        );
                      }
                    },
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
