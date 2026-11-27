import 'dart:math' as math;

import 'indicators.dart';
import 'models.dart';
import 'series.dart';
import 'strategies.dart';

/// User-adjustable scan parameters.
class ScanParams {
  double targetPct; // profit target in %
  double maxStopPct; // calls with a wider stop are ignored
  int maxHoldBars; // backtest: close the trade after this many 1h bars
  double feePct; // backtest: round-trip fees + slippage in %
  int freshBars; // a signal counts as live for this many closed 1h bars
  double minTurnoverUsd; // skip coins with less 24h volume
  bool includeShorts;
  bool onlyProven; // only strategies with a positive backtest

  ScanParams({
    this.targetPct = 8,
    this.maxStopPct = 6,
    this.maxHoldBars = 96,
    this.feePct = 0.1,
    this.freshBars = 3,
    this.minTurnoverUsd = 250000,
    this.includeShorts = true,
    this.onlyProven = false,
  });

  Map<String, dynamic> toJson() => {
        'targetPct': targetPct,
        'maxStopPct': maxStopPct,
        'minTurnoverUsd': minTurnoverUsd,
        'includeShorts': includeShorts,
        'onlyProven': onlyProven,
      };

  void loadJson(Map j) {
    targetPct = toDouble(j['targetPct']) ?? targetPct;
    maxStopPct = toDouble(j['maxStopPct']) ?? maxStopPct;
    minTurnoverUsd = toDouble(j['minTurnoverUsd']) ?? minTurnoverUsd;
    final s = j['includeShorts'];
    if (s is bool) includeShorts = s;
    final p = j['onlyProven'];
    if (p is bool) onlyProven = p;
  }
}

String statsKey(String strategy, Side side) => '$strategy-${side.name}';

class TradeResult {
  final double r;
  final bool win;
  final bool loss;
  const TradeResult(this.r, this.win, this.loss);
}

/// Simulates one signal forward. Returns null when there are not enough bars
/// after the signal to finish the trade.
/// Conservative: if stop and target are both inside one candle, it is a loss.
TradeResult? simulate(CoinSeries s, Signal sig, ScanParams p) {
  if (sig.index + p.maxHoldBars > s.n - 1) return null;
  final entry = sig.entry;
  final risk = (entry - sig.stop).abs();
  if (risk <= 0) return null;
  final isLong = sig.side == Side.long;
  final target = isLong ? entry * (1 + p.targetPct / 100) : entry * (1 - p.targetPct / 100);
  final feeR = entry * p.feePct / 100 / risk;
  final last = sig.index + p.maxHoldBars;
  for (var k = sig.index + 1; k <= last; k++) {
    if (isLong) {
      if (s.l[k] <= sig.stop) return TradeResult(-1 - feeR, false, true);
      if (s.h[k] >= target) return TradeResult((target - entry) / risk - feeR, true, false);
    } else {
      if (s.h[k] >= sig.stop) return TradeResult(-1 - feeR, false, true);
      if (s.l[k] <= target) return TradeResult((entry - target) / risk - feeR, true, false);
    }
  }
  final exit = s.c[last];
  final r = isLong ? (exit - entry) / risk : (entry - exit) / risk;
  return TradeResult(r - feeR, false, false);
}

/// 4h trend of BTC at every 1h bar time.
Map<int, int> btcTrendMap(List<Candle> raw, int nowSec) {
  final closed = raw.where((x) => x.time + 3600 <= nowSec).toList();
  final out = <int, int>{};
  if (closed.length < 60) return out;
  final s = CoinSeries.build(closed);
  for (var i = 0; i < s.n; i++) {
    out[s.b[i].time] = s.htf[i];
  }
  return out;
}

class CoinAnalysis {
  final CoinReport report;
  final Map<String, StratStats> stats;
  const CoinAnalysis(this.report, this.stats);
}

/// Runs every strategy over one coin's history, backtests the signals and
/// keeps the ones that fired in the last few closed candles.
CoinAnalysis? analyzeCoin(Ticker t, List<Candle> raw, int nowSec, Map<int, int> btcMap, ScanParams p) {
  final closed = raw.where((x) => x.time + 3600 <= nowSec).toList();
  if (closed.length < 60) return null;
  final s = CoinSeries.build(closed);
  final n = s.n;
  final sigs = runStrategies(s, btcMap, p.maxStopPct);

  final stats = <String, StratStats>{};
  for (final sig in sigs) {
    final res = simulate(s, sig, p);
    if (res == null) continue;
    stats.putIfAbsent(statsKey(sig.strategy, sig.side), () => StratStats()).add(res.r, res.win, res.loss);
  }

  final price = t.price > 0 ? t.price : s.c[n - 1];
  final recent = sigs.where((x) => x.index >= n - p.freshBars).toList();

  // daily ranges over the last 14 complete days
  final days = resample(closed, 86400).where((d) => d.time + 86400 <= nowSec).toList();
  final lastDays = days.length > 14 ? days.sublist(days.length - 14) : days;
  final ranges = <double>[for (final d in lastDays) if (d.open > 0) (d.high - d.low) / d.open * 100];
  final adr = mean(ranges);
  final bigDays = ranges.where((r) => r >= p.targetPct).length;

  double change = t.change24h ?? double.nan;
  if (change.isNaN) {
    change = n > 25 && s.c[n - 25] > 0 ? (price / s.c[n - 25] - 1) * 100 : 0.0;
  }
  final a = s.atr14[n - 1];
  final chart = s.c.sublist(math.max(0, n - 72)).toList()..add(price);

  final report = CoinReport(
    ticker: t,
    lastIndex: n - 1,
    change24h: change,
    atrPct: a.isNaN ? 0 : a / price * 100,
    adrPct: adr,
    bigDays: bigDays,
    daysCounted: ranges.length,
    volRatio: s.volRatio(n - 1),
    rsi1h: s.rsi14[n - 1],
    trend: s.htf[n - 1],
    chart: chart,
    recent: recent,
  );
  return CoinAnalysis(report, stats);
}

/// Turns the fresh signals of one coin into at most one live call, using the
/// pooled backtest of every strategy across all scanned coins.
TradeCall? buildCall(CoinReport r, Map<String, StratStats> pooled, ScanParams p, int btcNow) {
  TradeCall? best;
  final sides = p.includeShorts ? const [Side.long, Side.short] : const [Side.long];
  final otherSides = <Side>{};
  for (final sg in r.recent) {
    otherSides.add(sg.side);
  }

  for (final side in sides) {
    // latest signal per strategy on this side
    final byStrat = <String, Signal>{};
    for (final sg in r.recent) {
      if (sg.side != side) continue;
      final st = pooled[statsKey(sg.strategy, side)] ?? StratStats();
      if (p.onlyProven && !st.hasEdge) continue;
      final prev = byStrat[sg.strategy];
      if (prev == null || sg.index > prev.index) byStrat[sg.strategy] = sg;
    }
    if (byStrat.isEmpty) continue;

    final sources = <CallSource>[
      for (final sg in byStrat.values)
        CallSource(strategyById(sg.strategy), sg, pooled[statsKey(sg.strategy, side)] ?? StratStats()),
    ];
    double rank(CallSource c) => c.stats.reliable ? c.stats.avgR : -0.05;
    sources.sort((x, y) {
      final d = rank(y).compareTo(rank(x));
      return d != 0 ? d : y.signal.index.compareTo(x.signal.index);
    });
    final main = sources.first;
    final sig = main.signal;
    final isLong = side == Side.long;
    final entry = sig.entry;
    final stop = sig.stop;
    final target = isLong ? entry * (1 + p.targetPct / 100) : entry * (1 - p.targetPct / 100);
    final price = r.ticker.price;

    // still valid? not stopped out and not already halfway to target
    if (isLong && (price <= stop || price >= entry + 0.5 * (target - entry))) continue;
    if (!isLong && (price >= stop || price <= entry - 0.5 * (entry - target))) continue;

    final stopPct = sig.stopPct;
    final rr = p.targetPct / stopPct;
    final isBtc = r.symbol.startsWith('BTC');
    final dir = isLong ? 1 : -1;
    final btc = btcNow;

    // --- score
    final st = main.stats;
    final evidence = st.reliable ? clamp01((st.avgR + 0.2) / 0.8) * 35 : 14.0;
    final k = sources.length;
    final confluence = k >= 3 ? 25.0 : (k == 2 ? 15.0 : 0.0);
    final htfScore = r.trend == dir ? 15.0 : (r.trend == 0 ? 7.0 : 0.0);
    final btcScore = isBtc ? 7.0 : (btc == dir ? 10.0 : (btc == 0 ? 5.0 : 0.0));
    var maxVol = 1.0;
    for (final s in sources) {
      if (s.signal.volRatio > maxVol) maxVol = s.signal.volRatio;
    }
    final volScore = clamp01((maxVol - 1) / 2) * 10;
    final rrScore = clamp01((rr - 1.3) / 2.7) * 5;
    final score = (evidence + confluence + htfScore + btcScore + volScore + rrScore).round().clamp(0, 100).toInt();

    // --- explanation
    final reasons = <String>[
      for (final s in sources) '${s.info.name}: ${s.signal.note}',
      if (r.trend == dir) '4h trend agrees',
      if (!isBtc && btc == dir) 'BTC 4h trend agrees',
      if (k >= 2) '$k strategies agree (confluence)',
    ];
    final warnings = <String>[
      if (r.trend == -dir) '4h trend is against this trade',
      if (!isBtc && btc == -dir) 'BTC 4h trend is against this trade',
      if (!st.reliable) 'Only ${st.n} past trades for ${main.info.name} - stats not reliable yet',
      if (st.reliable && st.avgR <= 0) '${main.info.name} has had no edge on Delta lately (avg ${st.avgR.toStringAsFixed(2)}R)',
      if (otherSides.length > 1) 'Opposite signal also fired on this coin - mixed picture',
      if (isLong && sig.rsi > 75) 'RSI ${sig.rsi.round()} - overbought at entry',
      if (!isLong && sig.rsi < 25) 'RSI ${sig.rsi.round()} - oversold at entry',
      if (r.adrPct > 0 && r.adrPct < p.targetPct / 2)
        'Avg daily range is ${r.adrPct.toStringAsFixed(1)}% - a ${p.targetPct.toStringAsFixed(0)}% move may take days',
    ];

    final call = TradeCall(
      symbol: r.symbol,
      side: side,
      score: score,
      price: price,
      entry: entry,
      stop: stop,
      target: target,
      stopPct: stopPct,
      targetPct: p.targetPct,
      rr: rr,
      hoursAgo: r.lastIndex - sig.index,
      sources: sources,
      reasons: reasons,
      warnings: warnings,
    );
    if (best == null || call.score > best.score) best = call;
  }
  return best;
}
