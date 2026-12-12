// Plan DUO-61: `App` starts the Live Activity controller. Without it the
// shared activity would never start, update or end; at launch the controller
// ends whatever an earlier run left behind (signed out here).
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/models/user_session.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/services/biometric_service.dart';
import 'package:vault_approver/services/live_activity_service.dart';
import 'package:vault_approver/services/secure_storage_service.dart';
import 'package:vault_approver/services/settings_service.dart';

class _NoSession extends SecureStorageService {
  @override
  Future<UserSession?> loadSession() async => null;
}

class _NoBiometrics extends BiometricService {
  @override
  Future<bool> isAvailable() async => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(LiveActivityService.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Vault Approver',
      packageName: 'com.vaultapprover.app',
      version: '1.0.5',
      buildNumber: '35',
      buildSignature: '',
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (_) async => null,
    );
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets('App starts the Live Activity controller on iOS', (tester) async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'isSupported' ? true : null;
    });
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      final settings = SettingsService(await SharedPreferences.getInstance());
      await tester.pumpWidget(ProviderScope(
        overrides: [
          settingsServiceProvider.overrideWithValue(settings),
          secureStorageProvider.overrideWithValue(_NoSession()),
          biometricServiceProvider.overrideWithValue(_NoBiometrics()),
        ],
        child: const App(),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final ends = [
        for (final c in calls)
          if (c.method == 'end') c.arguments,
      ];
      expect(ends, [
        {'reason': 'signedOut'},
      ]);
      expect(calls.where((c) => c.method == 'show'), isEmpty);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
