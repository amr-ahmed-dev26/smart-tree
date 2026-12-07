import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class WeatherSummary {
  final double precipitationMm;
  final int precipitationProbability; // %
  final double? maxTempC;

  /// التبخر المرجعي ET0 (FAO-56) بالمليمتر في اليوم.
  final double? et0Mm;

  const WeatherSummary({
    required this.precipitationMm,
    required this.precipitationProbability,
    this.maxTempC,
    this.et0Mm,
  });

  /// مطر متوقع النهارده؟ (حدود بسيطة، غيّرها لو عايز)
  bool get rainExpected => precipitationMm >= 2 || precipitationProbability >= 60;
}

class _Cached {
  final DateTime at;
  final WeatherSummary? value;
  _Cached(this.at, this.value);
}

/// توقعات الطقس من Open-Meteo (مجانية ومن غير مفتاح).
/// لو الخدمة وقعت بنرجع null والتطبيق بيكمل من غير قرار الطقس.
class WeatherService {
  WeatherService._();
  static final WeatherService instance = WeatherService._();

  final Map<String, _Cached> _cache = {};

  Future<WeatherSummary?> today(double lat, double lon) async {
    final key = '${lat.toStringAsFixed(2)},${lon.toStringAsFixed(2)}';
    final hit = _cache[key];
    if (hit != null && DateTime.now().difference(hit.at).inMinutes < 30) {
      return hit.value;
    }
    WeatherSummary? result;
    try {
      final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': lat.toStringAsFixed(4),
        'longitude': lon.toStringAsFixed(4),
        'daily':
        'precipitation_sum,precipitation_probability_max,temperature_2m_max,et0_fao_evapotranspiration',
        'forecast_days': '1',
        'timezone': 'auto',
      });
      final res = await http.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final daily =
        (jsonDecode(res.body) as Map<String, dynamic>)['daily'] as Map?;
        double? first(String k) {
          final list = daily?[k] as List?;
          final v = (list == null || list.isEmpty) ? null : list.first;
          return v is num ? v.toDouble() : null;
        }

        result = WeatherSummary(
          precipitationMm: first('precipitation_sum') ?? 0,
          precipitationProbability:
          (first('precipitation_probability_max') ?? 0).round(),
          maxTempC: first('temperature_2m_max'),
          et0Mm: first('et0_fao_evapotranspiration'),
        );
      }
    } catch (e) {
      debugPrint('Weather unavailable: $e');
    }
    _cache[key] = _Cached(DateTime.now(), result);
    return result;
  }
}