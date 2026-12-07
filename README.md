# Sensor Fusion Visualizer

An interactive Flutter app that shows what a Kalman filter actually does to a
noisy position signal. A simulated target moves along a known ground-truth
trajectory, a simulated sensor reports its position with Gaussian noise, and a
one-dimensional constant-velocity Kalman filter fuses those measurements in real
time. Truth, raw measurements and the fused estimate are drawn on the same
chart, so the smoothing, the lag and the effect of each noise setting are
visible while the run plays.

Everything is simulated offline in pure Dart. The app makes no network calls of
its own and stores nothing. Build the web release with
`--no-web-resources-cdn` (as the commands below and CI do) so CanvasKit and the
fonts are embedded locally and even the first load needs no CDN.

![The completed run: truth, noisy measurements and the Kalman estimate](docs/preview.png)

## What it shows

- **Ground truth** — the analytic trajectory of the target (white line).
- **Noisy sensor** — 20 Hz position measurements with a configurable standard
  deviation (orange dots).
- **Kalman estimate** — the fused position with a shaded ±1σ uncertainty band
  (teal line), plus the live velocity estimate.
- **Live error metrics** — filter RMSE, raw-sensor RMSE and the resulting error
  reduction, all over the run so far.
- **Two sliders** — process noise `q` (logarithmic, 0.01–10 m²/s⁴) and sensor
  noise `σ` (0–5 m) — recompute the filter gains while it is running.
- **Pause / resume, reset and replay** — the run stops at the end of the
  trajectory instead of looping silently, so the finished chart stays readable.

With the default settings (`q = 2.0 m²/s⁴`, `σ = 2.5 m`, seed 1) the finished
20 s run reports roughly **0.6 m filter RMSE against 2.4 m for the raw sensor**,
about a 76 % error reduction. Lower `q` smooths harder but lags when the target
accelerates; higher `q` tracks the acceleration but lets more noise through.

## Running it

Requires Flutter 3.50 or newer (Dart 3.14+). The project depends on
`package:material_ui`, which is the current Material package for this SDK.

```bash
flutter pub get

# Interactive app in Chrome
flutter run -d chrome

# Or on the desktop
flutter run -d macos

# Static web build (output in build/web); the CDN flag embeds CanvasKit and
# fonts so the built app loads offline on first visit
flutter build web --release --no-web-resources-cdn

# Serve the built app locally
cd build/web && python3 -m http.server 8000
# then open http://localhost:8000
```

Checks:

```bash
flutter analyze
flutter test
```

## How the simulation works

### Ground truth

`TruthTrajectory` is a list of constant-acceleration segments, integrated
analytically rather than stepped numerically, so the truth has no integration
drift. The demo path is four segments — pull away at 0.75 m/s² for 4 s, cruise
at 3 m/s for 5 s, slow down at −0.5 m/s² for 4 s, then accelerate at 0.4 m/s²
for 7 s — for 20 s and about 46 m of travel.

### Sensor

A measurement is `z = x_true + σ · n` with `n` a standard normal draw. The noise
source is a xorshift32 generator feeding a Box–Muller transform, so a given seed
always produces the same sequence and a reset replays the identical run. The
generator is warmed up and its seed is mixed before use; without that, small
seeds such as `1` start with a tiny uniform draw and put a 4σ outlier in the very
first sample.

### Filter

The state is `x = [position, velocity]ᵀ` with a constant-velocity transition

```text
F = [1  dt]      H = [1  0]
    [0   1]
```

and discrete white-noise-acceleration process noise. Here `q` is the variance
of the acceleration increment applied over one prediction step
(`m²/s⁴`), not a continuous-time spectral density:

```text
Q = q · [dt⁴/4  dt³/2]
        [dt³/2  dt²  ]
R = σ²
```

Each step predicts and then fuses one measurement:

```text
x⁻ = F x            P⁻ = F P Fᵀ + Q
y  = z − H x⁻       S  = H P⁻ Hᵀ + R
K  = P⁻ Hᵀ S⁻¹
x  = x⁻ + K y       P  = (I − K H) P⁻ (I − K H)ᵀ + K R Kᵀ
```

`P` is stored as four scalars and updated in Joseph form to preserve symmetry
and positive semi-definiteness even when `R = 0`. Its diagonal gives the ±1σ
band drawn on the chart. The sample period is 50 ms and the model step is
0.05 s, so the app runs at real time.

## Project layout

```text
lib/
  main.dart                  entry point
  src/
    kalman_filter.dart       constant-velocity filter, covariance algebra
    simulation.dart          seeded noise, truth trajectory, FusionModel
    controller.dart          timer-driven playback, sliders, reset/replay
    app.dart                 theme, header, chart card, responsive layout
    ui/
      fusion_chart.dart      CustomPainter for truth, sensor, estimate, band
      control_panel.dart     sliders and metric readouts
test/
  kalman_filter_test.dart    17 unit tests: predict/update, Joseph covariance, gain, validation
  simulation_test.dart       23 unit tests: noise, trajectory, FusionModel, eviction, RMSE
  controller_test.dart       12 unit tests: playback, reset, clamping, disposal
  fusion_chart_test.dart      4 widget tests: painting at several sizes
  app_test.dart              11 widget tests: layout, sliders, units, buttons
```

`FusionModel`, `TruthTrajectory`, `GaussianNoise` and `KalmanFilter1D` contain no
Flutter imports, so the whole pipeline is unit-testable without pumping widgets.

## Tests

67 unit and widget tests covering the filter, simulation, controller, painter,
and responsive UI:

| File | Tests | Covers |
| --- | --- | --- |
| `kalman_filter_test.dart` | 17 | exact prediction, `Q` inflation and `q` units (per-step acceleration variance, `m²/s⁴`), gain limits at `R = 0` and `R → ∞`, Joseph-form covariance symmetry/PSD over 2 000 steps and at `R = 0`, input validation, convergence, RMSE gain over the raw sensor |
| `simulation_test.dart` | 23 | seed reproducibility, Gaussian mean/variance over 40 000 draws, analytic segment integration, clamping, sample cadence, `maxSamples` eviction, completion, slider effects, metric definitions |
| `controller_test.dart` | 12 | one sample per tick, pause/resume, reset replaying the same data, clamping, replay after completion, timer cancellation on dispose |
| `fusion_chart_test.dart` | 4 | painting a single sample, a full noisy run, repaint detection, a 240×120 canvas |
| `app_test.dart` | 11 | title/legend/metrics present, clock and sample counter, pause and reset buttons, both sliders and log-scale bounds, `q` unit label, Replay state, no overflow at 390×844 |

The widget tests drive the real widgets with injected controllers and fake time,
so they check behaviour that a screenshot cannot: that pausing freezes the
sample count, that reset rewinds to `t = 0`, and that dragging each slider moves
the corresponding filter parameter.

## Limitations

- **One dimension, one model.** Position only, with a constant-velocity motion
  model. A real tracker would carry acceleration in the state (or switch models
  per manoeuvre), and a vehicle case needs at least 2D position and heading.
- **Idealised sensor.** Additive white Gaussian noise only: no bias, drift,
  dropouts, outliers, quantisation or correlated noise. Those are exactly the
  cases where a plain Kalman filter needs gating, robust updates or an IMM.
- **Fixed, hand-written scenario.** The trajectory is a 20 s scripted path, not
  a recorded drive, and the run stops at its end; there is no import or export
  of the trajectory or of the estimates.
- **Timing is approximate.** The simulation is driven by a Flutter timer at
  20 Hz. Frames that arrive late are not caught up, so the wall-clock duration
  of a run depends on the machine; the simulated time axis stays exact.
- **No tuning aids.** The sliders change `q` and `σ` directly. There is no
  consistency check (NEES/NIS) or log-likelihood plot to judge whether a setting
  is statistically right.
- **Platform coverage.** Developed and tested against the web build and widget
  tests. The Android, iOS and macOS shells are standard Flutter platform
  templates and were not exercised.

## License

MIT — see [LICENSE](LICENSE). Copyright (c) 2026 Cem C.
