import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sensor_fusion_visualizer/src/controller.dart';
import 'package:sensor_fusion_visualizer/src/simulation.dart';

void main() {
  group('FusionController playback', () {
    test('starts running and advances one sample per tick', () {
      fakeAsync((async) {
        final controller = FusionController();
        addTearDown(controller.dispose);
        expect(controller.isRunning, isTrue);
        expect(controller.sampleCount, 1);

        async.elapse(const Duration(milliseconds: 200));

        expect(controller.sampleCount, 5);
        expect(controller.elapsed, closeTo(0.2, 1e-9));
      });
    });

    test('pause stops the clock and resume restarts it', () {
      fakeAsync((async) {
        final controller = FusionController();
        addTearDown(controller.dispose);
        async.elapse(const Duration(milliseconds: 100));
        final paused = controller.sampleCount;

        controller.pause();
        async.elapse(const Duration(seconds: 2));

        expect(controller.isRunning, isFalse);
        expect(controller.sampleCount, paused);

        controller.play();
        async.elapse(const Duration(milliseconds: 100));

        expect(controller.isRunning, isTrue);
        expect(controller.sampleCount, paused + 2);
      });
    });

    test('toggle flips between pause and play', () {
      fakeAsync((async) {
        final controller = FusionController();
        addTearDown(controller.dispose);

        controller.togglePlayPause();
        expect(controller.isRunning, isFalse);
        controller.togglePlayPause();
        expect(controller.isRunning, isTrue);
      });
    });

    test('notifies listeners on every tick and on state changes', () {
      fakeAsync((async) {
        final controller = FusionController();
        addTearDown(controller.dispose);
        var notifications = 0;
        controller.addListener(() => notifications++);

        async.elapse(const Duration(milliseconds: 150));
        final afterTicks = notifications;
        controller.pause();
        controller.reset();

        expect(afterTicks, greaterThanOrEqualTo(3));
        expect(notifications, greaterThan(afterTicks));
      });
    });
  });

  group('FusionController controls', () {
    test('reset rewinds to the first sample and replays the same data', () {
      fakeAsync((async) {
        final controller = FusionController(seed: 21);
        addTearDown(controller.dispose);
        async.elapse(const Duration(milliseconds: 500));
        final before = controller.model.samples
            .map((s) => s.measurement)
            .toList();

        controller.reset();
        expect(controller.sampleCount, 1);
        expect(controller.elapsed, 0);

        async.elapse(const Duration(milliseconds: 500));
        final after = controller.model.samples
            .map((s) => s.measurement)
            .toList();

        expect(after, equals(before));
      });
    });

    test('reset keeps the current play/pause state', () {
      fakeAsync((async) {
        final controller = FusionController();
        addTearDown(controller.dispose);
        controller.pause();

        controller.reset();

        expect(controller.isRunning, isFalse);
        async.elapse(const Duration(milliseconds: 200));
        expect(controller.sampleCount, 1);
      });
    });

    test(
      'sensor noise is clamped to the slider range and applied to the model',
      () {
        final controller = FusionController();
        addTearDown(controller.dispose);

        controller.sensorNoise = 100;
        expect(controller.sensorNoise, FusionController.maxSensorNoise);
        expect(controller.model.sensorNoise, FusionController.maxSensorNoise);

        controller.sensorNoise = -5;
        expect(controller.sensorNoise, FusionController.minSensorNoise);
        expect(controller.model.sensorNoise, FusionController.minSensorNoise);
      },
    );

    test(
      'process noise is clamped to the slider range and applied to the model',
      () {
        final controller = FusionController();
        addTearDown(controller.dispose);

        controller.processNoise = 1000;
        expect(controller.processNoise, FusionController.maxProcessNoise);
        expect(controller.model.processNoise, FusionController.maxProcessNoise);

        controller.processNoise = -1;
        expect(controller.processNoise, FusionController.minProcessNoise);
      },
    );

    test('metrics are exposed for the UI', () {
      final controller = FusionController(seed: 2);
      addTearDown(controller.dispose);
      controller.model.step();
      controller.model.step();

      expect(controller.estimateRmse, controller.model.estimateRmse);
      expect(controller.measurementRmse, controller.model.measurementRmse);
      expect(
        controller.improvementPercent,
        controller.model.improvementPercent,
      );
      expect(controller.latest, same(controller.model.latest));
    });
  });

  group('FusionController completion', () {
    test('stops at the end of the trajectory and exposes a replay action', () {
      fakeAsync((async) {
        final controller = FusionController(
          model: FusionModel(
            seed: 1,
            dt: 0.05,
            trajectory: TruthTrajectory(
              segments: const [
                TruthSegment(duration: 1, startVelocity: 2, acceleration: 0),
              ],
            ),
          ),
        );
        addTearDown(controller.dispose);

        async.elapse(const Duration(seconds: 5));

        expect(controller.isFinished, isTrue);
        expect(controller.isRunning, isFalse);
        expect(controller.playLabel, 'Replay');

        controller.togglePlayPause();

        expect(controller.isRunning, isTrue);
        expect(controller.isFinished, isFalse);
        expect(controller.sampleCount, 1);
      });
    });
  });

  group('FusionController disposal', () {
    test('cancels its timer so no work happens after dispose', () {
      fakeAsync((async) {
        final controller = FusionController();
        async.elapse(const Duration(milliseconds: 100));
        final count = controller.sampleCount;

        controller.dispose();
        async.elapse(const Duration(seconds: 2));

        expect(controller.sampleCount, count);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('disposing twice is safe', () {
      final controller = FusionController();
      controller.dispose();
      expect(controller.dispose, returnsNormally);
    });
  });
}
