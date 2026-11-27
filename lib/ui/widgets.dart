import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../theme.dart';

Color sideColor(Side s) => s == Side.long ? AppColors.green : AppColors.red;
Color sideBg(Side s) => s == Side.long ? AppColors.greenBg : AppColors.redBg;

Color scoreColor(int score) {
  if (score >= 75) return AppColors.green;
  if (score >= 60) return AppColors.blue;
  return AppColors.amber;
}

class Pill extends StatelessWidget {
  final String text;
  final Color color;
  final Color bg;
  final IconData? icon;
  final double size;

  const Pill(this.text, {super.key, required this.color, required this.bg, this.icon, this.size = 11.5});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: size + 2, color: color),
            const SizedBox(width: 4),
          ],
          Text(text, style: TextStyle(color: color, fontSize: size, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class SideBadge extends StatelessWidget {
  final Side side;
  const SideBadge(this.side, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(color: sideColor(side), borderRadius: BorderRadius.circular(6)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(side == Side.long ? Icons.trending_up : Icons.trending_down, size: 14, color: AppColors.bg),
          const SizedBox(width: 4),
          Text(sideLabel(side),
              style: const TextStyle(color: AppColors.bg, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.6)),
        ],
      ),
    );
  }
}

class ScoreBadge extends StatelessWidget {
  final int score;
  final String grade;
  const ScoreBadge(this.score, this.grade, {super.key});

  @override
  Widget build(BuildContext context) {
    final col = scoreColor(score);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text('$score', style: numStyle(size: 22, color: col, weight: FontWeight.w800)),
            Padding(
              padding: const EdgeInsets.only(bottom: 3, left: 1),
              child: Text('/100', style: numStyle(size: 10.5, color: AppColors.faint, weight: FontWeight.w500)),
            ),
          ],
        ),
        Text(grade, style: TextStyle(color: col, fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
      ],
    );
  }
}

class LevelBox extends StatelessWidget {
  final String label;
  final double value;
  final String? sub;
  final Color color;
  const LevelBox(this.label, this.value, {super.key, this.sub, this.color = AppColors.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: AppColors.card2, borderRadius: BorderRadius.circular(10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: labelTiny),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(fmtPrice(value), style: numStyle(size: 14.5, color: color)),
          ),
          if (sub != null) Text(sub!, style: numStyle(size: 11, color: color, weight: FontWeight.w500)),
        ],
      ),
    );
  }
}

class CardBox extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color? border;
  const CardBox({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.onTap, this.border});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Material(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: border ?? AppColors.line),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Row(
        children: [
          Expanded(child: Text(text.toUpperCase(), style: labelTiny)),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class StatRow extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const StatRow(this.label, this.value, {super.key, this.color = AppColors.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 13))),
          Text(value, style: numStyle(size: 13, color: color)),
        ],
      ),
    );
  }
}

/// Small line chart of recent closes with entry / stop / target lines.
class MiniChart extends StatelessWidget {
  final List<double> data;
  final double? entry;
  final double? stop;
  final double? target;
  final Color color;
  final double height;

  const MiniChart({
    super.key,
    required this.data,
    this.entry,
    this.stop,
    this.target,
    this.color = AppColors.blue,
    this.height = 150,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _ChartPainter(data, entry, stop, target, color)),
    );
  }
}

class _ChartPainter extends CustomPainter {
  final List<double> data;
  final double? entry;
  final double? stop;
  final double? target;
  final Color color;

  _ChartPainter(this.data, this.entry, this.stop, this.target, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (data.length < 2 || size.width <= 0 || size.height <= 0) return;
    var lo = data.first;
    var hi = data.first;
    for (final v in data) {
      if (v < lo) lo = v;
      if (v > hi) hi = v;
    }
    for (final v in [entry, stop, target]) {
      if (v == null) continue;
      if (v < lo) lo = v;
      if (v > hi) hi = v;
    }
    if (hi <= lo) hi = lo + 1;
    final pad = (hi - lo) * 0.06;
    lo -= pad;
    hi += pad;
    double y(double v) => size.height - (v - lo) / (hi - lo) * size.height;

    void dashed(double? v, Color col) {
      if (v == null) return;
      final p = Paint()
        ..color = col
        ..strokeWidth = 1.2;
      final yy = y(v);
      for (double x = 0; x < size.width; x += 9) {
        final x2 = (x + 5) > size.width ? size.width : x + 5;
        canvas.drawLine(Offset(x, yy), Offset(x2, yy), p);
      }
    }

    dashed(target, AppColors.green);
    dashed(entry, AppColors.blue);
    dashed(stop, AppColors.red);

    final path = Path();
    for (var i = 0; i < data.length; i++) {
      final x = i / (data.length - 1) * size.width;
      final yy = y(data[i]);
      if (i == 0) {
        path.moveTo(x, yy);
      } else {
        path.lineTo(x, yy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(Offset(size.width - 2, y(data.last)), 3.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) =>
      old.data != data || old.entry != entry || old.stop != stop || old.target != target;
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  final Widget? action;
  const EmptyState({super.key, required this.icon, required this.title, required this.body, this.action});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 48, 32, 24),
      child: Column(
        children: [
          Icon(icon, size: 44, color: AppColors.faint),
          const SizedBox(height: 14),
          Text(title, textAlign: TextAlign.center, style: titleText),
          const SizedBox(height: 8),
          Text(body, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted, fontSize: 13.5, height: 1.4)),
          if (action != null) ...[const SizedBox(height: 18), action!],
        ],
      ),
    );
  }
}
