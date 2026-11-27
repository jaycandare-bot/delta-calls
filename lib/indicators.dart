import 'dart:math' as math;

import 'models.dart';

/// Exponential moving average. Values before the first full period are NaN.
List<double> ema(List<double> v, int period) {
  final out = List<double>.filled(v.length, double.nan);
  if (period <= 0 || v.length < period) return out;
  final k = 2 / (period + 1);
  double sum = 0;
  for (var i = 0; i < period; i++) {
    sum += v[i];
  }
  double prev = sum / period;
  out[period - 1] = prev;
  for (var i = period; i < v.length; i++) {
    prev = v[i] * k + prev * (1 - k);
    out[i] = prev;
  }
  return out;
}

/// Wilder RSI.
List<double> rsi(List<double> c, int period) {
  final out = List<double>.filled(c.length, double.nan);
  if (c.length <= period) return out;
  double gain = 0;
  double loss = 0;
  for (var i = 1; i <= period; i++) {
    final d = c[i] - c[i - 1];
    if (d >= 0) {
      gain += d;
    } else {
      loss -= d;
    }
  }
  gain /= period;
  loss /= period;
  out[period] = _rsiValue(gain, loss);
  for (var i = period + 1; i < c.length; i++) {
    final d = c[i] - c[i - 1];
    gain = (gain * (period - 1) + (d > 0 ? d : 0)) / period;
    loss = (loss * (period - 1) + (d < 0 ? -d : 0)) / period;
    out[i] = _rsiValue(gain, loss);
  }
  return out;
}

double _rsiValue(double gain, double loss) {
  if (loss == 0) return gain == 0 ? 50 : 100;
  return 100 - 100 / (1 + gain / loss);
}

/// Wilder ATR.
List<double> atr(List<Candle> b, int period) {
  final out = List<double>.filled(b.length, double.nan);
  if (b.length <= period) return out;
  final tr = List<double>.filled(b.length, 0);
  for (var i = 0; i < b.length; i++) {
    if (i == 0) {
      tr[i] = b[i].high - b[i].low;
    } else {
      final pc = b[i - 1].close;
      tr[i] = math.max(b[i].high - b[i].low,
          math.max((b[i].high - pc).abs(), (b[i].low - pc).abs()));
    }
  }
  double a = 0;
  for (var i = 1; i <= period; i++) {
    a += tr[i];
  }
  a /= period;
  out[period] = a;
  for (var i = period + 1; i < b.length; i++) {
    a = (a * (period - 1) + tr[i]) / period;
    out[i] = a;
  }
  return out;
}

/// Bollinger band width as a fraction of the middle band: (upper - lower) / middle.
List<double> bbWidth(List<double> c, int period, double mult) {
  final out = List<double>.filled(c.length, double.nan);
  for (var i = period - 1; i < c.length; i++) {
    double s = 0;
    for (var j = i - period + 1; j <= i; j++) {
      s += c[j];
    }
    final m = s / period;
    double q = 0;
    for (var j = i - period + 1; j <= i; j++) {
      q += (c[j] - m) * (c[j] - m);
    }
    final sd = math.sqrt(q / period);
    out[i] = m == 0 ? double.nan : (2 * mult * sd) / m;
  }
  return out;
}

/// Share of the previous [lookback] values that are below v[idx] (0..1).
/// NaN when there is not enough history.
double pctRank(List<double> v, int idx, int lookback) {
  if (idx < 0 || idx >= v.length) return double.nan;
  final x = v[idx];
  if (x.isNaN) return double.nan;
  var n = 0;
  var below = 0;
  for (var i = math.max(0, idx - lookback); i < idx; i++) {
    if (v[i].isNaN) continue;
    n++;
    if (v[i] < x) below++;
  }
  if (n < 20) return double.nan;
  return below / n;
}

double median(List<double> v) {
  if (v.isEmpty) return 0;
  final s = List<double>.from(v)..sort();
  final mid = s.length ~/ 2;
  return s.length.isOdd ? s[mid] : (s[mid - 1] + s[mid]) / 2;
}

double mean(List<double> v) {
  if (v.isEmpty) return 0;
  double s = 0;
  for (final x in v) {
    s += x;
  }
  return s / v.length;
}

double clamp01(double x) {
  if (x.isNaN) return 0;
  if (x < 0) return 0;
  if (x > 1) return 1;
  return x;
}

/// Highest high of bars[from..to] inclusive.
double maxHigh(List<Candle> b, int from, int to) {
  var m = -double.infinity;
  for (var i = math.max(0, from); i <= to && i < b.length; i++) {
    if (b[i].high > m) m = b[i].high;
  }
  return m;
}

/// Lowest low of bars[from..to] inclusive.
double minLow(List<Candle> b, int from, int to) {
  var m = double.infinity;
  for (var i = math.max(0, from); i <= to && i < b.length; i++) {
    if (b[i].low < m) m = b[i].low;
  }
  return m;
}

/// Groups candles into larger buckets (e.g. 1h -> 4h with seconds = 14400).
/// Buckets are aligned to UTC multiples of [seconds]. The first bucket is
/// dropped when the source data starts in the middle of it.
List<Candle> resample(List<Candle> src, int seconds) {
  final out = <Candle>[];
  if (src.isEmpty) return out;
  int? bucket;
  double o = 0, h = 0, l = 0, c = 0, v = 0;
  for (final k in src) {
    final b = k.time - (k.time % seconds);
    if (bucket == null || b != bucket) {
      if (bucket != null) out.add(Candle(bucket, o, h, l, c, v));
      bucket = b;
      o = k.open;
      h = k.high;
      l = k.low;
      c = k.close;
      v = k.volume;
    } else {
      if (k.high > h) h = k.high;
      if (k.low < l) l = k.low;
      c = k.close;
      v += k.volume;
    }
  }
  if (bucket != null) out.add(Candle(bucket, o, h, l, c, v));
  if (out.isNotEmpty && src.first.time != out.first.time) {
    out.removeAt(0);
  }
  return out;
}
