import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../layout/adaptive.dart';
import '../../services/duo_geometry.dart';
import '../../services/privacy_service.dart';
import '../../theme/app_tokens.dart';
import '../../utils/external_picker.dart';
import '../../widgets/keyboard_dismiss.dart';
import '../../widgets/segmented_tabs.dart';
import 'legacy_mask_view.dart';
import 'pin24_view.dart';
import 'pin_columns.dart';
import 'pin_prefs.dart';
import 'pin_session.dart';
import 'pin_shift_view.dart';
import 'pin_viewport.dart';
import 'pin_widgets.dart';
import 'yubikey_view.dart';

/// Why the PIN content is covered right now.
enum PinVeil {
  none,

  /// The app is not active (app switcher, Control Center, a system alert):
  /// covered, but nothing is wiped, so a paste alert does not lose input.
  inactive,

  /// iOS reports screen recording, AirPlay or mirroring: covered and the
  /// keyboard is dismissed until capture stops.
  captured,
}

/// Whether any part of the PIN tab is on screen, set by the screen that
/// hosts the tab (`RequestsScreen`, from its tab controller). When it turns
/// `false` the mounted [PinSection] unfocuses and wipes everything, so a
/// focused field (which keeps its page alive offscreen) cannot keep secrets
/// around once the user has left the tab.
final ValueNotifier<bool> pinTabVisible = ValueNotifier<bool>(false);

/// The PIN tab: tool picker plus the selected tool.
///
/// Owns the section's safety rules, independent of the app lock timeout
/// (which may be "never") and of demo mode:
/// * `hidden`/`paused` wipes everything (unless a system file picker is
///   open, see [externalPickerActive]); `inactive` only covers the content;
/// * 120 s without interaction wipes everything ([PinSession.touch]);
/// * leaving the tab ([pinTabVisible] turns `false`) unfocuses and wipes
///   everything; the section is never kept alive offscreen;
/// * iOS screen capture covers the content; a screenshot shows a warning with
///   a Wipe action;
/// * closing the iPhone Duo wipes everything when "Wipe PIN when the phone
///   is closed" is on ([wipeOnFold], plan DUO-56; `UIHinge.status` closed
///   only, see [PhoneClosedDetector]);
/// * a user-initiated wipe (🧹, 🚨, the screenshot Wipe, leaving the tab)
///   also clears the clipboard: our own copy if it is still there, and a
///   pasted secret the user was reminded about.
///
/// FLAG_SECURE (Android) is switched by `RequestsScreen` from the tab index;
/// the section holds it as well until it is disposed, so it stays on while
/// the page is still alive after the tab changed.
///
/// In the single column a [PinViewportHost] decides the dense layout of a
/// short viewport ([kPinDenseMaxHeight], e.g. the iPhone Duo's outer
/// display: every step of PIN Shift on one screen), folds helper lines away
/// while typing, and lets a tool pin a compact copy of its result above the
/// keyboard ([PinStickyResult]).
///
/// [twoPane] (set by `RequestsScreen` in the two-pane tiers) puts each
/// tool's result in its own pane beside or under its inputs ([PinColumns]).
/// The tools keep their state when the window changes tier: their values
/// live in the tools' own state, which moves with them (a [GlobalKey] per
/// tool).
class PinSection extends ConsumerStatefulWidget {
  const PinSection({super.key, this.twoPane = false, this.wipeOnFold});

  /// Inputs and result in two panes (the window's [AdaptiveScope] layout).
  final bool twoPane;

  /// Reads the "Wipe PIN when the phone is closed" setting (DUO-56) when
  /// the phone is closed; null = off. Passed in by the host: PIN code never
  /// imports the app's settings (test/screens/pin/no_network_imports_test).
  final bool Function()? wipeOnFold;

  @override
  ConsumerState<PinSection> createState() => _PinSectionState();
}

class _PinSectionState extends ConsumerState<PinSection>
    with WidgetsBindingObserver {
  late final ProviderSubscription<PinSession> _sessionSub;
  late final PinSession _session;
  late final PrivacyService _privacy;
  StreamSubscription<PrivacyEvent>? _events;
  VoidCallback? _stopPhoneClosed;

  bool _inactive = false;
  bool _captured = false;
  bool? _showLegacy;
  bool _screenshotsAllowedBuild = false;
  bool _tabVisible = pinTabVisible.value;
  ScaffoldMessengerState? _messenger;

  /// One key per tool, so a tool's state (its typed values) moves with it
  /// between the one-column and the two-pane layout.
  final Map<PinTool, GlobalKey> _toolKeys = {
    for (final t in PinTool.values) t: GlobalKey(debugLabel: 'pin_tool_$t'),
  };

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
    // Nested with RequestsScreen's own hold: FLAG_SECURE stays on until this
    // section is gone, even if the tab index changed first.
    unawaited(_privacy.setSecureScreen(true));
    _session.touch();
    unawaited(_checkScreenshotsAllowedBuild());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.maybeOf(context);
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

  /// The tab was left: nothing of the section may stay alive or focused.
  void _onTabVisibility() {
    final visible = pinTabVisible.value;
    final left = _tabVisible && !visible;
    _tabVisible = visible;
    if (!left || !mounted) return;
    final hadUnsaved = _session.hasUnsavedValues;
    _session.wipe(reason: PinWipeReason.left);
    if (hadUnsaved) {
      final l = AppLocalizations.of(context)!;
      _messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l.pinYkRandomErasedLeft)));
    }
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

  /// Unfocuses the field that has focus inside this section (its keyboard
  /// and its keep-alive go with it).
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
  /// say so, so nobody mistakes such a build for a protected one.
  Future<void> _checkScreenshotsAllowedBuild() async {
    final allowed = await _privacy.isScreenshotsAllowedBuild();
    if (mounted && allowed) setState(() => _screenshotsAllowedBuild = true);
  }

  void _onPrivacyEvent(PrivacyEvent event) {
    if (!mounted) return;
    switch (event) {
      case CaptureChanged(:final captured):
        if (captured) FocusManager.instance.primaryFocus?.unfocus();
        if (captured != _captured) setState(() => _captured = captured);
      case ScreenshotTaken():
        final l = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            duration: const Duration(seconds: 10),
            content: Text(l.pinScreenshotWarning),
            action: SnackBarAction(
              label: l.pinWipeAction,
              onPressed: () => _session.wipe(reason: PinWipeReason.screenshot),
            ),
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
    if (event.reason == PinWipeReason.left) return;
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
      PinWipeReason.left => null,
    };
    if (message == null) return;
    final withClipboard = pasted &&
            (event.reason == PinWipeReason.user ||
                event.reason == PinWipeReason.screenshot)
        ? l.pinWipedClipboardToo(message)
        : message;
    _messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(withClipboard)));
  }

  Future<void> _selectTool(PinTool tool) async {
    _session.touch();
    final current = ref.read(pinToolProvider);
    if (tool == current) return;
    if (_session.hasUnsavedValues) {
      final l = AppLocalizations.of(context)!;
      final ok = await confirmPinAction(
        context: context,
        session: _session,
        tone: PinDialogTone.destructive,
        title: l.pinYkRandomLoseTitle,
        body: l.pinYkRandomLoseBody,
        confirmLabel: l.pinYkRandomLoseConfirm,
        confirmId: 'pin_tool_switch_confirm',
        cancelId: 'pin_tool_switch_cancel',
      );
      if (!ok || !mounted) return;
    }
    _session.returnTo = null;
    ref.read(pinToolProvider.notifier).state = tool;
  }

  void _setShowLegacy(PinPrefs prefs, bool show) {
    _session.touch();
    HapticFeedback.selectionClick();
    unawaited(prefs.setShowLegacyTools(show));
    setState(() => _showLegacy = show);
    // Hiding the legacy tools while one is open goes back to the first tool.
    if (!show && ref.read(pinToolProvider) == PinTool.legacyMask) {
      ref.read(pinToolProvider.notifier).state = PinTool.pinShift;
    }
  }

  PinVeil get _veil => _captured
      ? PinVeil.captured
      : (_inactive ? PinVeil.inactive : PinVeil.none);

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final prefsAsync = ref.watch(pinPrefsProvider);
    return prefsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(l.pinUnavailable, textAlign: TextAlign.center),
        ),
      ),
      data: (prefs) => _content(context, l, prefs),
    );
  }

  Widget _content(BuildContext context, AppLocalizations l, PinPrefs prefs) {
    final showLegacy = _showLegacy ??= prefs.showLegacyTools;
    final selected = ref.watch(pinToolProvider);
    final tool = selected == PinTool.legacyMask && !showLegacy
        ? PinTool.pinShift
        : selected;
    final veil = _veil;
    final padding = MediaQuery.paddingOf(context);

    final tools = [
      (value: PinTool.pinShift, label: l.pinToolShift),
      (value: PinTool.pin24, label: l.pinToolPin24),
      (value: PinTool.yubikey, label: l.pinToolYubikey),
      if (showLegacy) (value: PinTool.legacyMask, label: l.pinToolLegacy),
    ];

    // PIN Shift starts with its PIN field right under the picker; the
    // section's notes follow the tool there (its clipboard reminder sits
    // next to its fields, as in PIN 24 and YubiKey).
    final notesBelow = tool == PinTool.pinShift;
    final notes = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          PinCaption(l.pinOfflineNote),
          if (_screenshotsAllowedBuild) ...[
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Semantics(
                identifier: 'pin_screenshots_allowed',
                child: PinWarningChip(l.pinScreenshotsAllowedBuild),
              ),
            ),
          ],
          // PIN 24 shows its own hint next to the seed field.
          if (tool != PinTool.pin24) _SeedInMemoryRow(_session),
          // PIN Shift, PIN 24 and YubiKey show the reminder next to their
          // fields.
          if (tool == PinTool.legacyMask)
            PinClipboardReminder(
              session: _session,
              identifier: 'pin_clear_clipboard',
            ),
          const SizedBox(height: 6),
        ],
      ),
    );

    // The same control, at the same spot, as Vault's Pending/History
    // picker.
    final picker = SegmentedTabs<PinTool>(
      segments: tools,
      identifiers: [for (final t in tools) 'pin_tool_${t.value.id}'],
      selected: tool,
      onSelected: _selectTool,
    );
    // The picker's tap margin is part of the gap under its track.
    final underPicker = notesBelow
        ? const SizedBox(height: 7 - SegmentedTabs.tapMargin)
        : notes;
    final toolView = KeyedSubtree(
      key: _toolKeys[tool],
      child: switch (tool) {
        PinTool.pinShift => const PinShiftView(),
        PinTool.pin24 => const Pin24View(),
        PinTool.yubikey => const YubikeyView(),
        PinTool.legacyMask => const LegacyMaskView(),
      },
    );
    final legacySwitch = Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: PinSwitchRow(
        identifier: 'pin_show_legacy',
        label: l.pinShowLegacy,
        caption: l.pinShowLegacyHelp,
        value: showLegacy,
        onChanged: (v) => _setShowLegacy(prefs, v),
      ),
    );

    final layout = AdaptiveScope.of(context);
    if (widget.twoPane && layout.isSplit) {
      return _covered(
        veil,
        KeyboardDismissRegion(
          child: Listener(
            onPointerDown: (_) => _session.touch(),
            // The tool fills the window and splits itself ([PinColumns]):
            // picker and notes over its inputs, the switch under them.
            child: PinPaneScope(
              layout: layout,
              header: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [picker, underPicker],
              ),
              footer: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [if (notesBelow) notes, legacySwitch],
              ),
              child: toolView,
            ),
          ),
        ),
      );
    }

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        picker,
        underPicker,
        toolView,
        if (notesBelow) notes,
        legacySwitch,
      ],
    );

    // iOS number pads have no return key: a tap outside the fields, a drag
    // of the list or the Done pill closes the keyboard (unfocus only — the
    // wipe rules above are unchanged).
    final content = KeyboardDismissRegion(
      child: Listener(
        onPointerDown: (_) => _session.touch(),
        // The column is centred in the scroll view's own box (a pane is
        // narrower than the window), so measure it rather than the window.
        child: LayoutBuilder(
          builder: (context, constraints) {
            final columnSides =
                centeredColumnInsets(constraints.maxWidth, padding);
            // Dense layout on a short viewport, folded helper lines while
            // typing, and the sticky result strip ([PinViewport]).
            return PinViewportHost(
              width: constraints.maxWidth,
              gutters: EdgeInsets.only(
                left: columnSides.left + PinCard.gutter,
                right: columnSides.right + PinCard.gutter,
              ),
              child: Builder(builder: (context) {
                final viewport = PinViewport.of(context);
                // Room under the last card for the sticky strip, wherever it
                // may be shown.
                final stripRoom = viewport.dense || viewport.typing
                    ? PinViewport.stickyReserveOf(context)
                    : 0.0;
                return SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  // Side insets keep the cards clear of the Dynamic Island /
                  // cutout in landscape; the 20 pt gutters sit on top of
                  // them. On a wide box the tools keep to the centred
                  // content column (≤ 560 pt, as the Vault lists); the
                  // scroll view stays full width.
                  padding: EdgeInsets.fromLTRB(
                    columnSides.left,
                    padding.top + 8,
                    columnSides.right,
                    padding.bottom + 40 + stripRoom,
                  ),
                  child: column,
                );
              }),
            );
          },
        ),
      ),
    );

    return _covered(veil, content);
  }

  /// [content] under the privacy cover. A focused field asks its page to
  /// stay alive offscreen; the PIN tab never is (leaving it wipes, and the
  /// section must really go away).
  Widget _covered(PinVeil veil, Widget content) {
    return NotificationListener<KeepAliveNotification>(
      onNotification: (_) => true,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Offstage keeps the tools mounted (their input survives a brief
          // `inactive`), but nothing is painted, so the app-switcher snapshot
          // and a recording show only the cover.
          Offstage(
            offstage: veil != PinVeil.none,
            child: TickerMode(enabled: veil == PinVeil.none, child: content),
          ),
          if (veil != PinVeil.none) _PrivacyCover(veil: veil),
        ],
      ),
    );
  }
}

/// "A seed is in memory" with a Wipe button, shown on the other tools while
/// the section still caches the seed entered in PIN 24.
class _SeedInMemoryRow extends StatelessWidget {
  const _SeedInMemoryRow(this.session);

  final PinSession session;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return ListenableBuilder(
      listenable: session.seed,
      builder: (context, _) {
        if (!session.seed.hasSeed) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: PinNotice(
            l.pinSeedInMemory(session.seed.wordCount),
            action: Semantics(
              identifier: 'pin_wipe_cached_seed',
              child: TextButton.icon(
                onPressed: () => session.wipe(
                  scope: PinWipeScope.seed,
                  reason: PinWipeReason.user,
                ),
                icon: const Icon(Icons.cleaning_services_outlined, size: 18),
                label: Text(l.pin24WipeSeed),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Opaque cover over the PIN content while it must not be seen.
class _PrivacyCover extends StatelessWidget {
  const _PrivacyCover({required this.veil});

  final PinVeil veil;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final captured = veil == PinVeil.captured;
    return Semantics(
      identifier: 'pin_privacy_cover',
      container: true,
      child: ColoredBox(
        // The scene's base: the cover reads as the screen with nothing on it.
        color: AppTokens.of(context).palette.sceneBase,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  captured
                      ? Icons.screen_share_outlined
                      : Icons.visibility_off_outlined,
                  size: 64,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 16),
                Text(
                  captured ? l.pinHiddenCaptured : l.pinHiddenInactive,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
                if (captured) ...[
                  const SizedBox(height: 8),
                  Text(
                    l.pinHiddenCapturedHint,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
