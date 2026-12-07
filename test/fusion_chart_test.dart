import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sensor_fusion_visualizer/src/simulation.dart';
import 'package:sensor_fusion_visualizer/src/ui/fusion_chart.dart';

void main() {
  Future<void> pumpChart(WidgetTester tester, FusionModel model) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 420,
              height: 260,
              child: FusionChart(model: model),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('paints a single sample without throwing', (tester) async {
    final model = FusionModel(seed: 1);
    await pumpChart(tester, model);

    expect(tester.takeException(), isNull);
    expect(find.byType(FusionChart), findsOneWidget);
  });

  testWidgets('paints a full run with a very noisy sensor without throwing', (
    tester,
  ) async {
    final model = FusionModel(seed: 4, sensorNoise: 5.0, processNoise: 0.05);
    while (model.step()) {}

    await pumpChart(tester, model);

    expect(tester.takeException(), isNull);
    expect(model.samples.length, greaterThan(300));
  });

  testWidgets('repaints as samples are appended', (tester) async {
    final model = FusionModel(seed: 2);
    await pumpChart(tester, model);
    final painter = tester
        .widget<CustomPaint>(
          find.descendant(
            of: find.byType(FusionChart),
            matching: find.byType(CustomPaint),
          ),
        )
        .painter!;
    final before = painter.semanticsBuilder;

    model.step();
    await pumpChart(tester, model);

    final after = tester
        .widget<CustomPaint>(
          find.descendant(
            of: find.byType(FusionChart),
            matching: find.byType(CustomPaint),
          ),
        )
        .painter!;
    expect(after.shouldRepaint(painter), isTrue);
    expect(before, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('paints on a small canvas', (tester) async {
    final model = FusionModel(seed: 9);
    for (var i = 0; i < 100; i++) {
      model.step();
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 240,
            height: 120,
            child: FusionChart(model: model),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
  });
}
