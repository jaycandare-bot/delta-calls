import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../scanner.dart';
import '../strategies.dart';
import '../theme.dart';
import 'widgets.dart';

// ============================================================================
// Calls tab
class CallsTab extends StatelessWidget {
  final ScanResult result;
  final int minScore;
  final Side? sideFilter;
  final ValueChanged<Side?> onSideFilter;
  final void Function(TradeCall call) onOpen;
  final Future<void> Function() onRefresh;
  final double targetPct;

  const CallsTab({
    super.key,
    required this.result,
    required this.minScore,
    required this.sideFilter,
    required this.onSideFilter,
    required this.onOpen,
    required this.onRefresh,
    required this.targetPct,
  });

  @override
  Widget build(BuildContext context) {
    final all = result.calls.where((c) => c.score >= minScore).toList();
    final shown = sideFilter == null ? all : all.where((c) => c.side == sideFilter).toList();
    final longs = all.where((c) => c.side == Side.long).length;
    final shorts = all.length - longs;

    return RefreshIndicator(
      color: AppColors.green,
      backgroundColor: AppColors.card,
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 4, bottom: 24),
        children: [
          MarketStrip(result: result),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: Text('All ${all.length}'),
                  selected: sideFilter == null,
                  onSelected: (_) => onSideFilter(null),
                ),
                ChoiceChip(
                  label: Text('Long $longs'),
                  selected: sideFilter == Side.long,
                  onSelected: (_) => onSideFilter(Side.long),
                ),
                ChoiceChip(
                  label: Text('Short $shorts'),
                  selected: sideFilter == Side.short,
                  onSelected: (_) => onSideFilter(Side.short),
                ),
              ],
            ),
          ),
          if (shown.isEmpty)
            EmptyState(
              icon: Icons.radar,
              title: 'No calls above score $minScore right now',
              body: result.calls.isEmpty
                  ? 'No strategy fired on the last 3 closed 1h candles. Sniper setups are rare - that is normal. The app re-scans automatically.'
                  : '${result.calls.length} weaker setups are hidden. Lower the minimum score in settings to see them.',
            ),
          for (final c in shown) CallCard(call: c, onTap: () => onOpen(c)),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Text(
              'Calls fire only on closed 1h candles (no repaint). Target is ${targetPct.toStringAsFixed(0)}%, stop comes from each strategy\'s structure. Setups, not guarantees - forward-test on Delta demo first.',
              style: mutedSmall,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

class MarketStrip extends StatelessWidget {
  final ScanResult result;
  const MarketStrip({super.key, required this.result});

  @override
  Widget build(BuildContext context) {
    final btc = result.btc;
    final ch = btc?.change24h;
    final t = result.btcTrend;
    final tc = t > 0 ? AppColors.green : (t < 0 ? AppColors.red : AppColors.muted);
    return CardBox(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('BTC', style: labelTiny),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Text(btc == null ? '-' : fmtPrice(btc.price), style: numStyle(size: 16)),
                    const SizedBox(width: 8),
                    if (ch != null)
                      Text(fmtPct(ch, digits: 2),
                          style: numStyle(size: 12.5, color: ch >= 0 ? AppColors.green : AppColors.red)),
                  ],
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Text('BTC 4H TREND', style: labelTiny),
              const SizedBox(height: 4),
              Pill(trendText(t), color: tc, bg: AppColors.card2,
                  icon: t > 0 ? Icons.north_east : (t < 0 ? Icons.south_east : Icons.east)),
            ],
          ),
        ],
      ),
    );
  }
}

class CallCard extends StatelessWidget {
  final TradeCall call;
  final VoidCallback onTap;
  const CallCard({super.key, required this.call, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = call;
    final isLong = c.side == Side.long;
    return CardBox(
      onTap: onTap,
      border: c.score >= 75 ? sideBg(c.side) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SideBadge(c.side),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.symbol, style: titleText, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text('${fmtPrice(c.price)}  -  ${c.tf} signal ${fmtAgo(c.ageMin)}', style: numStyle(size: 12, color: AppColors.muted, weight: FontWeight.w500)),
                  ],
                ),
              ),
              ScoreBadge(c.score, c.grade),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: LevelBox('ENTRY', c.entry)),
              const SizedBox(width: 6),
              Expanded(
                  child: LevelBox('STOP', c.stop,
                      sub: '${isLong ? '-' : '+'}${c.stopPct.toStringAsFixed(1)}%', color: AppColors.red)),
              const SizedBox(width: 6),
              Expanded(
                  child: LevelBox('TARGET', c.target,
                      sub: '${isLong ? '+' : '-'}${c.targetPct.toStringAsFixed(0)}%', color: AppColors.green)),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (c.isSniper) const Pill('SNIPER', color: AppColors.amber, bg: AppColors.amberBg, icon: Icons.gps_fixed),
              Pill('R:R 1:${c.rr.toStringAsFixed(1)}', color: AppColors.text, bg: AppColors.card2),
              for (final s in c.sources)
                Pill('${s.info.name} ${s.signal.tf}',
                    color: s.stats.hasEdge ? AppColors.green : AppColors.blue,
                    bg: s.stats.hasEdge ? AppColors.greenBg : AppColors.blueBg,
                    icon: s.stats.hasEdge ? Icons.verified : null),
              if (c.warnings.isNotEmpty)
                Pill('${c.warnings.length} warning${c.warnings.length == 1 ? '' : 's'}',
                    color: AppColors.amber, bg: AppColors.amberBg, icon: Icons.warning_amber_rounded),
            ],
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// Movers tab: coins already moving 8%+ in 24h
class MoversTab extends StatelessWidget {
  final ScanResult result;
  final double targetPct;
  final void Function(TradeCall call) onOpen;
  final Future<void> Function() onRefresh;

  const MoversTab({
    super.key,
    required this.result,
    required this.targetPct,
    required this.onOpen,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final bySymbol = <String, CoinReport>{for (final r in result.reports) r.symbol: r};
    final rows = <_Mover>[];
    for (final t in result.tickers) {
      final rep = bySymbol[t.symbol];
      final ch = t.change24h ?? rep?.change24h;
      if (ch == null || ch.abs() < targetPct) continue;
      rows.add(_Mover(t, ch, rep?.call));
    }
    rows.sort((a, b) => b.change.abs().compareTo(a.change.abs()));
    final up = rows.where((r) => r.change > 0).length;

    return RefreshIndicator(
      color: AppColors.green,
      backgroundColor: AppColors.card,
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 4, bottom: 24),
        children: [
          SectionTitle('Moved ${targetPct.toStringAsFixed(0)}%+ in 24h',
              trailing: Text('$up up - ${rows.length - up} down', style: mutedSmall)),
          if (rows.isEmpty)
            EmptyState(
              icon: Icons.waves,
              title: 'No coin has moved ${targetPct.toStringAsFixed(0)}% in 24h',
              body: 'Quiet market. Check the Calls tab for setups that may start the next move.',
            ),
          for (final m in rows)
            CardBox(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              onTap: m.call == null ? null : () => onOpen(m.call!),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(m.t.symbol, style: titleText),
                        const SizedBox(height: 2),
                        Text('${fmtPrice(m.t.price)}  -  vol ${fmtUsd(m.t.turnoverUsd)}',
                            style: numStyle(size: 12, color: AppColors.muted, weight: FontWeight.w500)),
                      ],
                    ),
                  ),
                  if (m.call != null) ...[
                    Pill('${m.call!.sideText} call', color: sideColor(m.call!.side), bg: sideBg(m.call!.side)),
                    const SizedBox(width: 8),
                  ],
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: m.change >= 0 ? AppColors.greenBg : AppColors.redBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(fmtPct(m.change),
                        style: numStyle(size: 14, color: m.change >= 0 ? AppColors.green : AppColors.red, weight: FontWeight.w800)),
                  ),
                ],
              ),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Text(
              'These coins already moved. Chasing a finished move is risky - wait for a fresh call (pullback, retest) instead.',
              style: mutedSmall,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

class _Mover {
  final Ticker t;
  final double change;
  final TradeCall? call;
  _Mover(this.t, this.change, this.call);
}

// ============================================================================
// Strategies tab: live backtest of every strategy
class StrategiesTab extends StatelessWidget {
  final ScanResult result;
  final double targetPct;
  final Future<void> Function() onRefresh;

  const StrategiesTab({super.key, required this.result, required this.targetPct, required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final list = List<StrategyInfo>.from(kStrategies);
    double sortKey(StrategyInfo s) {
      final st = result.statsAll(s.id);
      return st.reliable ? st.avgR : -9.0;
    }

    list.sort((a, b) => sortKey(b).compareTo(sortKey(a)));
    final proven = kStrategies.where((s) =>
        result.stats(s.id, Side.long, '1h').hasEdge ||
        result.stats(s.id, Side.short, '1h').hasEdge ||
        result.stats(s.id, Side.long, '15m').hasEdge ||
        result.stats(s.id, Side.short, '15m').hasEdge).length;

    return RefreshIndicator(
      color: AppColors.green,
      backgroundColor: AppColors.card,
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 4, bottom: 24),
        children: [
          CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Live backtest on Delta data', style: titleText),
                const SizedBox(height: 6),
                Text(
                  '${result.totalTrades} past signals on ${result.scanned} coins: ~80 days of 1h candles'
                  '${result.use15m ? ' and ~20 days of 15m candles (15m entries only taken with the 4h trend)' : ''}. '
                  '${result.plan == 1 ? 'Trade plan SAFE: half is closed at +1R and the stop moves to entry; the rest runs to +${targetPct.toStringAsFixed(0)}%. "Win" = reached +1R.' : 'Trade plan FULL: the whole position runs to +${targetPct.toStringAsFixed(0)}% or the stop. "Win" = hit the target.'} '
                  'Trades close after 4 days at the latest. Fees of 0.1% are included. '
                  'If the stop and a profit level are inside the same candle it is counted as a loss.',
                  style: bodyText,
                ),
                const SizedBox(height: 10),
                Text('$proven of ${kStrategies.length} strategies show a positive edge right now.',
                    style: const TextStyle(color: AppColors.amber, fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                const Text(
                  'Avg R = average result per trade in units of risk. +0.3R means risking \$10 made \$3 per trade on average. 30+ trades are needed before trusting a number.',
                  style: mutedSmall,
                ),
              ],
            ),
          ),
          for (final s in list) _StrategyCard(info: s, result: result),
        ],
      ),
    );
  }
}

class _StrategyCard extends StatelessWidget {
  final StrategyInfo info;
  final ScanResult result;
  const _StrategyCard({required this.info, required this.result});

  @override
  Widget build(BuildContext context) {
    return CardBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(info.name, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppColors.text))),
              Pill(info.family, color: AppColors.blue, bg: AppColors.blueBg, size: 10.5),
            ],
          ),
          const SizedBox(height: 6),
          Text(info.about, style: const TextStyle(color: AppColors.muted, fontSize: 12.5, height: 1.35)),
          const SizedBox(height: 10),
          _SideStats(Side.long, '1h', result.stats(info.id, Side.long, '1h')),
          const SizedBox(height: 6),
          _SideStats(Side.short, '1h', result.stats(info.id, Side.short, '1h')),
          if (result.use15m && k15mStrategies.contains(info.id)) ...[
            const SizedBox(height: 6),
            _SideStats(Side.long, '15m', result.stats(info.id, Side.long, '15m')),
            const SizedBox(height: 6),
            _SideStats(Side.short, '15m', result.stats(info.id, Side.short, '15m')),
          ],
        ],
      ),
    );
  }
}

class _SideStats extends StatelessWidget {
  final Side side;
  final String tf;
  final StratStats st;
  const _SideStats(this.side, this.tf, this.st);

  @override
  Widget build(BuildContext context) {
    final vc = !st.reliable ? AppColors.muted : (st.avgR > 0 ? AppColors.green : AppColors.red);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: AppColors.card2, borderRadius: BorderRadius.circular(10)),
      child: Row(
        children: [
          SizedBox(
            width: 68,
            child: Text('${sideLabel(side)} $tf',
                style: TextStyle(color: sideColor(side), fontSize: 12, fontWeight: FontWeight.w800)),
          ),
          Expanded(child: _cell('Trades', '${st.n}')),
          Expanded(child: _cell('Win', st.n == 0 ? '-' : '${(st.winRate * 100).toStringAsFixed(0)}%')),
          Expanded(child: _cell('Avg', st.n == 0 ? '-' : fmtR(st.avgR))),
          Text(st.verdict, style: TextStyle(color: vc, fontSize: 11.5, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }

  Widget _cell(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: labelTiny),
        Text(value, style: numStyle(size: 13)),
      ],
    );
  }
}
