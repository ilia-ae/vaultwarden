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
import '../providers/service_providers.dart';
import '../providers/session_provider.dart';
import '../theme/ds.dart';
import '../services/duo_geometry.dart' show duoGeometryServiceProvider;
import '../ui/frame.dart';
import '../providers/auth_requests_provider.dart' show requestClockProvider;
import '../ui/home/home_state.dart'
    show HomeOpenEvent, lastPendingExpiriesProvider;
import '../ui/kit/tick.dart';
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
          // Every shell the lock puts up is an open event (§8.1).
          HomeOpenEvent(child: widget.child),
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
        // The list's column: clear of the Island's side insets in
        // landscape, as the shell's (RD-30a).
        return ColoredBox(
          color: c.ground,
          child: Padding(
              padding: EdgeInsets.only(
                  top: pad.top,
                  left: g.content.left,
                  right: g.size.width - g.content.right),
              child: list),
        );
      case UiFrame.cover:
        return ColoredBox(
          color: c.ground,
          child: Padding(
            padding: EdgeInsets.only(
                left: g.content.left, right: g.size.width - g.content.right),
            child: list,
          ),
        );
      case UiFrame.spread:
        // Left page = the list on ground (content x 20 … fold − 20), right
        // page = Verify on page; nothing but backgrounds in the fold band.
        final fold = g.fold!;
        final left = g.left!;
        final right = g.right!;
        final listRect = Rect.fromLTRB(left.left, 0, fold.left, g.size.height);
        const title = faces.LockSkeleton.titleBar;
        return ColoredBox(
          color: c.ground,
          child: Stack(children: [
            Positioned.fromRect(
              rect: Rect.fromLTRB(right.left, 0, right.right, g.size.height),
              child: ColoredBox(color: c.page),
            ),
            Positioned.fromRect(
              rect: Rect.fromLTRB(left.left, 0, left.right, g.size.height),
              child: KeyedSubtree(
                key: listKey,
                child: Padding(
                  padding: EdgeInsets.only(right: left.right - fold.left),
                  child: const faces.LockSkeleton.listPage(title: false),
                ),
              ),
            ),
            // The page title's bar, where RequestsList puts "Requests".
            Positioned.fromRect(
              rect: listRect,
              child: Stack(children: [
                PositionedDirectional(
                  start: title.left,
                  top: title.top,
                  width: title.width,
                  height: title.height,
                  child: KeyedSubtree(
                    key: titleKey,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                          color: c.control,
                          borderRadius:
                              const BorderRadius.all(DsRadius.skeleton)),
                    ),
                  ),
                ),
              ]),
            ),
            Positioned.fromRect(
              rect: right,
              child: const KeyedSubtree(
                key: verifyKey,
                child: faces.LockSkeleton.verifyPage(),
              ),
            ),
          ]),
        );
      case UiFrame.stand:
      case UiFrame.desk:
        // §4.4: the page (Verify, read zone) on top, the list below.
        final fold = g.fold!;
        return ColoredBox(
          color: c.ground,
          child: Stack(children: [
            Positioned.fromRect(
              rect: Rect.fromLTRB(0, 0, g.size.width, fold.top),
              child: KeyedSubtree(
                key: verifyKey,
                child: faces.LockSkeleton.verifyPage(top: pad.top + 52),
              ),
            ),
            Positioned.fromRect(
              rect: Rect.fromLTRB(
                  g.right!.left, fold.bottom, g.right!.right, g.size.height),
              child: const KeyedSubtree(
                key: listKey,
                child: KeyedSubtree(
                  key: titleKey,
                  child: faces.LockSkeleton.listPage(),
                ),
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

  /// The system's biometric prompt is up: the Touch ID cue shows (§5.24).
  bool _prompting = false;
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

  // R8: the sheet opens where the button is: the right page on the
  // spread, the bottom half on Stand / Desk.
  Future<void> _logout() => confirmLogout(context, ref,
      anchorPoint: FrameGeometry.fromContext(context).right?.center);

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
          if (mounted) setState(() => _prompting = true);
          await ref
              .read(sessionProvider.notifier)
              .unlockWithBiometrics(reason: reason);
          break;
        } catch (e) {
          if (attempt == 0 && _isNotInteractiveError(e)) {
            if (mounted) setState(() => _prompting = false);
            await Future.delayed(const Duration(milliseconds: 500));
            if (!mounted) return;
            continue;
          }
          rethrow;
        } finally {
          if (mounted && _prompting) setState(() => _prompting = false);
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
    final kind = ref.watch(biometricKindProvider);
    // The last requests the unlocked app saw, counted while their window
    // lasts (RD-60a); reading it never wakes the list: nothing is fetched,
    // polled or connected while locked.
    final expiries = ref.watch(lastPendingExpiriesProvider);
    final clock = ref.watch(requestClockProvider);
    // §5.24 "Duo only": a hinge reported and Touch ID.
    final hinge =
        ref.watch(duoGeometryServiceProvider).state.value?.hasHinge ?? false;
    return SecondTick(
      active: expiries.isNotEmpty,
      builder: (context) {
        final now = clock();
        return _build(context, kind, hinge,
            expiries.where((e) => e.isAfter(now)).length);
      },
    );
  }

  Widget _build(
      BuildContext context, BiometricKind kind, bool hinge, int waiting) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final g = FrameGeometry.of(AdaptiveScope.of(context));
    final pad = MediaQuery.paddingOf(context);
    final method = kind.label(l);
    final duo = hinge && kind == BiometricKind.touchId && g.frame != UiFrame.phone;

    final String title;
    final Widget tile;
    if (_keyMissing) {
      title = l.lockKeyMissing;
      tile =
          const SignalTile(SignalKind.danger, size: 56, glyph: AppGlyph.lock);
    } else if (_biometricUnavailable) {
      title = l.lockMethodUnavailable(kind.labelStart(l));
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
            Flexible(
              child: Text(l.lockWaitingCount(waiting),
                  style: ds.text.subhead.copyWith(color: c.label2)),
            ),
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

    // B32 centres the side-button line over the button on the cover; B47
    // and the Stand lead it at the page's content edge.
    final hintAlign =
        g.frame == UiFrame.cover ? TextAlign.center : TextAlign.start;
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
                textAlign: hintAlign,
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

    // §5.24: only while the prompt is pending, Duo only.
    final cue = duo && _prompting && !_keyMissing
        ? touchIdCuePlaced(g, label: method)
        : const <Widget>[];

    // iPad and other wide windows without a fold (no hinge, no measured
    // fold): B08's column — mark, title, count, then the button 32 below —
    // centred in the window, at most 340 wide. B47's two pages only make
    // sense across a physical fold; on a 13" iPad they left the text in a
    // corner and the button alone at the far bottom.
    if (g.frame == UiFrame.spread && !g.layout.foldMeasured && !hinge) {
      return Padding(
          // The whole window: the strip holds nothing while locked.
          padding: pad,
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(DsSize.s24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                    maxWidth: DsButton.primaryMaxWidth),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    shake(head),
                    const SizedBox(height: DsSize.s32),
                    actions,
                  ],
                ),
              ),
            ),
          ),
        );
    }

    switch (g.frame) {
      case UiFrame.phone:
      case UiFrame.cover:
        final area = g.frame == UiFrame.cover
            ? Rect.fromLTRB(
                g.content.left, 0, g.content.right, g.size.height - pad.bottom)
            : Rect.fromLTRB(g.content.left, pad.top, g.content.right,
                g.size.height - pad.bottom);
        return Stack(children: [
          Positioned.fromRect(
            rect: area,
            // At large text the column scrolls instead of overflowing.
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 96, 16, 8),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                      minHeight: math.max(0, box.maxHeight - 96 - 8)),
                  child: IntrinsicHeight(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          shake(head),
                          const Spacer(),
                          const SizedBox(height: 16),
                          actions,
                        ]),
                  ),
                ),
              ),
            ),
          ),
          ...cue,
        ]);
      case UiFrame.spread:
      case UiFrame.stand:
      case UiFrame.desk:
        final left = g.left!;
        final right = g.right!;
        final fold = g.fold!;
        final stacked = g.frame != UiFrame.spread;
        // Read zone above / left of the fold, decide zone below / right.
        final headArea = stacked
            ? Rect.fromLTRB(left.left + 24, pad.top + 96, left.right - 24,
                fold.top)
            : Rect.fromLTRB(left.left + 20, 96, fold.left - 20,
                g.size.height - pad.bottom);
        final actionsArea = stacked
            ? Rect.fromLTRB(right.left + 68.5, fold.bottom, right.right - 68.5,
                g.size.height - pad.bottom - 20)
            // §3.5: 16 from the fold band (x 511 at the 40 pt band).
            : Rect.fromLTRB(fold.right + DsSize.s16, 0, right.right - 16,
                g.size.height - pad.bottom - 8);
        return Stack(children: [
          Positioned.fromRect(
            rect: headArea,
            child: SingleChildScrollView(
              child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: shake(head)),
            ),
          ),
          Positioned.fromRect(
            rect: actionsArea,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: SingleChildScrollView(reverse: true, child: actions),
            ),
          ),
          ...cue,
        ]);
    }
  }
}
