import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../simulation.dart';

/// Series colours shared by the chart, the legend and the metrics.
class FusionPalette {
  const FusionPalette._();

  static const Color background = Color(0xFF0B0F14);
  static const Color surface = Color(0xFF121821);
  static const Color grid = Color(0xFF223040);
  static const Color truth = Color(0xFFE8EEF5);
  static const Color sensor = Color(0xFFF2A93B);
  static const Color estimate = Color(0xFF4FD1C5);
  static const Color mutedText = Color(0xFF8FA3B8);
}

/// The chart widget: ground truth, noisy measurements and the Kalman estimate
/// with its ±1σ band, drawn against time.
class FusionChart extends StatelessWidget {
  const FusionChart({super.key, required this.model});

  final FusionModel model;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return RepaintBoundary(
      child: CustomPaint(
        painter: FusionChartPainter(
          trajectory: model.trajectory,
          samples: model.samples,
          elapsed: model.time,
          axisColor: isDark ? FusionPalette.mutedText : const Color(0xFF5B6B7B),
          gridColor: isDark ? FusionPalette.grid : const Color(0xFFD9E2EC),
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class FusionChartPainter extends CustomPainter {
  FusionChartPainter({
    required this.trajectory,
    required this.samples,
    required this.elapsed,
    required this.axisColor,
    required this.gridColor,
  });

  final TruthTrajectory trajectory;
  final List<FusionSample> samples;
  final double elapsed;
  final Color axisColor;
  final Color gridColor;

  static const double _padLeft = 62;
  static const double _padRight = 16;
  static const double _padTop = 18;
  static const double _padBottom = 32;

  double _x(double time, Rect plot) =>
      plot.left + (time / math.max(trajectory.duration, 1e-9)) * plot.width;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTRB(
      _padLeft,
      _padTop,
      math.max(_padLeft + 10, size.width - _padRight),
      math.max(_padTop + 10, size.height - _padBottom),
    );

    final yRange = _yRange();
    double y(double position) =>
        plot.bottom -
        (position - yRange.$1) / (yRange.$2 - yRange.$1) * plot.height;

    _paintGrid(canvas, plot, yRange, y);
    _paintTruth(canvas, plot, y);
    _paintMeasurements(canvas, plot, y);
    _paintEstimate(canvas, plot, y);
    _paintCursor(canvas, plot, y);
    _paintAxisTitles(canvas, plot);
  }

  /// Position range including the ground truth, measurements, and estimates.
  (double, double) _yRange() {
    final bounds = trajectory.positionBounds();
    var min = bounds.min;
    var max = bounds.max;
    for (final sample in samples) {
      min = math.min(min, math.min(sample.measurement, sample.estimatePosition));
      max = math.max(max, math.max(sample.measurement, sample.estimatePosition));
    }
    var span = max - min;
    if (span < 4) {
      final centre = (min + max) / 2;
      min = centre - 2;
      max = centre + 2;
      span = 4;
    }
    final pad = span * 0.08;
    return (min - pad, max + pad);
  }

  void _paintGrid(
    Canvas canvas,
    Rect plot,
    (double, double) range,
    double Function(double) y,
  ) {
    final paint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    final labelStyle = TextStyle(color: axisColor, fontSize: 11, height: 1);

    final yStep = _niceStep((range.$2 - range.$1) / 5);
    var tick = (range.$1 / yStep).ceil() * yStep;
    while (tick <= range.$2) {
      final yy = y(tick);
      canvas.drawLine(Offset(plot.left, yy), Offset(plot.right, yy), paint);
      _label(
        canvas,
        _trim(tick),
        Offset(plot.left - 8, yy),
        labelStyle,
        alignRight: true,
      );
      tick += yStep;
    }

    final xStep = _niceStep(trajectory.duration / 6);
    var time = 0.0;
    while (time <= trajectory.duration + 1e-9) {
      final xx = _x(time, plot);
      canvas.drawLine(Offset(xx, plot.top), Offset(xx, plot.bottom), paint);
      _label(
        canvas,
        _trim(time),
        Offset(xx, plot.bottom + 8),
        labelStyle,
        centred: true,
      );
      time += xStep;
    }

    canvas.drawLine(
      Offset(plot.left, plot.bottom),
      Offset(plot.right, plot.bottom),
      Paint()
        ..color = axisColor.withValues(alpha: 0.45)
        ..strokeWidth = 1,
    );
  }

  void _paintTruth(Canvas canvas, Rect plot, double Function(double) y) {
    final full = Path();
    const steps = 240;
    for (var i = 0; i <= steps; i++) {
      final t = trajectory.duration * i / steps;
      final point = Offset(_x(t, plot), y(trajectory.positionAt(t)));
      i == 0
          ? full.moveTo(point.dx, point.dy)
          : full.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(
      full,
      Paint()
        ..color = FusionPalette.truth.withValues(alpha: 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    if (samples.length < 2) return;
    final travelled = Path();
    for (var i = 0; i < samples.length; i++) {
      final point = Offset(
        _x(samples[i].time, plot),
        y(samples[i].truthPosition),
      );
      i == 0
          ? travelled.moveTo(point.dx, point.dy)
          : travelled.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(
      travelled,
      Paint()
        ..color = FusionPalette.truth
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  void _paintMeasurements(Canvas canvas, Rect plot, double Function(double) y) {
    final paint = Paint()..color = FusionPalette.sensor.withValues(alpha: 0.55);
    for (final sample in samples) {
      canvas.drawCircle(
        Offset(_x(sample.time, plot), y(sample.measurement)),
        1.7,
        paint,
      );
    }
  }

  void _paintEstimate(Canvas canvas, Rect plot, double Function(double) y) {
    if (samples.isEmpty) return;

    final upper = <Offset>[];
    final lower = <Offset>[];
    for (final sample in samples) {
      final x = _x(sample.time, plot);
      upper.add(Offset(x, y(sample.estimatePosition + sample.estimateSigma)));
      lower.add(Offset(x, y(sample.estimatePosition - sample.estimateSigma)));
    }
    if (samples.length > 1) {
      final band = Path()..moveTo(upper.first.dx, upper.first.dy);
      for (final point in upper.skip(1)) {
        band.lineTo(point.dx, point.dy);
      }
      for (final point in lower.reversed) {
        band.lineTo(point.dx, point.dy);
      }
      band.close();
      canvas.drawPath(
        band,
        Paint()..color = FusionPalette.estimate.withValues(alpha: 0.16),
      );
    }

    if (samples.length > 1) {
      final line = Path()
        ..moveTo(upper.first.dx, y(samples.first.estimatePosition));
      for (var i = 1; i < samples.length; i++) {
        line.lineTo(_x(samples[i].time, plot), y(samples[i].estimatePosition));
      }
      canvas.drawPath(
        line,
        Paint()
          ..color = FusionPalette.estimate
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeJoin = StrokeJoin.round,
      );
    }

    final last = samples.last;
    final centre = Offset(_x(last.time, plot), y(last.estimatePosition));
    canvas.drawCircle(centre, 6.0, Paint()..color = FusionPalette.background);
    canvas.drawCircle(centre, 4.2, Paint()..color = FusionPalette.estimate);
  }

  void _paintCursor(Canvas canvas, Rect plot, double Function(double) y) {
    final x = _x(elapsed, plot).clamp(plot.left, plot.right);
    final paint = Paint()
      ..color = FusionPalette.truth.withValues(alpha: 0.14)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(x, plot.top), Offset(x, plot.bottom), paint);
  }

  void _paintAxisTitles(Canvas canvas, Rect plot) {
    final style = TextStyle(color: axisColor, fontSize: 11, height: 1);
    _label(canvas, 'position (m)', Offset(plot.left, plot.top - 12), style);
    _label(
      canvas,
      'time (s)',
      Offset(plot.right, plot.top - 12),
      style,
      alignRight: true,
    );
  }

  void _label(
    Canvas canvas,
    String text,
    Offset anchor,
    TextStyle style, {
    bool alignRight = false,
    bool centred = false,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    var dx = anchor.dx;
    if (alignRight) dx -= painter.width;
    if (centred) dx -= painter.width / 2;
    final dy = alignRight || centred
        ? anchor.dy - painter.height / 2
        : anchor.dy;
    painter.paint(canvas, Offset(dx, dy));
  }

  static double _niceStep(double raw) {
    if (raw <= 0 || raw.isNaN) return 1;
    final magnitude = math
        .pow(10, (math.log(raw) / math.ln10).floor())
        .toDouble();
    final normalised = raw / magnitude;
    final factor = normalised <= 1
        ? 1.0
        : normalised <= 2
        ? 2.0
        : normalised <= 5
        ? 5.0
        : 10.0;
    return factor * magnitude;
  }

  static String _trim(double value) {
    final rounded = value.abs() < 1e-9 ? 0.0 : value;
    return rounded == rounded.roundToDouble()
        ? rounded.toStringAsFixed(0)
        : rounded.toStringAsFixed(1);
  }

  @override
  bool shouldRepaint(FusionChartPainter old) =>
      old.trajectory != trajectory ||
      old.samples.length != samples.length ||
      old.elapsed != elapsed ||
      old.axisColor != axisColor ||
      old.gridColor != gridColor ||
      (samples.isNotEmpty &&
          old.samples.isNotEmpty &&
          (old.samples.last.estimatePosition != samples.last.estimatePosition ||
              old.samples.last.measurement != samples.last.measurement));
}
