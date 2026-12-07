import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sensor_fusion_visualizer/src/app.dart';
import 'package:sensor_fusion_visualizer/src/controller.dart';

void main() {
  FusionController buildController({int seed = 1}) =>
      FusionController(seed: seed, autoStart: false);

  Future<void> pumpApp(WidgetTester tester, FusionController controller) async {
    await tester.pumpWidget(SensorFusionApp(controller: controller));
    await tester.pump();
  }

  testWidgets('shows the title, chart, legend, metrics and controls', (
    tester,
  ) async {
    final controller = buildController();
    addTearDown(controller.dispose);
    await pumpApp(tester, controller);

    expect(find.text('Sensor Fusion Visualizer'), findsOneWidget);
    expect(find.byKey(const Key('fusion-chart')), findsOneWidget);
    expect(find.byKey(const Key('sensor-noise-slider')), findsOneWidget);
    expect(find.byKey(const Key('process-noise-slider')), findsOneWidget);
    expect(find.byKey(const Key('pause-button')), findsOneWidget);
    expect(find.byKey(const Key('reset-button')), findsOneWidget);
    expect(find.text('Truth'), findsOneWidget);
    expect(find.text('Noisy sensor'), findsOneWidget);
    expect(find.text('Kalman estimate'), findsOneWidget);
  });

  testWidgets('shows the run progress and sample count', (tester) async {
    final controller = buildController();
    addTearDown(controller.dispose);
    await pumpApp(tester, controller);

    expect(find.byKey(const Key('sample-count')), findsOneWidget);
    expect(find.textContaining('0.0 s / 20.0 s'), findsOneWidget);

    controller.play();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    expect(controller.sampleCount, 11);
    expect(find.textContaining('0.5 s / 20.0 s'), findsOneWidget);
  });

  testWidgets('the pause button stops and restarts the run', (tester) async {
    final controller = buildController();
    addTearDown(controller.dispose);
    await pumpApp(tester, controller);

    await tester.tap(find.byKey(const Key('pause-button')));
    await tester.pump();
    expect(controller.isRunning, isTrue);
    expect(find.text('Pause'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 200));
    final running = controller.sampleCount;
    expect(running, greaterThan(1));

    await tester.tap(find.byKey(const Key('pause-button')));
    await tester.pump();
    expect(controller.isRunning, isFalse);
    expect(find.text('Resume'), findsOneWidget);

    final frozen = controller.sampleCount;
    await tester.pump(const Duration(seconds: 1));
    expect(controller.sampleCount, frozen);

    await tester.tap(find.byKey(const Key('pause-button')));
    await tester.pump();
    expect(controller.isRunning, isTrue);
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.sampleCount, greaterThan(frozen));
  });

  testWidgets('reset rewinds the run', (tester) async {
    final controller = buildController();
    addTearDown(controller.dispose);
    await pumpApp(tester, controller);
    controller.play();
    await tester.pump(const Duration(seconds: 2));
    expect(controller.sampleCount, greaterThan(1));

    await tester.tap(find.byKey(const Key('reset-button')));
    await tester.pump();

    expect(controller.sampleCount, 1);
    expect(find.textContaining('0.0 s / 20.0 s'), findsOneWidget);
  });

  testWidgets(
    'dragging the sensor noise slider updates the controller and the label',
    (tester) async {
      final controller = buildController();
      addTearDown(controller.dispose);
      await pumpApp(tester, controller);

      final before = controller.sensorNoise;
      await tester.drag(
        find.byKey(const Key('sensor-noise-slider')),
        const Offset(120, 0),
      );
      await tester.pump();

      expect(controller.sensorNoise, greaterThan(before));
      expect(find.byKey(const Key('sensor-noise-value')), findsOneWidget);
    },
  );

  testWidgets('dragging the process noise slider updates the controller', (
    tester,
  ) async {
    final controller = buildController();
    addTearDown(controller.dispose);
    await pumpApp(tester, controller);

    final before = controller.processNoise;
    await tester.drag(
      find.byKey(const Key('process-noise-slider')),
      const Offset(-120, 0),
    );
    await tester.pump();

    expect(controller.processNoise, lessThan(before));
  });

  testWidgets('process noise slider spans log10 of controller bounds', (
    tester,
  ) async {
    final controller = buildController();
    addTearDown(controller.dispose);
    await pumpApp(tester, controller);

    final slider = tester.widget<Slider>(
      find.byKey(const Key('process-noise-slider')),
    );
    expect(slider.min, closeTo(-2.0, 1e-9));
    expect(slider.max, closeTo(1.0, 1e-9));
    expect(slider.value, inInclusiveRange(slider.min, slider.max));
  });

  testWidgets('labels process noise as a per-step acceleration variance', (
    tester,
  ) async {
    final controller = buildController();
    addTearDown(controller.dispose);
    await pumpApp(tester, controller);

    final readout = tester.widget<Text>(
      find.byKey(const Key('process-noise-value')),
    );
    expect(readout.data, contains('m²/s⁴'));
    expect(readout.data, isNot(contains('m²/s³')));
  });

  testWidgets('updates the metrics panel while running', (tester) async {
    final controller = buildController();
    addTearDown(controller.dispose);
    await pumpApp(tester, controller);
    controller.play();
    await tester.pump(const Duration(seconds: 4));

    expect(find.byKey(const Key('estimate-rmse')), findsOneWidget);
    expect(find.byKey(const Key('sensor-rmse')), findsOneWidget);
    expect(find.byKey(const Key('improvement')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('estimate-rmse')),
        matching: find.textContaining('m'),
      ),
      findsWidgets,
    );
  });

  testWidgets('switches the button to Replay when the run completes', (
    tester,
  ) async {
    final controller = buildController();
    addTearDown(controller.dispose);
    await pumpApp(tester, controller);
    controller.play();
    await tester.pump(const Duration(seconds: 21));
    await tester.pump();

    expect(controller.isFinished, isTrue);
    expect(find.text('Replay'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pause-button')));
    await tester.pump();

    expect(controller.isRunning, isTrue);
    expect(controller.sampleCount, 1);
  });

  testWidgets('renders on a narrow phone-sized viewport without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = buildController();
    addTearDown(controller.dispose);
    await pumpApp(tester, controller);
    controller.play();
    await tester.pump(const Duration(seconds: 2));

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('fusion-chart')), findsOneWidget);
  });
}
