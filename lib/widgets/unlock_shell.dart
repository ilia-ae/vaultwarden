import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app.dart';
import '../demo_fixtures.dart';
import '../l10n/app_localizations.dart';
import '../layout/adaptive.dart';
import '../providers/auth_requests_provider.dart';
import '../providers/service_providers.dart';
import '../providers/session_provider.dart';
import '../theme/ds.dart';
import '../ui/frame.dart';
import '../ui/kit/controls.dart';
import '../ui/kit/faces.dart' as faces;
import '../ui/kit/faces.dart' show AppMark;
import '../ui/kit/nav.dart';
import '../ui/kit/signal.dart';
import '../ui/requests/request_view.dart';
import '../ui/settings/settings_views.dart' show confirmLogout;
import '../utils/error_formatter.dart';

/// The biometric (Face ID / Touch ID) reveal: while locked, a full-screen
/// frosted layer (sigma 44 + scrim + lock UI) covers a content-shaped SKELETON — never real data,
/// so nothing sensitive enters memory before unlock. On success the real
/// screen mounts UNDER the still-opaque blur (the swap is invisible at
/// sigma 44) and the glass "evaporates" over ~700ms on a critically-damped
/// spring. Going to background snaps the blur back instantly — this IS the
/// privacy screen, one mechanism.
class UnlockShell extends StatefulWidget {
  const UnlockShell({super.key, required this.locked, required this.child});

  final bool locked;
  final Widget child;

  @override
  State<UnlockShell> createState() => _UnlockShellState();
}

class _UnlockShellState extends State<UnlockShell>
    with SingleTickerProviderStateMixin {
  // 1 = fully locked (blur + scrim + lock UI), 0 = revealed.
  late final AnimationController _veil =
      AnimationController(vsync: this, value: widget.locked ? 1 : 0);

  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 90, // settles in ~0.7s
    ratio: 1, // critically damped — blur can't overshoot below zero
  );

  bool get _veilVisible => widget.locked || _veil.value > 0.001;

  @override
  void didUpdateWidget(UnlockShell old) {
    super.didUpdateWidget(old);
    if (old.locked == widget.locked) return;
    if (widget.locked) {
      // Relock (background / timeout): privacy demands NO animation.
      _veil.stop();
      _veil.value = 1;
    } else {
      HapticFeedback.lightImpact(); // unlock success
      if (MediaQuery.disableAnimationsOf(context)) {
        _veil.value = 0; // Reduce Motion: instant reveal
      } else {
        // Unlock: real content just mounted under full blur — evaporate.
        _veil.animateWith(SpringSimulation(_spring, _veil.value, 0, 0));
      }
    }
  }

  @override
  void dispose() {
    _veil.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Text needs a Material ancestor for its default style; it paints
    // nothing itself.
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          AnimatedBuilder(
            animation: _veil,
            builder: (context, _) {
              if (!_veilVisible) return const SizedBox.shrink();
              final t = _veil.value.clamp(0.0, 1.0);
              final ds = Ds.of(context);
              return IgnorePointer(
                ignoring: !widget.locked,
                child: ClipRect(
                  child: BackdropFilter(
                    // §5.25 / §3.8: de-blur 30 → 0 and the veil fades.
                    filter: ui.ImageFilter.blur(
                      sigmaX: DsMotion.lockBlurSigma * t,
                      sigmaY: DsMotion.lockBlurSigma * t,
                    ),
                    child: ColoredBox(
                      color: ds.veil.withValues(alpha: ds.veil.a * t),
                      child: Opacity(
                        opacity: t,
                        child: _LockOverlay(active: widget.locked),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Content-shaped placeholder rendered UNDER the veil while locked.
/// Deliberately data-free and cheap: it sits behind sigma-44 blur, so
/// rough silhouettes are enough — no providers, no API, no secrets.
///
/// In the two-pane tiers it has the real screen's panes (DUO-25): a list
/// silhouette and a Verify silhouette on the same sides of the fold
/// ([verifyKey] marks the latter), so the reveal lands where they were.
class LockSkeleton extends StatelessWidget {
  const LockSkeleton({super.key});

  /// The Verify-shaped silhouette (two-pane tiers).
  static const Key verifyKey = ValueKey<String>('LockSkeleton.verify');

  /// The list-shaped silhouette.
  static const Key listKey = ValueKey<String>('LockSkeleton.list');

  /// The title bar silhouette.
  static const Key titleKey = ValueKey<String>('LockSkeleton.title');

  @override
  Widget build(BuildContext context) {
    final c = Ds.of(context).colors;
    final g = FrameGeometry.of(AdaptiveScope.of(context));
    final pad = MediaQuery.paddingOf(context);
    const list = KeyedSubtree(
      key: listKey,
      child: KeyedSubtree(
        key: titleKey,
        child: faces.LockSkeleton.requests(top: 8),
      ),
    );
    switch (g.frame) {
      case UiFrame.phone:
        return ColoredBox(
          color: c.ground,
          child: Padding(padding: EdgeInsets.only(top: pad.top), child: list),
        );
      case UiFrame.cover:
        return ColoredBox(
          color: c.ground,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: g.content.width, child: list),
          ),
        );
      case UiFrame.spread:
      case UiFrame.stand:
      case UiFrame.desk:
        return ColoredBox(
          color: c.ground,
          child: Stack(children: [
            Positioned.fromRect(rect: g.left!, child: list),
            Positioned.fromRect(
              rect: g.right!,
              child: KeyedSubtree(
                key: verifyKey,
                child: ColoredBox(
                    color: c.page, child: const faces.LockSkeleton.split()),
              ),
            ),
          ]),
        );
    }
  }
}

/// The lock UI + biometric logic (ported intact from the old LockScreen:
/// delayed auto-prompt, NotInteractive retry, unavailable fallback).
/// Failure plays the Apple-style horizontal shake: 3 oscillations, 8px,
/// decaying.
///
/// When the keychain holds a session but no encrypted user key (or unlock
/// fails with 'Setup not completed'), unlocking can never succeed, so the
/// overlay offers "Log out" (F7) — and "Retry", which checks again. The key
/// is only checked while the app is resumed (the first frame back from the
/// background runs before iOS makes the keychain available again), is
/// checked again on every resume, and a keychain that cannot be read never
/// counts as a missing key. A relock during the reveal animation re-arms
/// the automatic biometric prompt (R8).
class _LockOverlay extends ConsumerStatefulWidget {
  const _LockOverlay({required this.active});

  /// False while the reveal animation plays — suppresses interaction.
  final bool active;

  @override
  ConsumerState<_LockOverlay> createState() => _LockOverlayState();
}

class _LockOverlayState extends ConsumerState<_LockOverlay>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  bool _authenticating = false;
  bool _biometricUnavailable = false;
  bool _pendingUnlock = false;
  bool _keyMissing = false;
  bool _checkingKey = false;

  /// The last unlock failure, shown under the title (no SnackBar, RD-17).
  String? _error;

  late final AnimationController _shake = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 500));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (demoActive) return; // screenshots / demo capture the lock UI itself
    _scheduleAutoUnlock();
  }

  @override
  void didUpdateWidget(_LockOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    // R8: relocked while the reveal animation was still playing — this
    // overlay was never rebuilt, so arm the automatic prompt again.
    if (widget.active && !oldWidget.active && !demoActive) {
      _scheduleAutoUnlock();
    }
  }

  /// Check the key and prompt biometrics after this frame — only when iOS
  /// confirms the app is fully active (earlier triggers "User interaction
  /// required", and the keychain may not be available yet); otherwise on
  /// the next resume.
  void _scheduleAutoUnlock() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active) return;
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        _checkKeyThenUnlock();
      } else {
        _pendingUnlock = true;
      }
    });
  }

  /// No biometric prompt for an account whose key is gone. [_keyMissing]
  /// follows every check both ways, so a stale "missing" never sticks.
  /// The app is locked right now. The provider, not only [widget.active]:
  /// a resume inside the lock timeout unlocks without biometrics, and the
  /// overlay must not prompt in the frame before it is rebuilt.
  bool get _locked => widget.active && ref.read(isLockedProvider);

  Future<void> _checkKeyThenUnlock() async {
    if (_checkingKey || _authenticating || !_locked) return;
    _checkingKey = true;
    final bool present;
    try {
      present = await ref.read(sessionProvider.notifier).hasStoredUserKey();
    } finally {
      _checkingKey = false;
    }
    if (!mounted || !_locked) return;
    if (present == _keyMissing) setState(() => _keyMissing = !present);
    if (present) await _tryUnlock();
  }

  static bool _isSetupIncomplete(Object e) =>
      e is StateError && e.message == 'Setup not completed';

  Future<void> _logout() => confirmLogout(context, ref);

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _shake.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // A "missing" key is checked again too: it may have been a keychain
    // that was not available at the time.
    if (_pendingUnlock || _keyMissing) {
      _pendingUnlock = false;
      // Small safety margin for iOS to fully settle its UI stack.
      Future.delayed(const Duration(milliseconds: 200), () {
        if (mounted && _locked) _checkKeyThenUnlock();
      });
    }
  }

  bool _isNotInteractiveError(Object e) =>
      e is PlatformException &&
      e.code == 'NotAvailable' &&
      (e.details?.toString().contains('LocalAuthentication') ?? false);

  Future<void> _tryUnlock() async {
    if (_authenticating || !_locked || _keyMissing) return;
    _authenticating = true;
    if (_error != null) setState(() => _error = null);
    final reason = AppLocalizations.of(context)!.biometricReason;
    try {
      final biometric = ref.read(biometricServiceProvider);
      final available = await biometric.isAvailable();
      if (!available) {
        final existingKey = ref.read(userKeyProvider);
        if (existingKey != null) {
          ref.read(isLockedProvider.notifier).state = false;
          return;
        }
        if (mounted) setState(() => _biometricUnavailable = true);
        return;
      }
      if (mounted) setState(() => _biometricUnavailable = false);

      // Retry once if iOS reports "not interactive" (UI not yet ready).
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          await ref
              .read(sessionProvider.notifier)
              .unlockWithBiometrics(reason: reason);
          break;
        } catch (e) {
          if (attempt == 0 && _isNotInteractiveError(e)) {
            await Future.delayed(const Duration(milliseconds: 500));
            if (!mounted) return;
            continue;
          }
          rethrow;
        }
      }
      // Guard: if lock() zeroed the key mid-auth, do not unlock.
      if (mounted && ref.read(userKeyProvider) != null) {
        ref.read(isLockedProvider.notifier).state = false;
      }
    } catch (e) {
      if (_isSetupIncomplete(e)) {
        // The keychain definitely holds no key (an unreadable keychain
        // throws SecureStorageReadException instead): offer "Log out".
        if (mounted) setState(() => _keyMissing = true);
        return;
      }
      final msg = e.toString();
      final userCancelled =
          msg.contains('UserCancelled') || msg.contains('PasscodeNotSet');
      if (mounted && !userCancelled) {
        // Apple-style refusal; under Reduce Motion no shake (the snack bar
        // below still says what happened).
        if (!MediaQuery.disableAnimationsOf(context)) _shake.forward(from: 0);
        final l = AppLocalizations.of(context)!;
        setState(() => _error = l.unlockFailedMessage(formatError(e, l)));
      }
    } finally {
      _authenticating = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final g = FrameGeometry.of(AdaptiveScope.of(context));
    final pad = MediaQuery.paddingOf(context);
    final kind = ref.watch(biometricKindProvider);
    final method = kind.label(l);
    // The last known count (polling stops while locked, RD-60a).
    final waiting =
        (ref.watch(authRequestsProvider).valueOrNull ?? const []).length;

    final String title;
    final Widget tile;
    if (_keyMissing) {
      title = l.lockKeyMissing;
      tile =
          const SignalTile(SignalKind.danger, size: 56, glyph: AppGlyph.lock);
    } else if (_biometricUnavailable) {
      title = l.biometricUnavailable;
      tile = const SignalTile(SignalKind.caution, size: 56);
    } else {
      title = l.lockTitle;
      tile = const AppMark(size: 56);
    }

    final head = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        tile,
        const SizedBox(height: 16),
        Semantics(header: true, child: Text(title, style: ds.text.title2)),
        if (waiting > 0 && !_keyMissing) ...[
          const SizedBox(height: 4),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Glyph(AppGlyph.tray, size: 15, color: c.label2),
            const SizedBox(width: 6),
            Text(l.lockWaiting(waiting),
                style: ds.text.subhead.copyWith(color: c.label2)),
          ]),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(_error!,
                style: ds.text.footnote.copyWith(color: c.danger)),
          ),
        ],
      ],
    );

    final duo = kind == BiometricKind.touchId && g.frame != UiFrame.phone;
    final actions = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_keyMissing) ...[
          DsButton.primary(
            label: l.retry,
            expand: true,
            semanticsIdentifier: 'btn_lock_retry',
            onPressed: widget.active ? _checkKeyThenUnlock : null,
          ),
          const SizedBox(height: 12),
          DsButton.neutral(
            label: l.setLogout,
            destructive: true,
            expand: true,
            semanticsIdentifier: 'btn_lock_logout',
            onPressed: widget.active ? _logout : null,
          ),
        ] else ...[
          if (duo && !_biometricUnavailable) ...[
            Text(l.lockSideButton,
                textAlign: TextAlign.center,
                style: ds.text.footnote.copyWith(color: c.label2)),
            const SizedBox(height: 8),
          ],
          DsButton.primary(
            label: _biometricUnavailable
                ? l.biometricRetry
                : l.lockUnlockWith(method),
            glyph: _biometricUnavailable ? null : kind.glyph,
            expand: true,
            semanticsIdentifier: 'btn_unlock',
            onPressed: _tryUnlock,
          ),
        ],
      ],
    );

    Widget shake(Widget child) => AnimatedBuilder(
          animation: _shake,
          builder: (context, child) {
            final s = _shake.value;
            // 3 decaying oscillations, 8 px; none under Reduce Motion.
            final dx = MediaQuery.disableAnimationsOf(context)
                ? 0.0
                : 8 * math.sin(s * 3 * 2 * math.pi) * (1 - s);
            return Transform.translate(offset: Offset(dx, 0), child: child);
          },
          child: child,
        );

    switch (g.frame) {
      case UiFrame.phone:
      case UiFrame.cover:
        final area = g.frame == UiFrame.cover
            ? Rect.fromLTRB(
                g.content.left, 0, g.content.right, g.size.height - pad.bottom)
            : Rect.fromLTRB(
                0, pad.top, g.size.width, g.size.height - pad.bottom);
        final top = g.frame == UiFrame.cover ? 96.0 : 96.0;
        return Stack(children: [
          Positioned.fromRect(
            rect: area,
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, top, 16, 8),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    shake(head),
                    const Spacer(),
                    actions,
                  ]),
            ),
          ),
          if (duo && !_keyMissing && g.strip != null) ...[
            const Positioned(right: 0, top: 300, child: TouchIdCue()),
            Positioned(
              left: g.strip!.left,
              width: g.strip!.width - 6,
              top: 304,
              child: Center(child: TouchIdCueLabel(label: method)),
            ),
          ],
        ]);
      case UiFrame.spread:
      case UiFrame.stand:
      case UiFrame.desk:
        final left = g.left!;
        final right = g.right!;
        final stacked = g.frame != UiFrame.spread;
        return Stack(children: [
          Positioned(
            left: left.left + (stacked ? 24 : 20),
            right: g.size.width - left.right + 20,
            top: (stacked ? pad.top : 0) + 96,
            child: shake(head),
          ),
          Positioned(
            left: right.left + (stacked ? 68.5 : 36),
            right: g.size.width - right.right + (stacked ? 68.5 : 16),
            bottom: pad.bottom + (stacked ? 20 : 8),
            child: actions,
          ),
          if (duo && !_keyMissing && g.strip != null) ...[
            const Positioned(right: 0, top: 140, child: TouchIdCue()),
            Positioned(
              left: g.strip!.left,
              width: g.strip!.width,
              top: 144,
              child: Center(child: TouchIdCueLabel(label: method)),
            ),
          ],
        ]);
    }
  }
}
