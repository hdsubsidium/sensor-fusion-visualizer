import 'dart:math' as math;

import 'kalman_filter.dart';

/// Deterministic Gaussian noise source.
///
/// A xorshift32 generator feeds a Box–Muller transform, so a given seed always
/// produces the same standard-normal sequence on every platform. That keeps the
/// simulation reproducible in tests and lets the visualiser replay a run.
class GaussianNoise {
  GaussianNoise({int seed = 1}) : _state = _normaliseSeed(seed) {
    // xorshift32 needs a few rounds before its output is well mixed. Without
    // this, small seeds (1, 2, ...) start with a tiny first uniform draw and
    // produce a 4σ outlier as the very first sample.
    for (var i = 0; i < 4; i++) {
      _nextUint32();
    }
  }

  int _state;
  double? _spare;

  static int _normaliseSeed(int seed) {
    final mixed = (seed & 0xFFFFFFFF) ^ 0x9E3779B9;
    return mixed == 0 ? 0x6D2B79F5 : mixed;
  }

  static const int _mask = 0xFFFFFFFF;

  int _nextUint32() {
    var x = _state;
    x ^= (x << 13) & _mask;
    x ^= x >> 17;
    x ^= (x << 5) & _mask;
    _state = x & _mask;
    return _state;
  }

  /// Uniform draw in the open interval (0, 1).
  double _nextUniform() => (_nextUint32() + 0.5) / 4294967296.0;

  /// Next standard-normal sample (mean 0, variance 1).
  double next() {
    final cached = _spare;
    if (cached != null) {
      _spare = null;
      return cached;
    }
    final u1 = _nextUniform();
    final u2 = _nextUniform();
    final radius = math.sqrt(-2.0 * math.log(u1));
    final theta = 2.0 * math.pi * u2;
    _spare = radius * math.sin(theta);
    return radius * math.cos(theta);
  }
}

/// One constant-acceleration leg of the ground-truth trajectory.
class TruthSegment {
  const TruthSegment({
    required this.duration,
    required this.startVelocity,
    required this.acceleration,
  });

  final double duration;
  final double startVelocity;
  final double acceleration;

  double get endVelocity => startVelocity + acceleration * duration;

  double displacement() =>
      startVelocity * duration + 0.5 * acceleration * duration * duration;
}

/// Analytic ground truth: piecewise-constant acceleration, integrated exactly.
class TruthTrajectory {
  TruthTrajectory({
    required List<TruthSegment> segments,
    this.startPosition = 0,
  }) : segments = List<TruthSegment>.unmodifiable(segments) {
    if (this.segments.isEmpty) {
      throw ArgumentError('a trajectory needs at least one segment');
    }
    if (startPosition.isNaN || startPosition.isInfinite) {
      throw ArgumentError.value(
        startPosition,
        'startPosition',
        'must be finite',
      );
    }
    var t = 0.0;
    var p = startPosition;
    for (final segment in this.segments) {
      if (segment.duration.isNaN ||
          segment.duration.isInfinite ||
          segment.duration <= 0) {
        throw ArgumentError('segment durations must be finite and positive');
      }
      _starts.add(_SegmentStart(time: t, position: p));
      t += segment.duration;
      p += segment.displacement();
    }
    _duration = t;
  }

  final List<TruthSegment> segments;
  final double startPosition;

  final List<_SegmentStart> _starts = <_SegmentStart>[];
  late final double _duration;

  double get duration => _duration;

  int _indexAt(double t) {
    for (var i = 0; i < segments.length; i++) {
      if (t < _starts[i].time + segments[i].duration) return i;
    }
    return segments.length - 1;
  }

  double _clampedTime(double t) => t.clamp(0.0, _duration);

  /// Position in metres at time [t]; clamped to the ends of the run.
  double positionAt(double t) {
    final time = _clampedTime(t);
    final i = _indexAt(time);
    final segment = segments[i];
    final localTime = time - _starts[i].time;
    return _starts[i].position +
        segment.startVelocity * localTime +
        0.5 * segment.acceleration * localTime * localTime;
  }

  /// Velocity in m/s at time [t]; clamped to the ends of the run.
  double velocityAt(double t) {
    final time = _clampedTime(t);
    final i = _indexAt(time);
    final segment = segments[i];
    final localTime = time - _starts[i].time;
    return segment.startVelocity + segment.acceleration * localTime;
  }

  late final PositionBounds _defaultBounds = _computeBounds(400);

  /// Sampled position range over the whole run, used to size the chart axis.
  PositionBounds positionBounds({int samples = 400}) {
    if (samples == 400) return _defaultBounds;
    if (samples <= 0) {
      throw ArgumentError.value(samples, 'samples', 'must be positive');
    }
    return _computeBounds(samples);
  }

  PositionBounds _computeBounds(int samples) {
    var min = positionAt(0);
    var max = min;
    for (var i = 1; i <= samples; i++) {
      final value = positionAt(_duration * i / samples);
      if (value < min) min = value;
      if (value > max) max = value;
    }
    return PositionBounds(min: min, max: max);
  }
}

class _SegmentStart {
  const _SegmentStart({required this.time, required this.position});
  final double time;
  final double position;
}

class PositionBounds {
  const PositionBounds({required this.min, required this.max});
  final double min;
  final double max;
  double get span => max - min;
}

/// The demo trajectory: accelerate from rest, cruise, slow down, then pull away
/// again. Twenty seconds long with a top speed of 3.8 m/s.
final TruthTrajectory demoTrajectory = TruthTrajectory(
  segments: <TruthSegment>[
    TruthSegment(duration: 4, startVelocity: 0, acceleration: 0.75),
    TruthSegment(duration: 5, startVelocity: 3.0, acceleration: 0),
    TruthSegment(duration: 4, startVelocity: 3.0, acceleration: -0.5),
    TruthSegment(duration: 7, startVelocity: 1.0, acceleration: 0.4),
  ],
);

/// One time step of the visible run.
class FusionSample {
  const FusionSample({
    required this.time,
    required this.truthPosition,
    required this.truthVelocity,
    required this.measurement,
    required this.estimatePosition,
    required this.estimateVelocity,
    required this.estimateSigma,
  });

  final double time;
  final double truthPosition;
  final double truthVelocity;
  final double measurement;
  final double estimatePosition;
  final double estimateVelocity;

  /// One-sigma uncertainty of [estimatePosition] at this step, in metres.
  final double estimateSigma;

  double get sensorError => measurement - truthPosition;
  double get estimateError => estimatePosition - truthPosition;
}

/// The whole simulation: ground truth, noisy sensor and a constant-velocity
/// Kalman filter, advanced one sample at a time.
///
/// This class holds no Flutter dependencies so the whole pipeline can be unit
/// tested without pumping widgets.
class FusionModel {
  FusionModel({
    this.seed = 1,
    this.dt = 0.05,
    double sensorNoise = 2.5,
    double processNoise = 2.0,
    TruthTrajectory? trajectory,
    this.maxSamples = 4000,
  }) : trajectory = trajectory ?? demoTrajectory,
       _sensorNoise = _validated(sensorNoise, 'sensorNoise'),
       _processNoise = _validated(processNoise, 'processNoise'),
       _filter = KalmanFilter1D(
         processNoise: processNoise,
         measurementNoise: sensorNoise * sensorNoise,
       ) {
    if (dt.isNaN || dt.isInfinite || dt <= 0) {
      throw ArgumentError.value(dt, 'dt', 'must be finite and positive');
    }
    if (maxSamples < 2) {
      throw ArgumentError.value(maxSamples, 'maxSamples', 'must be at least 2');
    }
    _restart();
  }

  final TruthTrajectory trajectory;
  final double dt;

  /// Upper bound on retained samples; the oldest are dropped past this.
  final int maxSamples;

  /// Seed of the noise generator; resetting replays the same run.
  final int seed;
  final KalmanFilter1D _filter;
  final List<FusionSample> _samples = <FusionSample>[];

  late GaussianNoise _noise;
  double _time = 0;
  double _sensorNoise;
  double _processNoise;
  bool _finished = false;

  List<FusionSample> get samples => List<FusionSample>.unmodifiable(_samples);
  double get time => _time;
  bool get isFinished => _finished;
  FusionSample get latest => _samples.last;

  double get sensorNoise => _sensorNoise;
  set sensorNoise(double value) {
    _sensorNoise = _validated(value, 'sensorNoise');
    _filter.measurementNoise = _sensorNoise * _sensorNoise;
  }

  /// Process-noise acceleration variance in m²/s⁴ (per prediction step),
  /// matching [KalmanFilter1D.processNoise].
  double get processNoise => _processNoise;

  set processNoise(double value) {
    _processNoise = _validated(value, 'processNoise');
    _filter.processNoise = _processNoise;
  }

  static double _validated(double value, String name) {
    if (value.isNaN || value.isInfinite || value < 0) {
      throw ArgumentError.value(value, name, 'must be finite and non-negative');
    }
    return value;
  }

  void _restart() {
    _noise = GaussianNoise(seed: seed);
    _time = 0;
    _finished = false;
    _samples
      ..clear()
      ..add(_sampleAt(0, initial: true));
  }

  void reset() {
    _filter.measurementNoise = _sensorNoise * _sensorNoise;
    _filter.processNoise = _processNoise;
    _restart();
  }

  /// Advances the simulation by one step. Returns false once the run is over.
  bool step() {
    if (_finished) return false;
    final nextTime = math.min(_time + dt, trajectory.duration);
    _time = nextTime;
    _filter.predict(nextTime - (_samples.last.time));
    _samples.add(_sampleAt(nextTime));
    if (_samples.length > maxSamples) _samples.removeAt(0);
    if (nextTime >= trajectory.duration - 1e-9) _finished = true;
    return true;
  }

  FusionSample _sampleAt(double t, {bool initial = false}) {
    final truthPosition = trajectory.positionAt(t);
    final truthVelocity = trajectory.velocityAt(t);
    final measurement = truthPosition + _noise.next() * _sensorNoise;
    if (initial) {
      _filter.initialiseFromMeasurement(measurement);
    } else {
      _filter.update(measurement);
    }
    return FusionSample(
      time: t,
      truthPosition: truthPosition,
      truthVelocity: truthVelocity,
      measurement: measurement,
      estimatePosition: _filter.position,
      estimateVelocity: _filter.velocity,
      estimateSigma: _filter.positionStandardDeviation,
    );
  }

  // --- Error metrics over the run so far (the t = 0 initialisation sample is
  // excluded because it carries no prediction and would bias the numbers).

  Iterable<FusionSample> get _scored => _samples.where((s) => s.time > 0);

  double get measurementRmse => _rmse(_scored.map((s) => s.sensorError));
  double get estimateRmse => _rmse(_scored.map((s) => s.estimateError));

  double get maxAbsoluteError => _scored.isEmpty
      ? 0
      : _scored
            .map((s) => s.estimateError.abs())
            .reduce((a, b) => a > b ? a : b);

  /// Percentage error reduction of the filter against the raw sensor.
  double get improvementPercent {
    final sensor = measurementRmse;
    if (sensor <= 1e-12) return 0;
    final improvement = (1 - estimateRmse / sensor) * 100;
    return improvement.isNaN ? 0 : improvement.clamp(-1000.0, 100.0);
  }

  static double _rmse(Iterable<double> errors) {
    var sum = 0.0;
    var count = 0;
    for (final error in errors) {
      sum += error * error;
      count++;
    }
    if (count == 0) return 0;
    return math.sqrt(sum / count);
  }
}
