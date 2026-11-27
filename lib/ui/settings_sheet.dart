import 'package:flutter/material.dart';

import '../format.dart';
import '../settings.dart';
import '../theme.dart';

/// Opens the settings sheet. Returns true when the user saved changes.
Future<bool> showSettingsSheet(BuildContext context, AppSettings s) async {
  // work on copies so "close" discards changes
  var minScore = s.minScore.toDouble().clamp(40.0, 90.0).toDouble();
  var target = s.params.targetPct.clamp(3.0, 15.0).toDouble();
  var maxStop = s.params.maxStopPct.clamp(1.0, 8.0).toDouble();
  var minVol = s.params.minTurnoverUsd;
  var auto = s.autoMinutes;
  var risk = s.riskUsd;
  var shorts = s.params.includeShorts;
  var proven = s.params.onlyProven;
  var use15 = s.params.use15m;
  var plan = s.params.plan;

  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.bg,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        Widget chips<T>(List<T> values, T current, String Function(T) label, void Function(T) pick) {
          return Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final v in values)
                ChoiceChip(
                  label: Text(label(v)),
                  selected: v == current,
                  onSelected: (_) => setLocal(() => pick(v)),
                ),
            ],
          );
        }

        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.85,
          maxChildSize: 0.95,
          minChildSize: 0.4,
          builder: (ctx, controller) => ListView(
            controller: controller,
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            children: [
              const Text('Scanner settings', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.text)),
              const SizedBox(height: 18),
              _label('Trade plan', plan == 1 ? 'Safe' : 'Full'),
              const SizedBox(height: 6),
              chips<int>(const [1, 0], plan, (v) => v == 1 ? 'Safe: 50% at +1R, stop to entry' : 'Full: all to target',
                  (v) => plan = v),
              const SizedBox(height: 4),
              const Text('Safe wins more often (it only needs +1R). Full makes more per winner. The Strategies tab shows the numbers for the plan you pick.',
                  style: mutedSmall),
              const SizedBox(height: 18),
              _label('Minimum call score', '${minScore.round()}'),
              Slider(
                value: minScore,
                min: 40,
                max: 90,
                divisions: 10,
                label: '${minScore.round()}',
                onChanged: (v) => setLocal(() => minScore = v),
              ),
              _label('Profit target', '${target.toStringAsFixed(0)}%'),
              Slider(
                value: target,
                min: 3,
                max: 15,
                divisions: 12,
                label: '${target.toStringAsFixed(0)}%',
                onChanged: (v) => setLocal(() => target = v),
              ),
              _label('Maximum stop-loss', '${maxStop.toStringAsFixed(1)}%'),
              Slider(
                value: maxStop,
                min: 1,
                max: 8,
                divisions: 14,
                label: '${maxStop.toStringAsFixed(1)}%',
                onChanged: (v) => setLocal(() => maxStop = v),
              ),
              const Text('Tighter = more "sniper" calls with better reward:risk, but fewer of them.', style: mutedSmall),
              const SizedBox(height: 18),
              _label('Skip coins with 24h volume below', fmtUsd(minVol)),
              const SizedBox(height: 6),
              chips<double>(const [100000, 250000, 1000000, 5000000], minVol, fmtUsd, (v) => minVol = v),
              const SizedBox(height: 18),
              _label('Auto re-scan while the app is open', auto == 0 ? 'Off' : 'Every $auto min'),
              const SizedBox(height: 6),
              chips<int>(const [0, 5, 15, 30, 60], auto, (v) => v == 0 ? 'Off' : '$v min', (v) => auto = v),
              const SizedBox(height: 18),
              _label('Risk per trade (for position size)', '\$${risk.toStringAsFixed(0)}'),
              const SizedBox(height: 6),
              chips<double>(const [5, 10, 25, 50, 100], risk, (v) => '\$${v.toStringAsFixed(0)}', (v) => risk = v),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('15m sniper entries', style: TextStyle(color: AppColors.text)),
                subtitle: const Text('Also scan 15m candles, only in the direction of the 4h trend. First scan downloads more data.', style: mutedSmall),
                value: use15,
                onChanged: (v) => setLocal(() => use15 = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Show SHORT calls', style: TextStyle(color: AppColors.text)),
                subtitle: const Text('Turn off to see LONG calls only', style: mutedSmall),
                value: shorts,
                onChanged: (v) => setLocal(() => shorts = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Only proven strategies', style: TextStyle(color: AppColors.text)),
                subtitle: const Text('Hide calls from strategies with no positive backtest on Delta (30+ trades)', style: mutedSmall),
                value: proven,
                onChanged: (v) => setLocal(() => proven = v),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 48,
                child: FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text('Save & re-scan', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );

  if (saved != true) return false;
  s.minScore = minScore.round();
  s.params.targetPct = target;
  s.params.maxStopPct = maxStop;
  s.params.minTurnoverUsd = minVol;
  s.autoMinutes = auto;
  s.riskUsd = risk;
  s.params.includeShorts = shorts;
  s.params.onlyProven = proven;
  s.params.use15m = use15;
  s.params.plan = plan;
  await s.save();
  return true;
}

Widget _label(String title, String value) {
  return Row(
    children: [
      Expanded(child: Text(title, style: const TextStyle(color: AppColors.text, fontSize: 14, fontWeight: FontWeight.w600))),
      Text(value, style: numStyle(size: 14, color: AppColors.green)),
    ],
  );
}
