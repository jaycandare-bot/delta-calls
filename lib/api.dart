import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'models.dart';

class ApiError implements Exception {
  final String message;
  ApiError(this.message);
  @override
  String toString() => message;
}

/// Public (no API key) market data from Delta Exchange India.
class DeltaApi {
  static const List<String> hosts = [
    'https://api.india.delta.exchange',
    'https://cdn.india.deltaex.org',
  ];

  final HttpClient _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 12)
    ..idleTimeout = const Duration(seconds: 20)
    ..userAgent = 'DeltaCalls/1.0 (Android)';
  int _host = 0;

  Future<dynamic> _get(String path, Map<String, String> query) async {
    Object? lastError;
    for (var attempt = 0; attempt < 4; attempt++) {
      final base = hosts[_host % hosts.length];
      final uri = Uri.parse('$base$path').replace(queryParameters: query.isEmpty ? null : query);
      try {
        final req = await _client.getUrl(uri).timeout(const Duration(seconds: 15));
        req.headers.set(HttpHeaders.acceptHeader, 'application/json');
        final res = await req.close().timeout(const Duration(seconds: 25));
        final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 25));
        if (res.statusCode == 429) {
          final wait = int.tryParse(res.headers.value('x-rate-limit-reset') ?? '') ?? 1500;
          await Future<void>.delayed(Duration(milliseconds: wait.clamp(300, 10000).toInt()));
          lastError = 'rate limited';
          continue;
        }
        if (res.statusCode >= 500) {
          lastError = 'server error ${res.statusCode}';
          _host++;
        } else if (res.statusCode != 200) {
          final short = body.length > 160 ? body.substring(0, 160) : body;
          throw ApiError('Delta API ${res.statusCode}: $short');
        } else {
          final decoded = jsonDecode(body);
          if (decoded is Map) {
            if (decoded['success'] == false) {
              throw ApiError('Delta API error: ${decoded['error'] ?? decoded}');
            }
            return decoded['result'];
          }
          return decoded;
        }
      } on ApiError {
        rethrow;
      } on SocketException catch (e) {
        lastError = e.message;
        _host++;
      } on TimeoutException {
        lastError = 'timeout';
        _host++;
      } on HandshakeException catch (e) {
        lastError = e.message;
        _host++;
      } on HttpException catch (e) {
        lastError = e.message;
        _host++;
      } on FormatException {
        lastError = 'bad response';
        _host++;
      }
      await Future<void>.delayed(Duration(milliseconds: 500 * (attempt + 1)));
    }
    throw ApiError('Could not reach Delta Exchange ($lastError). Check your internet.');
  }

  /// All live perpetual futures tickers.
  Future<List<Ticker>> perpetualTickers() async {
    final r = await _get('/v2/tickers', {'contract_types': 'perpetual_futures'});
    final out = <Ticker>[];
    if (r is List) {
      for (final t in r) {
        if (t is Map) {
          final tk = Ticker.fromJson(t);
          if (tk != null) out.add(tk);
        }
      }
    }
    return out;
  }

  /// OHLCV candles, oldest first. Delta returns at most 2000 per call.
  Future<List<Candle>> candles(String symbol, String resolution, int start, int end) async {
    final r = await _get('/v2/history/candles', {
      'resolution': resolution,
      'symbol': symbol,
      'start': '$start',
      'end': '$end',
    });
    final out = <Candle>[];
    if (r is List) {
      for (final c in r) {
        if (c is! Map) continue;
        var t = toDouble(c['time'])?.toInt();
        final o = toDouble(c['open']);
        final h = toDouble(c['high']);
        final l = toDouble(c['low']);
        final cl = toDouble(c['close']);
        final v = toDouble(c['volume']) ?? 0;
        if (t == null || o == null || h == null || l == null || cl == null) continue;
        if (o <= 0 || h <= 0 || l <= 0 || cl <= 0) continue;
        if (t > 100000000000) t = t ~/ 1000; // milliseconds -> seconds
        out.add(Candle(t, o, h, l, cl, v));
      }
    }
    out.sort((a, b) => a.time.compareTo(b.time));
    // drop duplicate timestamps
    final dedup = <Candle>[];
    for (final c in out) {
      if (dedup.isEmpty || dedup.last.time != c.time) {
        dedup.add(c);
      } else {
        dedup[dedup.length - 1] = c;
      }
    }
    return dedup;
  }
}
