String fmtPrice(double p) {
  if (p.isNaN || p.isInfinite) return '-';
  final a = p.abs();
  if (a >= 1000) return p.toStringAsFixed(1);
  if (a >= 100) return p.toStringAsFixed(2);
  if (a >= 1) return p.toStringAsFixed(3);
  if (a >= 0.01) return p.toStringAsFixed(4);
  return p.toStringAsFixed(7);
}

String fmtPct(double v, {int digits = 1, bool sign = true}) {
  if (v.isNaN || v.isInfinite) return '-';
  final s = v.toStringAsFixed(digits);
  return (sign && v > 0) ? '+$s%' : '$s%';
}

String fmtUsd(double v) {
  if (v.isNaN) return '-';
  if (v >= 1e9) return '\$${(v / 1e9).toStringAsFixed(2)}B';
  if (v >= 1e6) return '\$${(v / 1e6).toStringAsFixed(1)}M';
  if (v >= 1e3) return '\$${(v / 1e3).toStringAsFixed(0)}K';
  return '\$${v.toStringAsFixed(0)}';
}

String fmtR(double r) => '${r >= 0 ? '+' : ''}${r.toStringAsFixed(2)}R';

String fmtClock(DateTime t) {
  final h = t.hour.toString().padLeft(2, '0');
  final m = t.minute.toString().padLeft(2, '0');
  return '$h:$m';
}

String fmtAgo(int minutes) {
  if (minutes < 2) return 'just now';
  if (minutes < 60) return '${minutes}m ago';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m == 0 ? '${h}h ago' : '${h}h ${m}m ago';
}

String trendText(int t) => t > 0 ? 'Uptrend' : (t < 0 ? 'Downtrend' : 'Mixed');
