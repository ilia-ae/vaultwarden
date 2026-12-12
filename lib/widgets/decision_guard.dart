import 'dart:async';

/// How long Approve and Deny take no taps after the layout (tier or window
/// size) or the request under them changed, so a tap aimed at the old
/// layout cannot land on a different request or button (plan DUO-23).
/// Reduce Motion removes the animations around it, never this delay.
const Duration kDecisionGuard = Duration(milliseconds: 500);

/// Arms after [kDecisionGuard] of quiet: [disarm] on every change, ask
/// [armed] before acting on a tap. Timer-based, so widget tests drive it
/// with `pump(duration)`.
class DecisionGuard {
  DecisionGuard({bool armed = true}) : _armed = armed;

  bool _armed;
  Timer? _timer;

  /// Whether a decision tap may act now.
  bool get armed => _armed;

  /// Starts (or restarts) the quiet period; [onArmed] runs when it ends.
  void disarm([void Function()? onArmed]) {
    _armed = false;
    _timer?.cancel();
    _timer = Timer(kDecisionGuard, () {
      _timer = null;
      _armed = true;
      onArmed?.call();
    });
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}
