import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum RefreshRateReason {
  unsupportedDisplay,
  batterySaver,
  gpuNotRecommended,
  activeHigh,
}

class DisplayCapabilities {
  final double maxRefreshRate;
  final bool supportsHighRefreshRate;
  final String gpuName;
  final int totalRamMb;
  final bool isGpuRecommendedFor120Hz;
  final bool isPowerSaveMode;

  const DisplayCapabilities({
    this.maxRefreshRate = 60.0,
    this.supportsHighRefreshRate = false,
    this.gpuName = 'Unknown',
    this.totalRamMb = 0,
    this.isGpuRecommendedFor120Hz = true,
    this.isPowerSaveMode = false,
  });

  factory DisplayCapabilities.fromMap(Map<dynamic, dynamic>? map) {
    if (map == null) return const DisplayCapabilities();
    return DisplayCapabilities(
      maxRefreshRate: (map['maxRefreshRate'] as num?)?.toDouble() ?? 60.0,
      supportsHighRefreshRate: (map['supportsHighRefreshRate'] as bool?) ?? false,
      gpuName: (map['gpuName'] as String?) ?? 'Unknown',
      totalRamMb: (map['totalRamMb'] as num?)?.toInt() ?? 0,
      isGpuRecommendedFor120Hz: (map['isGpuRecommendedFor120Hz'] as bool?) ?? true,
      isPowerSaveMode: (map['isPowerSaveMode'] as bool?) ?? false,
    );
  }
}

class RefreshRateState {
  final DisplayCapabilities capabilities;
  final double activeHz;
  final RefreshRateReason reason;

  const RefreshRateState({
    this.capabilities = const DisplayCapabilities(),
    this.activeHz = 60.0,
    this.reason = RefreshRateReason.unsupportedDisplay,
  });

  bool get isHighRefreshActive => activeHz >= 89.0;
}

abstract class RefreshRateBridge {
  Future<DisplayCapabilities> getDisplayCapabilities();
  Future<double> setTargetRefreshRate(int targetHz);
}

class _MethodChannelRefreshRateBridge implements RefreshRateBridge {
  static const MethodChannel _channel =
      MethodChannel('com.example.my_money_flutter/display_performance');

  @override
  Future<DisplayCapabilities> getDisplayCapabilities() async {
    try {
      final res = await _channel.invokeMapMethod<dynamic, dynamic>('getDisplayCapabilities');
      return DisplayCapabilities.fromMap(res);
    } on MissingPluginException {
      return const DisplayCapabilities();
    } catch (_) {
      return const DisplayCapabilities();
    }
  }

  @override
  Future<double> setTargetRefreshRate(int targetHz) async {
    try {
      final res = await _channel.invokeMethod<dynamic>(
        'setTargetRefreshRate',
        {'targetHz': targetHz},
      );
      return (res as num?)?.toDouble() ?? targetHz.toDouble();
    } on MissingPluginException {
      return 60.0;
    } catch (_) {
      return 60.0;
    }
  }
}

/// Automatically detects display refresh-rate modes, GPU tier, RAM, and
/// Battery Saver state on startup/resume and applies 120Hz when supported
/// or 60Hz on budget GPUs / Battery Saver / 60Hz displays.
class RefreshRateService {
  RefreshRateService._();
  static final RefreshRateService instance = RefreshRateService._();

  final ValueNotifier<RefreshRateState> stateNotifier =
      ValueNotifier<RefreshRateState>(const RefreshRateState());

  RefreshRateBridge _bridge = _MethodChannelRefreshRateBridge();
  bool _initialized = false;

  RefreshRateState get state => stateNotifier.value;

  @visibleForTesting
  void resetForTest({RefreshRateBridge? bridge}) {
    _bridge = bridge ?? _MethodChannelRefreshRateBridge();
    _initialized = false;
    stateNotifier.value = const RefreshRateState();
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    await _reconcile();
  }

  Future<void> refreshOnResume() async {
    if (!_initialized) {
      await init();
      return;
    }
    await _reconcile();
  }

  Future<void> _reconcile() async {
    final caps = await _bridge.getDisplayCapabilities();

    if (!caps.supportsHighRefreshRate) {
      final applied = await _bridge.setTargetRefreshRate(60);
      stateNotifier.value = RefreshRateState(
        capabilities: caps,
        activeHz: applied,
        reason: RefreshRateReason.unsupportedDisplay,
      );
      return;
    }

    if (caps.isPowerSaveMode) {
      final applied = await _bridge.setTargetRefreshRate(60);
      stateNotifier.value = RefreshRateState(
        capabilities: caps,
        activeHz: applied,
        reason: RefreshRateReason.batterySaver,
      );
      return;
    }

    if (!caps.isGpuRecommendedFor120Hz) {
      final applied = await _bridge.setTargetRefreshRate(60);
      stateNotifier.value = RefreshRateState(
        capabilities: caps,
        activeHz: applied,
        reason: RefreshRateReason.gpuNotRecommended,
      );
      return;
    }

    final applied = await _bridge.setTargetRefreshRate(120);
    final isHigh = applied >= 89.0;
    stateNotifier.value = RefreshRateState(
      capabilities: caps,
      activeHz: applied,
      reason: isHigh ? RefreshRateReason.activeHigh : RefreshRateReason.unsupportedDisplay,
    );
  }
}
