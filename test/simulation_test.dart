import 'package:flutter_test/flutter_test.dart';
import 'package:sensor_fusion_visualizer/src/simulation.dart';

void main() {
  group('GaussianNoise', () {
    test('is reproducible for a given seed', () {
      final a = GaussianNoise(seed: 1234);
      final b = GaussianNoise(seed: 1234);
      final first = List.generate(50, (_) => a.next());
      final second = List.generate(50, (_) => b.next());

      expect(first, equals(second));
    });

    test('produces different sequences for different seeds', () {
      final a = GaussianNoise(seed: 1);
      final b = GaussianNoise(seed: 2);

      expect(a.next(), isNot(equals(b.next())));
    });

    test('has approximately zero mean and unit variance', () {
      final noise = GaussianNoise(seed: 99);
      const n = 40000;
      var sum = 0.0;
      var sumSquares = 0.0;
      for (var i = 0; i < n; i++) {
        final value = noise.next();
        sum += value;
        sumSquares += value * value;
      }
      final mean = sum / n;
      final variance = sumSquares / n - mean * mean;

      expect(mean, closeTo(0.0, 0.02));
      expect(variance, closeTo(1.0, 0.03));
    });

    test('small seeds do not start with an extreme outlier', () {
      // Regression: a raw xorshift32 seed of 1 produced a 4.4 sigma first draw,
      // which showed up as an 11 m error in the first chart sample.
      for (var seed = 1; seed <= 20; seed++) {
        expect(
          GaussianNoise(seed: seed).next().abs(),
          lessThan(3.0),
          reason: 'first draw for seed $seed',
        );
      }
    });

    test('is bounded within a plausible number of standard deviations', () {
      final noise = GaussianNoise(seed: 5);
      final values = List.generate(20000, (_) => noise.next().abs());

      expect(values.reduce((a, b) => a > b ? a : b), lessThan(6.0));
    });
  });

  group('TruthTrajectory', () {
    test('integrates piecewise-constant acceleration exactly', () {
      final trajectory = TruthTrajectory(
        startPosition: 0,
        segments: [
          TruthSegment(
            duration: 2,
            startVelocity: 0,
            acceleration: 1,
          ), // v: 0 -> 2
          TruthSegment(
            duration: 4,
            startVelocity: 2,
            acceleration: 0,
          ), // cruise
        ],
      );

      expect(trajectory.duration, 6);
      expect(trajectory.positionAt(0), 0);
      // 0.5 * a * t^2 with a = 1 after 2 s.
      expect(trajectory.positionAt(2), closeTo(2.0, 1e-12));
      expect(trajectory.velocityAt(2), closeTo(2.0, 1e-12));
      expect(trajectory.positionAt(4), closeTo(6.0, 1e-12));
      expect(trajectory.positionAt(6), closeTo(10.0, 1e-12));
    });

    test('clamps outside its time range instead of throwing', () {
      final trajectory = TruthTrajectory(
        segments: [
          TruthSegment(duration: 1, startVelocity: 1, acceleration: 0),
        ],
      );

      expect(trajectory.positionAt(-5), 0);
      expect(trajectory.positionAt(10), closeTo(1.0, 1e-12));
      expect(trajectory.velocityAt(10), closeTo(1.0, 1e-12));
    });

    test('rejects an empty segment list or negative durations', () {
      expect(() => TruthTrajectory(segments: const []), throwsArgumentError);
      expect(
        () => TruthTrajectory(
          segments: const [
            TruthSegment(duration: -1, startVelocity: 0, acceleration: 0),
          ],
        ),
        throwsArgumentError,
      );
    });

    test('exposes a position envelope covering the whole run', () {
      final trajectory = demoTrajectory;

      final bounds = trajectory.positionBounds();
      expect(bounds.min, closeTo(0.0, 0.5));
      expect(bounds.max, greaterThan(40.0));
    });
  });

  group('FusionModel', () {
    test('initialises with a single sample at t = 0', () {
      final model = FusionModel(seed: 1);

      expect(model.samples, hasLength(1));
      expect(model.samples.single.time, 0);
      expect(model.time, 0);
      expect(model.isFinished, isFalse);
    });

    test('each step advances time by dt and appends one sample', () {
      final model = FusionModel(seed: 1, dt: 0.1);

      model.step();
      model.step();

      expect(model.samples, hasLength(3));
      expect(model.samples.last.time, closeTo(0.2, 1e-12));
    });

    test('reaches the end of the trajectory and reports completion', () {
      final model = FusionModel(seed: 1, dt: 0.5);

      for (var i = 0; i < model.trajectory.duration * 2 + 4; i++) {
        model.step();
      }

      expect(model.isFinished, isTrue);
      expect(model.samples.last.time, closeTo(model.trajectory.duration, 1e-9));
    });

    test('measurement noise scales with the configured sensor sigma', () {
      final quiet = FusionModel(seed: 7, sensorNoise: 0.05);
      final loud = FusionModel(seed: 7, sensorNoise: 4.0);
      for (var i = 0; i < 200; i++) {
        quiet.step();
        loud.step();
      }

      expect(loud.measurementRmse, greaterThan(quiet.measurementRmse * 5));
    });

    test('the filtered estimate tracks truth better than the raw sensor', () {
      final model = FusionModel(seed: 3, sensorNoise: 2.0, processNoise: 0.5);
      for (var i = 0; i < 600; i++) {
        model.step();
      }

      expect(model.estimateRmse, lessThan(model.measurementRmse));
      expect(model.improvementPercent, greaterThan(40));
    });

    test('a well-matched constant-velocity run is filtered far below the sensor noise', () {
      final model = FusionModel(
        seed: 4,
        sensorNoise: 2.0,
        processNoise: 0.01,
        trajectory: TruthTrajectory(
          segments: const [
            TruthSegment(duration: 20, startVelocity: 2, acceleration: 0),
          ],
        ),
      );
      for (var i = 0; i < 500; i++) {
        model.step();
      }

      expect(model.measurementRmse, closeTo(2.0, 0.25));
      expect(model.estimateRmse, lessThan(0.7));
      expect(model.improvementPercent, greaterThan(65));
    });

    test('trading smoothness for responsiveness: more process noise means more error on a CV run', () {
      final cv = TruthTrajectory(
        segments: const [
          TruthSegment(duration: 20, startVelocity: 2, acceleration: 0),
        ],
      );
      final errors = <double>[];
      for (final q in <double>[1.0, 100.0, 1000000.0]) {
        final model = FusionModel(
          seed: 5,
          sensorNoise: 2.0,
          processNoise: q,
          trajectory: cv,
        );
        while (model.step()) {}
        errors.add(model.estimateRmse);
      }

      expect(errors, orderedEquals(<double>[...errors]..sort()));
      expect(errors.last, greaterThan(errors.first * 2));
      expect(errors.last, closeTo(2.1, 0.4));
    });

    test(
      'changing the sensor noise rebuilds the filter gain for new samples',
      () {
        final model = FusionModel(seed: 3, sensorNoise: 0.2);
        for (var i = 0; i < 40; i++) {
          model.step();
        }
        final tightSigma = model.samples.last.estimateSigma;

        model.sensorNoise = 8.0;
        for (var i = 0; i < 40; i++) {
          model.step();
        }

        expect(model.samples.last.estimateSigma, greaterThan(tightSigma));
      },
    );

    test('changing process noise is applied to the running filter', () {
      final stiff = FusionModel(seed: 3, processNoise: 0.001);
      for (var i = 0; i < 250; i++) {
        stiff.step();
      }
      final stiffSigma = stiff.latest.estimateSigma;

      final loose = FusionModel(seed: 3, processNoise: 25.0);
      for (var i = 0; i < 250; i++) {
        loose.step();
      }
      expect(loose.latest.estimateSigma, greaterThan(stiffSigma));

      // Switching the knob mid-run must move the live filter, not just future runs.
      final switched = FusionModel(seed: 3, processNoise: 0.001);
      for (var i = 0; i < 250; i++) {
        switched.step();
      }
      switched.processNoise = 25.0;
      for (var i = 0; i < 250; i++) {
        switched.step();
      }
      expect(
        switched.latest.estimateSigma,
        closeTo(loose.latest.estimateSigma, 0.05),
      );
    });

    test('reset restores the initial state and replays the same seed', () {
      final model = FusionModel(seed: 11);
      for (var i = 0; i < 25; i++) {
        model.step();
      }
      final before = model.samples.map((s) => s.measurement).toList();

      model.reset();
      expect(model.samples, hasLength(1));
      expect(model.time, 0);

      for (var i = 0; i < 25; i++) {
        model.step();
      }
      final after = model.samples.map((s) => s.measurement).toList();

      expect(after, equals(before));
    });

    test('rejects invalid noise settings', () {
      final model = FusionModel(seed: 1);
      expect(() => model.sensorNoise = -1, throwsArgumentError);
      expect(() => model.processNoise = -1, throwsArgumentError);
    });

    test('reports zero error metrics before enough data exists', () {
      final model = FusionModel(seed: 1);

      expect(model.estimateRmse, 0);
      expect(model.improvementPercent, 0);
      expect(model.maxAbsoluteError, 0);
    });

    test('rejects invalid dt or maxSamples', () {
      expect(() => FusionModel(dt: 0), throwsArgumentError);
      expect(() => FusionModel(dt: double.infinity), throwsArgumentError);
      expect(() => FusionModel(maxSamples: 1), throwsArgumentError);
    });

    test('evicts oldest samples past maxSamples without dropping scored metrics', () {
      final model = FusionModel(seed: 1, dt: 0.1, maxSamples: 5);
      for (var i = 0; i < 10; i++) {
        model.step();
      }

      expect(model.samples, hasLength(5));
      expect(model.samples.first.time, greaterThan(0));
      expect(model.estimateRmse, greaterThan(0));
      expect(model.measurementRmse, greaterThan(0));
    });
  });
}
