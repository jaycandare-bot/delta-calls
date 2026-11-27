import 'indicators.dart';
import 'models.dart';

/// Bars on each side needed to confirm a swing high / low.
const int pivotK = 3;

/// All indicator arrays for one coin, computed once and shared by every strategy.
/// Index i always refers to the i-th closed 1h bar.
class CoinSeries {
  final List<Candle> b;
  final int barSec; // 3600 for 1h bars, 900 for 15m bars
  final List<double> o, h, l, c, v;
  final List<double> ema20, ema50, ema200, rsi14, atr14, bbw, bbPct, volAvg;

  // 4h context (built from the 1h bars)
  final List<Candle> b4;
  final List<double> c4, ema20h4, ema50h4, ema300h4, atrH4;
  final List<int> k4; // latest closed 4h bar at each 1h bar (-1 if none)
  final List<bool> closes4h; // true when 1h bar i completes a 4h bar
  final List<int> htf; // 4h trend at each 1h bar: +1 up, -1 down, 0 mixed

  // swing points (pivot bar indices, ascending)
  final List<int> pivHi, pivLo;
  // position in pivHi / pivLo of the latest pivot already confirmed at bar i
  final List<int> lastPh, lastPl;

  CoinSeries._({
    required this.b,
    required this.barSec,
    required this.o,
    required this.h,
    required this.l,
    required this.c,
    required this.v,
    required this.ema20,
    required this.ema50,
    required this.ema200,
    required this.rsi14,
    required this.atr14,
    required this.bbw,
    required this.bbPct,
    required this.volAvg,
    required this.b4,
    required this.c4,
    required this.ema20h4,
    required this.ema50h4,
    required this.ema300h4,
    required this.atrH4,
    required this.k4,
    required this.closes4h,
    required this.htf,
    required this.pivHi,
    required this.pivLo,
    required this.lastPh,
    required this.lastPl,
  });

  int get n => b.length;

  /// [barSec] is the bar size, [htfSec] the higher timeframe used for the
  /// trend filter (1h bars -> 4h trend, 15m bars -> 1h trend).
  factory CoinSeries.build(List<Candle> bars, {int barSec = 3600, int htfSec = 14400}) {
    final n = bars.length;
    final o = <double>[for (final x in bars) x.open];
    final h = <double>[for (final x in bars) x.high];
    final l = <double>[for (final x in bars) x.low];
    final c = <double>[for (final x in bars) x.close];
    final v = <double>[for (final x in bars) x.volume];

    final bw = bbWidth(c, 20, 2);
    final bbPct = List<double>.filled(n, double.nan);
    for (var i = 0; i < n; i++) {
      bbPct[i] = pctRank(bw, i, 100);
    }

    // average volume of the previous 48 bars (excludes the bar itself)
    final volAvg = List<double>.filled(n, double.nan);
    double run = 0;
    for (var i = 0; i < n; i++) {
      if (i >= 48) volAvg[i] = run / 48;
      run += v[i];
      if (i >= 48) run -= v[i - 48];
    }

    // 4h bars
    final b4 = resample(bars, htfSec);
    final c4 = <double>[for (final x in b4) x.close];
    final e20h4 = ema(c4, 20);
    final e50h4 = ema(c4, 50);
    final e300h4 = ema(c4, 300);
    final atrH4 = atr(b4, 14);

    final k4 = List<int>.filled(n, -1);
    final closes4h = List<bool>.filled(n, false);
    final htf = List<int>.filled(n, 0);
    var k = -1;
    for (var i = 0; i < n; i++) {
      final end = bars[i].time + barSec;
      while (k + 1 < b4.length && b4[k + 1].time + htfSec <= end) {
        k++;
      }
      k4[i] = k;
      if (k >= 0) {
        closes4h[i] = b4[k].time + htfSec == end;
        final cc = c4[k];
        final a = e20h4[k];
        final z = e50h4[k];
        if (!a.isNaN && !z.isNaN) {
          if (cc > z && a > z) {
            htf[i] = 1;
          } else if (cc < z && a < z) {
            htf[i] = -1;
          }
        }
      }
    }

    // swing highs / lows
    final pivHi = <int>[];
    final pivLo = <int>[];
    for (var j = pivotK; j < n - pivotK; j++) {
      var isHi = true;
      var isLo = true;
      for (var d = 1; d <= pivotK; d++) {
        if (!(h[j] > h[j - d] && h[j] >= h[j + d])) isHi = false;
        if (!(l[j] < l[j - d] && l[j] <= l[j + d])) isLo = false;
      }
      if (isHi) pivHi.add(j);
      if (isLo) pivLo.add(j);
    }
    final lastPh = List<int>.filled(n, -1);
    final lastPl = List<int>.filled(n, -1);
    var ph = -1;
    var pl = -1;
    for (var i = 0; i < n; i++) {
      while (ph + 1 < pivHi.length && pivHi[ph + 1] + pivotK <= i) {
        ph++;
      }
      while (pl + 1 < pivLo.length && pivLo[pl + 1] + pivotK <= i) {
        pl++;
      }
      lastPh[i] = ph;
      lastPl[i] = pl;
    }

    return CoinSeries._(
      b: bars,
      barSec: barSec,
      o: o,
      h: h,
      l: l,
      c: c,
      v: v,
      ema20: ema(c, 20),
      ema50: ema(c, 50),
      ema200: ema(c, 200),
      rsi14: rsi(c, 14),
      atr14: atr(bars, 14),
      bbw: bw,
      bbPct: bbPct,
      volAvg: volAvg,
      b4: b4,
      c4: c4,
      ema20h4: e20h4,
      ema50h4: e50h4,
      ema300h4: e300h4,
      atrH4: atrH4,
      k4: k4,
      closes4h: closes4h,
      htf: htf,
      pivHi: pivHi,
      pivLo: pivLo,
      lastPh: lastPh,
      lastPl: lastPl,
    );
  }

  /// Volume of bar i relative to the previous 48 bars.
  double volRatio(int i) {
    final a = volAvg[i];
    if (a.isNaN || a <= 0) return 1;
    return v[i] / a;
  }

  /// Close is in the top half of the bar.
  bool closeHigh(int i) => (c[i] - l[i]) >= 0.5 * (h[i] - l[i]);

  /// Close is in the bottom half of the bar.
  bool closeLow(int i) => (h[i] - c[i]) >= 0.5 * (h[i] - l[i]);
}
