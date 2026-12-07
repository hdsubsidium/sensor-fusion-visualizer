import 'dart:async';

import 'package:flutter/foundation.dart';

import 'simulation.dart';

/// Drives the simulation in real time and exposes it to the UI.
///
/// Each [tick] advances the [FusionModel] by one sample. The controller owns the
/// timer, so widget tests can pump fake time instead of waiting.
class FusionController extends ChangeNotifier {
  FusionController({
    FusionModel? model,
    int seed = 1,
    this.tick = const Duration(milliseconds: 50),
    bool autoStart = true,
  }) : model = model ?? FusionModel(seed: seed) {
    if (autoStart) play();
  }

  static const double minSensorNoise = 0;
  static const double maxSensorNoise = 5;
  static const double minProcessNoise = 0.01;
  static const double maxProcessNoise = 10;

  final FusionModel model;

  /// Wall-clock interval between simulated samples.
  final Duration tick;

  Timer? _timer;
  bool _running = false;
  bool _disposed = false;

  bool get isRunning => _running;
  bool get isFinished => model.isFinished;
  int get sampleCount => model.samples.length;
  double get elapsed => model.time;
  double get duration => model.trajectory.duration;
  FusionSample get latest => model.latest;

  double get estimateRmse => model.estimateRmse;
  double get measurementRmse => model.measurementRmse;
  double get improvementPercent => model.improvementPercent;

  double get sensorNoise => model.sensorNoise;
  set sensorNoise(double value) {
    model.sensorNoise = value.clamp(minSensorNoise, maxSensorNoise);
    _notify();
  }

  double get processNoise => model.processNoise;
  set processNoise(double value) {
    model.processNoise = value.clamp(minProcessNoise, maxProcessNoise);
    _notify();
  }

  /// Label for the primary transport button.
  String get playLabel {
    if (_running) return 'Pause';
    if (model.isFinished) return 'Replay';
    return 'Resume';
  }

  void play() {
    if (_disposed) return;
    if (model.isFinished) model.reset();
    _running = true;
    _startTimer();
    _notify();
  }

  void pause() {
    if (_disposed) return;
    _running = false;
    _timer?.cancel();
    _timer = null;
    _notify();
  }

  void togglePlayPause() => _running ? pause() : play();

  /// Rewinds to the first sample. The play/pause state is preserved; a finished
  /// run that is restarted keeps playing.
  void reset() {
    if (_disposed) return;
    model.reset();
    if (_running) _startTimer();
    _notify();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(tick, (_) => _advance());
  }

  void _advance() {
    if (_disposed) return;
    if (model.isFinished) {
      _running = false;
      _timer?.cancel();
      _timer = null;
      _notify();
      return;
    }
    model.step();
    if (model.isFinished) {
      _running = false;
      _timer?.cancel();
      _timer = null;
    }
    _notify();
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
