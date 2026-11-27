import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:delta_calls/engine.dart';
import 'package:delta_calls/indicators.dart';
import 'package:delta_calls/models.dart';
import 'package:delta_calls/series.dart';
import 'package:delta_calls/strategies.dart';

const int base = 1700006400; // multiple of 4h (14400 s)

List<Candle> randomWalk(int n, int seed) {
  final rnd = math.Random(seed);
  final out = <Candle>[];
  var p = 100.0;
  for (var i = 0; i < n; i++) {
    final o = p;
    final c = o * (1 + (rnd.nextDouble() - 0.5) * 0.02);
    final h = math.max(o, c) * (1 + rnd.nextDouble() * 0.005);
    final l = math.min(o, c) * (1 - rnd.nextDouble() * 0.005);
    final v = 1000 + rnd.nextDouble() * 4000 * (rnd.nextDouble() < 0.05 ? 4 : 1);
    out.add(Candle(base + i * 3600, o, h, l, c, v));
    p = c;
  }
  return out;
}

void main() {
  test('ema of a constant is the constant', () {
    final e = ema(List<double>.filled(50, 5), 10);
    expect(e[9], closeTo(5, 1e-9));
    expect(e[49], closeTo(5, 1e-9));
    expect(e[8].isNaN, isTrue);
  });

  test('rsi of a rising series is 100', () {
    final r = rsi([for (var i = 0; i < 40; i++) i.toDouble()], 14);
    expect(r[39], closeTo(100, 1e-9));
  });

  test('resample 1h -> 4h', () {
    final bars = [
      for (var i = 0; i < 8; i++) Candle(base + i * 3600, 10.0 + i, 11.0 + i, 9.0 + i, 10.5 + i, 1)
    ];
    final b4 = resample(bars, 14400);
    expect(b4.length, 2);
    expect(b4[0].open, 10);
    expect(b4[0].high, 14);
    expect(b4[0].low, 9);
    expect(b4[0].close, 13.5);
    expect(b4[0].volume, 4);
    expect(b4[1].time, base + 14400);
  });

  test('every signal has a valid stop and the backtest stays in range', () {
    for (final seed in [1, 2, 3, 4, 5]) {
      final bars = randomWalk(2000, seed);
      final s = CoinSeries.build(bars);
      final sigs = runStrategies(s, const {}, 6);
      for (final sg in sigs) {
        if (sg.side == Side.long) {
          expect(sg.stop, lessThan(sg.entry));
        } else {
          expect(sg.stop, greaterThan(sg.entry));
        }
        expect(sg.stopPct, lessThanOrEqualTo(6.0001));
        expect(sg.stopPct, greaterThanOrEqualTo(0.2499));
        final res = simulate(s, sg, ScanParams());
        if (res != null) {
          expect(res.full.r, greaterThan(-1.5));
          expect(res.safe.r, greaterThan(-1.5));
          // safe plan never loses more than the full plan on the same trade
          if (res.full.loss) expect(res.safe.loss, isTrue);
        }
      }
    }
  });

  test('4h breakout fires on a clean range break', () {
    final bars = <Candle>[];
    var prev = 100.0;
    for (var i = 0; i < 396; i++) {
      final c = 100 + 0.3 * math.sin(i.toDouble());
      bars.add(Candle(base + i * 3600, prev, math.max(prev, c) + 0.2, math.min(prev, c) - 0.2, c, 1000));
      prev = c;
    }
    for (final c in [100.5, 101.5, 102.5, 103.5]) {
      final i = bars.length;
      bars.add(Candle(base + i * 3600, prev, c + 0.2, prev - 0.2, c, 3000));
      prev = c;
    }
    final s = CoinSeries.build(bars);
    final sigs = runStrategies(s, const {}, 6);
    expect(sigs.any((x) => x.strategy == 'donchian' && x.side == Side.long && x.index == 399), isTrue);
  });

  test('analyzeCoin and buildCall run end to end', () {
    final bars = randomWalk(2000, 7);
    final now = bars.last.time + 3600;
    final t = Ticker(
      symbol: 'TESTUSD',
      last: bars.last.close,
      mark: bars.last.close,
      open24h: bars[bars.length - 24].open,
      turnoverUsd: 5e6,
      oiUsd: 1e6,
    );
    final p = ScanParams();
    final bars15 = [
      for (var i = 0; i < 2000; i++)
        Candle(bars.last.time + 3600 - (2000 - i) * 900, bars[1000 + i ~/ 4].open, bars[1000 + i ~/ 4].high,
            bars[1000 + i ~/ 4].low, bars[1000 + i ~/ 4].close, 500)
    ];
    final a = analyzeCoin(t, bars, bars15, now, const {}, p);
    expect(a, isNotNull);
    expect(a!.report.chart.length, greaterThan(10));
    // should never throw, call may or may not exist
    buildCall(a.report, a.stats, p, 0, now);
  });

  test('15m strategies respect the 4h trend gate', () {
    final bars = randomWalk(2000, 11);
    final s = CoinSeries.build(bars, barSec: 900, htfSec: 3600);
    final upOnly = <int, int>{for (final b in bars) hourKey(b.time, 900): 1};
    final sigs = runStrategies(s, const {}, 6, tf: '15m', gate: upOnly, only: k15mStrategies);
    for (final sg in sigs) {
      expect(sg.side, Side.long);
      expect(sg.tf, '15m');
    }
  });
}
