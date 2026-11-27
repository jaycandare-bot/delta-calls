import 'indicators.dart';
import 'models.dart';
import 'series.dart';

/// Every strategy the scanner runs. All rules are evaluated on CLOSED 1h
/// candles only, so a signal never repaints once shown.
const List<StrategyInfo> kStrategies = [
  StrategyInfo('sweep', 'Liquidity Sweep', 'Institutional',
      'Price runs the stops below equal lows (or above equal highs), then closes back inside on volume. ICT "turtle soup" / stop hunt.',
      false),
  StrategyInfo('ob', 'Order Block Retest', 'Institutional',
      'After a break of structure with displacement, price returns to the last opposite candle before the move (the order block) and rejects it.',
      false),
  StrategyInfo('fvg', 'Fair Value Gap Retest', 'Institutional',
      'A strong candle leaves a 3-candle imbalance (FVG). Price comes back into the gap and rejects it.',
      false),
  StrategyInfo('ote', 'Structure Break + OTE', 'Institutional',
      'Price breaks the last swing (BOS / CHoCH), then pulls back into the 62-79% Fibonacci "optimal trade entry" zone of that impulse.',
      false),
  StrategyInfo('spring', 'Wyckoff Spring / Upthrust', 'Institutional',
      'In a sideways range, price fakes out below the range low (spring) or above the high (upthrust) on volume and closes back inside.',
      false),
  StrategyInfo('donchian', '4h Range Breakout', 'Classic',
      'A 4h candle closes beyond the 20-bar 4h high/low with the long-term trend (turtle breakout). Stop 2x 4h ATR.',
      true),
  StrategyInfo('squeeze', 'Squeeze Breakout', 'Classic',
      'Bollinger width is in the tightest 15% of the last 100 bars, then price breaks the 20-bar range on volume.',
      true),
  StrategyInfo('ignition', 'Volume Ignition', 'Classic',
      'After a quiet day, one candle prints 3x normal volume with a large body closing near its extreme.',
      true),
  StrategyInfo('pullback', 'EMA Trend Pullback', 'Classic',
      '4h and 1h trends agree (EMA 20 > 50 > 200), price dips into the 20-50 EMA zone and prints an engulfing or pin bar.',
      true),
  StrategyInfo('divergence', 'RSI Divergence', 'Classic',
      'Price makes a lower low but RSI makes a higher low (or the reverse at highs) with RSI in the oversold/overbought zone.',
      false),
  StrategyInfo('flag', 'Bull / Bear Flag', 'Pattern',
      'A sharp pole of 3.5+ ATR, a shallow flag holding at least half the pole, then a breakout of the flag on volume.',
      true),
  StrategyInfo('double', 'Double Bottom / Top', 'Pattern',
      'Two swing lows (or highs) at the same level, then a close through the neckline between them.',
      false),
];

StrategyInfo strategyById(String id) {
  for (final s in kStrategies) {
    if (s.id == id) return s;
  }
  return kStrategies.first;
}

String fmtLevel(double p) {
  if (p >= 1000) return p.toStringAsFixed(1);
  if (p >= 100) return p.toStringAsFixed(2);
  if (p >= 1) return p.toStringAsFixed(3);
  if (p >= 0.01) return p.toStringAsFixed(4);
  return p.toStringAsFixed(7);
}

/// Strategies that also run on 15m candles (sniper entries).
const Set<String> k15mStrategies = {
  'sweep', 'ob', 'fvg', 'ote', 'squeeze', 'ignition', 'pullback', 'divergence', 'flag', 'double',
};

/// Open time of the last closed 1h bar when a bar of [barSec] that opened at
/// [t] closes. For 1h bars this is t itself.
int hourKey(int t, int barSec) => ((t + barSec) ~/ 3600) * 3600 - 3600;

/// Collects signals and applies the common filters.
class _Emitter {
  final CoinSeries s;
  final Map<int, int> btcMap;
  final double maxStopPct;
  final String tf;
  final Map<int, int>? gate; // 4h trend by hour; 15m signals must agree with it
  final List<Signal> out = [];
  final Map<String, int> _last = {};

  _Emitter(this.s, this.btcMap, this.maxStopPct, this.tf, this.gate);

  void emit(String id, Side side, int i, double stop, String note) {
    final entry = s.c[i];
    if (entry <= 0 || stop.isNaN || stop.isInfinite) return;
    if (side == Side.long && stop >= entry) return;
    if (side == Side.short && stop <= entry) return;
    final sp = (entry - stop).abs() / entry * 100;
    if (sp < 0.25 || sp > maxStopPct) return;
    final htf = s.htf[i];
    if (strategyById(id).trendFollowing) {
      if (side == Side.long && htf < 0) return;
      if (side == Side.short && htf > 0) return;
    }
    final hk = hourKey(s.b[i].time, s.barSec);
    final g = gate;
    if (g != null) {
      final trend4h = g[hk] ?? 0;
      if (side == Side.long && trend4h != 1) return;
      if (side == Side.short && trend4h != -1) return;
    }
    final key = '$id-${side.name}';
    final prev = _last[key];
    if (prev != null && i - prev < 6) return;
    _last[key] = i;
    out.add(Signal(
      strategy: id,
      side: side,
      index: i,
      time: s.b[i].time,
      entry: entry,
      stop: stop,
      note: note,
      volRatio: s.volRatio(i),
      htf: htf,
      btc: btcMap[hk] ?? 0,
      rsi: s.rsi14[i],
      tf: tf,
      barSec: s.barSec,
    ));
  }
}

/// Minimum number of closed bars before any strategy runs.
const int kWarmup = 210;

/// Runs the strategies over the whole history of one coin.
/// For 15m: pass tf '15m', the 4h trend [gate] and [only] = k15mStrategies.
List<Signal> runStrategies(CoinSeries s, Map<int, int> btcMap, double maxStopPct,
    {String tf = '1h', Map<int, int>? gate, Set<String>? only}) {
  final e = _Emitter(s, btcMap, maxStopPct, tf, gate);
  if (s.n < kWarmup + 20) return e.out;
  bool on(String id) => only == null || only.contains(id);
  if (on('sweep')) _sweep(s, e);
  if (on('ob')) _orderBlock(s, e);
  if (on('fvg')) _fvg(s, e);
  if (on('ote')) _ote(s, e);
  if (on('spring')) _spring(s, e);
  if (on('donchian')) _donchian(s, e);
  if (on('squeeze')) _squeeze(s, e);
  if (on('ignition')) _ignition(s, e);
  if (on('pullback')) _pullback(s, e);
  if (on('divergence')) _divergence(s, e);
  if (on('flag')) _flag(s, e);
  if (on('double')) _double(s, e);
  e.out.sort((a, b) => a.index.compareTo(b.index));
  return e.out;
}

double _atr(CoinSeries s, int i) {
  final a = s.atr14[i];
  return (a.isNaN || a <= 0) ? 0 : a;
}

// ---------------------------------------------------------------------------
// 1. Liquidity sweep of equal lows / equal highs
void _sweep(CoinSeries s, _Emitter e) {
  for (var i = kWarmup; i < s.n; i++) {
    final a = _atr(s, i);
    if (a == 0) continue;
    final vr = s.volRatio(i);
    if (vr < 1.2) continue;

    // LONG: sweep of sell-side liquidity (equal lows)
    if (s.l[i] < s.l[i - 1] && s.closeHigh(i) && s.c[i] > s.o[i]) {
      final p = s.lastPl[i - 1];
      double best = double.nan;
      for (var q2 = p; q2 >= 1 && q2 > p - 6; q2--) {
        final j2 = s.pivLo[q2];
        if (j2 < i - 48) break;
        for (var q1 = q2 - 1; q1 >= 0 && q1 > q2 - 6; q1--) {
          final j1 = s.pivLo[q1];
          if (j1 < i - 48) break;
          if ((s.l[j1] - s.l[j2]).abs() > 0.3 * a) continue;
          final level = s.l[j1] < s.l[j2] ? s.l[j1] : s.l[j2];
          // liquidity must still be resting there (not taken before bar i)
          if (minLow(s.b, j2 + 1, i - 1) < level) continue;
          if (s.l[i] < level && s.c[i] > level) {
            if (best.isNaN || level > best) best = level;
          }
        }
      }
      if (!best.isNaN) {
        e.emit('sweep', Side.long, i, s.l[i] - 0.1 * a,
            'Swept equal lows at ${fmtLevel(best)} and closed back above (volume ${vr.toStringAsFixed(1)}x)');
      }
    }

    // SHORT: sweep of buy-side liquidity (equal highs)
    if (s.h[i] > s.h[i - 1] && s.closeLow(i) && s.c[i] < s.o[i]) {
      final p = s.lastPh[i - 1];
      double best = double.nan;
      for (var q2 = p; q2 >= 1 && q2 > p - 6; q2--) {
        final j2 = s.pivHi[q2];
        if (j2 < i - 48) break;
        for (var q1 = q2 - 1; q1 >= 0 && q1 > q2 - 6; q1--) {
          final j1 = s.pivHi[q1];
          if (j1 < i - 48) break;
          if ((s.h[j1] - s.h[j2]).abs() > 0.3 * a) continue;
          final level = s.h[j1] > s.h[j2] ? s.h[j1] : s.h[j2];
          if (maxHigh(s.b, j2 + 1, i - 1) > level) continue;
          if (s.h[i] > level && s.c[i] < level) {
            if (best.isNaN || level < best) best = level;
          }
        }
      }
      if (!best.isNaN) {
        e.emit('sweep', Side.short, i, s.h[i] + 0.1 * a,
            'Swept equal highs at ${fmtLevel(best)} and closed back below (volume ${vr.toStringAsFixed(1)}x)');
      }
    }
  }
}

// ---------------------------------------------------------------------------
// 2. Order block retest
void _orderBlock(CoinSeries s, _Emitter e) {
  var bullOn = false;
  double bullLo = 0, bullHi = 0;
  var bullFrom = 0, bullExp = 0;
  var bearOn = false;
  double bearLo = 0, bearHi = 0;
  var bearFrom = 0, bearExp = 0;

  for (var i = kWarmup; i < s.n; i++) {
    final a = _atr(s, i);
    if (a == 0) continue;

    // --- retests of existing blocks
    if (bullOn && i > bullFrom) {
      if (i > bullExp || s.c[i] < bullLo) {
        bullOn = false;
      } else if (s.l[i] <= bullHi && s.c[i] >= bullLo && s.c[i] > s.o[i] && s.closeHigh(i)) {
        e.emit('ob', Side.long, i, bullLo - 0.15 * a,
            'Rejected bullish order block ${fmtLevel(bullLo)}-${fmtLevel(bullHi)} after a break of structure');
        bullOn = false;
      }
    }
    if (bearOn && i > bearFrom) {
      if (i > bearExp || s.c[i] > bearHi) {
        bearOn = false;
      } else if (s.h[i] >= bearLo && s.c[i] <= bearHi && s.c[i] < s.o[i] && s.closeLow(i)) {
        e.emit('ob', Side.short, i, bearHi + 0.15 * a,
            'Rejected bearish order block ${fmtLevel(bearLo)}-${fmtLevel(bearHi)} after a break of structure');
        bearOn = false;
      }
    }

    // --- new bullish block: close breaks the last swing high with displacement
    final ph = s.lastPh[i - 1];
    if (ph >= 0) {
      final level = s.h[s.pivHi[ph]];
      final displaced = (s.c[i] - s.o[i]) >= a || (s.c[i] - s.c[i - 3]) >= 2 * a;
      if (s.c[i] > level && s.c[i - 1] <= level && displaced) {
        for (var j = i - 1; j >= i - 8; j--) {
          if (s.c[j] < s.o[j]) {
            if (s.c[i] > s.o[j]) {
              bullOn = true;
              bullLo = s.l[j];
              bullHi = s.o[j];
              bullFrom = i;
              bullExp = i + 72;
            }
            break;
          }
        }
      }
    }
    // --- new bearish block
    final pl = s.lastPl[i - 1];
    if (pl >= 0) {
      final level = s.l[s.pivLo[pl]];
      final displaced = (s.o[i] - s.c[i]) >= a || (s.c[i - 3] - s.c[i]) >= 2 * a;
      if (s.c[i] < level && s.c[i - 1] >= level && displaced) {
        for (var j = i - 1; j >= i - 8; j--) {
          if (s.c[j] > s.o[j]) {
            if (s.c[i] < s.o[j]) {
              bearOn = true;
              bearLo = s.o[j];
              bearHi = s.h[j];
              bearFrom = i;
              bearExp = i + 72;
            }
            break;
          }
        }
      }
    }
  }
}

// ---------------------------------------------------------------------------
// 3. Fair value gap retest
void _fvg(CoinSeries s, _Emitter e) {
  var bullOn = false;
  double bullBot = 0, bullTop = 0;
  var bullFrom = 0, bullExp = 0;
  var bearOn = false;
  double bearBot = 0, bearTop = 0;
  var bearFrom = 0, bearExp = 0;

  for (var i = kWarmup; i < s.n; i++) {
    final a = _atr(s, i);
    if (a == 0) continue;

    if (bullOn && i > bullFrom) {
      if (i > bullExp || s.c[i] < bullBot) {
        bullOn = false;
      } else if (s.l[i] <= bullTop && s.c[i] >= bullBot && s.c[i] > s.o[i] && s.closeHigh(i)) {
        final base = s.l[i] < bullBot ? s.l[i] : bullBot;
        e.emit('fvg', Side.long, i, base - 0.2 * a,
            'Bounced from bullish FVG ${fmtLevel(bullBot)}-${fmtLevel(bullTop)}');
        bullOn = false;
      }
    }
    if (bearOn && i > bearFrom) {
      if (i > bearExp || s.c[i] > bearTop) {
        bearOn = false;
      } else if (s.h[i] >= bearBot && s.c[i] <= bearTop && s.c[i] < s.o[i] && s.closeLow(i)) {
        final base = s.h[i] > bearTop ? s.h[i] : bearTop;
        e.emit('fvg', Side.short, i, base + 0.2 * a,
            'Rejected bearish FVG ${fmtLevel(bearBot)}-${fmtLevel(bearTop)}');
        bearOn = false;
      }
    }

    // new gaps (bar i is the third candle)
    final midBody = s.c[i - 1] - s.o[i - 1];
    if (s.l[i] > s.h[i - 2] && midBody >= a && (s.l[i] - s.h[i - 2]) >= 0.25 * a) {
      bullOn = true;
      bullBot = s.h[i - 2];
      bullTop = s.l[i];
      bullFrom = i;
      bullExp = i + 48;
    }
    if (s.h[i] < s.l[i - 2] && -midBody >= a && (s.l[i - 2] - s.h[i]) >= 0.25 * a) {
      bearOn = true;
      bearBot = s.h[i];
      bearTop = s.l[i - 2];
      bearFrom = i;
      bearExp = i + 48;
    }
  }
}

// ---------------------------------------------------------------------------
// 4. Structure break (BOS / CHoCH) + OTE pullback
void _ote(CoinSeries s, _Emitter e) {
  var upOn = false;
  double upLow = 0, upHigh = 0;
  var upExp = 0;
  var upLabel = 'BOS';
  var dnOn = false;
  double dnLow = 0, dnHigh = 0;
  var dnExp = 0;
  var dnLabel = 'BOS';

  for (var i = kWarmup; i < s.n; i++) {
    final a = _atr(s, i);
    if (a == 0) continue;

    // --- manage bullish leg
    if (upOn) {
      if (i > upExp || s.l[i] < upLow) {
        upOn = false;
      } else if (s.h[i] > upHigh) {
        upHigh = s.h[i]; // impulse still extending
      } else {
        final z62 = upHigh - 0.618 * (upHigh - upLow);
        final z79 = upHigh - 0.79 * (upHigh - upLow);
        if (s.l[i] <= z62 && s.c[i] >= z79 && s.c[i] > s.o[i]) {
          e.emit('ote', Side.long, i, upLow - 0.1 * a,
              '$upLabel up, then pulled back into the 62-79% OTE zone (${fmtLevel(z79)}-${fmtLevel(z62)})');
          upOn = false;
        }
      }
    }
    // --- manage bearish leg
    if (dnOn) {
      if (i > dnExp || s.h[i] > dnHigh) {
        dnOn = false;
      } else if (s.l[i] < dnLow) {
        dnLow = s.l[i];
      } else {
        final z62 = dnLow + 0.618 * (dnHigh - dnLow);
        final z79 = dnLow + 0.79 * (dnHigh - dnLow);
        if (s.h[i] >= z62 && s.c[i] <= z79 && s.c[i] < s.o[i]) {
          e.emit('ote', Side.short, i, dnHigh + 0.1 * a,
              '$dnLabel down, then pulled back into the 62-79% OTE zone (${fmtLevel(z62)}-${fmtLevel(z79)})');
          dnOn = false;
        }
      }
    }

    // --- new bullish break of the last swing high
    final ph = s.lastPh[i - 1];
    if (ph >= 0) {
      final shIdx = s.pivHi[ph];
      final level = s.h[shIdx];
      if (s.c[i] > level && s.c[i - 1] <= level) {
        final legLow = minLow(s.b, shIdx, i);
        if (s.h[i] - legLow >= 3 * a) {
          upOn = true;
          upLow = legLow;
          upHigh = s.h[i];
          upExp = i + 48;
          upLabel = (ph >= 1 && s.h[s.pivHi[ph - 1]] > level) ? 'CHoCH' : 'BOS';
        }
      }
    }
    // --- new bearish break of the last swing low
    final pl = s.lastPl[i - 1];
    if (pl >= 0) {
      final slIdx = s.pivLo[pl];
      final level = s.l[slIdx];
      if (s.c[i] < level && s.c[i - 1] >= level) {
        final legHigh = maxHigh(s.b, slIdx, i);
        if (legHigh - s.l[i] >= 3 * a) {
          dnOn = true;
          dnHigh = legHigh;
          dnLow = s.l[i];
          dnExp = i + 48;
          dnLabel = (pl >= 1 && s.l[s.pivLo[pl - 1]] < level) ? 'CHoCH' : 'BOS';
        }
      }
    }
  }
}

// ---------------------------------------------------------------------------
// 5. Wyckoff spring / upthrust in a sideways range
void _spring(CoinSeries s, _Emitter e) {
  for (var i = kWarmup; i < s.n; i++) {
    final a = _atr(s, i);
    if (a == 0) continue;
    final vr = s.volRatio(i);
    if (vr < 1.5) continue;
    final hi = maxHigh(s.b, i - 60, i - 1);
    final lo = minLow(s.b, i - 60, i - 1);
    final width = hi - lo;
    if (width < 4 * a || width / s.c[i - 1] * 100 > 15) continue;
    if ((s.c[i - 1] - s.c[i - 60]).abs() > 0.35 * width) continue; // must be sideways

    if (s.l[i] < lo && s.c[i] > lo && s.closeHigh(i)) {
      e.emit('spring', Side.long, i, s.l[i] - 0.1 * a,
          'Spring: faked below the 60h range low ${fmtLevel(lo)} and closed back inside');
    }
    if (s.h[i] > hi && s.c[i] < hi && s.closeLow(i)) {
      e.emit('spring', Side.short, i, s.h[i] + 0.1 * a,
          'Upthrust: faked above the 60h range high ${fmtLevel(hi)} and closed back inside');
    }
  }
}

// ---------------------------------------------------------------------------
// 6. 4h Donchian (turtle) breakout, N = 20
void _donchian(CoinSeries s, _Emitter e) {
  for (var i = kWarmup; i < s.n; i++) {
    if (!s.closes4h[i]) continue;
    final k = s.k4[i];
    if (k < 22) continue;
    final at4 = s.atrH4[k];
    if (at4.isNaN || at4 <= 0) continue;
    final hi = maxHigh(s.b4, k - 20, k - 1);
    final lo = minLow(s.b4, k - 20, k - 1);
    final prevHi = maxHigh(s.b4, k - 21, k - 2);
    final prevLo = minLow(s.b4, k - 21, k - 2);
    final c4 = s.c4[k];
    final slow = s.ema300h4[k];
    if (c4 > hi && s.c4[k - 1] <= prevHi && (slow.isNaN || c4 > slow)) {
      e.emit('donchian', Side.long, i, s.c[i] - 2 * at4,
          '4h candle closed above the 20-bar 4h high ${fmtLevel(hi)}');
    }
    if (c4 < lo && s.c4[k - 1] >= prevLo && (slow.isNaN || c4 < slow)) {
      e.emit('donchian', Side.short, i, s.c[i] + 2 * at4,
          '4h candle closed below the 20-bar 4h low ${fmtLevel(lo)}');
    }
  }
}

// ---------------------------------------------------------------------------
// 7. Squeeze breakout
void _squeeze(CoinSeries s, _Emitter e) {
  for (var i = kWarmup; i < s.n; i++) {
    final a = _atr(s, i);
    if (a == 0) continue;
    final sq = s.bbPct[i - 1];
    if (sq.isNaN || sq > 0.15) continue;
    final vr = s.volRatio(i);
    if (vr < 1.5) continue;
    final hi = maxHigh(s.b, i - 20, i - 1);
    final lo = minLow(s.b, i - 20, i - 1);
    if (s.c[i] > hi && s.c[i] > s.o[i]) {
      e.emit('squeeze', Side.long, i, minLow(s.b, i - 10, i - 1) - 0.1 * a,
          'Broke out of a tight squeeze (volatility in the lowest ${(sq * 100).round()}%) on ${vr.toStringAsFixed(1)}x volume');
    }
    if (s.c[i] < lo && s.c[i] < s.o[i]) {
      e.emit('squeeze', Side.short, i, maxHigh(s.b, i - 10, i - 1) + 0.1 * a,
          'Broke down from a tight squeeze (volatility in the lowest ${(sq * 100).round()}%) on ${vr.toStringAsFixed(1)}x volume');
    }
  }
}

// ---------------------------------------------------------------------------
// 8. Volume ignition after a quiet day
void _ignition(CoinSeries s, _Emitter e) {
  for (var i = kWarmup; i < s.n; i++) {
    final a = _atr(s, i);
    if (a == 0) continue;
    final vr = s.volRatio(i);
    if (vr < 3) continue;
    final range = s.h[i] - s.l[i];
    if (range <= 0) continue;
    final quiet = (maxHigh(s.b, i - 24, i - 1) - minLow(s.b, i - 24, i - 1)) <= 6 * a;
    if (!quiet) continue;
    final body = s.c[i] - s.o[i];
    if (body >= 1.2 * a && (s.c[i] - s.l[i]) >= 0.75 * range) {
      e.emit('ignition', Side.long, i, s.l[i] - 0.1 * a,
          'Quiet period, then a ${vr.toStringAsFixed(1)}x volume candle closing near its high');
    }
    if (-body >= 1.2 * a && (s.h[i] - s.c[i]) >= 0.75 * range) {
      e.emit('ignition', Side.short, i, s.h[i] + 0.1 * a,
          'Quiet period, then a ${vr.toStringAsFixed(1)}x volume candle closing near its low');
    }
  }
}

// ---------------------------------------------------------------------------
// 9. EMA trend pullback with engulfing / pin bar
void _pullback(CoinSeries s, _Emitter e) {
  for (var i = kWarmup; i < s.n; i++) {
    final a = _atr(s, i);
    if (a == 0) continue;
    final e20 = s.ema20[i];
    final e50 = s.ema50[i];
    final e200 = s.ema200[i];
    if (e20.isNaN || e50.isNaN || e200.isNaN) continue;
    final body = (s.c[i] - s.o[i]).abs();
    final lowerWick = (s.c[i] < s.o[i] ? s.c[i] : s.o[i]) - s.l[i];
    final upperWick = s.h[i] - (s.c[i] > s.o[i] ? s.c[i] : s.o[i]);

    if (s.htf[i] == 1 && e20 > e50 && e50 > e200 && s.l[i] <= e20 && s.l[i] >= e50 - 0.5 * a && s.c[i] > e20) {
      final engulf = s.c[i] > s.o[i] && s.c[i - 1] < s.o[i - 1] && s.c[i] >= s.o[i - 1] && s.o[i] <= s.c[i - 1];
      final pin = s.c[i] > s.o[i] && lowerWick >= 2 * body && lowerWick >= 0.5 * a;
      if (engulf || pin) {
        final lo = s.l[i] < s.l[i - 1] ? s.l[i] : s.l[i - 1];
        e.emit('pullback', Side.long, i, lo - 0.2 * a,
            'Uptrend pullback to the 20/50 EMA with a ${engulf ? 'bullish engulfing' : 'pin bar'}');
      }
    }
    if (s.htf[i] == -1 && e20 < e50 && e50 < e200 && s.h[i] >= e20 && s.h[i] <= e50 + 0.5 * a && s.c[i] < e20) {
      final engulf = s.c[i] < s.o[i] && s.c[i - 1] > s.o[i - 1] && s.c[i] <= s.o[i - 1] && s.o[i] >= s.c[i - 1];
      final pin = s.c[i] < s.o[i] && upperWick >= 2 * body && upperWick >= 0.5 * a;
      if (engulf || pin) {
        final hi = s.h[i] > s.h[i - 1] ? s.h[i] : s.h[i - 1];
        e.emit('pullback', Side.short, i, hi + 0.2 * a,
            'Downtrend pullback to the 20/50 EMA with a ${engulf ? 'bearish engulfing' : 'shooting star'}');
      }
    }
  }
}

// ---------------------------------------------------------------------------
// 10. RSI divergence at a fresh swing
void _divergence(CoinSeries s, _Emitter e) {
  for (var i = kWarmup; i < s.n; i++) {
    final a = _atr(s, i);
    if (a == 0) continue;

    final pl = s.lastPl[i];
    if (pl >= 1 && s.pivLo[pl] == i - pivotK) {
      final j = s.pivLo[pl];
      final j0 = s.pivLo[pl - 1];
      final gap = j - j0;
      final r = s.rsi14[j];
      final r0 = s.rsi14[j0];
      if (gap >= 5 && gap <= 40 && !r.isNaN && !r0.isNaN &&
          s.l[j] < s.l[j0] && r > r0 + 3 && r < 40 && s.c[i] > s.o[i] && s.c[i] > s.c[j]) {
        e.emit('divergence', Side.long, i, s.l[j] - 0.1 * a,
            'Bullish divergence: lower low in price, higher low in RSI (${r0.round()} -> ${r.round()})');
      }
    }
    final ph = s.lastPh[i];
    if (ph >= 1 && s.pivHi[ph] == i - pivotK) {
      final j = s.pivHi[ph];
      final j0 = s.pivHi[ph - 1];
      final gap = j - j0;
      final r = s.rsi14[j];
      final r0 = s.rsi14[j0];
      if (gap >= 5 && gap <= 40 && !r.isNaN && !r0.isNaN &&
          s.h[j] > s.h[j0] && r < r0 - 3 && r > 60 && s.c[i] < s.o[i] && s.c[i] < s.c[j]) {
        e.emit('divergence', Side.short, i, s.h[j] + 0.1 * a,
            'Bearish divergence: higher high in price, lower high in RSI (${r0.round()} -> ${r.round()})');
      }
    }
  }
}

// ---------------------------------------------------------------------------
// 11. Bull / bear flag breakout
void _flag(CoinSeries s, _Emitter e) {
  for (var i = kWarmup; i < s.n; i++) {
    final a = _atr(s, i);
    if (a == 0) continue;
    final vr = s.volRatio(i);
    if (vr < 1.2) continue;

    // bull flag
    var hIdx = i - 8;
    for (var j = i - 8; j <= i - 1; j++) {
      if (s.h[j] > s.h[hIdx]) hIdx = j;
    }
    if (hIdx <= i - 3) {
      final top = s.h[hIdx];
      final poleLow = minLow(s.b, hIdx - 12, hIdx - 1);
      final pole = top - poleLow;
      if (pole >= 3.5 * a && pole / top * 100 >= 3) {
        final flagLow = minLow(s.b, hIdx + 1, i - 1);
        final flagHigh = maxHigh(s.b, hIdx + 1, i - 1);
        if ((top - flagLow) <= 0.5 * pole && s.c[i] > flagHigh && s.c[i] > s.o[i]) {
          e.emit('flag', Side.long, i, flagLow - 0.1 * a,
              'Bull flag: ${(pole / poleLow * 100).toStringAsFixed(1)}% pole, tight flag, breakout on ${vr.toStringAsFixed(1)}x volume');
        }
      }
    }

    // bear flag
    var lIdx = i - 8;
    for (var j = i - 8; j <= i - 1; j++) {
      if (s.l[j] < s.l[lIdx]) lIdx = j;
    }
    if (lIdx <= i - 3) {
      final bottom = s.l[lIdx];
      final poleHigh = maxHigh(s.b, lIdx - 12, lIdx - 1);
      final pole = poleHigh - bottom;
      if (pole >= 3.5 * a && pole / poleHigh * 100 >= 3) {
        final flagHigh = maxHigh(s.b, lIdx + 1, i - 1);
        final flagLow = minLow(s.b, lIdx + 1, i - 1);
        if ((flagHigh - bottom) <= 0.5 * pole && s.c[i] < flagLow && s.c[i] < s.o[i]) {
          e.emit('flag', Side.short, i, flagHigh + 0.1 * a,
              'Bear flag: ${(pole / poleHigh * 100).toStringAsFixed(1)}% pole, tight flag, breakdown on ${vr.toStringAsFixed(1)}x volume');
        }
      }
    }
  }
}

// ---------------------------------------------------------------------------
// 12. Double bottom / double top neckline break
void _double(CoinSeries s, _Emitter e) {
  for (var i = kWarmup; i < s.n; i++) {
    final a = _atr(s, i);
    if (a == 0) continue;

    final pl = s.lastPl[i];
    if (pl >= 1) {
      final j2 = s.pivLo[pl];
      final j1 = s.pivLo[pl - 1];
      if (j2 - j1 >= 6 && i - j2 <= 30 && (s.l[j1] - s.l[j2]).abs() <= 0.4 * a) {
        final neck = maxHigh(s.b, j1, j2);
        final base = s.l[j1] < s.l[j2] ? s.l[j1] : s.l[j2];
        if (neck - base >= 2 * a && s.c[i] > neck && s.c[i - 1] <= neck) {
          e.emit('double', Side.long, i, base - 0.1 * a,
              'Double bottom at ${fmtLevel(base)}, closed above the neckline ${fmtLevel(neck)}');
        }
      }
    }
    final ph = s.lastPh[i];
    if (ph >= 1) {
      final j2 = s.pivHi[ph];
      final j1 = s.pivHi[ph - 1];
      if (j2 - j1 >= 6 && i - j2 <= 30 && (s.h[j1] - s.h[j2]).abs() <= 0.4 * a) {
        final neck = minLow(s.b, j1, j2);
        final top = s.h[j1] > s.h[j2] ? s.h[j1] : s.h[j2];
        if (top - neck >= 2 * a && s.c[i] < neck && s.c[i - 1] >= neck) {
          e.emit('double', Side.short, i, top + 0.1 * a,
              'Double top at ${fmtLevel(top)}, closed below the neckline ${fmtLevel(neck)}');
        }
      }
    }
  }
}
