// Approve / Deny sequencing, lifted out of the old RequestsScreen so it lives
// above the layout switch (DESIGN.md §8.2) and drives every frame's dock.
//
// Security rules kept from the old screen (DUO-23, DUO-66, DUO-69, F5, A1):
// - taps are ignored for 500 ms after any layout / selection / list / fold /
//   theme / keyboard change (the guard; the dock shows the arming sweep);
// - Approve needs a fresh biometric check unless the user turned it off;
// - Approve is unavailable while the screen is captured or mirrored, and is
//   re-checked after the biometric prompt;
// - the request is re-read by id right before sending;
// - Deny needs neither biometrics nor capture checks; it is one tap.
import 'dart:async';

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../demo_fixtures.dart' show demoActive;
import '../../models/auth_request.dart';
import '../../providers/auth_requests_provider.dart';
import '../../providers/service_providers.dart';
import '../../services/biometric_service.dart';
import '../../services/privacy_service.dart';
import '../../widgets/decision_guard.dart';
import '../haptics.dart';

/// What happened to a request on this phone, for its band and dock.
enum DecisionOutcome { approved, denied }

/// Why Approve did not go through (the dock's failure line).
enum ApproveFailure {
  /// The PUT failed (network, server): "Couldn't approve…", Try again.
  request,

  /// The biometric did not match or was cancelled.
  biometric,

  /// Biometrics are locked out (the passcode still works).
  lockedOut,

  /// No biometrics on this device at all.
  unavailable,

  /// The request left its window before it was sent.
  expired,

  /// No phrase could be computed: never approvable (A1).
  noPhrase,
}

/// The texts the biometric prompt needs (resolved by the screen).
class ApprovePromptCopy {
  const ApprovePromptCopy({required this.reason, required this.alerts});
  final String reason;
  final BiometricAlerts alerts;
}

class DecisionController extends ChangeNotifier {
  DecisionController({
    required this.ref,
    required TickerProvider vsync,
  }) : arming = AnimationController(
          vsync: vsync,
          duration: kDecisionGuard,
          value: 1,
        ) {
    _privacyEvents =
        ref.read(privacyServiceProvider).events.listen(_onPrivacyEvent);
  }

  final WidgetRef ref;

  /// 0 → 1 while the guard arms (drives the dock's sweep).
  final AnimationController arming;

  final DecisionGuard _guard = DecisionGuard();
  StreamSubscription<PrivacyEvent>? _privacyEvents;

  bool _captured = false;
  bool _confirming = false;
  String? _approvingId;
  String? _denyingId;
  String? _touchIdPendingId;
  final Map<String, DecisionOutcome> _outcomes = {};
  final Map<String, ApproveFailure> _failures = {};
  final Map<String, String> _denyFailures = {};
  bool _disposed = false;

  /// The screen is recorded, mirrored or AirPlayed: Approve is off (DUO-66).
  bool get captured => _captured;

  /// Taps may act now.
  bool get armed => _guard.armed;

  bool isApproving(String id) => _approvingId == id;
  bool isDenying(String id) => _denyingId == id;
  bool isTouchIdPending(String id) => _touchIdPendingId == id;
  DecisionOutcome? outcomeOf(String id) => _outcomes[id];
  ApproveFailure? failureOf(String id) => _failures[id];
  String? denyFailureOf(String id) => _denyFailures[id];

  /// Whether the user will be asked for biometrics on Approve.
  bool get asksBiometric =>
      !demoActive &&
      !ref.read(runtimeDemoScopeProvider) &&
      ref.read(approveBiometricProvider);

  /// Restart the 500 ms quiet period (the buttons moved or changed).
  void disarm() {
    if (_disposed) return;
    arming.forward(from: 0);
    _guard.disarm(() {
      if (_disposed) return;
      arming.value = 1;
      notifyListeners();
    });
    notifyListeners();
  }

  void _onPrivacyEvent(PrivacyEvent event) {
    if (event case CaptureChanged(:final captured) when captured != _captured) {
      _captured = captured;
      disarm(); // the buttons change under the finger
    }
  }

  /// Clears what this phone remembers about [id] (it left the list).
  void forget(String id) {
    _outcomes.remove(id);
    _failures.remove(id);
    _denyFailures.remove(id);
  }

  void _set(VoidCallback f) {
    if (_disposed) return;
    f();
    notifyListeners();
  }

  /// DUO-69: a fresh biometric check right before an approval is sent.
  Future<ApproveFailure?> _confirmApproval(ApprovePromptCopy copy) async {
    if (!asksBiometric) return null;
    final biometric = ref.read(biometricServiceProvider);
    try {
      if (!await biometric.isAvailable()) {
        return await biometric.isDeviceSupported()
            ? ApproveFailure.lockedOut
            : ApproveFailure.unavailable;
      }
      if (await biometric.authenticate(reason: copy.reason, alerts: copy.alerts)) {
        return null;
      }
    } catch (_) {
      // Cancelled, locked out, not enrolled: nothing is sent.
    }
    return ApproveFailure.biometric;
  }

  /// Approves [id]. Returns true when the server took it.
  Future<bool> approve(String id, ApprovePromptCopy copy) async {
    if (!_guard.armed || _captured || _confirming || _approvingId != null) {
      return false;
    }
    Haptics.tap();
    _set(() {
      _failures.remove(id);
      _confirming = true;
      _touchIdPendingId = asksBiometric ? id : null;
    });
    try {
      final failure = await _confirmApproval(copy);
      _set(() {
        _confirming = false;
        _touchIdPendingId = null;
      });
      if (_disposed) return false;
      if (failure != null) {
        Haptics.error();
        _set(() => _failures[id] = failure);
        return false;
      }
      // Locked, captured or gone meanwhile: nothing is sent.
      if (_captured) return false;
      final requests = ref.read(authRequestsProvider).valueOrNull ?? const [];
      AuthRequest? request;
      for (final r in requests) {
        if (r.id == id) request = r;
      }
      if (request == null) return false;
      _set(() => _approvingId = id);
      await ref.read(authRequestsProvider.notifier).approve(request);
      Haptics.success();
      _set(() => _outcomes[id] = DecisionOutcome.approved);
      return true;
    } on AuthRequestExpiredException {
      _set(() => _failures[id] = ApproveFailure.expired);
      return false;
    } on FingerprintUnavailableException {
      _set(() => _failures[id] = ApproveFailure.noPhrase);
      return false;
    } catch (_) {
      Haptics.error();
      _set(() => _failures[id] = ApproveFailure.request);
      return false;
    } finally {
      _set(() {
        _confirming = false;
        _touchIdPendingId = null;
        if (_approvingId == id) _approvingId = null;
      });
    }
  }

  /// Denies [id]. [errorText] formats a failure for the dock's hint line.
  Future<bool> deny(String id, String Function(Object error) errorText) async {
    if (!_guard.armed || _denyingId != null || _approvingId == id) return false;
    Haptics.warning();
    _set(() {
      _denyFailures.remove(id);
      _denyingId = id;
    });
    try {
      final requests = ref.read(authRequestsProvider).valueOrNull ?? const [];
      AuthRequest? request;
      for (final r in requests) {
        if (r.id == id) request = r;
      }
      if (request == null) return false;
      await ref.read(authRequestsProvider.notifier).deny(request);
      _set(() => _outcomes[id] = DecisionOutcome.denied);
      return true;
    } catch (e) {
      _set(() => _denyFailures[id] = errorText(e));
      return false;
    } finally {
      _set(() {
        if (_denyingId == id) _denyingId = null;
      });
    }
  }

  /// Deny all pending requests one by one (§8.3). Returns how many went.
  Future<int> denyAll(List<String> ids, String Function(Object) errorText) async {
    var n = 0;
    for (final id in ids) {
      // The guard does not gate a confirmed action-sheet choice.
      _set(() => _denyingId = id);
      try {
        final requests = ref.read(authRequestsProvider).valueOrNull ?? const [];
        final match = requests.where((r) => r.id == id);
        if (match.isEmpty) continue;
        await ref.read(authRequestsProvider.notifier).deny(match.first);
        _outcomes[id] = DecisionOutcome.denied;
        n++;
      } catch (e) {
        _denyFailures[id] = errorText(e);
      } finally {
        _set(() => _denyingId = null);
      }
    }
    if (n > 0) Haptics.warning();
    return n;
  }

  @override
  void dispose() {
    _disposed = true;
    _guard.dispose();
    arming.dispose();
    unawaited(_privacyEvents?.cancel());
    super.dispose();
  }
}
