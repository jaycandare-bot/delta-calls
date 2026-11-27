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
  });

  StratStats stats(String strategy, Side side) => pooled[statsKey(strategy, side)] ?? StratStats();

  StratStats statsBoth(String strategy) {
    final s = StratStats();
    s.merge(stats(strategy, Side.long));
    s.merge(stats(strategy, Side.short));
    return s;
  }

  int get totalTrades {
    var t = 0;
    for (final s in pooled.values) {
      t += s.n;
    }
    return t;
  }
}

typedef Progress = void Function(int done, int total);

class Scanner {
  final DeltaApi api = DeltaApi();
  final Map<String, List<Candle>> _cache = {};
  final _DiskCache _disk = _DiskCache();

  static const int _hours = 1999; // Delta returns max 2000 candles per call

  /// Full history on the first scan, then only the newest candles.
  Future<List<Candle>> _history(String symbol, int nowSec) async {
    var cached = _cache[symbol];
    cached ??= await _disk.read(symbol);
    if (cached == null || cached.isEmpty || cached.last.time < nowSec - 1000 * 3600) {
      final fresh = await api.candles(symbol, '1h', nowSec - _hours * 3600, nowSec);
      _cache[symbol] = fresh;
      await _disk.write(symbol, fresh);
      return fresh;
    }
    final from = cached.last.time - 3 * 3600;
    final add = await api.candles(symbol, '1h', from, nowSec);
    if (add.isEmpty) {
      _cache[symbol] = cached;
      return cached;
    }
    final firstNew = add.first.time;
    final merged = <Candle>[
      for (final c in cached)
        if (c.time < firstNew) c,
      ...add,
    ];
    final cut = nowSec - 2000 * 3600;
    merged.removeWhere((c) => c.time < cut);
    final grew = merged.isNotEmpty && merged.last.time != cached.last.time;
    _cache[symbol] = merged;
    if (grew) await _disk.write(symbol, merged); // only when a new hour arrived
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
          final a = analyzeCoin(t, raw, nowSec, btcMap, p);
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
      r.call = buildCall(r, pooled, p, btcNow);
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
    );
  }
}
