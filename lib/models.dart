/// Plain data types shared by the API client, engine and UI.

class Candle {
  final int time; // unix seconds, bar open time
  final double open;
  final double high;
  final double low;
  final double close;
  final double volume;

  const Candle(this.time, this.open, this.high, this.low, this.close, this.volume);
}

/// Parses numbers that Delta may send as num or as String.
double? toDouble(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v);
  return null;
}

class Ticker {
  final String symbol;
  final double last; // last traded price
  final double mark; // mark price
  final double open24h; // price 24h ago (0 if unknown)
  final double turnoverUsd; // 24h traded value in USD
  final double oiUsd; // open interest in USD
  final double? fundingRate; // as reported by Delta

  const Ticker({
    required this.symbol,
    required this.last,
    required this.mark,
    required this.open24h,
    required this.turnoverUsd,
    required this.oiUsd,
    this.fundingRate,
  });

  /// Price used everywhere in the app: last traded, else mark.
  double get price => last > 0 ? last : mark;

  /// 24h change in percent, or null when Delta did not send the 24h open.
  double? get change24h {
    if (open24h <= 0 || price <= 0) return null;
    return (price / open24h - 1) * 100;
  }

  static Ticker? fromJson(Map j) {
    final sym = j['symbol'];
    if (sym is! String || sym.isEmpty) return null;
    final type = j['contract_type'];
    if (type is String && type != 'perpetual_futures') return null;
    final status = j['product_trading_status'];
    if (status is String && status.isNotEmpty && status != 'operational') return null;
    final last = toDouble(j['close']) ?? 0;
    final mark = toDouble(j['mark_price']) ?? 0;
    if (last <= 0 && mark <= 0) return null;
    return Ticker(
      symbol: sym,
      last: last,
      mark: mark,
      open24h: toDouble(j['open']) ?? 0,
      turnoverUsd: toDouble(j['turnover_usd']) ?? 0,
      oiUsd: toDouble(j['oi_value_usd']) ?? 0,
      fundingRate: toDouble(j['funding_rate']),
    );
  }
}

enum Side { long, short }

String sideLabel(Side s) => s == Side.long ? 'LONG' : 'SHORT';

/// Description of one strategy.
class StrategyInfo {
  final String id;
  final String name;
  final String family; // Institutional, Classic, Pattern
  final String about;
  final bool trendFollowing; // true = needs the 4h trend on its side

  const StrategyInfo(this.id, this.name, this.family, this.about, this.trendFollowing);
}

/// A strategy firing on a closed 1h candle.
class Signal {
  final String strategy; // StrategyInfo.id
  final Side side;
  final int index; // index of the 1h bar that fired
  final int time; // open time of that bar
  final double entry; // close of that bar
  final double stop;
  final String note; // why it fired, in plain words
  final double volRatio; // volume of the bar vs its 48h average
  final int htf; // 4h trend at the time (+1 up, -1 down, 0 mixed)
  final int btc; // BTC 4h trend at the time
  final double rsi; // RSI at the bar
  final String tf; // '1h' or '15m'
  final int barSec; // 3600 or 900

  const Signal({
    required this.strategy,
    required this.side,
    required this.index,
    required this.time,
    required this.entry,
    required this.stop,
    required this.note,
    required this.volRatio,
    required this.htf,
    required this.btc,
    required this.rsi,
    this.tf = '1h',
    this.barSec = 3600,
  });

  double get stopPct => (entry - stop).abs() / entry * 100;
}

/// Pooled backtest results for one strategy (and side).
class StratStats {
  int n = 0;
  int wins = 0;
  int losses = 0;
  double sumR = 0;

  void add(double r, bool win, bool loss) {
    n++;
    if (win) wins++;
    if (loss) losses++;
    sumR += r;
  }

  void merge(StratStats o) {
    n += o.n;
    wins += o.wins;
    losses += o.losses;
    sumR += o.sumR;
  }

  double get winRate => n == 0 ? 0 : wins / n;
  double get avgR => n == 0 ? 0 : sumR / n;

  /// Enough trades to say something.
  bool get reliable => n >= 30;
  bool get hasEdge => reliable && avgR > 0;

  String get verdict {
    if (n == 0) return 'No trades';
    if (!reliable) return 'Too few trades';
    if (avgR >= 0.25) return 'Edge';
    if (avgR > 0) return 'Small edge';
    return 'No edge';
  }
}

/// One strategy that supports a live call, with its track record.
class CallSource {
  final StrategyInfo info;
  final Signal signal;
  final StratStats stats; // this strategy + this side, pooled over all coins

  const CallSource(this.info, this.signal, this.stats);
}

class TradeCall {
  final String symbol;
  final Side side;
  final int score; // 0-100
  final double price; // price at scan time
  final double entry;
  final double stop;
  final double target;
  final double stopPct;
  final double targetPct;
  final double rr; // reward : risk
  final int ageMin; // minutes since the main signal candle closed
  final String tf; // timeframe of the main signal
  final bool partialPlan; // true = take 50% at +1R and move stop to entry
  final double partialAt; // price of +1R
  final List<CallSource> sources;
  final List<String> reasons;
  final List<String> warnings;

  const TradeCall({
    required this.symbol,
    required this.side,
    required this.score,
    required this.price,
    required this.entry,
    required this.stop,
    required this.target,
    required this.stopPct,
    required this.targetPct,
    required this.rr,
    required this.ageMin,
    required this.tf,
    required this.partialPlan,
    required this.partialAt,
    required this.sources,
    required this.reasons,
    required this.warnings,
  });

  String get sideText => sideLabel(side);

  String get grade {
    if (score >= 75) return 'STRONG';
    if (score >= 60) return 'GOOD';
    return 'WATCH';
  }

  /// Tight stop relative to the target.
  bool get isSniper => rr >= 3 || tf == '15m';

  /// How far price has moved from the entry, in % (positive = in profit).
  double get movedPct {
    final m = (price / entry - 1) * 100;
    return side == Side.long ? m : -m;
  }

  String get key => '$symbol-${side.name}';
}

class CoinReport {
  final Ticker ticker;
  final double change24h; // percent
  final double atrPct; // 1h ATR(14) as % of price
  final double adrPct; // average daily range over 14 days, %
  final int bigDays; // days in last 14 with a range >= target %
  final int daysCounted;
  final double volRatio; // last closed 1h volume vs 48h average
  final double rsi1h;
  final int trend; // 4h trend: +1 up, -1 down, 0 mixed
  final List<double> chart; // recent 1h closes for the mini chart
  final List<Signal> recent; // signals in the last few closed bars
  final int lastIndex; // index of the last closed 1h bar
  TradeCall? call; // filled in after all coins are backtested

  CoinReport({
    required this.ticker,
    required this.lastIndex,
    required this.change24h,
    required this.atrPct,
    required this.adrPct,
    required this.bigDays,
    required this.daysCounted,
    required this.volRatio,
    required this.rsi1h,
    required this.trend,
    required this.chart,
    required this.recent,
    this.call,
  });

  String get symbol => ticker.symbol;
}
