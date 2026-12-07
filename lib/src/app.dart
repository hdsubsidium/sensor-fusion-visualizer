import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'ui/control_panel.dart';
import 'ui/fusion_chart.dart';

/// Root widget. A [FusionController] can be injected for tests.
class SensorFusionApp extends StatefulWidget {
  const SensorFusionApp({super.key, this.controller});

  final FusionController? controller;

  @override
  State<SensorFusionApp> createState() => _SensorFusionAppState();
}

class _SensorFusionAppState extends State<SensorFusionApp> {
  late final FusionController _controller =
      widget.controller ?? FusionController();

  @override
  void dispose() {
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Sensor Fusion Visualizer',
      debugShowCheckedModeBanner: false,
      theme: _theme(),
      home: FusionHomePage(controller: _controller),
    );
  }

  ThemeData _theme() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: FusionPalette.estimate,
        brightness: Brightness.dark,
        surface: FusionPalette.surface,
      ),
    );
    return base.copyWith(
      scaffoldBackgroundColor: FusionPalette.background,
      cardTheme: base.cardTheme.copyWith(
        color: FusionPalette.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: FusionPalette.grid),
        ),
      ),
      textTheme: base.textTheme.apply(
        bodyColor: const Color(0xFFE8EEF5),
        displayColor: const Color(0xFFE8EEF5),
        fontFamily: 'Roboto',
      ),
    );
  }
}

class FusionHomePage extends StatelessWidget {
  const FusionHomePage({super.key, required this.controller});

  final FusionController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: AnimatedBuilder(
          animation: controller,
          builder: (context, _) => LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 760;
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1180),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      compact ? 14 : 24,
                      14,
                      compact ? 14 : 24,
                      14,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Header(controller: controller, compact: compact),
                        const SizedBox(height: 12),
                        Expanded(
                          child: compact
                              ? SingleChildScrollView(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      SizedBox(
                                        height: 300,
                                        child: _ChartCard(
                                          controller: controller,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      ControlPanel(controller: controller),
                                    ],
                                  ),
                                )
                              : Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(
                                      child: _ChartCard(controller: controller),
                                    ),
                                    const SizedBox(width: 14),
                                    SizedBox(
                                      width: 336,
                                      child: SingleChildScrollView(
                                        child: ControlPanel(
                                          controller: controller,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.controller, required this.compact});

  final FusionController controller;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Sensor Fusion Visualizer',
          style: textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w600,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'One-dimensional constant-velocity Kalman filter over simulated noisy position measurements',
          style: textTheme.bodySmall?.copyWith(color: FusionPalette.mutedText),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${controller.elapsed.toStringAsFixed(1)} s / ${controller.duration.toStringAsFixed(1)} s',
              key: const Key('run-clock'),
              style: textTheme.labelLarge?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
                color: FusionPalette.estimate,
              ),
            ),
            const SizedBox(width: 16),
            Text(
              '${controller.sampleCount} samples',
              key: const Key('sample-count'),
              style: textTheme.labelMedium?.copyWith(
                color: FusionPalette.mutedText,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ],
    );

    final buttons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FilledButton.tonalIcon(
          key: const Key('pause-button'),
          onPressed: controller.togglePlayPause,
          icon: Icon(
            controller.isRunning ? Icons.pause : Icons.play_arrow,
            size: 18,
          ),
          label: Text(controller.playLabel),
        ),
        const SizedBox(width: 10),
        OutlinedButton.icon(
          key: const Key('reset-button'),
          onPressed: controller.reset,
          icon: const Icon(Icons.restart_alt, size: 18),
          label: const Text('Reset'),
        ),
      ],
    );

    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [title, const SizedBox(height: 10), buttons],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(child: title),
        buttons,
      ],
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.controller});

  final FusionController controller;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 10, bottom: 4),
              child: Wrap(
                spacing: 18,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _legendEntry('Truth', FusionPalette.truth),
                  _legendEntry('Noisy sensor', FusionPalette.sensor),
                  _legendEntry('Kalman estimate', FusionPalette.estimate),
                  Text(
                    'shaded band: ±1σ estimate',
                    style: textTheme.bodySmall?.copyWith(
                      color: FusionPalette.mutedText,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: FusionChart(
                  key: const Key('fusion-chart'),
                  model: controller.model,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _legendEntry(String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(fontSize: 12, color: color)),
      ],
    );
  }
}
