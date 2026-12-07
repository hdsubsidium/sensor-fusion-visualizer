import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:sensor_fusion_visualizer/src/kalman_filter.dart';

void main() {
  group('KalmanFilter1D construction', () {
    test('starts at the given state with the given covariance', () {
      final filter = KalmanFilter1D(
        processNoise: 0.5,
        measurementNoise: 1.5,
        position: 3.0,
        velocity: 1.0,
        positionVariance: 4.0,
        velocityVariance: 0.25,
      );

      expect(filter.position, 3.0);
      expect(filter.velocity, 1.0);
      expect(filter.covariance[0][0], 4.0);
      expect(filter.covariance[1][1], 0.25);
    });

    test('rejects negative noise levels', () {
      expect(
        () => KalmanFilter1D(processNoise: -1, measurementNoise: 1),
        throwsArgumentError,
      );
      expect(
        () => KalmanFilter1D(processNoise: 1, measurementNoise: -1),
        throwsArgumentError,
      );
    });

    test('rejects a non-positive or non-finite prediction step', () {
      final filter = KalmanFilter1D(processNoise: 1, measurementNoise: 1);
      expect(() => filter.predict(0), throwsArgumentError);
      expect(() => filter.predict(-0.1), throwsArgumentError);
      expect(() => filter.predict(double.nan), throwsArgumentError);
      expect(() => filter.predict(double.infinity), throwsArgumentError);
    });

    test('rejects non-finite measurements and negative velocity variance', () {
      final filter = KalmanFilter1D(processNoise: 1, measurementNoise: 1);
      expect(() => filter.update(double.nan), throwsArgumentError);
      expect(() => filter.update(double.infinity), throwsArgumentError);
      expect(
        () => filter.initialiseFromMeasurement(double.nan),
        throwsArgumentError,
      );
      expect(
        () => filter.initialiseFromMeasurement(0, velocityVariance: -1),
        throwsArgumentError,
      );
    });
  });

  group('predict', () {
    test('propagates a constant-velocity state exactly when q is zero', () {
      final filter = KalmanFilter1D(
        processNoise: 0,
        measurementNoise: 1,
        position: 2.0,
        velocity: 3.0,
      );

      filter.predict(0.5);

      expect(filter.position, closeTo(3.5, 1e-12));
      expect(filter.velocity, closeTo(3.0, 1e-12));
    });

    test('inflates position variance by q * dt^4 / 4 for a diagonal prior', () {
      final filter = KalmanFilter1D(
        processNoise: 2.0,
        measurementNoise: 1,
        positionVariance: 1.0,
        velocityVariance: 1.0,
      );
      const dt = 0.5;

      filter.predict(dt);

      // P' = F P F^T + Q with Q = q * [[dt^4/4, dt^3/2], [dt^3/2, dt^2]].
      final expected = 1.0 + dt * dt * 1.0 + 2.0 * math.pow(dt, 4) / 4.0;
      expect(filter.covariance[0][0], closeTo(expected, 1e-12));
      expect(filter.covariance[1][1], closeTo(1.0 + 2.0 * dt * dt, 1e-12));
    });

    test('introduces position/velocity correlation when q is positive', () {
      final filter = KalmanFilter1D(
        processNoise: 1.0,
        measurementNoise: 1,
        positionVariance: 0,
        velocityVariance: 0,
      );

      filter.predict(1.0);

      expect(filter.covariance[0][1], closeTo(0.5, 1e-12));
      expect(filter.covariance[1][0], closeTo(0.5, 1e-12));
    });

    test('treats q as a per-step acceleration variance (m^2/s^4), not a spectral density', () {
      // Q11 = q * dt^2. A continuous-time spectral density would give
      // Q11 = q * dt instead, so doubling dt must quadruple, not double, the
      // velocity variance added by one prediction step.
      double addedVelocityVariance(double dt) {
        final filter = KalmanFilter1D(
          processNoise: 2.0,
          measurementNoise: 1,
          positionVariance: 0,
          velocityVariance: 0,
        );
        filter.predict(dt);
        return filter.covariance[1][1];
      }

      expect(addedVelocityVariance(0.5), closeTo(2.0 * 0.25, 1e-12));
      expect(addedVelocityVariance(1.0), closeTo(4 * 2.0 * 0.25, 1e-12));
    });
  });

  group('update', () {
    test('follows the measurement completely when R is zero', () {
      final filter = KalmanFilter1D(
        processNoise: 0,
        measurementNoise: 0,
        position: 0,
        velocity: 0,
        positionVariance: 1,
        velocityVariance: 1,
      );

      filter.update(10.0);

      expect(filter.position, closeTo(10.0, 1e-12));
    });

    test('ignores the measurement when R is huge', () {
      final filter = KalmanFilter1D(
        processNoise: 0,
        measurementNoise: 1e12,
        position: 4.0,
        velocity: 0,
        positionVariance: 1,
        velocityVariance: 1,
      );

      filter.update(100.0);

      expect(filter.position, closeTo(4.0, 1e-6));
      expect(filter.covariance[0][0], closeTo(1.0, 1e-6));
    });

    test('reduces position variance after an update', () {
      final filter = KalmanFilter1D(
        processNoise: 0,
        measurementNoise: 2.0,
        positionVariance: 5.0,
        velocityVariance: 1.0,
      );
      final before = filter.covariance[0][0];

      filter.update(1.0);

      expect(filter.covariance[0][0], lessThan(before));
    });

    test('a noisier sensor yields a smaller Kalman gain', () {
      KalmanFilter1D build(double r) => KalmanFilter1D(
        processNoise: 1.0,
        measurementNoise: r,
        positionVariance: 4.0,
        velocityVariance: 1.0,
      );

      final crisp = build(0.01);
      final noisy = build(1000.0);
      crisp.update(1.0);
      noisy.update(1.0);

      final crispGain = (1.0 - crisp.covariance[0][0] / 4.0);
      expect(crispGain, greaterThan(0.9));
      expect(noisy.covariance[0][0], closeTo(4.0, 0.1));
    });

    test('moves velocity in the direction of the innovation for a correlated state', () {
      final filter = KalmanFilter1D(
        processNoise: 1.0,
        measurementNoise: 1.0,
        velocityVariance: 1.0,
      );
      filter.predict(0.2); // builds the position/velocity correlation
      final velocityBefore = filter.velocity;

      filter.update(filter.position + 1.0);

      expect(filter.velocity, greaterThan(velocityBefore));
    });
  });

  group('numerical behaviour', () {
    test(
      'covariance stays symmetric and positive semi-definite over a long run',
      () {
        final filter = KalmanFilter1D(processNoise: 0.7, measurementNoise: 2.5);
        final random = math.Random(7);

        for (var i = 0; i < 2000; i++) {
          filter.predict(0.05);
          filter.update(2.0 * i * 0.05 + random.nextDouble());
        }

        final p = filter.covariance;
        expect(p[0][1], closeTo(p[1][0], 1e-9));
        expect(p[0][0], greaterThanOrEqualTo(0));
        expect(p[1][1], greaterThanOrEqualTo(0));
        expect(
          p[0][0] * p[1][1] - p[0][1] * p[1][0],
          greaterThanOrEqualTo(-1e-9),
        );
      },
    );

    test(
      'converges to a stationary target fed repeated constant measurements',
      () {
        final filter = KalmanFilter1D(
          processNoise: 0.01,
          measurementNoise: 1.0,
        );

        for (var i = 0; i < 400; i++) {
          filter.predict(0.1);
          filter.update(12.0);
        }

        expect(filter.position, closeTo(12.0, 0.05));
        expect(filter.velocity.abs(), lessThan(0.05));
      },
    );

    test('estimation error beats the raw measurement on a noisy constant-velocity target', () {
      const dt = 0.1;
      final random = math.Random(42);
      const velocity = 1.5;
      final filter = KalmanFilter1D(
        processNoise: 0.01,
        measurementNoise: 4.0,
        positionVariance: 4.0,
        velocityVariance: 1.0,
      );

      var sensorSquaredError = 0.0;
      var estimateSquaredError = 0.0;
      const steps = 600;
      for (var i = 1; i <= steps; i++) {
        final t = i * dt;
        final truth = velocity * t;
        // Box-Muller standard normal, sigma = 2 m.
        final u1 = random.nextDouble().clamp(1e-12, 1.0);
        final u2 = random.nextDouble();
        final noise =
            math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2) * 2.0;
        final measurement = truth + noise;

        filter.predict(dt);
        filter.update(measurement);

        sensorSquaredError += noise * noise;
        estimateSquaredError += math.pow(filter.position - truth, 2);
      }

      final sensorRmse = math.sqrt(sensorSquaredError / steps);
      final estimateRmse = math.sqrt(estimateSquaredError / steps);
      expect(sensorRmse, closeTo(2.0, 0.3));
      expect(estimateRmse, lessThan(sensorRmse * 0.5));
    });

    test('covariance remains PSD when R is zero after correlated predictions', () {
      final filter = KalmanFilter1D(
        processNoise: 1.0,
        measurementNoise: 0.0,
        positionVariance: 2.0,
        velocityVariance: 3.0,
      );

      for (var i = 0; i < 100; i++) {
        filter.predict(0.05);
        filter.update(i * 0.1);
        final p = filter.covariance;
        expect(p[0][0], greaterThanOrEqualTo(0));
        expect(p[1][1], greaterThanOrEqualTo(0));
        expect(p[0][1], closeTo(p[1][0], 1e-12));
        expect(
          p[0][0] * p[1][1] - p[0][1] * p[1][0],
          greaterThanOrEqualTo(-1e-12),
        );
      }
    });
  });
}
