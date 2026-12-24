import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/currency/providers/currency_provider.dart';

/// 실시간 환율 변환기 화면 (국가별 국기 이모지, 오프라인 캐시, 양방향 스왑, 빠른 금액 프리셋 지원)
class CurrencyConverterScreen extends ConsumerStatefulWidget {
  const CurrencyConverterScreen({super.key});

  @override
  ConsumerState<CurrencyConverterScreen> createState() =>
      _CurrencyConverterScreenState();
}

class _CurrencyConverterScreenState extends ConsumerState<CurrencyConverterScreen> {
  late TextEditingController _amountController;

  // 주요 지원 여행 통화 리스트 및 국기 매핑
  static const List<String> _currencies = [
    'KRW',
    'USD',
    'JPY',
    'EUR',
    'CNY',
    'GBP',
    'THB',
    'VND',
    'TWD',
    'AUD',
    'CAD',
  ];

  static const Map<String, String> _currencyFlags = {
    'KRW': '🇰🇷 KRW (대한민국 원)',
    'USD': '🇺🇸 USD (미국 달러)',
    'JPY': '🇯🇵 JPY (일본 엔)',
    'EUR': '🇪🇺 EUR (유럽 유로)',
    'CNY': '🇨🇳 CNY (중국 위안)',
    'GBP': '🇬🇧 GBP (영국 파운드)',
    'THB': '🇹🇭 THB (태국 밧)',
    'VND': '🇻🇳 VND (베트남 동)',
    'TWD': '🇹🇼 TWD (대만 달러)',
    'AUD': '🇦🇺 AUD (호주 달러)',
    'CAD': '🇨🇦 CAD (캐나다 달러)',
  };

  static const Map<String, String> _currencyFlagsShort = {
    'KRW': '🇰🇷 KRW',
    'USD': '🇺🇸 USD',
    'JPY': '🇯🇵 JPY',
    'EUR': '🇪🇺 EUR',
    'CNY': '🇨🇳 CNY',
    'GBP': '🇬🇧 GBP',
    'THB': '🇹🇭 THB',
    'VND': '🇻🇳 VND',
    'TWD': '🇹🇼 TWD',
    'AUD': '🇦🇺 AUD',
    'CAD': '🇨🇦 CAD',
  };

  @override
  void initState() {
    super.initState();
    final state = ref.read(currencyProvider);
    _amountController = TextEditingController(
      text: _formatNumber(state.amount),
    );
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  String _formatNumber(double number) {
    if (number == number.roundToDouble()) {
      return number.toInt().toString().replaceAllMapped(
            RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
            (Match m) => '${m[1]},',
          );
    }
    return number.toStringAsFixed(2).replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (Match m) => '${m[1]},',
        );
  }

  void _onAmountChanged(String val) {
    final cleaned = val.replaceAll(',', '');
    final parsed = double.tryParse(cleaned);
    if (parsed != null) {
      ref.read(currencyProvider.notifier).setAmount(parsed);
    } else if (cleaned.isEmpty) {
      ref.read(currencyProvider.notifier).setAmount(0.0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final currencyState = ref.watch(currencyProvider);

    // 상태 변경 시 컨트롤러 텍스트 동기화
    final formattedCurrent = _formatNumber(currencyState.amount);
    if (_amountController.text != formattedCurrent &&
        double.tryParse(_amountController.text.replaceAll(',', '')) !=
            currencyState.amount) {
      _amountController.text = formattedCurrent;
      _amountController.selection = TextSelection.fromPosition(
        TextPosition(offset: _amountController.text.length),
      );
    }

    final updated = currencyState.updatedAt;
    final dateStr = '${updated.year}-${updated.month.toString().padLeft(2, '0')}-${updated.day.toString().padLeft(2, '0')} ${updated.hour.toString().padLeft(2, '0')}:${updated.minute.toString().padLeft(2, '0')}';

    return Scaffold(
      appBar: AppBar(
        title: const Text('실시간 환율 변환기'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.pop(),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: '환율 최신화 새로고침',
            onPressed: currencyState.isLoading
                ? null
                : () {
                    ref.read(currencyProvider.notifier).loadRates(forceRefresh: true);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('최신 환율 정보를 갱신했습니다.'),
                        behavior: SnackBarBehavior.floating,
                        duration: Duration(seconds: 2),
                      ),
                    );
                  },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. 환율 상태 및 캐시 안내 배너
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: currencyState.isFromCache
                    ? colorScheme.surfaceContainerHighest
                    : colorScheme.primaryContainer.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: currencyState.isFromCache
                      ? colorScheme.outlineVariant
                      : colorScheme.primary.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    currencyState.isFromCache
                        ? Icons.cloud_off_rounded
                        : Icons.cloud_done_rounded,
                    color: currencyState.isFromCache
                        ? colorScheme.onSurfaceVariant
                        : colorScheme.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          currencyState.isFromCache ? '오프라인 캐시 환율 적용 중' : '실시간 최신 환율 연동됨',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '마지막 갱신 시각: $dateStr',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (currencyState.isLoading)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // 2. 환율 변환 메인 카드
            Card(
              elevation: 2,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20.0),
                child: Column(
                  children: [
                    // 기준 통화 선택 및 금액 입력
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: DropdownButtonFormField<String>(
                            value: currencyState.baseCurrency,
                            decoration: const InputDecoration(
                              labelText: '보내는 통화',
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                            ),
                            items: _currencies.map((c) {
                              return DropdownMenuItem(
                                value: c,
                                child: Text(
                                  _currencyFlagsShort[c] ?? c,
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                                ),
                              );
                            }).toList(),
                            onChanged: (val) {
                              if (val != null) {
                                ref.read(currencyProvider.notifier).setBaseCurrency(val);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 3,
                          child: TextFormField(
                            controller: _amountController,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: _onAmountChanged,
                            decoration: const InputDecoration(
                              labelText: '금액',
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                            ),
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // 양방향 스왑 버튼 (⇅)
                    Center(
                      child: IconButton.filledTonal(
                        onPressed: () {
                          ref.read(currencyProvider.notifier).swapCurrencies();
                        },
                        icon: const Icon(Icons.swap_vert_rounded),
                        tooltip: '통화 맞바꾸기',
                      ),
                    ),
                    const SizedBox(height: 16),

                    // 대상 통화 선택 및 환산 결과
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: DropdownButtonFormField<String>(
                            value: currencyState.targetCurrency,
                            decoration: const InputDecoration(
                              labelText: '받는 통화',
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                            ),
                            items: _currencies.map((c) {
                              return DropdownMenuItem(
                                value: c,
                                child: Text(
                                  _currencyFlagsShort[c] ?? c,
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                                ),
                              );
                            }).toList(),
                            onChanged: (val) {
                              if (val != null) {
                                ref.read(currencyProvider.notifier).setTargetCurrency(val);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 3,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
                            decoration: BoxDecoration(
                              color: colorScheme.primaryContainer.withValues(alpha: 0.4),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: colorScheme.outlineVariant),
                            ),
                            child: Text(
                              _formatNumber(currencyState.convertedAmount),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: colorScheme.primary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // 1단위 기준 환율 안내 텍스트
                    Text(
                      '적용 환율: 1 ${currencyState.baseCurrency} = ${_formatNumber(currencyState.exchangeRate)} ${currencyState.targetCurrency}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // 3. 빠른 금액 프리셋 및 초기화 버튼 (우측 벽 밀착 정렬)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildPresetButton(context, '+1,000', 1000),
                      _buildPresetButton(context, '+10,000', 10000),
                      _buildPresetButton(context, '+50,000', 50000),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => ref.read(currencyProvider.notifier).setAmount(0),
                  child: const Text('초기화'),
                ),
              ],
            ),
            const SizedBox(height: 28),

            // 4. 다중 통화 동시 비교 미니 보드
            Text(
              '자주 사용하는 주요 통화 동시 비교',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(height: 12),

            Card(
              child: ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _currencies.length,
                separatorBuilder: (context, index) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final target = _currencies[index];
                  if (target == currencyState.baseCurrency) return const SizedBox.shrink();

                  final converted = ref
                      .read(currencyProvider.notifier)
                      .convertValue(
                        amount: currencyState.amount,
                        fromCurrency: currencyState.baseCurrency,
                        toCurrency: target,
                      );

                  return ListTile(
                    dense: true,
                    title: Text(
                      _currencyFlags[target] ?? target,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    trailing: Text(
                      '${_formatNumber(converted)} $target',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colorScheme.primary,
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPresetButton(BuildContext context, String label, double delta) {
    return FilledButton.tonal(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      onPressed: () => ref.read(currencyProvider.notifier).addAmount(delta),
      child: Text(label),
    );
  }
}
