import 'dart:math' as math;

/// A linear Kalman filter for one-dimensional position with a constant-velocity
/// motion model.
///
/// The state is `x = [position, velocity]`. The transition over a step `dt` is
///
/// ```text
/// F = [1, dt]      H = [1, 0]
///     [0,  1]
/// ```
///
/// and the process noise uses the standard discrete white-noise-acceleration
/// model, where `q` is the variance of the acceleration increment applied over
/// one prediction step (m^2/s^4), not a continuous spectral density:
///
/// ```text
/// Q = q * [dt^4/4, dt^3/2]
///         [dt^3/2, dt^2  ]
/// ```
class KalmanFilter1D {
  KalmanFilter1D({
    required double processNoise,
    required double measurementNoise,
    double position = 0,
    double velocity = 0,
    double positionVariance = 1,
    double velocityVariance = 1,
  }) : _q = _validated(processNoise, 'processNoise'),
       _r = _validated(measurementNoise, 'measurementNoise'),
       _position = _validatedFinite(position, 'position'),
       _velocity = _validatedFinite(velocity, 'velocity'),
       _p00 = _validated(positionVariance, 'positionVariance'),
       _p01 = 0,
       _p10 = 0,
       _p11 = _validated(velocityVariance, 'velocityVariance');

  double _q;
  double _r;
  double _position;
  double _velocity;
  double _p00;
  double _p01;
  double _p10;
  double _p11;

  static double _validated(double value, String name) {
    if (value.isNaN || value.isInfinite || value < 0) {
      throw ArgumentError.value(value, name, 'must be finite and non-negative');
    }
    return value;
  }

  static double _validatedFinite(double value, String name) {
    if (value.isNaN || value.isInfinite) {
      throw ArgumentError.value(value, name, 'must be finite');
    }
    return value;
  }

  double get position => _position;
  double get velocity => _velocity;

  /// Process-noise acceleration variance in m^2/s^4: the variance of the
  /// acceleration increment applied over one prediction step.
  double get processNoise => _q;
  set processNoise(double value) => _q = _validated(value, 'processNoise');

  /// Measurement-noise variance in m^2.
  double get measurementNoise => _r;
  set measurementNoise(double value) =>
      _r = _validated(value, 'measurementNoise');

  /// Standard deviation of the position estimate, in metres.
  double get positionStandardDeviation => math.sqrt(math.max(_p00, 0));

  /// Standard deviation of the velocity estimate, in m/s.
  double get velocityStandardDeviation => math.sqrt(math.max(_p11, 0));

  /// State covariance as `[[p00, p01], [p10, p11]]`.
  List<List<double>> get covariance => <List<double>>[
    <double>[_p00, _p01],
    <double>[_p10, _p11],
  ];

  /// Seeds the filter from a first measurement. Position is taken as known to
  /// within the measurement variance; the velocity is unknown, so its prior
  /// spread ([velocityVariance], in (m/s)^2) is wide by default.
  void initialiseFromMeasurement(
    double measurement, {
    double velocityVariance = 4.0,
  }) {
    _position = _validatedFinite(measurement, 'measurement');
    _velocity = 0;
    _p00 = _r;
    _p01 = 0;
    _p10 = 0;
    _p11 = _validated(velocityVariance, 'velocityVariance');
  }

  /// Propagates the state and covariance over [dt] seconds.
  void predict(double dt) {
    if (dt.isNaN || dt.isInfinite || dt <= 0) {
      throw ArgumentError.value(dt, 'dt', 'must be finite and positive');
    }

    _position += _velocity * dt;

    final p00 = _p00;
    final p01 = _p01;
    final p11 = _p11;

    final dt2 = dt * dt;
    final dt3 = dt2 * dt;
    final dt4 = dt2 * dt2;

    // P = F P F^T + Q, expanded by hand to keep the code allocation-free.
    final newP00 = p00 + 2 * dt * p01 + dt2 * p11 + _q * dt4 / 4.0;
    final newP01 = p01 + dt * p11 + _q * dt3 / 2.0;
    final newP11 = p11 + _q * dt2;

    _p00 = newP00;
    _p01 = newP01;
    _p10 = newP01;
    _p11 = newP11;
  }

  /// Fuses a position measurement into the state.
  ///
  /// Returns the innovation (measurement minus prediction) in metres.
  double update(double measurement) {
    _validatedFinite(measurement, 'measurement');
    final innovation = measurement - _position;
    final s = _p00 + _r;
    final k0 = s > 0 ? _p00 / s : 1.0;
    final k1 = s > 0 ? _p01 / s : 0.0;

    _position += k0 * innovation;
    _velocity += k1 * innovation;

    final p00 = _p00;
    final p01 = _p01;
    final p11 = _p11;

    // Joseph form: P = (I - K H) P (I - K H)^T + K R K^T, with H = [1, 0].
    // Preserves symmetry and positive semi-definiteness even when R is zero.
    final a = 1 - k0;
    final newP00 = a * a * p00 + k0 * k0 * _r;
    final newP01 = a * (p01 - k1 * p00) + k0 * k1 * _r;
    final newP11 = p11 - 2 * k1 * p01 + k1 * k1 * (p00 + _r);

    _p00 = math.max(newP00, 0);
    _p01 = newP01;
    _p10 = newP01;
    _p11 = math.max(newP11, 0);

    return innovation;
  }
}
