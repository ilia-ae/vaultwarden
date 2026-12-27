// The signed-in app (DESIGN.md §1, §4, §8): three tabs drawn in five frames.
// Navigation state (homeNavProvider), the decision controller and the typed
// words live here, above the frame switch, so fold / unfold / rotation only
// redraw the same state ("the right page wins", §8.2).
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:animations/animations.dart' show PageTransitionSwitcher;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart' show themeModeProvider, wipePinOnFoldProvider;
import '../../demo_runtime.dart';
import '../../l10n/app_localizations.dart';
import '../../layout/adaptive.dart';
import '../../models/auth_request.dart';
import '../../providers/auth_requests_provider.dart';
import '../../providers/session_provider.dart' show sessionProvider;
import '../../services/link_service.dart' show openPendingRequestedProvider;
import '../../providers/verify_state.dart';
import '../../screens/pin/pin_section.dart' show pinTabVisible;
import '../../services/privacy_service.dart';
import '../../services/duo_geometry.dart' show duoGeometryServiceProvider;
import '../../screens/pin/pin_session.dart'
    show PinTool, pinDemoFillProvider, pinSessionProvider;
import '../../theme/ds.dart';
import '../frame.dart';
import '../haptics.dart';
import '../kit/controls.dart';
import '../kit/faces.dart';
import '../kit/motion.dart';
import '../kit/nav.dart';
import '../kit/overlays.dart';
import '../kit/signal.dart';
import '../kit/surface.dart';
import '../kit/tick.dart';
import '../requests/history_views.dart';
import '../requests/request_sheets.dart';
import '../requests/request_view.dart';
import '../requests/requests_list.dart';
import '../requests/verify_inputs.dart';
import '../requests/verify_view.dart';
import '../settings/settings_views.dart';
import 'decision_controller.dart';
import 'home_state.dart';
import '../pin/pin_area.dart';
import '../pin/pin_kit.dart' show showPinAlert;

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final DecisionController _decisions;
  final VerifyInputs _inputs = VerifyInputs();
  late final AuthRequestsNotifier _requests;
  late final PrivacyService _privacy;
  bool _pinSecureHeld = false;

  /// The app is in the foreground (Desk keep-awake, §13 A1).
  bool _foreground = true;

  /// Read fresh each time: [homeNavProvider] is rebuilt when the lock flag
  /// flips, also without a frame in between (GAP-T7-9).
  HomeNavNotifier get _nav => ref.read(homeNavProvider.notifier);

  /// Scroll offsets of the lists, kept across fold, unfold and rotation
  /// (§8.2: state lives above the layout switch).
  final _requestsScroll = KeptScrollController();
  final _historyScroll = KeptScrollController();

  /// Spread: where the left page's first block under its header starts;
  /// the right page's status face starts on the same line (§13 A10).
  final _spreadBodyTop = ValueNotifier<double?>(null);

  /// §3.8 unfold: the left page slides 24 pt out of the seam and fades in.
  late final AnimationController _unfold =
      AnimationController(vsync: this, duration: DsMotion.unfold, value: 1);

  /// This mount is an open event of §8.1 (the lock put the shell up).
  bool _openEvent = false;

  /// Unfolded from the cover's list with one request waiting: its Verify,
  /// until the navigation says so after this frame.
  String? _unfoldVerify;

  // What re-arms the decision guard (DUO-23).
  Size? _lastSize;
  UiFrame? _lastFrame;
  TextScaler? _lastScaler;
  Brightness? _lastBrightness;
  double? _lastKeyboard;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final life = WidgetsBinding.instance.lifecycleState;
    _foreground = life == null ||
        life == AppLifecycleState.resumed ||
        life == AppLifecycleState.inactive;
    // Read once: `ref` must not be used in dispose().
    _requests = ref.read(authRequestsProvider.notifier);
    _privacy = ref.read(privacyServiceProvider);
    _decisions = DecisionController(ref: ref, vsync: this);
    // Polling + refresh burst on unlock (R3).
    _requests.resume();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _openEvent = HomeOpenEvent.of(context);
      _openIfAsked();
      _openDemoStartTab();
      _syncPinVisibility();
      _rememberCount(ref.read(authRequestsProvider).valueOrNull);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Locked or logged out: stop polling and the WebSocket (R3); a lock
    // closes the views (the next unlock starts on Requests).
    _requests.pause();
    _decisions.dispose();
    _inputs.dispose();
    _unfold.dispose();
    _spreadBodyTop.dispose();
    _requestsScroll.dispose();
    _historyScroll.dispose();
    if (_pinSecureHeld) unawaited(_privacy.setSecureScreen(false));
    // Locked or logged out: the screen may sleep again.
    unawaited(_privacy.setKeepAwake(false));
    // After this frame: the PIN section reacts by wiping, which must not
    // happen while the tree is being torn down.
    scheduleMicrotask(() => pinTabVisible.value = false);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _requests.pause();
    } else if (state == AppLifecycleState.resumed) {
      _requests.resume();
    }
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
    } else if (state != AppLifecycleState.inactive) {
      _foreground = false;
    }
    _syncKeepAwake();
  }

  /// §13 A1 Desk keep-awake (default off): the screen stays on only in the
  /// Desk frame, in the foreground, with the setting on. The shell exists
  /// only while unlocked; its dispose turns it off.
  void _syncKeepAwake() {
    if (!mounted) return;
    final on = _foreground &&
        _lastFrame == UiFrame.desk &&
        ref.read(deskKeepAwakeProvider);
    unawaited(_privacy.setKeepAwake(on));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A fold, unfold, rotation, resize, text-size, theme or keyboard change
    // moves the buttons: a tap aimed at the old layout must not land on the
    // new one. The keyboard by its height: where the dock rides above it
    // (landscape, the spread, Stand), a taller or shorter keyboard moves it.
    final size = MediaQuery.sizeOf(context);
    final frame = frameFor(AdaptiveScope.of(context));
    final scaler = MediaQuery.textScalerOf(context);
    final brightness = Theme.of(context).brightness;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    if (_lastSize != null &&
        (size != _lastSize ||
            frame != _lastFrame ||
            scaler != _lastScaler ||
            brightness != _lastBrightness ||
            keyboard != _lastKeyboard)) {
      _decisions.disarm();
    }
    final previous = _lastFrame;
    if (previous != null && previous.isCompact && frame == UiFrame.spread) {
      _unfolded();
    }
    _lastSize = size;
    _lastFrame = frame;
    _lastScaler = scaler;
    _lastBrightness = brightness;
    _lastKeyboard = keyboard;
    _syncKeepAwake();
  }

  /// §8.2 unfold: the list slides in on the left; a cover list with exactly
  /// one request waiting opens its Verify on the right page (0: Listening,
  /// 2+: "Choose a request" — nothing is picked).
  void _unfolded() {
    _unfold.forward(from: 0);
    final nav = ref.read(homeNavProvider);
    if (nav.tab != HomeTab.requests || nav.canPop) return;
    final pending = ref.read(authRequestsProvider).valueOrNull ?? const [];
    if (pending.length != 1) return;
    final id = pending.single.id;
    // Drawn in this very frame (the right page appears with the spread, no
    // cross-fade from "Listening"), committed to the navigation after it.
    _unfoldVerify = id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _unfoldVerify != id) return;
      _unfoldVerify = null;
      final now = ref.read(homeNavProvider);
      if (now.tab != HomeTab.requests || now.canPop) return;
      _nav.showDetail(VerifyPage(id));
      _decisions.disarm();
    });
  }

  /// §8.1 open events (cold start, unlock, resume, and DUO-58's
  /// vaultapprover://pending): with exactly one request waiting its Verify
  /// opens; 2+ stay on Requests with nothing selected. Waits for the first
  /// load; never answers anything, and arrival never navigates (RD-49).
  void _openIfAsked() {
    if (!mounted) return;
    final asked = ref.read(openPendingRequestedProvider);
    if (!_openEvent && !asked) return;
    final async = ref.read(authRequestsProvider);
    final list = async.valueOrNull;
    if (list == null && !async.hasError) return; // the first load comes
    _openEvent = false;
    if (asked) ref.read(openPendingRequestedProvider.notifier).state = false;
    final nav = ref.read(homeNavProvider);
    final untouched = nav.tab == HomeTab.requests && !nav.canPop;
    if (list != null && list.length == 1 && (asked || untouched)) {
      _nav.openVerify(list.single.id);
      _decisions.disarm();
    } else if (asked) {
      _nav.selectTab(HomeTab.requests);
      _nav.popToRoot(HomeTab.requests);
    }
  }

  /// The lock shows the last known count without waking the list (T7-1).
  void _rememberCount(List<AuthRequest>? list) {
    if (list == null || !mounted) return;
    final now = ref.read(requestClockProvider)();
    final expiries = [
      for (final r in list)
        if (r.isActionableAt(now)) now.add(r.remaining(now)),
    ];
    final last = ref.read(lastPendingExpiriesProvider.notifier);
    if (!listEquals(last.state, expiries)) last.state = expiries;
  }

  /// Screenshot builds (`DEMO_TAB`): open the tab or view asked for, once.
  void _openDemoStartTab() {
    if (!mounted) return;
    final tab = ref.read(demoStartTabProvider);
    if (tab == null) return;
    ref.read(demoStartTabProvider.notifier).state = null;
    switch (tab) {
      case DemoStartTab.vault:
        _nav.selectTab(HomeTab.requests);
      case DemoStartTab.history:
        _nav.selectTab(HomeTab.requests);
        _nav.push(const HistoryPage());
      case DemoStartTab.pin:
        _nav.selectTab(HomeTab.pin);
        // B12: DEMO_PIN=fill opens the filled PIN Shift page.
        if (ref.read(pinDemoFillProvider)) {
          _nav.push(PinToolPage(PinTool.pinShift.name));
        }
      case DemoStartTab.settings:
        _nav.selectTab(HomeTab.settings);
      case DemoStartTab.verify:
        // Verify of the first waiting request, as soon as the list has one.
        _nav.selectTab(HomeTab.requests);
        final waiting = ref.read(answerableRequestsProvider);
        if (waiting.isNotEmpty) {
          _openDemoVerify(waiting.first);
        } else {
          ProviderSubscription<List<AuthRequest>>? sub;
          sub = ref.listenManual(answerableRequestsProvider, (_, next) {
            if (next.isEmpty || !mounted) return;
            sub?.close();
            _openDemoVerify(next.first);
          });
        }
    }
    _syncPinVisibility();
  }

  /// `DEMO_TAB=verify`: Verify of [r]; with `DEMO_VERIFY=typed` its word
  /// is typed in already, as a person would type it (nothing is answered).
  void _openDemoVerify(AuthRequest r) {
    if (ref.read(demoVerifyTypedProvider)) {
      final words = phraseWords(r.fingerprint);
      if (words.length >= 2) {
        final n = ref
            .read(wordIndexProvider)
            .indexFor(r.id, wordCount: words.length);
        _inputs.textFor(r.id).text = words[n - 1];
        _inputs.setMatched(r.id, true);
      }
    }
    _nav.openVerify(r.id);
  }

  /// FLAG_SECURE (Android) and the PIN wipe-on-leave follow the PIN tab.
  void _syncPinVisibility() {
    final pin = ref.read(homeNavProvider).tab == HomeTab.pin;
    if (pin != _pinSecureHeld) {
      _pinSecureHeld = pin;
      unawaited(_privacy.setSecureScreen(pin));
    }
    pinTabVisible.value = pin; // leaving the tab wipes it
  }

  /// "Wipe PIN tools when closed" (DUO-56), read when the phone closes: the
  /// PIN code never imports the app's settings.
  bool _wipePinOnFold() => ref.read(wipePinOnFoldProvider);

  void _selectTab(HomeTab t) {
    // The tab controls give the selection haptic themselves (§3.8: one).
    if (ref.read(homeNavProvider).tab == t) {
      _nav.popToRoot(t);
    } else {
      _nav.selectTab(t);
    }
    _syncPinVisibility();
  }

  void _openRequest(String id) {
    final top = ref.read(homeNavProvider).top;
    if (top is VerifyPage && top.requestId == id) return;
    Haptics.selection();
    _nav.showDetail(VerifyPage(id));
    _decisions.disarm();
  }

  void _back() => unawaited(_backAsked());

  /// Back. From a PIN tool holding values that exist nowhere else (YubiKey
  /// random values) it asks first, like switching tool, Clear and Wipe do
  /// (§8.3): leaving the tool erases them.
  Future<void> _backAsked() async {
    if (ref.read(homeNavProvider).top is PinToolPage) {
      final session = ref.read(pinSessionProvider);
      if (session.hasUnsavedValues) {
        final l = AppLocalizations.of(context)!;
        // R8: on Stand / Desk the bottom half, as the PIN area's own Wipe
        // and Switch alerts; on the spread the left page, the tool's page
        // (B44). The shell's centre is the fold's: a tie between halves.
        final g = FrameGeometry.fromContext(context);
        final ok = await showPinAlert(
          context: context,
          session: session,
          title: l.pinYkRandomLoseTitle,
          body: l.pinYkRandomLoseBody,
          confirmLabel: l.pinYkRandomLoseConfirm,
          confirmId: 'pin_back_confirm',
          cancelId: 'pin_back_cancel',
          anchorPoint: g.frame.isStacked ? g.right?.center : g.left?.center,
        );
        if (!ok || !mounted) return;
        if (ref.read(homeNavProvider).top is! PinToolPage) return;
      }
    }
    if (_nav.pop()) _decisions.disarm();
  }

  Offset? _anchor(FrameGeometry g) => g.right?.center;

  Future<void> _afterDeny(AuthRequest r, FrameGeometry g) async {
    final l = AppLocalizations.of(context)!;
    final device = deviceTitle(l, r.requestDeviceType, r.requestDeviceTypeValue);
    final wasntMe = await showDenyFollowUp(context,
        body: l.denyFollowBody(device, ltr(ipText(r))), anchorPoint: _anchor(g));
    if (wasntMe && mounted) await showSecureAccount(context, ref, anchorPoint: _anchor(g));
  }

  Future<void> _denyAll(FrameGeometry g) async {
    final l = AppLocalizations.of(context)!;
    final ids = (ref.read(authRequestsProvider).valueOrNull ?? const [])
        .map((r) => r.id)
        .toList();
    if (ids.isEmpty) return;
    if (!await showDenyAllSheet(context, ids.length, anchorPoint: _anchor(g))) return;
    final n = await _decisions.denyAll(ids, (e) => e.toString());
    if (n == 0 || !mounted) return;
    final wasntMe = await showDenyFollowUp(context,
        body: l.denyFollowBodyAll(n), anchorPoint: _anchor(g));
    if (wasntMe && mounted) await showSecureAccount(context, ref, anchorPoint: _anchor(g));
  }

  Future<void> _historyMenu(BuildContext anchorContext) async {
    final l = AppLocalizations.of(context)!;
    // R8: the confirmation opens on the page of the ⋯ button (spread).
    final sheetAnchor = dsTriggerAnchor(anchorContext);
    final choice = await showDsMenu<int>(anchorContext,
        anchor: dsAnchorRect(anchorContext),
        items: [DsMenuItem(l.histClear, 1, destructive: true)]);
    if (choice != 1 || !mounted) return;
    final ok = await showDsActionSheet<bool>(context,
        title: l.histClearTitle,
        message: l.histClearBody,
        actions: [DsSheetAction(l.histClearAction, true, destructive: true)],
        cancelLabel: l.cancel,
        anchorPoint: sheetAnchor);
    if (ok == true) {
      await ref.read(historyProvider.notifier).clear();
      _nav.popToRoot(HomeTab.requests);
      _nav.push(const HistoryPage());
    }
  }

  @override
  Widget build(BuildContext context) {
    // The list changed: remember what was seen (a vanished selection shows
    // "No longer pending" in place), forget inputs of gone requests, re-arm.
    ref.listen<AsyncValue<List<AuthRequest>>>(authRequestsProvider, (prev, next) {
      final list = next.valueOrNull;
      if (list == null) return;
      final seen = {...ref.read(lastSeenRequestsProvider)};
      for (final r in list) {
        seen[r.id] = r;
      }
      ref.read(lastSeenRequestsProvider.notifier).state = seen;
      final ids = list.map((r) => r.id).toSet();
      final before = prev?.valueOrNull?.map((r) => r.id).toSet() ?? const {};
      if (ids.length != before.length || !ids.containsAll(before)) {
        if (list.isNotEmpty) _decisions.disarm();
      }
      _rememberCount(list);
    });
    // The first load after an open event (§8.1).
    ref.listen<AsyncValue<List<AuthRequest>>>(
        authRequestsProvider, (_, __) => _openIfAsked());
    ref.listen(homeNavProvider.select((n) => n.tab), (_, __) => _syncPinVisibility());
    // Security rule 1: every navigation (tab, push, pop, another request,
    // Verify opened from History, a lock that rebuilt the state) moves what
    // is under the finger — the dock waits 500 ms again, also the Verify
    // that is fading out.
    ref.listen<HomeNav>(homeNavProvider, (prev, next) {
      if (prev != null && !identical(prev, next)) _decisions.disarm();
    });
    // The guard starts with the setting, not when the animated theme's
    // brightness flips ~100 ms later.
    ref.listen<ThemeMode>(themeModeProvider, (prev, next) {
      if (prev != next) _decisions.disarm();
    });
    ref.listen<bool>(deskKeepAwakeProvider, (_, __) => _syncKeepAwake());

    final layout = AdaptiveScope.of(context);
    final g = FrameGeometry.of(layout);
    final nav = ref.watch(homeNavProvider);
    return PopScope(
      canPop: !nav.canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      // Text fields and ink need a Material ancestor; it paints nothing.
      child: Material(
        type: MaterialType.transparency,
        child: switch (g.frame) {
          UiFrame.phone => _phone(context, g, nav),
          UiFrame.cover => _cover(context, g, nav),
          UiFrame.spread => _spread(context, g, nav),
          UiFrame.stand || UiFrame.desk => _stand(context, g, nav),
        },
      ),
    );
  }

  // ── Shared pieces ──

  List<DsTab> _tabs(AppLocalizations l) {
    // Requests that can still be answered (the clock closes windows).
    final waiting = ref.watch(answerableRequestsProvider).length;
    return [
      DsTab(
        glyph: AppGlyph.tray,
        label: l.tabRequests,
        badge: waiting,
        semanticLabel: waiting > 0 ? l.tabRequestsWaiting(waiting) : l.tabRequests,
        identifier: 'tab_vault',
      ),
      DsTab(
          glyph: AppGlyph.keyHorizontal,
          label: l.tabPin,
          semanticLabel: l.tabPin,
          identifier: 'tab_pin'),
      DsTab(
          glyph: AppGlyph.gearshape,
          label: l.tabSettings,
          semanticLabel: l.tabSettings,
          identifier: 'btn_open_settings'),
    ];
  }

  VerifyContext _verifyCtx(UiFrame frame, FrameGeometry g, {Widget? alsoWaiting}) =>
      VerifyContext(
        decisions: _decisions,
        inputs: _inputs,
        frame: frame,
        onBack: () {
          final top = ref.read(homeNavProvider).top;
          if (top is VerifyPage) _back();
        },
        onDenied: (r) => _afterDeny(r, g),
        alsoWaiting: alsoWaiting,
      );

  String? _title(AppLocalizations l, HomePage p) => switch (p) {
        HistoryPage() => l.histTitle,
        PinRoot() => l.pinToolsTitle,
        SettingsRoot() => l.tabSettings,
        SettingsSubPage(:final id) => settingsTitle(l, id),
        _ => null,
      };

  Widget _requestsList(FrameGeometry g, {RequestsHeaderStyle header = RequestsHeaderStyle.status,
      String? selected, EdgeInsets? padding, bool emptyFace = true,
      bool spread = false}) =>
      RequestsList(
        header: header,
        selectedId: selected,
        emptyFace: emptyFace,
        // The spread's left face carries the account, the watch line and
        // "Check now"; its right page says how (§13 A11).
        emptyBody: !spread,
        onBodyTop: spread ? (y) => _spreadBodyTop.value = y : null,
        controller: _requestsScroll,
        padding: padding ?? const EdgeInsets.fromLTRB(16, 8, 16, 24),
        onOpen: _openRequest,
        onAllHistory: () => _nav.push(const HistoryPage()),
        onDenyAll: () => _denyAll(g),
        onSecure: () => showSecureAccount(context, ref, anchorPoint: _anchor(g)),
        onOpenHistoryEntry: (id) {
          _nav.push(const HistoryPage());
          _nav.push(HistoryDetailPage(id));
        },
      );

  /// The page for a compact frame (phone, cover) or a list page.
  Widget _compactPage(BuildContext context, FrameGeometry g, HomePage p,
      {required EdgeInsets pad, required double dockBottom}) {
    return switch (p) {
      RequestsRoot() => _requestsList(g, padding: pad),
      VerifyPage(:final requestId) => VerifyView(
          key: ValueKey('verify_$requestId'),
          requestId: requestId,
          ctx: _verifyCtx(g.frame, g),
          contentPadding: EdgeInsets.symmetric(horizontal: pad.left),
          dockBottom: dockBottom,
        ),
      HistoryPage() => _keptHistory(HistoryList(
          padding: pad,
          onOpen: (id) => _nav.push(HistoryDetailPage(id)),
        )),
      HistoryDetailPage(:final requestId) => HistoryDetail(
          requestId: requestId,
          frame: g.frame,
          contentPadding: EdgeInsets.symmetric(horizontal: pad.left),
          onWasntMe: () => showSecureAccount(context, ref, anchorPoint: _anchor(g)),
          onOpenWaiting: (id) => _nav.openVerify(id),
        ),
      PinRoot() => PinArea(
          frame: g.frame,
          geometry: g,
          tool: null,
          onOpenTool: (t) => _nav.push(PinToolPage(t)),
          onBack: _back,
          wipeOnFold: _wipePinOnFold,
        ),
      PinToolPage(:final tool) => PinArea(
          frame: g.frame,
          geometry: g,
          tool: tool,
          onOpenTool: (t) => _nav.replaceTop(PinToolPage(t)),
          onBack: _back,
          wipeOnFold: _wipePinOnFold,
        ),
      SettingsRoot() => SettingsRootView(
          padding: pad,
          frame: g.frame,
          onOpen: (id) => _nav.push(SettingsSubPage(id)),
        ),
      SettingsSubPage(:final id) => SettingsDetailView(
          id: id,
          padding: pad,
          frame: g.frame,
          onOpen: (sub) => _nav.push(SettingsSubPage(sub)),
          onDone: _back,
        ),
    };
  }

  bool _onPage(HomePage p) => p is VerifyPage || p is HistoryDetailPage;

  /// History scrolls on [_historyScroll] in every frame (its list takes the
  /// primary controller).
  Widget _keptHistory(Widget list) =>
      PrimaryScrollController(controller: _historyScroll, child: list);

  // ── iPhone (PH) ──

  Widget _phone(BuildContext context, FrameGeometry g, HomeNav nav) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final top = nav.top;
    final bg = _onPage(top) ? c.page : c.ground;
    final pad = MediaQuery.paddingOf(context);
    final isRoot = !nav.canPop;
    final tabs = isRoot;
    final hasNavRow = top is! RequestsRoot && nav.tab != HomeTab.pin;
    final bottomPad = tabs ? 96.0 + 8 : pad.bottom + 16;

    final pending = ref.watch(answerableRequestsProvider);
    String? title = _title(l, top);
    TextStyle? titleStyle;
    if (top is VerifyPage && pending.length >= 2) {
      final i = pending.indexWhere((r) => r.id == top.requestId);
      if (i >= 0) {
        title = l.verifyRequestOf(i + 1, pending.length);
        titleStyle = ds.text.footnoteStrong.copyWith(color: c.label2);
      }
    }

    Widget? trailing;
    if (top is HistoryPage) {
      trailing = Builder(
        builder: (ctx) => GlassCircle(
          glyph: AppGlyph.ellipsis,
          semanticLabel: l.stripMore,
          onPressed: () => _historyMenu(ctx),
        ),
      );
    }

    // B09: History's filter track sits 8 under the nav row (106); the
    // control keeps its 44 layout, so its margin comes off the padding.
    final content = _compactPage(context, g, top,
        pad: EdgeInsets.fromLTRB(
            16, top is HistoryPage ? 8 - DsSegmented.margin : 8, 16, bottomPad),
        dockBottom: pad.bottom > 0 ? 8 : 16);

    return ColoredBox(
      color: bg,
      child: Stack(children: [
        // RD-30a: in landscape the column keeps clear of the Island's side
        // insets (the frame's content, x 62–894 on a 956 pt iPhone).
        Padding(
          padding: EdgeInsets.only(
              left: g.content.left, right: g.size.width - g.content.right),
          child: MediaQuery.removePadding(
            context: context,
            removeLeft: true,
            removeRight: true,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(height: pad.top),
              if (hasNavRow)
                SizedBox(
                  height: 44,
                  child: NavigationToolbar(
                    leading: nav.canPop
                        ? Padding(
                            padding: const EdgeInsetsDirectional.only(start: 16),
                            child: GlassCircle(
                              glyph: AppGlyph.chevronBackward,
                              semanticLabel: l.stripBack,
                              semanticsIdentifier: 'btn_back',
                              onPressed: _back,
                            ),
                          )
                        : null,
                    middle: title == null
                        ? null
                        : Semantics(
                            header: true,
                            child: Text(title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: titleStyle ?? ds.text.headline),
                          ),
                    trailing: trailing == null
                        ? null
                        : Padding(
                            padding: const EdgeInsetsDirectional.only(end: 16),
                            child: trailing,
                          ),
                  ),
                ),
              Expanded(
                child: MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  child: _compactSwap(context, nav, content, fill: bg),
                ),
              ),
            ]),
          ),
        ),
        if (tabs) ...[
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 96 + 32,
            // The list fades out above the tab bar and stays behind a
            // backdrop under and around it: no row peeks out beside the
            // bar or below it (1.2.0 (46) store captures, Settings).
            // Stretched: a ScrollEdge has no width of its own (centred in
            // the old Align it was 0 wide, so it never showed).
            child: IgnorePointer(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ScrollEdge(background: bg),
                  Expanded(child: ColoredBox(color: ds.scrollEdge(bg))),
                ],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: pad.bottom > 0 ? pad.bottom : 12,
            child: Center(
              child: PhoneTabBar(
                tabs: _tabs(l),
                selected: nav.tab.index,
                onSelect: (i) => _selectTab(HomeTab.values[i]),
              ),
            ),
          ),
        ],
      ]),
    );
  }

  // ── Duo cover (OUT) ──

  Widget _cover(BuildContext context, FrameGeometry g, HomeNav nav) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final top = nav.top;
    final bg = _onPage(top) ? c.page : c.ground;
    final strip = g.strip!;
    final pad = MediaQuery.paddingOf(context);
    final title = top is VerifyPage ||
            top is HistoryDetailPage ||
            top is RequestsRoot ||
            nav.tab == HomeTab.pin
        ? null
        : _title(l, top);
    final showTabs = top.showsTabs && top is! PinToolPage;
    // Where the strip ends, from the window's bottom: the inset, or a
    // camera at the bottom of the bar (landscape, camera edge down).
    final stripEnd = g.size.height - g.stripBottom;

    // B37: under the cover's title (12–37) Settings starts at 49; B35:
    // History's filter track too (the control keeps its 44 layout).
    final settingsPage = top is SettingsRoot || top is SettingsSubPage;
    final page = _compactPage(context, g, top,
        pad: EdgeInsets.fromLTRB(
            16,
            title == null || settingsPage
                ? 12
                : 12 - DsSegmented.margin,
            16,
            16),
        dockBottom: 8);

    final content = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (title != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Semantics(
            header: true,
            child: Text(title, style: ds.text.title3),
          ),
        ),
      Expanded(child: page),
    ]);

    final topLane = <Widget>[
      if (nav.canPop)
        StripItem(
          glyph: AppGlyph.chevronBackward,
          label: l.stripBack,
          identifier: 'btn_back',
          onTap: _back,
        ),
      if (top is HistoryPage)
        Builder(
          builder: (ctx) => StripItem(
            glyph: AppGlyph.ellipsis,
            label: l.stripMore,
            onTap: () => _historyMenu(ctx),
          ),
        ),
      if (top is PinToolPage)
        for (final a in ref.watch(stripActionsProvider))
          StripItem(
            glyph: a.glyph,
            label: a.label,
            identifier: a.identifier,
            onTap: a.onTap,
          ),
    ];

    return ColoredBox(
      color: bg,
      child: Stack(children: [
        Positioned.fromRect(
          rect: Rect.fromLTRB(g.content.left, 0, g.content.right,
              g.size.height - pad.bottom),
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            removeBottom: true,
            removeRight: true,
            removeLeft: true,
            child: _compactSwap(context, nav, content, fill: bg),
          ),
        ),
        // A list that runs on past the bottom inset fades out there instead
        // of ending in a cut row (found in the 1.2.0 (46) store captures).
        // Not over a page with controls at its foot (Verify's dock, the
        // History entry's actions).
        if (top is! VerifyPage && top is! HistoryDetailPage)
          Positioned(
            left: g.content.left,
            right: g.size.width - g.content.right,
            bottom: pad.bottom,
            height: DsSize.coverEdge,
            child: ScrollEdge(background: bg, height: DsSize.coverEdge),
          ),
        // The strip: same surface as the page it serves (§4.2).
        Positioned.fromRect(
          rect: strip,
          child: _Strip(
            top: g.stripTop,
            topLane: topLane,
            tabs: showTabs
                ? StripTabs(
                    tabs: _tabs(l),
                    selected: nav.tab.index,
                    onSelect: (i) => _selectTab(HomeTab.values[i]),
                  )
                : null,
            // §4.2: the capsule ends at y 653, 4 above the inset (or 4
            // above a camera at the bottom of the bar).
            bottom: stripEnd > 0 ? stripEnd + 4 : 25,
          ),
        ),
        _cueLayer(g, nav),
      ]),
    );
  }

  /// §5.24: the Touch ID cue, on the Duo only (a hinge reported, Touch ID),
  /// only while Touch ID is pending — Approve of the open request, or the
  /// device owner's check for turning a protection off (Settings).
  Widget _cueLayer(FrameGeometry g, HomeNav nav) {
    final hinge =
        ref.watch(duoGeometryServiceProvider).state.value?.hasHinge ?? false;
    final touchId = ref.watch(biometricKindProvider) == BiometricKind.touchId;
    if (!hinge || !touchId || g.frame == UiFrame.phone) {
      return const SizedBox.shrink();
    }
    final owner = ref.watch(ownerCheckPendingProvider);
    return Positioned.fill(
      child: IgnorePointer(
        child: ListenableBuilder(
          listenable: _decisions,
          builder: (context, _) {
            final top = nav.top;
            final pending = owner ||
                (top is VerifyPage && _decisions.isTouchIdPending(top.requestId));
            if (!pending) return const SizedBox.shrink();
            return Stack(
                children: touchIdCuePlaced(g, label: BiometricKind.touchId.label(
                    AppLocalizations.of(context)!)));
          },
        ),
      ),
    );
  }

  // ── Duo spread (INL), iPad ──

  Widget _spread(BuildContext context, FrameGeometry g, HomeNav nav) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final left = g.left!;
    final right = g.right!;
    final strip = g.strip!;
    final pad = MediaQuery.paddingOf(context);
    final bottom = g.size.height - pad.bottom;
    // The pages start under a status bar across the top (iPad, wide
    // windows); the Duo's inner display draws it in the strip (top 0).
    final pageTop = pad.top;
    final stack = nav.stack;
    final top = nav.top;
    final listPage = stack.lastWhere((p) => p.isList, orElse: () => stack.first);
    final unfoldId = _unfoldVerify;
    final detail = top.isList
        ? (unfoldId != null && nav.tab == HomeTab.requests && top is RequestsRoot
            ? VerifyPage(unfoldId)
            : null)
        : top;

    Widget leftPage;
    Widget rightPage;
    const lp = EdgeInsets.fromLTRB(20, 16, 20, 24);
    // §3.5: the right page's content starts 16 from the fold band (x 511
    // at the 40 pt band), however wide a division UIKit measures; the page
    // itself (its fills, the signal band) still starts at the fold line.
    final rp = EdgeInsets.only(
        left: g.fold!.right + DsSize.s16 - right.left, right: DsSize.s16);
    switch (nav.tab) {
      case HomeTab.pin:
        // The PIN section lays out its own inputs | result split.
        return ColoredBox(
          color: c.ground,
          child: Stack(children: [
            // Under a top status bar (iPad) the right page's `page` runs up
            // to the top edge, as on the other tabs.
            if (pageTop > 0)
              Positioned.fromRect(
                rect: Rect.fromLTRB(left.right, 0, g.size.width, pageTop),
                child: ColoredBox(color: c.page),
              ),
            Positioned.fromRect(
              rect: Rect.fromLTRB(
                  g.content.left, pageTop, g.content.right, bottom),
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                removeBottom: true,
                removeRight: true,
                child: PinArea(
                  frame: UiFrame.spread,
                  geometry: g,
                  tool: top is PinToolPage ? top.tool : null,
                  onOpenTool: (t) => top is PinToolPage
                      ? _nav.replaceTop(PinToolPage(t))
                      : _nav.push(PinToolPage(t)),
                  onBack: _back,
                  wipeOnFold: _wipePinOnFold,
                ),
              ),
            ),
            // §4.3 / B44: the strip is `page` on every tab.
            Positioned.fromRect(rect: strip, child: _spreadStrip(l, nav, pad.bottom, c.page)),
          ]),
        );
      case HomeTab.requests:
        final selected = detail is VerifyPage ? detail.requestId : null;
        if (listPage is HistoryPage) {
          final sel = detail is HistoryDetailPage ? detail.requestId : null;
          leftPage = _keptHistory(HistoryList(
            // B43: Back circle 8–52, title 16–41.
            padding: lp.copyWith(top: 8),
            selectedId: sel,
            header: _paneHeader(l, ds, l.histTitle, back: true, more: true),
            onOpen: (id) => _nav.showDetail(HistoryDetailPage(id)),
          ));
          rightPage = detail is HistoryDetailPage
              ? HistoryDetail(
                  requestId: detail.requestId,
                  frame: UiFrame.spread,
                  contentPadding: rp,
                  onWasntMe: () => showSecureAccount(context, ref, anchorPoint: _anchor(g)),
                  onOpenWaiting: (id) => _nav.openVerify(id),
                )
              : _face(rp, const SignalTile(SignalKind.time, size: 48), l.histChooseTitle, null);
        } else {
          leftPage = _requestsList(g,
              header: RequestsHeaderStyle.titled,
              selected: selected,
              padding: lp,
              spread: true);
          final pending = ref.watch(answerableRequestsProvider);
          rightPage = detail is VerifyPage
              ? VerifyView(
                  key: ValueKey('verify_${detail.requestId}'),
                  requestId: detail.requestId,
                  ctx: _verifyCtx(UiFrame.spread, g),
                  contentPadding: rp,
                  dockBottom: 8,
                  // The signal card on the line of the left page's title
                  // (§13 A11: both pages read level).
                  cardTop: lp.top,
                )
              // The faces start on the line of the left page's first block
              // under its header (§13 A10: both pages read level).
              : ValueListenableBuilder<double?>(
                  valueListenable: _spreadBodyTop,
                  builder: (context, top, _) => pending.length >= 2
                      ? _face(rp, const SignalTile(SignalKind.pace, size: 48),
                          l.reqChooseTitle, l.reqChooseBody(pending.length),
                          top: top)
                      // One waiting and none chosen: say so, as the Stand
                      // does; never "Listening" beside a waiting row, and
                      // never opened by itself (RD-49).
                      : pending.length == 1
                          ? _face(rp,
                              const SignalTile(SignalKind.caution, size: 48),
                              l.reqChooseTitle, null,
                              top: top)
                          // Nothing waits: the left page says so and
                          // listens; this one says how (§13 A11).
                          : _face(rp,
                              const GlyphTile(AppGlyph.laptopcomputer,
                                  size: 48),
                              l.reqHowTitle, null,
                              top: top,
                              steps: [l.reqStep1, l.reqStep2, l.reqStep3]),
                );
        }
      case HomeTab.settings:
        final subs = stack.whereType<SettingsSubPage>().toList();
        final shown = subs.isEmpty ? 'security' : subs.last.id;
        // A pushed picker keeps its category marked and has a Back of its
        // own on the right page (R13, §4.3, B43).
        final pushed = subs.length >= 2 || !isSettingsCategory(shown);
        leftPage = SettingsRootView(
          padding: lp,
          frame: UiFrame.spread,
          selectedCategory: settingsCategoryOf(shown),
          onOpen: (id) {
            _nav.popToRoot(HomeTab.settings);
            _nav.push(SettingsSubPage(id));
          },
        );
        rightPage = SettingsDetailView(
          id: shown,
          padding: rp.copyWith(top: 16),
          frame: UiFrame.spread,
          onOpen: (s) => _nav.push(SettingsSubPage(s)),
          onDone: _back,
          onBack: pushed ? _back : null,
        );
    }

    // The left page's content keeps 20 from the fold band (§4: x 20–435).
    final fold = g.fold!;
    final reduce = _reduce(context);
    return ColoredBox(
      color: c.page,
      child: Stack(children: [
        Positioned.fromRect(
          rect: Rect.fromLTRB(
              left.left < strip.left ? 0 : strip.right, 0, left.right, g.size.height),
          child: ColoredBox(color: c.ground),
        ),
        Positioned.fromRect(
          rect: Rect.fromLTRB(left.left, pageTop, fold.left, bottom),
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            removeBottom: true,
            removeLeft: true,
            removeRight: true,
            // §3.8 unfold: the list slides 24 pt out of the seam and fades
            // in over 400 ms (Reduce Motion: the fade only).
            child: AnimatedBuilder(
              animation: _unfold,
              builder: (context, child) {
                final t = Curves.easeOut.transform(_unfold.value);
                return Opacity(
                  opacity: reduce
                      ? math.min(1.0, _unfold.value * DsMotion.unfold.inMilliseconds /
                          DsMotion.reducedFade.inMilliseconds)
                      : t,
                  child: Transform.translate(
                    offset: Offset(reduce ? 0 : (1 - t) * DsMotion.unfoldSlide, 0),
                    child: child,
                  ),
                );
              },
              child: KeyedSubtree(key: ValueKey(listPage), child: leftPage),
            ),
          ),
        ),
        Positioned.fromRect(
          rect: Rect.fromLTRB(right.left, pageTop, right.right, bottom),
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            removeBottom: true,
            removeLeft: true,
            removeRight: true,
            child: _swap(context, detail ?? nav.tab, rightPage),
          ),
        ),
        Positioned.fromRect(rect: strip, child: _spreadStrip(l, nav, pad.bottom, c.page)),
        _cueLayer(g, nav),
      ]),
    );
  }

  Widget _spreadStrip(AppLocalizations l, HomeNav nav, double bottom, Color bg) =>
      ColoredBox(
        color: bg,
        child: _Strip(
          top: 64,
          topLane: const [],
          tabs: StripTabs(
            tabs: _tabs(l),
            selected: nav.tab.index,
            onSelect: (i) => _selectTab(HomeTab.values[i]),
          ),
          // §4.3: the capsule ends at y 649, on the inset (items 469 …).
          bottom: bottom > 0 ? bottom : 20,
        ),
      );

  Widget _paneHeader(AppLocalizations l, Ds ds, String title,
      {bool back = false, bool more = false}) {
    return SizedBox(
      height: 44,
      child: Row(children: [
        if (back) ...[
          GlassCircle(
              glyph: AppGlyph.chevronBackward,
              semanticLabel: l.stripBack,
              semanticsIdentifier: 'btn_back',
              onPressed: _back),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Semantics(header: true, child: Text(title, style: ds.text.title3)),
        ),
        if (more)
          Builder(
            builder: (ctx) => GlassCircle(
              glyph: AppGlyph.ellipsis,
              semanticLabel: l.stripMore,
              onPressed: () => _historyMenu(ctx),
            ),
          ),
      ]),
    );
  }

  /// A status face on a page (§5.23): leading, in the upper third; it
  /// scrolls when large text outgrows the page.
  Widget _face(EdgeInsets pad, Widget tile, String title, String? body,
          {double? top, bool pulse = false, List<String> steps = const []}) =>
      SizedBox.expand(
        child: SingleChildScrollView(
          padding: pad.copyWith(top: top ?? 96, bottom: 24),
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: StatusFace(
                tile: tile,
                title: title,
                subtitle: body,
                pulse: pulse,
                steps: steps),
          ),
        ),
      );

  // The compact frames' last page, for the direction of the next swap.
  Object? _swapTop;
  int _swapDepth = 1;
  HomeTab? _swapTab;
  bool _swapSlide = false;
  bool _swapReverse = false;

  /// A compact page swap (§13 A11): going deeper (a request, History,
  /// a settings page) the new page slides in along the reading axis, going
  /// back it slides the other way (the `animations` package's shared axis,
  /// 300 ms: over before Approve arms); a tab switch or the next request
  /// fades through, opacity only. Motion
  /// off or Reduce Motion: [_swap].
  Widget _compactSwap(BuildContext context, HomeNav nav, Widget child,
      {required Color fill}) {
    final top = nav.top;
    if (!Motion.on(context)) return _swap(context, top, child);
    if (top != _swapTop) {
      final depth = nav.stack.length;
      _swapSlide = _swapTop != null && _swapTab == nav.tab && depth != _swapDepth;
      final back = depth < _swapDepth;
      // The slide follows the reading direction (right to left in Arabic).
      _swapReverse = back != (Directionality.of(context) == TextDirection.rtl);
      _swapTop = top;
      _swapDepth = depth;
      _swapTab = nav.tab;
    }
    return PageTransitionSwitcher(
      duration: DsMotion.sharedAxis,
      reverse: _swapReverse,
      transitionBuilder: _swapSlide ? sharedAxisX(fill) : fadeThroughPage,
      child: KeyedSubtree(key: ValueKey(top), child: child),
    );
  }

  /// A page swap (compact pages, the spread's right page, Stand's read
  /// zone): fade through (§13 A10); the §3.8 cross-fade under Reduce
  /// Motion.
  Widget _swap(BuildContext context, Object id, Widget child) {
    final key = ValueKey(id);
    final on = Motion.on(context);
    return AnimatedSwitcher(
      duration: on
          ? DsMotion.paneThrough
          : (_reduce(context) ? DsMotion.reducedFade : DsMotion.paneSwap),
      transitionBuilder:
          on ? fadeThrough(key) : AnimatedSwitcher.defaultTransitionBuilder,
      child: KeyedSubtree(key: key, child: child),
    );
  }

  // ── Duo inner portrait: Stand / Desk (INP, DESK) ──

  Widget _stand(BuildContext context, FrameGeometry g, HomeNav nav) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final fold = g.fold!;
    final pad = MediaQuery.paddingOf(context);
    final top = nav.top;
    final stack = nav.stack;
    final listPage = stack.lastWhere((p) => p.isList, orElse: () => stack.first);
    final detail = top.isList ? null : top;
    final barTop = pad.top;
    const barH = 52.0;
    final showTabs = top.showsTabs || top is VerifyPage || top is HistoryDetailPage;
    // §4.4: the top bar names the page; pushed pages add Back (B52).
    final title = switch (top) {
      VerifyPage() || RequestsRoot() => l.tabRequests,
      HistoryDetailPage() => l.histTitle,
      SettingsSubPage() => _title(l, top) ?? l.tabSettings,
      _ => _title(l, listPage) ?? l.tabRequests,
    };
    final tabs = StandTopTabs(
      tabs: _tabs(l),
      selected: nav.tab.index,
      onSelect: (i) => _selectTab(HomeTab.values[i]),
    );

    final bar = SizedBox(
      height: barH,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: DsSize.marginStand),
        child: Row(children: [
          if (nav.canPop && top is! VerifyPage) ...[
            GlassCircle(
              glyph: AppGlyph.chevronBackward,
              semanticLabel: l.stripBack,
              semanticsIdentifier: 'btn_back',
              size: DsSize.glassCircleStand,
              onPressed: _back,
            ),
            // §4.4: the title at x 76 (the circle keeps a 44 hit area, A3).
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: ds.text.title3),
            ),
          ),
          // B52: ⋯ (Clear history…) before the tab capsule.
          if (nav.tab == HomeTab.requests && listPage is HistoryPage) ...[
            Builder(
              builder: (ctx) => GlassCircle(
                glyph: AppGlyph.ellipsis,
                semanticLabel: l.stripMore,
                size: DsSize.glassCircleStand,
                onPressed: () => _historyMenu(ctx),
              ),
            ),
            const SizedBox(width: 8),
          ],
          if (showTabs) tabs,
        ]),
      ),
    );

    final foldTop = fold.top - barTop - barH;
    final foldBottom = fold.bottom - barTop - barH;
    final bodyHeight = g.size.height - barTop - barH - pad.bottom;
    const zonePad = EdgeInsets.symmetric(horizontal: DsSize.marginStand);

    Widget body;
    switch (nav.tab) {
      case HomeTab.pin:
        // The PIN area draws its own top bar (Back, title ⌄, Wipe); the tab
        // capsule of its root is the shell's, so the tabs are there in the
        // first frame and whatever the PIN preferences do (GAP-T9-1).
        return Stack(children: [
          ColoredBox(
            color: c.ground,
            child: Padding(
              padding: EdgeInsets.only(top: barTop, bottom: pad.bottom),
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                removeBottom: true,
                child: PinArea(
                  frame: g.frame,
                  geometry: g,
                  tool: top is PinToolPage ? top.tool : null,
                  onOpenTool: (t) => top is PinToolPage
                      ? _nav.replaceTop(PinToolPage(t))
                      : _nav.push(PinToolPage(t)),
                  onBack: _back,
                  wipeOnFold: _wipePinOnFold,
                ),
              ),
            ),
          ),
          if (top is! PinToolPage)
            PositionedDirectional(
              top: barTop,
              end: DsSize.marginStand,
              height: barH,
              child: Center(child: tabs),
            ),
          _cueLayer(g, nav),
        ]);
      case HomeTab.settings:
        // R8: the page keeps out of the fold band in every scroll position
        // (its rows are split into a part above and a part below the band).
        final split = (foldTop: foldTop, foldBottom: foldBottom);
        body = switch (top) {
          SettingsSubPage(:final id) => SettingsDetailView(
              id: id,
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              frame: g.frame,
              standSplit: split,
              onOpen: (sub) => _nav.push(SettingsSubPage(sub)),
              onDone: _back,
            ),
          _ => SettingsRootView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              frame: g.frame,
              standSplit: split,
              onOpen: (id) => _nav.push(SettingsSubPage(id)),
            ),
        };
      case HomeTab.requests:
        final pending = ref.watch(answerableRequestsProvider);
        if (detail is VerifyPage) {
          final others = pending.where((r) => r.id != detail.requestId).toList();
          body = VerifyView(
            key: ValueKey('verify_${detail.requestId}'),
            requestId: detail.requestId,
            ctx: _verifyCtx(g.frame, g,
                alsoWaiting: others.isEmpty
                    ? null
                    : AlsoWaiting(exceptId: detail.requestId, onOpen: _openRequest)),
            contentPadding: zonePad,
            dockBottom: 20,
            standSplit: (foldTop: foldTop, foldBottom: foldBottom),
          );
        } else if (listPage is HistoryPage) {
          body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: foldTop,
              child: detail is HistoryDetailPage
                  ? HistoryDetail(
                      requestId: detail.requestId,
                      frame: g.frame,
                      contentPadding: zonePad,
                      onWasntMe: () =>
                          showSecureAccount(context, ref, anchorPoint: _anchor(g)),
                      onOpenWaiting: (id) => _nav.openVerify(id),
                    )
                  : ColoredBox(
                      color: c.page,
                      child: _face(zonePad, const SignalTile(SignalKind.time, size: 48),
                          l.histChooseBelow, null),
                    ),
            ),
            SizedBox(height: foldBottom - foldTop),
            Expanded(
              child: _keptHistory(HistoryList(
                // B52: the filter track starts 16 below the fold band.
                padding: const EdgeInsets.fromLTRB(
                    24, 16 - DsSegmented.margin, 24, 24),
                selectedId: detail is HistoryDetailPage ? detail.requestId : null,
                onOpen: (id) => _nav.showDetail(HistoryDetailPage(id)),
              )),
            ),
          ]);
        } else {
          final Widget topFace = pending.length >= 2
              ? StatusFace(
                  tile: const SignalTile(SignalKind.pace, size: 48),
                  title: l.reqChooseBelow,
                  subtitle: l.reqChooseBody(pending.length))
              : pending.isEmpty
                  ? const _StandAllClear()
                  : StatusFace(
                      tile: const SignalTile(SignalKind.caution, size: 48),
                      title: l.reqChooseBelow);
          body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: foldTop,
              child: ColoredBox(
                color: c.page,
                // Large text scrolls inside the read zone (GAP-T3-7).
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 16),
                  child: Align(alignment: AlignmentDirectional.topStart, child: topFace),
                ),
              ),
            ),
            SizedBox(height: foldBottom - foldTop),
            Expanded(
              child: _requestsList(g,
                  header: RequestsHeaderStyle.none,
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  emptyFace: false),
            ),
          ]);
        }
    }

    final topBg = nav.tab == HomeTab.requests ? c.page : c.ground;
    return Stack(children: [
      Positioned.fill(child: ColoredBox(color: c.ground)),
      // §4.4: on Requests y 0–475 is `page` down to the fold line (the band's
      // upper half too), the decide zone below it `ground`.
      if (nav.tab == HomeTab.requests)
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: fold.center.dy,
          child: ColoredBox(color: c.page),
        ),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ColoredBox(
          color: topBg,
          child: Column(children: [SizedBox(height: barTop), bar]),
        ),
        SizedBox(
          height: bodyHeight,
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            removeBottom: true,
            child: body,
          ),
        ),
      ]),
      _cueLayer(g, nav),
    ]);
  }

  bool _reduce(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;
}

/// The Duo strip's lanes (§4.2): top lane capsules under the system zone
/// and the tab capsule at the bottom; the hardware lane between them holds
/// only the Touch ID cue, drawn by the shell ([touchIdCuePlaced]). Its
/// surface colour is the caller's.
class _Strip extends StatelessWidget {
  const _Strip({
    required this.top,
    required this.topLane,
    required this.tabs,
    required this.bottom,
  });

  final double top;
  final List<Widget> topLane;
  final Widget? tabs;

  /// The tab capsule's distance from the window's bottom edge.
  final double bottom;

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      Positioned(
        top: top,
        left: 0,
        right: 0,
        child: Column(children: [
          for (var i = 0; i < topLane.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            topLane[i],
          ],
        ]),
      ),
      if (tabs != null)
        Positioned(
          left: 0,
          right: 0,
          bottom: bottom,
          child: Center(child: tabs),
        ),
    ]);
  }
}

/// A [ScrollController] whose next scroll view starts where the last one
/// was: the lists keep their offset across fold, unfold and rotation, where
/// each frame builds its own scroll view (§8.2).
class KeptScrollController extends ScrollController {
  KeptScrollController() {
    addListener(_track);
  }

  double _kept = 0;

  void _track() {
    if (hasClients) _kept = positions.last.pixels;
  }

  @override
  ScrollPosition createScrollPosition(ScrollPhysics physics,
          ScrollContext context, ScrollPosition? oldPosition) =>
      ScrollPositionWithSingleContext(
        physics: physics,
        context: context,
        initialPixels: _kept,
        keepScrollOffset: keepScrollOffset,
        oldPosition: oldPosition,
        debugLabel: debugLabel,
      );
}

/// B51: the Stand's all-clear read zone — status face, the watch line with
/// "Check now" and the weekly line (§5.13, §6).
class _StandAllClear extends ConsumerWidget {
  const _StandAllClear();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      SecondTick(builder: (context) => _build(context, ref));

  Widget _build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final watch = ref.watch(requestsWatchProvider);
    final now = ref.watch(signalClockProvider)();
    final week = ref.watch(weeklyStatsProvider);
    final checking = watch.checking && watch.lastChecked == null;
    final session = ref.watch(sessionProvider).valueOrNull;
    final host =
        session == null ? '' : Uri.tryParse(session.serverUrl)?.host ?? '';
    // As the list's header: never claim a check that did not happen. No
    // account line on the Stand names the host, so the watch line does
    // (§6 "Listening · vault.example.com · 12 s ago", board B51); only the
    // spread's header drops it (§9.6).
    final line = watch.offline
        ? (watch.lastChecked == null
            ? l.reqOfflineNoCheck
            : l.reqOffline(agoText(l, watch.lastChecked, now)))
        : checking
            ? l.reqChecking
            : l.reqListening(ltr(host), agoText(l, watch.lastChecked, now));
    final tone = watch.offline ? c.caution : c.label2;
    // B51: the watch line 244–262 with "Check now" at its trailing end (the
    // control keeps its 44 hit area, A3), the weekly line 266–284 under it.
    final watchLine = Row(children: [
      if (checking)
        const DsSpinner(size: 14)
      else if (watch.offline)
        Glyph(AppGlyph.wifiSlash, size: 14, color: tone)
      else
        LiveGlyph(child: Glyph(AppGlyph.radiowaves, size: 14, color: tone)),
      const SizedBox(width: 6),
      // One line: a long host is cut, never pushed into the weekly line.
      Expanded(
        child: Text(line,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ds.text.footnote.copyWith(color: tone)),
      ),
      const SizedBox(width: 8),
      DsButton.text(
        label: watch.offline ? l.reqTryAgain : l.reqCheckNow,
        onPressed: () => ref.read(authRequestsProvider.notifier).refresh(),
        semanticsIdentifier: 'btn_refresh',
      ),
    ]);
    final weekly = week.isEmpty
        ? null
        : Text(l.reqWeekly(week.approved, week.denied, week.expired),
            style: ds.text.footnote.copyWith(color: c.label2));
    // Larger text: the lines stack instead of sharing the control's height.
    final roomy = MediaQuery.textScalerOf(context).scale(1) > 1;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StatusFace(
          tile: const SignalTile(SignalKind.neutral, size: 48),
          title: l.reqEmptyTitle,
          subtitle: l.reqEmptyBody,
          measure: double.infinity,
          pulse: !watch.offline && !checking,
        ),
        if (roomy || weekly == null) ...[
          watchLine,
          if (weekly != null) weekly,
        ] else
          Stack(children: [
            Padding(
              padding: const EdgeInsets.only(top: DsSize.hit - 10),
              child: weekly,
            ),
            watchLine,
          ]),
      ],
    );
  }
}
