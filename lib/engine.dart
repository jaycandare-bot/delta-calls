import 'dart:math' as math;

import 'indicators.dart';
import 'models.dart';
import 'series.dart';
import 'strategies.dart';

/// Trade plans the backtest can simulate.
const int kPlanFull = 0; // all-in, all-out: stop or +target%
const int kPlanSafe = 1; // 50% off at +1R, stop to entry, rest to +target%

/// User-adjustable scan parameters.
class ScanParams {
  double targetPct; // profit target in %
  double maxStopPct; // calls with a wider stop are ignored
  int maxHoldHours; // backtest: close the trade after this many hours
  double feePct; // backtest: round-trip fees + slippage in %
  int freshBars; // a 1h signal counts as live for this many closed 1h bars
  int fresh15Bars; // a 15m signal counts as live for this many closed 15m bars
  double minTurnoverUsd; // skip coins with less 24h volume
  bool includeShorts;
  bool onlyProven; // only strategies with a positive backtest
  bool use15m; // also scan 15m sniper entries
  int plan; // kPlanFull or kPlanSafe

  ScanParams({
    this.targetPct = 8,
    this.maxStopPct = 6,
    this.maxHoldHours = 96,
    this.feePct = 0.1,
    this.freshBars = 3,
    this.fresh15Bars = 4,
    this.minTurnoverUsd = 250000,
    this.includeShorts = true,
    this.onlyProven = false,
    this.use15m = true,
    this.plan = kPlanSafe,
  });

  Map<String, dynamic> toJson() => {
        'targetPct': targetPct,
        'maxStopPct': maxStopPct,
        'minTurnoverUsd': minTurnoverUsd,
        'includeShorts': includeShorts,
        'onlyProven': onlyProven,
        'use15m': use15m,
        'plan': plan,
      };

  void loadJson(Map j) {
    targetPct = toDouble(j['targetPct']) ?? targetPct;
    maxStopPct = toDouble(j['maxStopPct']) ?? maxStopPct;
    minTurnoverUsd = toDouble(j['minTurnoverUsd']) ?? minTurnoverUsd;
    final s = j['includeShorts'];
    if (s is bool) includeShorts = s;
    final p = j['onlyProven'];
    if (p is bool) onlyProven = p;
    final m = j['use15m'];
    if (m is bool) use15m = m;
    final pl = toDouble(j['plan']);
    if (pl != null) plan = pl.toInt() == kPlanFull ? kPlanFull : kPlanSafe;
  }
}

String statsKey(String strategy, Side side, String tf, int plan) => '$strategy-${side.name}-$tf-$plan';

class TradeResult {
  final double r;
  final bool win; // full plan: hit target. safe plan: reached +1R
  final bool loss; // stopped out before any profit was taken
  const TradeResult(this.r, this.win, this.loss);
}

class SimResult {
  final TradeResult full;
  final TradeResult safe;
  const SimResult(this.full, this.safe);
}

/// Simulates one signal forward under both trade plans. Returns null when
/// there are not enough bars after the signal to finish the trade.
/// Conservative: when the stop and a profit level are inside the same candle,
/// the stop is assumed to have been hit first.
SimResult? simulate(CoinSeries s, Signal sig, ScanParams p) {
  final hold = (p.maxHoldHours * 3600) ~/ s.barSec;
  if (sig.index + hold > s.n - 1) return null;
  final entry = sig.entry;
  final risk = (entry - sig.stop).abs();
  if (risk <= 0) return null;
  final isLong = sig.side == Side.long;
  final dir = isLong ? 1.0 : -1.0;
  final target = entry * (1 + dir * p.targetPct / 100);
  final targetR = (target - entry).abs() / risk;
  final oneR = entry + dir * risk;
  final feeR = entry * p.feePct / 100 / risk;
  final last = sig.index + hold;

  bool hitStop(int k, double level) => isLong ? s.l[k] <= level : s.h[k] >= level;
  bool hitUp(int k, double level) => isLong ? s.h[k] >= level : s.l[k] <= level;
  double rAt(double price) => dir * (price - entry) / risk;

  // --- full plan
  TradeResult? full;
  for (var k = sig.index + 1; k <= last; k++) {
    if (hitStop(k, sig.stop)) {
      full = TradeResult(-1 - feeR, false, true);
      break;
    }
    if (hitUp(k, target)) {
      full = TradeResult(targetR - feeR, true, false);
      break;
    }
  }
  full ??= TradeResult(rAt(s.c[last]) - feeR, false, false);

  // --- safe plan: half off at +1R, stop to breakeven
  TradeResult? safe;
  var partialBar = -1;
  for (var k = sig.index + 1; k <= last; k++) {
    if (hitStop(k, sig.stop)) {
      safe = TradeResult(-1 - feeR, false, true);
      break;
    }
    if (hitUp(k, oneR)) {
      partialBar = k;
      break;
    }
  }
  if (safe == null && partialBar < 0) {
    safe = TradeResult(rAt(s.c[last]) - feeR, false, false);
  }
  if (safe == null) {
    double rest = rAt(s.c[last]);
    if (hitUp(partialBar, target)) {
      rest = targetR;
    } else if (!hitStop(partialBar, entry)) {
      for (var k = partialBar + 1; k <= last; k++) {
        if (hitStop(k, entry)) {
          rest = 0;
          break;
        }
        if (hitUp(k, target)) {
          rest = targetR;
          break;
        }
      }
    } else {
      rest = 0;
    }
    safe = TradeResult(0.5 * 1 + 0.5 * rest - feeR, true, false);
  }
  return SimResult(full, safe);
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

void _backtest(CoinSeries s, List<Signal> sigs, ScanParams p, Map<String, StratStats> stats) {
  for (final sig in sigs) {
    final res = simulate(s, sig, p);
    if (res == null) continue;
    stats
        .putIfAbsent(statsKey(sig.strategy, sig.side, sig.tf, kPlanFull), () => StratStats())
        .add(res.full.r, res.full.win, res.full.loss);
    stats
        .putIfAbsent(statsKey(sig.strategy, sig.side, sig.tf, kPlanSafe), () => StratStats())
        .add(res.safe.r, res.safe.win, res.safe.loss);
  }
}

/// Runs every strategy over one coin's history (1h, plus 15m sniper entries),
/// backtests the signals and keeps the ones that fired in the last few candles.
CoinAnalysis? analyzeCoin(Ticker t, List<Candle> raw, List<Candle> raw15, int nowSec,
    Map<int, int> btcMap, ScanParams p) {
  final closed = raw.where((x) => x.time + 3600 <= nowSec).toList();
  if (closed.length < 60) return null;
  final s = CoinSeries.build(closed);
  final n = s.n;
  final sigs = runStrategies(s, btcMap, p.maxStopPct);

  final stats = <String, StratStats>{};
  _backtest(s, sigs, p, stats);
  final recent = sigs.where((x) => x.index >= n - p.freshBars).toList();

  // 15m sniper entries, only in the direction of the 4h trend
  if (p.use15m) {
    final closed15 = raw15.where((x) => x.time + 900 <= nowSec).toList();
    if (closed15.length >= kWarmup + 20) {
      final gate = <int, int>{for (var i = 0; i < n; i++) s.b[i].time: s.htf[i]};
      final s15 = CoinSeries.build(closed15, barSec: 900, htfSec: 3600);
      final sigs15 = runStrategies(s15, btcMap, p.maxStopPct, tf: '15m', gate: gate, only: k15mStrategies);
      _backtest(s15, sigs15, p, stats);
      recent.addAll(sigs15.where((x) => x.index >= s15.n - p.fresh15Bars));
    }
  }

  final price = t.price > 0 ? t.price : s.c[n - 1];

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

/// London (07-10 UTC) or New York (13-16 UTC) open: the most active hours.
bool inActiveSession(int time) {
  final h = DateTime.fromMillisecondsSinceEpoch(time * 1000, isUtc: true).hour;
  return (h >= 7 && h < 10) || (h >= 13 && h < 16);
}

/// Turns the fresh signals of one coin into at most one live call, using the
/// pooled backtest of every strategy across all scanned coins.
TradeCall? buildCall(CoinReport r, Map<String, StratStats> pooled, ScanParams p, int btcNow, int nowSec) {
  TradeCall? best;
  final sides = p.includeShorts ? const [Side.long, Side.short] : const [Side.long];
  final otherSides = <Side>{};
  for (final sg in r.recent) {
    otherSides.add(sg.side);
  }

  for (final side in sides) {
    // latest signal per strategy + timeframe on this side
    final byStrat = <String, Signal>{};
    for (final sg in r.recent) {
      if (sg.side != side) continue;
      final st = pooled[statsKey(sg.strategy, side, sg.tf, p.plan)] ?? StratStats();
      if (p.onlyProven && !st.hasEdge) continue;
      final k = '${sg.strategy}-${sg.tf}';
      final prev = byStrat[k];
      if (prev == null || sg.time > prev.time) byStrat[k] = sg;
    }
    if (byStrat.isEmpty) continue;

    final sources = <CallSource>[
      for (final sg in byStrat.values)
        CallSource(strategyById(sg.strategy), sg,
            pooled[statsKey(sg.strategy, side, sg.tf, p.plan)] ?? StratStats()),
    ];
    double rank(CallSource c) => c.stats.reliable ? c.stats.avgR : -0.05;
    sources.sort((x, y) {
      final d = rank(y).compareTo(rank(x));
      return d != 0 ? d : y.signal.time.compareTo(x.signal.time);
    });
    final main = sources.first;
    final sig = main.signal;
    final isLong = side == Side.long;
    final entry = sig.entry;
    final stop = sig.stop;
    final target = isLong ? entry * (1 + p.targetPct / 100) : entry * (1 - p.targetPct / 100);
    final oneR = isLong ? entry + (entry - stop) : entry - (stop - entry);
    final price = r.ticker.price;

    // still valid? not stopped out and not already halfway to target
    if (isLong && (price <= stop || price >= entry + 0.5 * (target - entry))) continue;
    if (!isLong && (price >= stop || price <= entry - 0.5 * (entry - target))) continue;
    // with the safe plan, skip calls that already passed the +1R level
    if (p.plan == kPlanSafe && (isLong ? price >= oneR : price <= oneR)) continue;

    final stopPct = sig.stopPct;
    final rr = p.targetPct / stopPct;
    final isBtc = r.symbol.startsWith('BTC');
    final dir = isLong ? 1 : -1;
    final btc = btcNow;
    final session = inActiveSession(sig.time);
    final has15 = sources.any((c) => c.signal.tf == '15m');
    final has1h = sources.any((c) => c.signal.tf == '1h');

    // --- score
    final st = main.stats;
    final evidence = st.reliable ? clamp01((st.avgR + 0.2) / 0.8) * 30 : 12.0;
    final k = sources.length;
    final confluence = (k >= 3 ? 20.0 : (k == 2 ? 12.0 : 0.0)) + (has15 && has1h ? 5.0 : 0.0);
    final htfScore = r.trend == dir ? 15.0 : (r.trend == 0 ? 7.0 : 0.0);
    final btcScore = isBtc ? 7.0 : (btc == dir ? 10.0 : (btc == 0 ? 5.0 : 0.0));
    var maxVol = 1.0;
    for (final s in sources) {
      if (s.signal.volRatio > maxVol) maxVol = s.signal.volRatio;
    }
    final volScore = clamp01((maxVol - 1) / 2) * 10;
    final rrScore = clamp01((rr - 1.3) / 2.7) * 5;
    final sessionScore = session ? 5.0 : 0.0;
    final score = (evidence + confluence + htfScore + btcScore + volScore + rrScore + sessionScore)
        .round()
        .clamp(0, 100)
        .toInt();

    String nameOf(CallSource s) => '${s.info.name} (${s.signal.tf})';

    // --- explanation
    final reasons = <String>[
      for (final s in sources) '${nameOf(s)}: ${s.signal.note}',
      if (r.trend == dir) '4h trend agrees',
      if (!isBtc && btc == dir) 'BTC 4h trend agrees',
      if (k >= 2) '$k strategies agree (confluence)',
      if (has15 && has1h) '15m sniper entry inside a 1h setup',
      if (session) 'Fired during the London / New York open (most active hours)',
    ];
    final warnings = <String>[
      if (r.trend == -dir) '4h trend is against this trade',
      if (!isBtc && btc == -dir) 'BTC 4h trend is against this trade',
      if (!st.reliable) 'Only ${st.n} past trades for ${nameOf(main)} - stats not reliable yet',
      if (st.reliable && st.avgR <= 0)
        '${nameOf(main)} has had no edge on Delta lately (avg ${st.avgR.toStringAsFixed(2)}R)',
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
      ageMin: math.max(0, (nowSec - sig.time - sig.barSec) ~/ 60),
      tf: sig.tf,
      partialPlan: p.plan == kPlanSafe,
      partialAt: oneR,
      sources: sources,
      reasons: reasons,
      warnings: warnings,
    );
    if (best == null || call.score > best.score) best = call;
  }
  return best;
}
