import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/currency_service.dart';

@immutable
class CurrencyState {
  final Map<String, double> rates;
  final String baseCurrency;
  final String targetCurrency;
  final double amount;
  final DateTime updatedAt;
  final bool isFromCache;
  final bool isLoading;
  final String? errorMessage;

  const CurrencyState({
    required this.rates,
    this.baseCurrency = 'USD',
    this.targetCurrency = 'KRW',
    this.amount = 100.0,
    required this.updatedAt,
    this.isFromCache = false,
    this.isLoading = false,
    this.errorMessage,
  });

  /// 1 baseCurrency당 targetCurrency 환율 계산
  double get exchangeRate {
    final baseRate = rates[baseCurrency] ?? 1.0;
    final targetRate = rates[targetCurrency] ?? 1.0;
    if (baseRate == 0) return 1.0;
    return targetRate / baseRate;
  }

  /// 환산된 금액
  double get convertedAmount => amount * exchangeRate;

  CurrencyState copyWith({
    Map<String, double>? rates,
    String? baseCurrency,
    String? targetCurrency,
    double? amount,
    DateTime? updatedAt,
    bool? isFromCache,
    bool? isLoading,
    String? errorMessage,
  }) {
    return CurrencyState(
      rates: rates ?? this.rates,
      baseCurrency: baseCurrency ?? this.baseCurrency,
      targetCurrency: targetCurrency ?? this.targetCurrency,
      amount: amount ?? this.amount,
      updatedAt: updatedAt ?? this.updatedAt,
      isFromCache: isFromCache ?? this.isFromCache,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
    );
  }
}

class CurrencyNotifier extends StateNotifier<CurrencyState> {
  final CurrencyService _currencyService;

  CurrencyNotifier(this._currencyService)
      : super(CurrencyState(
          rates: CurrencyService.defaultUsdRates,
          updatedAt: DateTime.now(),
        )) {
    loadRates();
  }

  Future<void> loadRates({bool forceRefresh = false}) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final result = await _currencyService.fetchLatestRates(forceRefresh: forceRefresh);
      state = state.copyWith(
        rates: result.rates,
        updatedAt: result.updatedAt,
        isFromCache: result.isFromCache,
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: '환율 정보를 불러오지 못했습니다: $e',
      );
    }
  }

  void setBaseCurrency(String currency) {
    state = state.copyWith(baseCurrency: currency);
  }

  void setTargetCurrency(String currency) {
    state = state.copyWith(targetCurrency: currency);
  }

  void setAmount(double amount) {
    state = state.copyWith(amount: amount);
  }

  void addAmount(double delta) {
    final newAmount = (state.amount + delta).clamp(0.0, 1000000000.0);
    state = state.copyWith(amount: newAmount);
  }

  void swapCurrencies() {
    final temp = state.baseCurrency;
    state = state.copyWith(
      baseCurrency: state.targetCurrency,
      targetCurrency: temp,
    );
  }

  /// 외부 정산(expenses) 등에서 호출하여 특정 외화를 다른 통화(기본 KRW)로 환산해주는 헬퍼 메서드
  double convertValue({
    required double amount,
    required String fromCurrency,
    required String toCurrency,
  }) {
    final baseRate = state.rates[fromCurrency] ?? 1.0;
    final targetRate = state.rates[toCurrency] ?? 1.0;
    if (baseRate == 0) return amount;
    return amount * (targetRate / baseRate);
  }
}

final currencyServiceProvider = Provider<CurrencyService>((ref) {
  return CurrencyService();
});

final currencyProvider =
    StateNotifierProvider<CurrencyNotifier, CurrencyState>((ref) {
  return CurrencyNotifier(ref.watch(currencyServiceProvider));
});
