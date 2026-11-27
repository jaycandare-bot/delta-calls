import 'dart:convert';
import 'dart:io';

import 'api.dart';
import 'engine.dart';
import 'models.dart';

/// Keeps candles on the phone so a restart doesn't re-download 80 days of data.
class _DiskCache {
  Directory? _dir;

  Future<Directory?> _folder() async {
    if (_dir != null) return _dir;
    try {
      final d = Directory('${Directory.systemTemp.path}/delta_calls_candles');
      if (!await d.exists()) await d.create(recursive: true);
      _dir = d;
    } catch (_) {
      _dir = null;
    }
    return _dir;
  }

  String _name(String symbol) => symbol.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_');

  Future<List<Candle>?> read(String symbol) async {
    try {
      final d = await _folder();
      if (d == null) return null;
      final f = File('${d.path}/${_name(symbol)}.json');
      if (!await f.exists()) return null;
      final j = jsonDecode(await f.readAsString());
      if (j is! List) return null;
      final out = <Candle>[];
      for (final r in j) {
        if (r is List && r.length >= 6) {
          final t = toDouble(r[0]);
          final o = toDouble(r[1]);
          final h = toDouble(r[2]);
          final l = toDouble(r[3]);
          final c = toDouble(r[4]);
          final v = toDouble(r[5]);
          if (t == null || o == null || h == null || l == null || c == null || v == null) continue;
          out.add(Candle(t.toInt(), o, h, l, c, v));
        }
      }
      return out;
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String symbol, List<Candle> candles) async {
    try {
      final d = await _folder();
      if (d == null) return;
      final rows = [
        for (final c in candles) [c.time, c.open, c.high, c.low, c.close, c.volume]
      ];
      await File('${d.path}/${_name(symbol)}.json').writeAsString(jsonEncode(rows));
    } catch (_) {}
  }
}

class ScanResult {
  final DateTime at;
  final List<Ticker> tickers; // perpetuals that passed the volume filter
  final List<CoinReport> reports; // coins that were analysed
  final Map<String, StratStats> pooled; // backtest per strategy-side
  final List<TradeCall> calls; // live calls, best first
  final int btcTrend;
  final Ticker? btc;
  final int failed;
  final int scanned;
  final int plan; // trade plan used for the stats
  final bool use15m;

  const ScanResult({
    required this.at,
    required this.tickers,
    required this.reports,
    required this.pooled,
    required this.calls,
    required this.btcTrend,
    required this.btc,
    required this.failed,
    required this.scanned,
    required this.plan,
    required this.use15m,
  });

  StratStats stats(String strategy, Side side, String tf) =>
      pooled[statsKey(strategy, side, tf, plan)] ?? StratStats();

  /// Both sides and both timeframes together.
  StratStats statsAll(String strategy) {
    final s = StratStats();
    for (final tf in const ['1h', '15m']) {
      s.merge(stats(strategy, Side.long, tf));
      s.merge(stats(strategy, Side.short, tf));
    }
    return s;
  }

  int get totalTrades {
    var t = 0;
    pooled.forEach((k, v) {
      if (k.endsWith('-$plan')) t += v.n;
    });
    return t;
  }
}

typedef Progress = void Function(int done, int total);

class Scanner {
  final DeltaApi api = DeltaApi();
  final Map<String, List<Candle>> _cache = {};
  final _DiskCache _disk = _DiskCache();

  static const int _bars = 1999; // Delta returns max 2000 candles per call

  /// Full history on the first scan, then only the newest candles.
  Future<List<Candle>> _history(String symbol, int nowSec, {String res = '1h', int barSec = 3600}) async {
    final key = res == '1h' ? symbol : '${symbol}_$res';
    var cached = _cache[key];
    cached ??= await _disk.read(key);
    if (cached == null || cached.isEmpty || cached.last.time < nowSec - 1000 * barSec) {
      final fresh = await api.candles(symbol, res, nowSec - _bars * barSec, nowSec);
      _cache[key] = fresh;
      await _disk.write(key, fresh);
      return fresh;
    }
    final from = cached.last.time - 3 * barSec;
    final add = await api.candles(symbol, res, from, nowSec);
    if (add.isEmpty) {
      _cache[key] = cached;
      return cached;
    }
    final firstNew = add.first.time;
    final merged = <Candle>[
      for (final c in cached)
        if (c.time < firstNew) c,
      ...add,
    ];
    final cut = nowSec - 2000 * barSec;
    merged.removeWhere((c) => c.time < cut);
    final grew = merged.isNotEmpty && merged.last.time != cached.last.time;
    _cache[key] = merged;
    if (grew) await _disk.write(key, merged); // only when a new candle arrived
    return merged;
  }

  Future<ScanResult> run(ScanParams p, Progress onProgress) async {
    final tickers = await api.perpetualTickers();
    if (tickers.isEmpty) {
      throw ApiError('Delta returned no perpetual contracts. Try again in a minute.');
    }
    final universe = tickers.where((t) => t.turnoverUsd >= p.minTurnoverUsd).toList()
      ..sort((a, b) => b.turnoverUsd.compareTo(a.turnoverUsd));
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    Ticker? btc;
    for (final t in tickers) {
      if (t.symbol == 'BTCUSD') btc = t;
    }

    var failed = 0;
    var done = 0;
    final total = universe.length + 1;
    onProgress(0, total);

    // BTC first: its 4h trend is used as a filter for every other coin
    var btcMap = <int, int>{};
    if (btc != null) {
      try {
        btcMap = btcTrendMap(await _history(btc.symbol, nowSec), nowSec);
      } catch (_) {
        failed++;
      }
    }
    done++;
    onProgress(done, total);
    var btcNow = 0;
    if (btcMap.isNotEmpty) {
      var lastT = -1;
      btcMap.forEach((t, v) {
        if (t > lastT) {
          lastT = t;
          btcNow = v;
        }
      });
    }

    final reports = <CoinReport>[];
    final pooled = <String, StratStats>{};
    var next = 0;

    Future<void> worker() async {
      while (next < universe.length) {
        final t = universe[next++];
        try {
          final raw = await _history(t.symbol, nowSec);
          final raw15 = p.use15m
              ? await _history(t.symbol, nowSec, res: '15m', barSec: 900)
              : const <Candle>[];
          final a = analyzeCoin(t, raw, raw15, nowSec, btcMap, p);
          if (a != null) {
            reports.add(a.report);
            a.stats.forEach((k, v) {
              pooled.putIfAbsent(k, () => StratStats()).merge(v);
            });
          }
        } catch (_) {
          failed++;
        }
        done++;
        onProgress(done, total);
      }
    }

    await Future.wait(List.generate(4, (_) => worker()));

    final calls = <TradeCall>[];
    for (final r in reports) {
      r.call = buildCall(r, pooled, p, btcNow, nowSec);
      final c = r.call;
      if (c != null) calls.add(c);
    }
    calls.sort((a, b) => b.score.compareTo(a.score));

    return ScanResult(
      at: DateTime.now(),
      tickers: universe,
      reports: reports,
      pooled: pooled,
      calls: calls,
      btcTrend: btcNow,
      btc: btc,
      failed: failed,
      scanned: reports.length,
      plan: p.plan,
      use15m: p.use15m,
    );
  }
}
