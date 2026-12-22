import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../demo_runtime.dart' show isDemoMode, storeScreenshotBuild;
import '../../l10n/app_localizations.dart';
import '../../layout/adaptive.dart';
import '../../services/duo_geometry.dart';
import '../../services/privacy_service.dart';
import '../../ui/frame.dart';
import '../../ui/pin/pin_area.dart';
import '../../ui/pin/pin_kit.dart' show PinVeil;
import '../../utils/external_picker.dart';
import 'pin_prefs.dart';
import 'pin_session.dart';

export '../../ui/pin/pin_kit.dart' show PinVeil;

/// Whether the PIN tools say "Test build: screenshots of this screen are
/// allowed." The Android build made with `-Pallow-screenshots=true` (no
/// FLAG_SECURE) says so, so nobody mistakes it for a protected one; the
/// store-screenshot demo build (`DEMO_MODE` set, `DEMO_BANNER=off`) needs
/// the flag to be captured at all and shows demo data only, so it does not.
bool showsScreenshotsAllowedBanner({
  required bool allowed,
  required bool demo,
  required bool storeScreenshots,
}) =>
    allowed && !(demo && storeScreenshots);

/// Whether any part of the PIN tab is on screen, set by the screen that
/// hosts the tab (the shell, from its navigation). When it turns `false`
/// the mounted [PinHost] unfocuses and wipes everything, so a focused field
/// cannot keep secrets around once the user has left the tab.
final ValueNotifier<bool> pinTabVisible = ValueNotifier<bool>(false);

/// What the PIN area's host knows: handed to the area it builds.
@immutable
class PinHostData {
  const PinHostData({
    required this.session,
    required this.prefs,
    required this.showLegacy,
    required this.veil,
    required this.screenshotsAllowedBuild,
  });

  final PinSession session;
  final PinPrefs prefs;

  /// "Show legacy tools" (Settings → PIN tools).
  final bool showLegacy;
  final PinVeil veil;

  /// A test build made with `-Pallow-screenshots=true` (no FLAG_SECURE).
  final bool screenshotsAllowedBuild;
}

/// The PIN tab's safety rules, independent of the app lock timeout (which
/// may be "never") and of demo mode. Every PinArea sits under one:
/// * `hidden`/`paused` wipes everything (unless a system file picker is
///   open, see [externalPickerActive]); `inactive` only covers the content;
/// * 120 s without interaction wipes everything ([PinSession.touch]);
/// * leaving the tab ([pinTabVisible] turns `false`) unfocuses and wipes
///   everything;
/// * iOS screen capture covers the content; a screenshot shows a danger
///   banner with "Wipe now";
/// * closing the iPhone Duo wipes everything when "Wipe PIN tools when
///   closed" is on ([wipeOnFold], plan DUO-56; `UIHinge.status` closed only,
///   see [PhoneClosedDetector]);
/// * a user-initiated wipe (Wipe, Wipe now, leaving the tab) also clears
///   the clipboard: our own copy if it is still there, and a pasted secret
///   the user was reminded about;
/// * after a wipe by leaving, backgrounding, idling or folding, the next
///   visit says so (an info banner, [pinMessagesProvider]).
///
/// FLAG_SECURE (Android) is switched by the shell from the tab
/// ([pinTabVisible]); the host holds it as well until it is disposed, so it
/// stays on while the page is still alive after the tab changed.
class PinHost extends ConsumerStatefulWidget {
  const PinHost({super.key, this.wipeOnFold, required this.builder});

  /// Reads the "Wipe PIN tools when closed" setting when the phone is
  /// closed; null = off. Passed in by the host screen: PIN code never
  /// imports the app's settings (test/screens/pin/no_network_imports_test).
  final bool Function()? wipeOnFold;

  final Widget Function(BuildContext context, PinHostData host) builder;

  @override
  ConsumerState<PinHost> createState() => _PinHostState();
}

class _PinHostState extends ConsumerState<PinHost> with WidgetsBindingObserver {
  late final ProviderSubscription<PinSession> _sessionSub;
  late final PinSession _session;
  late final PrivacyService _privacy;
  StreamSubscription<PrivacyEvent>? _events;
  VoidCallback? _stopPhoneClosed;

  bool _inactive = false;
  bool _captured = false;
  bool _screenshotsAllowedBuild = false;
  bool _tabVisible = pinTabVisible.value;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sessionSub = ref.listenManual(pinSessionProvider, (_, __) {});
    _session = _sessionSub.read();
    _session.wipes.addListener(_onWipe);
    _session.onUserCleanup = _userCleanup;
    _privacy = ref.read(privacyServiceProvider);
    _events = _privacy.events.listen(_onPrivacyEvent);
    _stopPhoneClosed = listenForPhoneClosed(
        ref.read(duoGeometryServiceProvider).state, _onPhoneClosed);
    pinTabVisible.addListener(_onTabVisibility);
    // Nested with the shell's own hold: FLAG_SECURE stays on until this
    // host is gone, even if the tab changed first.
    unawaited(_privacy.setSecureScreen(true));
    _session.touch();
    unawaited(_checkScreenshotsAllowedBuild());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    pinTabVisible.removeListener(_onTabVisibility);
    unawaited(_events?.cancel());
    _stopPhoneClosed?.call();
    _session.wipes.removeListener(_onWipe);
    if (_session.onUserCleanup == _userCleanup) _session.onUserCleanup = null;
    _sessionSub.close();
    unawaited(_privacy.setSecureScreen(false));
    super.dispose();
  }

  PinMessages get _messages => ref.read(pinMessagesProvider.notifier);

  /// The tab was left: nothing of the PIN tools may stay alive or focused.
  void _onTabVisibility() {
    final visible = pinTabVisible.value;
    final left = _tabVisible && !visible;
    _tabVisible = visible;
    if (!left || !mounted) return;
    _session.wipe(reason: PinWipeReason.left);
  }

  /// Clipboard cleanup of a user-initiated wipe or Clear: our own copy if it
  /// is still on the clipboard, and a secret the user pasted.
  Future<void> _userCleanup() async {
    final pasted = _session.clipboardHoldsPaste.value;
    await _privacy.clearClipboardIfOurs();
    if (pasted) {
      await _privacy.clearClipboard();
      if (mounted) _session.clipboardHoldsPaste.value = false;
    }
  }

  /// Unfocuses the field that has focus inside this host (its keyboard and
  /// its keep-alive go with it).
  void _unfocusInside() {
    final focus = FocusManager.instance.primaryFocus;
    final focusContext = focus?.context;
    if (focus == null || focusContext == null || !mounted) return;
    var inside = false;
    focusContext.visitAncestorElements((e) {
      if (e == context) {
        inside = true;
        return false;
      }
      return true;
    });
    if (inside) focus.unfocus();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        if (_inactive) setState(() => _inactive = false);
      case AppLifecycleState.inactive:
        if (!_inactive) setState(() => _inactive = true);
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        if (!_inactive) setState(() => _inactive = true);
        // A system file picker backgrounds the app on Android; its caller
        // must get its answer, so nothing is wiped while one is open.
        if (!externalPickerActive) {
          _session.wipe(reason: PinWipeReason.background);
        }
    }
  }

  /// DUO-56: the phone was closed; with the setting on, nothing of the PIN
  /// tools stays on either display.
  void _onPhoneClosed() {
    if (!mounted || !(widget.wipeOnFold?.call() ?? false)) return;
    _session.wipe(reason: PinWipeReason.folded);
  }

  /// Test builds made with `-Pallow-screenshots=true` never set FLAG_SECURE;
  /// say so, so nobody mistakes such a build for a protected one — except
  /// in the store-screenshot demo build, see [showsScreenshotsAllowedBanner].
  Future<void> _checkScreenshotsAllowedBuild() async {
    final allowed = await _privacy.isScreenshotsAllowedBuild();
    if (mounted &&
        showsScreenshotsAllowedBanner(
            allowed: allowed,
            demo: isDemoMode,
            storeScreenshots: storeScreenshotBuild)) {
      setState(() => _screenshotsAllowedBuild = true);
    }
  }

  void _onPrivacyEvent(PrivacyEvent event) {
    if (!mounted) return;
    switch (event) {
      case CaptureChanged(:final captured):
        if (captured) FocusManager.instance.primaryFocus?.unfocus();
        if (captured != _captured) setState(() => _captured = captured);
      case ScreenshotTaken():
        final l = AppLocalizations.of(context)!;
        _messages.show(PinMessage(
          l.pinScreenshotTaken,
          kind: PinMessageKind.danger,
          sticky: true,
          actionLabel: l.pinWipeNow,
          actionId: 'pin_screenshot_wipe',
          identifier: 'pin_screenshot_warning',
          onAction: () => _session.wipe(reason: PinWipeReason.screenshot),
        ));
    }
  }

  void _onWipe() {
    final event = _session.wipes.value;
    if (event == null || !mounted) return;
    // Wiped fields must not keep focus (nor the keyboard, nor an undo client).
    _unfocusInside();
    final pasted = _session.clipboardHoldsPaste.value;
    switch (event.reason) {
      case PinWipeReason.user:
      case PinWipeReason.screenshot:
      case PinWipeReason.left:
        // The user asked for it: take our copy back, and the pasted secret.
        unawaited(_userCleanup());
      case PinWipeReason.inactivity:
      case PinWipeReason.folded:
        // Our own copy only; a pasted secret keeps its reminder.
        unawaited(_privacy.clearClipboardIfOurs());
      case PinWipeReason.background:
        // The user may be pasting the result into another app right now;
        // the reminder about a pasted secret is back on return.
        break;
    }
    final l = AppLocalizations.of(context)!;
    final String? message = switch (event.reason) {
      PinWipeReason.user =>
        event.scope == PinWipeScope.seed ? l.pinWipedSeed : l.pinWipedAll,
      PinWipeReason.screenshot => l.pinWipedAll,
      PinWipeReason.background =>
        event.hadContent ? l.pinWipedBackground : null,
      PinWipeReason.inactivity =>
        event.hadContent ? l.pinWipedInactivity : null,
      PinWipeReason.folded => event.hadContent ? l.pinWipedFolded : null,
      PinWipeReason.left => event.hadContent ? l.pinWipedLeft : null,
    };
    if (message == null) {
      // A screenshot warning goes with the wipe it asked for.
      return;
    }
    final withClipboard = pasted &&
            (event.reason == PinWipeReason.user ||
                event.reason == PinWipeReason.screenshot)
        ? l.pinWipedClipboardToo(message)
        : message;
    _messages.show(PinMessage(
      withClipboard,
      identifier: 'pin_wiped_message',
      // Wiped while away: still there on the next visit, until a touch.
      sticky: false,
    ));
  }

  PinVeil get _veil => _captured
      ? PinVeil.captured
      : (_inactive ? PinVeil.inactive : PinVeil.none);

  @override
  Widget build(BuildContext context) {
    final prefsAsync = ref.watch(pinPrefsProvider);
    final override = ref.watch(pinShowLegacyProvider);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        _session.touch();
        _messages.touched();
      },
      // A focused field asks its page to stay alive offscreen; the PIN tab
      // never is (leaving it wipes, and the tools must really go away).
      child: NotificationListener<KeepAliveNotification>(
        onNotification: (_) => true,
        child: prefsAsync.when(
          loading: () => const SizedBox.expand(),
          error: (_, __) => _Unavailable(veil: _veil),
          data: (prefs) => widget.builder(
            context,
            PinHostData(
              session: _session,
              prefs: prefs,
              showLegacy: override ?? prefs.showLegacyTools,
              veil: _veil,
              screenshotsAllowedBuild: _screenshotsAllowedBuild,
            ),
          ),
        ),
      ),
    );
  }
}

/// The preferences could not be read: say so (no values are at stake).
class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.veil});

  final PinVeil veil;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: Text(l.pinUnavailable),
      ),
    );
  }
}

/// The PIN tab on its own, for hosts without the shell (the pre-shell home
/// screen and widget tests): the tool list or a tool, navigated in place.
/// It opens on [pinToolProvider] (PIN Shift). [twoPane] lays it out in the
/// window's own frame (spread / Stand); otherwise it is the phone frame.
class PinSection extends ConsumerStatefulWidget {
  const PinSection({super.key, this.twoPane = false, this.wipeOnFold});

  final bool twoPane;
  final bool Function()? wipeOnFold;

  @override
  ConsumerState<PinSection> createState() => _PinSectionState();
}

class _PinSectionState extends ConsumerState<PinSection> {
  String? _tool;

  @override
  void initState() {
    super.initState();
    _tool = ref.read(pinToolProvider).name;
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final layout = widget.twoPane
        ? AdaptiveScope.of(context)
        : AdaptiveLayout(
            size: size,
            padding: padding,
            tier: LayoutTier.compact,
            panes: [Offset.zero & size],
            seam: null,
            foldMeasured: false,
            railEdge: RailEdge.none,
          );
    final g = FrameGeometry.of(layout);
    return PinArea(
      frame: g.frame,
      geometry: g,
      tool: _tool,
      wipeOnFold: widget.wipeOnFold,
      onOpenTool: (t) => setState(() => _tool = t),
      onBack: () => setState(() => _tool = null),
    );
  }
}
