# Delta Calls

An Android app that scans every Delta Exchange India perpetual and gives LONG / SHORT calls
with entry, stop-loss and a profit target (default +8%). It needs no API key, no laptop and no
server, because it reads Delta's public market data straight from the phone.

## What it does

* Downloads about 80 days of 1h candles for every perpetual with at least $250K of 24h volume.
* Runs 12 strategies on closed candles only, so signals never repaint:
  * Institutional (ICT / SMC): Liquidity Sweep of equal highs/lows, Order Block retest,
    Fair Value Gap retest, Structure break (BOS/CHoCH) + OTE 62-79% pullback, Wyckoff spring/upthrust
  * Classic: 4h Donchian breakout, Squeeze breakout, Volume ignition, EMA trend pullback, RSI divergence
  * Patterns: Bull/bear flag, Double bottom/top
* Backtests every strategy on that same Delta data on every scan: hit +8% before the stop within 4 days,
  fees 0.1% included, same-candle stop/target counted as a loss. The **Strategies** tab shows trades,
  win rate and average R for each one.
* Scores each live call from 0 to 100:
  * strategy track record: 35
  * several strategies agreeing (confluence): 25
  * 4h trend: 15
  * BTC trend: 10
  * volume: 10
  * reward:risk: 5
* The **Movers** tab lists coins that have already moved 8%+ in 24h.
* It re-scans automatically while the app is open (every 15 min by default) and vibrates on a new
  STRONG call. Later scans only download new candles.

## Build the APK - option A: on your Windows laptop

You need Flutter and the Android SDK. Run `flutter doctor`; it must show a green tick for
"Android toolchain". If it doesn't, install Android Studio once and run `flutter doctor --android-licenses`.

```powershell
cd delta_calls
flutter create --org com.parekhdesign --project-name delta_calls --platforms=android .
flutter build apk --release
```

The APK is at `build\app\outputs\flutter-apk\app-release.apk`. Copy it to your phone and open it.
You will need to allow "Install unknown apps" once.

`flutter create .` only adds the missing Android files. It keeps `lib/`, `pubspec.yaml` and the
ready-made `AndroidManifest.xml`, which holds the INTERNET permission.

## Build the APK - option B: GitHub builds it for you (no Android Studio needed)

1. Create a new empty repository on github.com.
2. Upload everything in this folder, including the hidden `.github` folder.
   If the web upload skips `.github`, go to the repo, choose **Add file > Create new file**, name it
   `.github/workflows/build-apk.yml`, and paste in the contents of that file.
3. Open the **Actions** tab. The "Build APK" run starts on every push, or you can use
   **Run workflow**. It takes about 6-8 minutes.
4. Open the finished run and download **delta-calls-apk** (a zip with `app-release.apk` inside).

Builds made on different computers are signed with different debug keys. If an update won't
install, uninstall the old app first.

## Notes

* Calls are setups, not guarantees. The backtest covers recent data only (~80 days). Forward-test on
  Delta demo before you trade real money.
* Settings (the sliders icon): minimum score, target %, maximum stop %, minimum volume, auto-scan
  interval, risk per trade for position sizing, show/hide shorts, and "only proven strategies".
