import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import 'fusion_chart.dart';

/// Sliders for the two noise terms plus the live error readouts.
class ControlPanel extends StatelessWidget {
  const ControlPanel({super.key, required this.controller});

  final FusionController controller;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final minProcessLog =
        math.log(FusionController.minProcessNoise) / math.ln10;
    final maxProcessLog =
        math.log(FusionController.maxProcessNoise) / math.ln10;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _noiseSlider(
              context,
              valueKey: const Key('process-noise-value'),
              title: 'Process noise q',
              hint:
                  'variance of the per-step acceleration increment '
                  '(not a spectral density)',
              valueText: '${controller.processNoise.toStringAsFixed(2)} m²/s⁴',
              slider: Slider(
                key: const Key('process-noise-slider'),
                min: minProcessLog,
                max: maxProcessLog,
                divisions: 200,
                value: (math.log(controller.processNoise) / math.ln10).clamp(
                  minProcessLog,
                  maxProcessLog,
                ),
                label: controller.processNoise.toStringAsFixed(2),
                onChanged: (value) =>
                    controller.processNoise = math.pow(10, value).toDouble(),
              ),
            ),
            const SizedBox(height: 6),
            _noiseSlider(
              context,
              valueKey: const Key('sensor-noise-value'),
              title: 'Sensor noise σ',
              hint: 'standard deviation of the position measurements',
              valueText: '${controller.sensorNoise.toStringAsFixed(2)} m',
              slider: Slider(
                key: const Key('sensor-noise-slider'),
                min: FusionController.minSensorNoise,
                max: FusionController.maxSensorNoise,
                divisions: 50,
                value: controller.sensorNoise,
                label: controller.sensorNoise.toStringAsFixed(2),
                onChanged: (value) => controller.sensorNoise = value,
              ),
            ),
            const SizedBox(height: 10),
            Divider(
              height: 1,
              color: Theme.of(context).dividerColor.withValues(alpha: 0.4),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 28,
              runSpacing: 10,
              children: [
                _metric(
                  context,
                  key: const Key('estimate-rmse'),
                  label: 'Filter RMSE',
                  value: '${controller.estimateRmse.toStringAsFixed(2)} m',
                  accent: FusionPalette.estimate,
                ),
                _metric(
                  context,
                  key: const Key('sensor-rmse'),
                  label: 'Sensor RMSE',
                  value: '${controller.measurementRmse.toStringAsFixed(2)} m',
                  accent: FusionPalette.sensor,
                ),
                _metric(
                  context,
                  key: const Key('improvement'),
                  label: 'Error reduction',
                  value: '${controller.improvementPercent.toStringAsFixed(0)}%',
                  accent: FusionPalette.truth,
                ),
                _metric(
                  context,
                  key: const Key('velocity'),
                  label: 'Velocity estimate',
                  value:
                      '${controller.latest.estimateVelocity.toStringAsFixed(2)} m/s',
                  accent: FusionPalette.mutedText,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Lower q smooths noise but lags when the target accelerates; higher q '
              'reacts faster and passes more noise through.',
              style: textTheme.bodySmall?.copyWith(
                color: FusionPalette.mutedText,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _noiseSlider(
    BuildContext context, {
    required Key valueKey,
    required String title,
    required String hint,
    required String valueText,
    required Widget slider,
  }) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              valueText,
              key: valueKey,
              style: textTheme.labelLarge?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
                color: FusionPalette.estimate,
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3,
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
          ),
          child: slider,
        ),
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 2),
          child: Text(
            hint,
            style: textTheme.bodySmall?.copyWith(
              color: FusionPalette.mutedText,
            ),
          ),
        ),
      ],
    );
  }

  Widget _metric(
    BuildContext context, {
    required Key key,
    required String label,
    required String value,
    required Color accent,
  }) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: textTheme.bodySmall?.copyWith(color: FusionPalette.mutedText),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: textTheme.titleMedium?.copyWith(
            color: accent,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
