import 'package:flutter_test/flutter_test.dart';
import 'package:my_money_flutter/services/refresh_rate_service.dart';

class _FakeRefreshRateBridge implements RefreshRateBridge {
  DisplayCapabilities caps;
  final List<int> appliedTargets = [];

  _FakeRefreshRateBridge(this.caps);

  @override
  Future<DisplayCapabilities> getDisplayCapabilities() async => caps;

  @override
  Future<double> setTargetRefreshRate(int targetHz) async {
    appliedTargets.add(targetHz);
    if (targetHz >= 90 && caps.supportsHighRefreshRate) {
      return caps.maxRefreshRate;
    }
    return 60.0;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RefreshRateService Tests', () {
    test('Enables 120Hz for capable display and recommended GPU', () async {
      final bridge = _FakeRefreshRateBridge(
        const DisplayCapabilities(
          maxRefreshRate: 120.0,
          supportsHighRefreshRate: true,
          gpuName: 'Adreno (TM) 740',
          totalRamMb: 8192,
          isGpuRecommendedFor120Hz: true,
          isPowerSaveMode: false,
        ),
      );

      final service = RefreshRateService.instance;
      service.resetForTest(bridge: bridge);
      await service.init();

      expect(service.state.isHighRefreshActive, isTrue);
      expect(service.state.activeHz, 120.0);
      expect(service.state.reason, RefreshRateReason.activeHigh);
      expect(bridge.appliedTargets, [120]);
    });

    test('Uses 60Hz when GPU is not recommended', () async {
      final bridge = _FakeRefreshRateBridge(
        const DisplayCapabilities(
          maxRefreshRate: 120.0,
          supportsHighRefreshRate: true,
          gpuName: 'Mali-G57',
          totalRamMb: 4096,
          isGpuRecommendedFor120Hz: false,
          isPowerSaveMode: false,
        ),
      );

      final service = RefreshRateService.instance;
      service.resetForTest(bridge: bridge);
      await service.init();

      expect(service.state.isHighRefreshActive, isFalse);
      expect(service.state.activeHz, 60.0);
      expect(service.state.reason, RefreshRateReason.gpuNotRecommended);
      expect(bridge.appliedTargets, [60]);
    });

    test('Locks to 60Hz when Battery Saver is active or display is 60Hz-only', () async {
      final bridge = _FakeRefreshRateBridge(
        const DisplayCapabilities(
          maxRefreshRate: 120.0,
          supportsHighRefreshRate: true,
          gpuName: 'Adreno (TM) 750',
          isGpuRecommendedFor120Hz: true,
          isPowerSaveMode: true,
        ),
      );

      final service = RefreshRateService.instance;
      service.resetForTest(bridge: bridge);
      await service.init();

      expect(service.state.isHighRefreshActive, isFalse);
      expect(service.state.reason, RefreshRateReason.batterySaver);

      bridge.caps = const DisplayCapabilities(
        maxRefreshRate: 60.0,
        supportsHighRefreshRate: false,
        isPowerSaveMode: false,
      );
      await service.refreshOnResume();
      expect(service.state.reason, RefreshRateReason.unsupportedDisplay);
    });
  });
}
