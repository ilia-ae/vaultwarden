// Approve / Deny sequencing, lifted out of the old RequestsScreen so it lives
// above the layout switch (DESIGN.md §8.2) and drives every frame's dock.
//
// Security rules kept from the old screen (DUO-23, DUO-66, DUO-69, F5, A1):
// - taps are ignored for 500 ms after any layout / selection / list / fold /
//   theme / keyboard change (the guard; the dock shows the arming sweep);
// - Approve needs a fresh biometric check unless the user turned it off;
// - Approve is unavailable while the screen is captured or mirrored, and is
//   re-checked after the biometric prompt;
// - the request is re-read by id right before sending, and must still be in
//   its 5-minute window;
// - a Deny that went through while the check was pending wins: the check's
//   late success sends nothing;
// - Deny needs neither biometrics nor capture checks; it is one tap.
import 'dart:async';

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/widgets.dart'
    show AppLifecycleState, WidgetsBinding, WidgetsBindingObserver;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../demo_fixtures.dart' show demoActive;
import '../../models/auth_request.dart';
import '../../models/risk.dart';
import '../../providers/auth_requests_provider.dart';
import '../../providers/service_providers.dart';
import '../../providers/verify_state.dart';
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

  /// The biometric did not match.
  biometric,

  /// The prompt was cancelled (by the user, the system or a fold): not an
  /// error, Approve is back to ready (§8.2).
  cancelled,

  /// Biometrics are locked out (the passcode still works).
  lockedOut,

  /// No biometrics on this device at all.
  unavailable,

  /// The request left its window before it was sent.
  expired,

  /// No phrase could be computed: never approvable (A1).
  noPhrase,
}

/// The failures that only exist because the biometric check is on: they no
/// longer stand once "`<method>` for every approval" is off.
const Set<ApproveFailure> kBiometricFailures = {
  ApproveFailure.biometric,
  ApproveFailure.cancelled,
  ApproveFailure.lockedOut,
  ApproveFailure.unavailable,
};

/// The texts the biometric prompt needs (resolved by the screen).
class ApprovePromptCopy {
  const ApprovePromptCopy({required this.reason, required this.alerts});
  final String reason;
  final BiometricAlerts alerts;
}

/// The local_auth error codes (PlatformException.code) and what they mean
/// for the dock.
ApproveFailure promptFailureOf(Object error) {
  final code = error is PlatformException ? error.code : '$error';
  final c = code.toLowerCase();
  if (c.contains('lockedout') || c.contains('locked_out')) {
    return ApproveFailure.lockedOut;
  }
  if (c.contains('notenrolled') ||
      c.contains('notavailable') ||
      c.contains('passcodenotset') ||
      c.contains('no_biometric') ||
      c.contains('nobiometric')) {
    return ApproveFailure.unavailable;
  }
  if (c.contains('cancel') || c.contains('timeout')) {
    return ApproveFailure.cancelled;
  }
  return ApproveFailure.biometric;
}

class DecisionController extends ChangeNotifier with WidgetsBindingObserver {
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
    WidgetsBinding.instance.addObserver(this);
    try {
      _settingSub =
          ref.listenManual<bool>(approveBiometricProvider, (prev, next) {
        if (prev == next) return;
        // The check was turned on or off: what stood because of it goes,
        // and Approve changes under the finger.
        _failures.removeWhere((_, f) => kBiometricFailures.contains(f));
        disarm();
      });
    } catch (_) {
      // No such provider in this scope (unit tests of the controller).
    }
  }

  final WidgetRef ref;

  /// 0 → 1 while the guard arms (drives the dock's sweep).
  final AnimationController arming;

  final DecisionGuard _guard = DecisionGuard();
  StreamSubscription<PrivacyEvent>? _privacyEvents;
  ProviderSubscription<bool>? _settingSub;

  bool _captured = false;
  bool _confirming = false;
  String? _approvingId;
  String? _denyingId;
  String? _touchIdPendingId;
  final Map<String, DecisionOutcome> _outcomes = {};
  final Map<String, ApproveFailure> _failures = {};
  final Map<String, Object> _denyErrors = {};
  bool _disposed = false;

  /// The frame the current Verify is drawn in (set by the view) and the
  /// frame the pending prompt started in: a fold or rotation during the
  /// prompt cancels it (§8.2), which is not an error.
  Object? _frame;
  Object? _promptFrame;

  /// Per request, what must outlive a frame change (the Verify subtree is
  /// rebuilt on fold, unfold and rotation, §8.2): the signal it opened
  /// with, whether the "Denied here before" warning was given, and the word
  /// it asked to type.
  final Map<String, RequestSignal> _openedSignals = {};
  final Set<String> _warned = {};
  final Map<String, int> _typeWords = {};

  /// The screen is recorded, mirrored or AirPlayed: Approve is off (DUO-66).
  bool get captured => _captured;

  /// Taps may act now.
  bool get armed => _guard.armed;

  bool isApproving(String id) => _approvingId == id;
  bool isDenying(String id) => _denyingId == id;
  bool isTouchIdPending(String id) => _touchIdPendingId == id;
  DecisionOutcome? outcomeOf(String id) => _outcomes[id];

  /// Why the last Approve of [id] did not go through. Failures that only
  /// exist because of the biometric check do not count once it is off.
  ApproveFailure? failureOf(String id) {
    final f = _failures[id];
    if (f != null && kBiometricFailures.contains(f) && !biometricSetting) {
      return null;
    }
    return f;
  }

  /// The error of the last Deny of [id] that did not go through (the dock
  /// words it; never shown raw).
  Object? denyErrorOf(String id) => _denyErrors[id];

  /// "`<method>` for every approval" is on (the dock's looks: glyph and
  /// "Approve with `<method>`", also in the demo, which never asks).
  bool get biometricSetting {
    try {
      return ref.read(approveBiometricProvider);
    } catch (_) {
      return true;
    }
  }

  /// Whether the user will be asked for biometrics on Approve.
  bool get asksBiometric =>
      !demoActive && !ref.read(runtimeDemoScopeProvider) && biometricSetting;

  /// Restart the 500 ms quiet period (the buttons moved or changed).
  void disarm() {
    if (_disposed) return;
    arming.forward(from: 0);
    _guard.disarm(_onArmed);
    notifyListeners();
  }

  void _onArmed() {
    if (_disposed) return;
    arming.value = 1;
    notifyListeners();
  }

  /// A Verify view was mounted for [id] (a new selection, a shell that
  /// mounts onto Verify, a view reused through the navigation state, a
  /// frame change): its buttons are new under the finger, so the guard
  /// starts. Safe to call while building: nothing is notified now; the
  /// view reads [armed] right after, and the sweep starts after the frame.
  void viewShown(String id, {Object? frame}) {
    if (_disposed) return;
    if (frame != null) _frame = frame;
    _guard.disarm(_onArmed);
    // The sweep restarts unless a disarm of this same change already runs
    // it (a row tap disarms, then mounts the view).
    if (arming.isAnimating) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || _guard.armed || arming.isAnimating) return;
      arming.forward(from: 0);
    });
  }

  /// The frame Verify is drawn in now (fold, unfold, rotation).
  void noteFrame(Object frame) => _frame = frame;

  /// The signal [id] opened with ([compute] on the first call).
  RequestSignal openedSignal(String id, RequestSignal Function() compute) =>
      _openedSignals.putIfAbsent(id, compute);

  /// True the first time only: the "Denied here before" warning haptic is
  /// given once per request, not again on fold, unfold or rotation.
  bool warnOnce(String id) => _warned.add(id);

  /// The word [id] asks to type (kept for its record after an answer, so
  /// the masked well and the field stay as they were behind the follow-up
  /// sheet, B07).
  void rememberTypeWord(String id, int? n) {
    if (n == null) {
      _typeWords.remove(id);
    } else {
      _typeWords[id] = n;
    }
  }

  int? typeWordOf(String id) => _typeWords[id];

  void _onPrivacyEvent(PrivacyEvent event) {
    if (event case CaptureChanged(:final captured) when captured != _captured) {
      _captured = captured;
      disarm(); // the buttons change under the finger
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _disposed) return;
    // Back from the system (e.g. unlocked with the passcode after a
    // lockout): "then try again" (§5.8) must be possible.
    final before = _failures.length;
    _failures.removeWhere((_, f) =>
        f == ApproveFailure.lockedOut || f == ApproveFailure.unavailable);
    if (_failures.length != before) disarm();
  }

  /// Clears what this phone remembers about [id] (it left the list).
  void forget(String id) {
    _outcomes.remove(id);
    _failures.remove(id);
    _denyErrors.remove(id);
    _openedSignals.remove(id);
    _warned.remove(id);
    _typeWords.remove(id);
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
      if (await biometric.authenticate(
          reason: copy.reason, alerts: copy.alerts)) {
        return null;
      }
    } catch (e) {
      // Cancelled, locked out, not enrolled: nothing is sent.
      return promptFailureOf(e);
    }
    return ApproveFailure.biometric;
  }

  AuthRequest? _listed(String id) {
    final requests = ref.read(authRequestsProvider).valueOrNull ?? const [];
    for (final r in requests) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// Approves [id]. Returns true when the server took it.
  Future<bool> approve(String id, ApprovePromptCopy copy) async {
    if (!_guard.armed || _captured || _confirming || _approvingId != null) {
      return false;
    }
    if (_outcomes[id] != null || _denyingId == id) return false;
    Haptics.tap();
    _set(() {
      _failures.remove(id);
      _confirming = true;
      _promptFrame = _frame;
      _touchIdPendingId = asksBiometric ? id : null;
    });
    try {
      var failure = await _confirmApproval(copy);
      final folded = _promptFrame != _frame;
      _set(() {
        _confirming = false;
        _touchIdPendingId = null;
      });
      if (_disposed) return false;
      // A fold or rotation while the prompt was up cancels it (§8.2).
      if (failure == ApproveFailure.biometric && folded) {
        failure = ApproveFailure.cancelled;
      }
      if (failure != null) {
        if (failure != ApproveFailure.cancelled) Haptics.error();
        _set(() => _failures[id] = failure!);
        return false;
      }
      // Denied meanwhile (the Deny went through while the check waited),
      // captured or gone: nothing is sent.
      if (_captured || _outcomes[id] != null || _denyingId == id) return false;
      final request = _listed(id);
      if (request == null) return false;
      // Its window closed while the check was up: never sent (F5).
      if (!request.isActionableAt(ref.read(requestClockProvider)())) {
        _set(() => _failures[id] = ApproveFailure.expired);
        return false;
      }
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
        _promptFrame = null;
        if (_approvingId == id) _approvingId = null;
      });
    }
  }

  /// Denies [id]. [errorText] is kept for callers that word the error
  /// themselves; the dock words [denyErrorOf].
  Future<bool> deny(String id,
      [String Function(Object error)? errorText]) async {
    if (!_guard.armed || _denyingId != null || _approvingId == id) return false;
    if (_outcomes[id] != null) return false;
    Haptics.warning();
    _set(() {
      _denyErrors.remove(id);
      _denyingId = id;
    });
    try {
      final request = _listed(id);
      if (request == null) return false;
      await ref.read(authRequestsProvider.notifier).deny(request);
      _set(() {
        _outcomes[id] = DecisionOutcome.denied;
        _failures.remove(id);
      });
      _clearDenyAllFailure();
      return true;
    } catch (e) {
      _set(() => _denyErrors[id] = e);
      return false;
    } finally {
      _set(() {
        if (_denyingId == id) _denyingId = null;
      });
    }
  }

  void _clearDenyAllFailure() {
    try {
      ref.read(denyAllFailureProvider.notifier).state = null;
    } catch (_) {
      // Disposed meanwhile.
    }
  }

  /// Deny all pending requests one by one (§8.3). Returns how many went.
  /// When none went through, the Requests list says so in words
  /// ([denyAllFailureProvider]); the raw error is never shown.
  Future<int> denyAll(List<String> ids,
      [String Function(Object)? errorText]) async {
    var n = 0;
    Object? lastError;
    _clearDenyAllFailure();
    for (final id in ids) {
      // The guard does not gate a confirmed action-sheet choice.
      _set(() => _denyingId = id);
      try {
        final match = _listed(id);
        if (match == null) continue;
        await ref.read(authRequestsProvider.notifier).deny(match);
        _outcomes[id] = DecisionOutcome.denied;
        _denyErrors.remove(id);
        n++;
      } catch (e) {
        _denyErrors[id] = e;
        lastError = e;
      } finally {
        _set(() => _denyingId = null);
      }
    }
    if (n > 0) Haptics.warning();
    if (n == 0 && lastError != null && !_disposed) {
      try {
        ref.read(denyAllFailureProvider.notifier).state = lastError;
      } catch (_) {
        // Disposed meanwhile.
      }
      Haptics.error();
    }
    return n;
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _settingSub?.close();
    _guard.dispose();
    arming.dispose();
    unawaited(_privacyEvents?.cancel());
    super.dispose();
  }
}
