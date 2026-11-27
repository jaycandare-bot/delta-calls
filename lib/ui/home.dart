import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../format.dart';
import '../models.dart';
import '../scanner.dart';
import '../settings.dart';
import '../theme.dart';
import 'detail.dart';
import 'settings_sheet.dart';
import 'tabs.dart';
import 'widgets.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final Scanner _scanner = Scanner();
  AppSettings _settings = AppSettings();
  ScanResult? _result;
  bool _scanning = false;
  int _done = 0;
  int _total = 0;
  String? _error;
  int _tab = 0;
  Side? _sideFilter;
  Timer? _timer;
  final Set<String> _known = {};
  bool _hadFirstScan = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  Future<void> _init() async {
    final s = await AppSettings.load();
    if (!mounted) return;
    setState(() => _settings = s);
    _restartTimer();
    await _scan();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _scanning) return;
    final r = _result;
    if (r == null || DateTime.now().difference(r.at).inMinutes >= 5) {
      _scan();
    }
  }

  void _restartTimer() {
    _timer?.cancel();
    _timer = null;
    final m = _settings.autoMinutes;
    if (m > 0) {
      _timer = Timer.periodic(Duration(minutes: m), (_) {
        if (!_scanning) _scan();
      });
    }
  }

  Future<void> _scan() async {
    if (_scanning) return;
    setState(() {
      _scanning = true;
      _error = null;
      _done = 0;
      _total = 0;
    });
    try {
      final r = await _scanner.run(_settings.params, (d, t) {
        if (mounted) {
          setState(() {
            _done = d;
            _total = t;
          });
        }
      });
      if (!mounted) return;
      final fresh = r.calls
          .where((c) => c.score >= 75 && c.score >= _settings.minScore && !_known.contains(c.key))
          .toList();
      _known
        ..clear()
        ..addAll(r.calls.map((c) => c.key));
      setState(() {
        _result = r;
        _scanning = false;
      });
      if (_hadFirstScan && fresh.isNotEmpty) {
        HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          duration: const Duration(seconds: 8),
          content: Text('New STRONG call: ${fresh.map((c) => '${c.sideText} ${c.symbol}').join(', ')}'),
        ));
      }
      _hadFirstScan = true;
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _openSettings() async {
    final changed = await showSettingsSheet(context, _settings);
    if (!changed || !mounted) return;
    setState(() {});
    _restartTimer();
    await _scan();
  }

  void _openCall(TradeCall c) {
    final r = _result;
    CoinReport? rep;
    if (r != null) {
      for (final x in r.reports) {
        if (x.symbol == c.symbol) rep = x;
      }
    }
    showCallDetail(context, c, rep, _settings.riskUsd);
  }

  String _status() {
    final r = _result;
    if (_scanning) {
      return _total > 0 ? 'Scanning $_done / $_total coins...' : 'Loading Delta markets...';
    }
    if (r == null) return 'Not scanned yet';
    final fail = r.failed > 0 ? ' - ${r.failed} failed' : '';
    final auto = _settings.autoMinutes > 0 ? ' - auto ${_settings.autoMinutes}m' : '';
    return '${r.scanned} coins - ${fmtClock(r.at)}$fail$auto';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 16,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Delta Calls', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.text)),
            Text(_status(), style: mutedSmall),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.tune, color: AppColors.text),
            onPressed: _scanning ? null : _openSettings,
          ),
          IconButton(
            tooltip: 'Scan now',
            icon: _scanning
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.green),
                  )
                : const Icon(Icons.refresh, color: AppColors.text),
            onPressed: _scanning ? null : _scan,
          ),
          const SizedBox(width: 4),
        ],
        bottom: _scanning
            ? PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: LinearProgressIndicator(
                  value: _total > 0 ? _done / _total : null,
                  minHeight: 3,
                  color: AppColors.green,
                  backgroundColor: AppColors.card,
                ),
              )
            : null,
      ),
      body: _body(),
      bottomNavigationBar: NavigationBar(
        backgroundColor: AppColors.card,
        indicatorColor: AppColors.greenBg,
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.gps_not_fixed),
            selectedIcon: const Icon(Icons.gps_fixed, color: AppColors.green),
            label: 'Calls${_result == null ? '' : ' (${_result!.calls.where((c) => c.score >= _settings.minScore).length})'}',
          ),
          const NavigationDestination(
            icon: Icon(Icons.local_fire_department_outlined),
            selectedIcon: Icon(Icons.local_fire_department, color: AppColors.green),
            label: 'Movers',
          ),
          const NavigationDestination(
            icon: Icon(Icons.query_stats),
            selectedIcon: Icon(Icons.query_stats, color: AppColors.green),
            label: 'Strategies',
          ),
        ],
      ),
    );
  }

  Widget _body() {
    final r = _result;
    if (r == null) {
      if (_error != null) {
        return EmptyState(
          icon: Icons.wifi_off,
          title: 'Could not load Delta data',
          body: _error!,
          action: FilledButton(onPressed: _scan, child: const Text('Try again')),
        );
      }
      return const EmptyState(
        icon: Icons.radar,
        title: 'Scanning every Delta India perpetual',
        body: 'The first scan downloads 80 days of 1h and 20 days of 15m candles per coin and backtests every strategy. '
            'It takes a couple of minutes; later scans only fetch new candles and are much faster.',
      );
    }

    final Widget tab;
    switch (_tab) {
      case 1:
        tab = MoversTab(
          result: r,
          targetPct: _settings.params.targetPct,
          onOpen: _openCall,
          onRefresh: _scan,
        );
        break;
      case 2:
        tab = StrategiesTab(result: r, targetPct: _settings.params.targetPct, onRefresh: _scan);
        break;
      default:
        tab = CallsTab(
          result: r,
          minScore: _settings.minScore,
          sideFilter: _sideFilter,
          onSideFilter: (s) => setState(() => _sideFilter = s),
          onOpen: _openCall,
          onRefresh: _scan,
          targetPct: _settings.params.targetPct,
        );
    }

    if (_error == null) return tab;
    return Column(
      children: [
        Container(
          width: double.infinity,
          color: AppColors.redBg,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text('Last scan failed: $_error', style: const TextStyle(color: AppColors.red, fontSize: 12.5)),
        ),
        Expanded(child: tab),
      ],
    );
  }
}
