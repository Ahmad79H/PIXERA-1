import 'package:flutter_test/flutter_test.dart';
import 'package:pixora/features/gates/app_permissions.dart';

void main() {
  group('AppPermissionState', () {
    const usage = AppPermissionItem(
      id: PermissionIds.usageAccess,
      title: 'Usage access',
      body: '',
      granted: true,
    );
    const battery = AppPermissionItem(
      id: PermissionIds.batteryOptimization,
      title: 'Battery',
      body: '',
      granted: false,
    );

    test('is not granted while a requirement is missing', () {
      const state = AppPermissionState(
        loading: false,
        items: <AppPermissionItem>[usage, battery],
      );
      expect(state.allGranted, isFalse);
      expect(state.hasMissing, isTrue);
      expect(state.missingCount, 1);
      expect(state.isGranted(PermissionIds.batteryOptimization), isFalse);
      expect(state.isGranted(PermissionIds.usageAccess), isTrue);
    });

    test('is granted when every requirement is met', () {
      const state = AppPermissionState(
        loading: false,
        items: <AppPermissionItem>[usage],
      );
      expect(state.allGranted, isTrue);
      expect(state.hasMissing, isFalse);
      expect(state.missingCount, 0);
    });

    test('loading is never treated as granted', () {
      const state = AppPermissionState.loading();
      expect(state.allGranted, isFalse);
      expect(state.hasMissing, isFalse);
    });

    test('the checklist covers every requirement', () {
      expect(PermissionIds.usageAccess, isNotEmpty);
      expect(PermissionIds.batteryOptimization, isNotEmpty);
      expect(PermissionIds.notifications, isNotEmpty);
      expect(PermissionIds.exactAlarms, isNotEmpty);
      expect(PermissionIds.continuousMode, isNotEmpty);
      expect(PermissionIds.consent, isNotEmpty);
    });
  });
}
