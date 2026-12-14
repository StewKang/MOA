import 'dart:convert';
import 'package:http/http.dart' as http;

/// 실시간 환율 정보 모델 및 오프라인 인메모리/캐시 관리 서비스
class CurrencyService {
  static Map<String, double>? _memoryCachedRates;
  static DateTime? _memoryCachedTime;

  // 내장 기본 환율 폴백 표 (USD 기준 1 USD당 상대 가치)
  static const Map<String, double> defaultUsdRates = {
    'USD': 1.0,
    'KRW': 1420.0,
    'JPY': 155.0,
    'EUR': 0.92,
    'CNY': 7.25,
    'GBP': 0.79,
    'THB': 35.0,
    'VND': 25000.0,
    'TWD': 32.0,
    'AUD': 1.55,
    'CAD': 1.38,
  };

  /// 최신 환율 정보 가져오기 (오프라인 캐싱 지원)
  Future<CurrencyFetchResult> fetchLatestRates({bool forceRefresh = false}) async {
    if (!forceRefresh && _memoryCachedRates != null && _memoryCachedTime != null) {
      return CurrencyFetchResult(
        rates: _memoryCachedRates!,
        updatedAt: _memoryCachedTime!,
        isFromCache: true,
      );
    }

    // 1순위: Frankfurter API (USD 기준)
    try {
      final uri = Uri.parse('https://api.frankfurter.app/latest?from=USD');
      final response = await http.get(uri).timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final rawRates = data['rates'] as Map<String, dynamic>? ?? {};
        final Map<String, double> rates = {'USD': 1.0};
        rawRates.forEach((k, v) {
          if (v is num) rates[k] = v.toDouble();
        });

        defaultUsdRates.forEach((k, v) {
          rates.putIfAbsent(k, () => v);
        });

        final now = DateTime.now();
        _memoryCachedRates = rates;
        _memoryCachedTime = now;

        return CurrencyFetchResult(
          rates: rates,
          updatedAt: now,
          isFromCache: false,
        );
      }
    } catch (_) {}

    // 2순위(폴백): Open ER API (USD 기준)
    try {
      final uri = Uri.parse('https://open.er-api.com/v6/latest/USD');
      final response = await http.get(uri).timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final rawRates = data['rates'] as Map<String, dynamic>? ?? {};
        final Map<String, double> rates = {'USD': 1.0};
        rawRates.forEach((k, v) {
          if (v is num) rates[k] = v.toDouble();
        });

        defaultUsdRates.forEach((k, v) {
          rates.putIfAbsent(k, () => v);
        });

        final now = DateTime.now();
        _memoryCachedRates = rates;
        _memoryCachedTime = now;

        return CurrencyFetchResult(
          rates: rates,
          updatedAt: now,
          isFromCache: false,
        );
      }
    } catch (_) {}

    // 3순위(최종 폴백): 기존 메모리 캐시 또는 내장 기본 환율 반환
    if (_memoryCachedRates != null) {
      return CurrencyFetchResult(
        rates: _memoryCachedRates!,
        updatedAt: _memoryCachedTime ?? DateTime.now(),
        isFromCache: true,
      );
    }

    return CurrencyFetchResult(
      rates: defaultUsdRates,
      updatedAt: DateTime.now(),
      isFromCache: true,
    );
  }
}

class CurrencyFetchResult {
  final Map<String, double> rates;
  final DateTime updatedAt;
  final bool isFromCache;

  const CurrencyFetchResult({
    required this.rates,
    required this.updatedAt,
    required this.isFromCache,
  });
}
