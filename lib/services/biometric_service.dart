import 'package:local_auth/local_auth.dart';
import 'package:local_auth_darwin/local_auth_darwin.dart' show IOSAuthMessages;

/// Localized texts for the alerts iOS's local_auth shows on its own (the
/// lockout alert always appears after too many failed tries); without them
/// the plugin shows English.
class BiometricAlerts {
  const BiometricAlerts({required this.lockedOut, required this.ok});

  /// Biometrics are locked after too many tries.
  final String lockedOut;

  /// The alert's dismiss button.
  final String ok;
}

class BiometricService {
  final LocalAuthentication _auth = LocalAuthentication();

  Future<bool> isAvailable() async {
    final canCheck = await _auth.canCheckBiometrics;
    final isSupported = await _auth.isDeviceSupported();
    return canCheck && isSupported;
  }

  /// Whether the device can confirm its owner at all: biometrics or the
  /// device passcode. True while biometrics are locked out (the passcode
  /// still works); false only on a device with no passcode set.
  Future<bool> isDeviceSupported() => _auth.isDeviceSupported();

  Future<List<BiometricType>> getAvailableBiometrics() {
    return _auth.getAvailableBiometrics();
  }

  /// Callers pass the localized `biometricReason`; the English default is
  /// only a fallback for code without a BuildContext.
  Future<bool> authenticate({
    String reason = 'Authenticate to access Vault Approver',
    BiometricAlerts? alerts,
  }) async {
    return _auth.authenticate(
      localizedReason: reason,
      authMessages: _messages(alerts),
      options: const AuthenticationOptions(
        stickyAuth: true,
        biometricOnly: true,
      ),
    );
  }

  /// The device owner: biometrics, or the device passcode when biometrics
  /// are locked out or absent. For turning a protection off.
  Future<bool> authenticateOwner({
    required String reason,
    BiometricAlerts? alerts,
  }) async {
    return _auth.authenticate(
      localizedReason: reason,
      authMessages: _messages(alerts),
      options: const AuthenticationOptions(stickyAuth: true),
    );
  }

  static List<IOSAuthMessages> _messages(BiometricAlerts? alerts) => [
        alerts == null
            ? const IOSAuthMessages()
            : IOSAuthMessages(
                lockOut: alerts.lockedOut, cancelButton: alerts.ok),
      ];
}
