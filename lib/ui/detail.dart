import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../format.dart';
import '../models.dart';
import '../theme.dart';
import 'widgets.dart';

String callAsText(TradeCall c) {
  final b = StringBuffer()
    ..writeln('${c.sideText} ${c.symbol} (Delta India perpetual, ${c.tf} entry) - score ${c.score}/100 ${c.grade}')
    ..writeln('Entry: ${fmtPrice(c.entry)}')
    ..writeln('Stop: ${fmtPrice(c.stop)} (-${c.stopPct.toStringAsFixed(2)}%)')
    ..writeln(c.partialPlan ? 'Take 50% at: ${fmtPrice(c.partialAt)} (+1R), then stop to entry' : 'Plan: full position to target')
    ..writeln('Target: ${fmtPrice(c.target)} (${c.side == Side.long ? '+' : '-'}${c.targetPct.toStringAsFixed(1)}%)  R:R 1:${c.rr.toStringAsFixed(1)}')
    ..writeln('Why:');
  for (final s in c.sources) {
    b.writeln('- ${s.info.name} (${s.signal.tf}): ${s.signal.note}');
  }
  b.writeln('Not financial advice. Test on demo first.');
  return b.toString();
}

void showCallDetail(BuildContext context, TradeCall call, CoinReport? report, double riskUsd) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.bg,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      minChildSize: 0.5,
      maxChildSize: 0.97,
      builder: (ctx, controller) => _CallDetail(call: call, report: report, riskUsd: riskUsd, controller: controller),
    ),
  );
}

class _CallDetail extends StatelessWidget {
  final TradeCall call;
  final CoinReport? report;
  final double riskUsd;
  final ScrollController controller;

  const _CallDetail({required this.call, required this.report, required this.riskUsd, required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = call;
    final r = report;
    final isLong = c.side == Side.long;
    final notional = c.stopPct > 0 ? riskUsd / (c.stopPct / 100) : 0.0;
    final otherReasons =
        c.reasons.where((x) => !c.sources.any((s) => x.startsWith('${s.info.name} (${s.signal.tf}):'))).toList();

    return ListView(
      controller: controller,
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        Center(
          child: Container(
            margin: const EdgeInsets.only(top: 10, bottom: 6),
            width: 40,
            height: 4,
            decoration: BoxDecoration(color: AppColors.line, borderRadius: BorderRadius.circular(4)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            children: [
              SideBadge(c.side),
              const SizedBox(width: 10),
              Expanded(child: Text(c.symbol, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.text))),
              ScoreBadge(c.score, c.grade),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Pill('Now ${fmtPrice(c.price)}', color: AppColors.text, bg: AppColors.card2),
              Pill('${c.tf} signal ${fmtAgo(c.ageMin)}', color: AppColors.muted, bg: AppColors.card2, icon: Icons.schedule),
              if (c.isSniper) const Pill('SNIPER', color: AppColors.amber, bg: AppColors.amberBg, icon: Icons.gps_fixed),
              Pill('${c.movedPct >= 0 ? '+' : ''}${c.movedPct.toStringAsFixed(2)}% from entry',
                  color: c.movedPct >= 0 ? AppColors.green : AppColors.red,
                  bg: c.movedPct >= 0 ? AppColors.greenBg : AppColors.redBg),
            ],
          ),
        ),
        if (r != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
            child: MiniChart(
              data: r.chart,
              entry: c.entry,
              stop: c.stop,
              target: c.target,
              color: sideColor(c.side),
            ),
          ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 2, 16, 8),
          child: Text('Last 72 hours, 1h closes. Blue = entry, red = stop, green = target.', style: mutedSmall),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(child: LevelBox('ENTRY', c.entry)),
              const SizedBox(width: 8),
              Expanded(
                  child: LevelBox('STOP', c.stop,
                      sub: '${isLong ? '-' : '+'}${c.stopPct.toStringAsFixed(2)}%', color: AppColors.red)),
              const SizedBox(width: 8),
              Expanded(
                  child: LevelBox('TARGET', c.target,
                      sub: '${isLong ? '+' : '-'}${c.targetPct.toStringAsFixed(1)}%', color: AppColors.green)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Text(
            c.partialPlan
                ? 'Plan: close half at ${fmtPrice(c.partialAt)} (+1R), then move the stop to entry and let the rest run to the target. Full reward : risk = 1 : ${c.rr.toStringAsFixed(1)}.'
                : 'Plan: hold the full position to the target or the stop. Reward : risk = 1 : ${c.rr.toStringAsFixed(1)}.',
            style: bodyText,
          ),
        ),
        SectionTitle('Position size for \$${riskUsd.toStringAsFixed(0)} risk'),
        CardBox(
          child: Column(
            children: [
              StatRow('Position value', fmtUsd(notional)),
              StatRow('Margin at 5x', fmtUsd(notional / 5)),
              StatRow('Margin at 10x', fmtUsd(notional / 10)),
              StatRow('Loss if stopped', '-\$${riskUsd.toStringAsFixed(0)}', color: AppColors.red),
              if (c.partialPlan)
                StatRow('Profit if +1R then breakeven', '+\$${(riskUsd * 0.5).toStringAsFixed(0)}', color: AppColors.green),
              StatRow('Profit at target', '+\$${(riskUsd * (c.partialPlan ? 0.5 + 0.5 * c.rr : c.rr)).toStringAsFixed(0)}',
                  color: AppColors.green),
            ],
          ),
        ),
        const SectionTitle('Why this call'),
        for (final s in c.sources)
          CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('${s.info.name} (${s.signal.tf})', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.text))),
                    Pill(s.info.family, color: AppColors.blue, bg: AppColors.blueBg, size: 10.5),
                  ],
                ),
                const SizedBox(height: 6),
                Text(s.signal.note, style: bodyText),
                const SizedBox(height: 8),
                _StatsLine(s.stats, c.targetPct, c.partialPlan),
              ],
            ),
          ),
        if (otherReasons.isNotEmpty)
          CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final x in otherReasons)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.check_circle, size: 16, color: AppColors.green),
                        const SizedBox(width: 8),
                        Expanded(child: Text(x, style: bodyText)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (c.warnings.isNotEmpty) ...[
          const SectionTitle('Warnings'),
          CardBox(
            border: AppColors.amberBg,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final w in c.warnings)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.warning_amber_rounded, size: 16, color: AppColors.amber),
                        const SizedBox(width: 8),
                        Expanded(child: Text(w, style: bodyText)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (r != null) ...[
          const SectionTitle('Coin stats'),
          CardBox(
            child: Column(
              children: [
                StatRow('24h change', fmtPct(r.change24h),
                    color: r.change24h >= 0 ? AppColors.green : AppColors.red),
                StatRow('24h volume', fmtUsd(r.ticker.turnoverUsd)),
                if (r.ticker.oiUsd > 0) StatRow('Open interest', fmtUsd(r.ticker.oiUsd)),
                if (r.ticker.fundingRate != null)
                  StatRow('Funding rate', '${r.ticker.fundingRate!.toStringAsFixed(4)}%'),
                StatRow('4h trend', trendText(r.trend),
                    color: r.trend > 0 ? AppColors.green : (r.trend < 0 ? AppColors.red : AppColors.muted)),
                StatRow('1h RSI', r.rsi1h.isNaN ? '-' : r.rsi1h.toStringAsFixed(0)),
                StatRow('1h ATR', fmtPct(r.atrPct, digits: 2, sign: false)),
                StatRow('Avg daily range (14d)', fmtPct(r.adrPct, sign: false)),
                StatRow('Days moving ${c.targetPct.toStringAsFixed(0)}%+', '${r.bigDays} of ${r.daysCounted}'),
              ],
            ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: SizedBox(
            height: 48,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: sideColor(c.side), foregroundColor: AppColors.bg),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: callAsText(c)));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Call copied')));
              },
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Copy call', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: Text(
            'A call is a setup, not a promise. Backtest numbers are from recent Delta data and can change. Forward-test on Delta demo before using real money. Not financial advice.',
            style: mutedSmall,
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}

class _StatsLine extends StatelessWidget {
  final StratStats st;
  final double targetPct;
  final bool safePlan;
  const _StatsLine(this.st, this.targetPct, this.safePlan);

  @override
  Widget build(BuildContext context) {
    final good = st.hasEdge;
    final col = !st.reliable ? AppColors.muted : (good ? AppColors.green : AppColors.red);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: AppColors.card2, borderRadius: BorderRadius.circular(10)),
      child: Row(
        children: [
          Icon(good ? Icons.verified : Icons.query_stats, size: 16, color: col),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              st.n == 0
                  ? 'Backtest: no past trades on Delta yet'
                  : 'Backtest: ${st.n} trades, ${(st.winRate * 100).toStringAsFixed(0)}% ${safePlan ? 'reached +1R' : 'hit ${targetPct.toStringAsFixed(0)}%'}, avg ${fmtR(st.avgR)} - ${st.verdict}',
              style: TextStyle(color: col, fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
