// The signed-in app (DESIGN.md §1, §4, §8): three tabs drawn in five frames.
// Navigation state (homeNavProvider), the decision controller and the typed
// words live here, above the frame switch, so fold / unfold / rotation only
// redraw the same state ("the right page wins", §8.2).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart' show wipePinOnFoldProvider;
import '../../demo_runtime.dart';
import '../../l10n/app_localizations.dart';
import '../../layout/adaptive.dart';
import '../../models/auth_request.dart';
import '../../providers/auth_requests_provider.dart';
import '../../services/link_service.dart' show openPendingRequestedProvider;
import '../../providers/verify_state.dart';
import '../../screens/pin/pin_section.dart' show pinTabVisible;
import '../../services/privacy_service.dart';
import '../../theme/ds.dart';
import '../frame.dart';
import '../haptics.dart';
import '../kit/controls.dart';
import '../kit/faces.dart';
import '../kit/nav.dart';
import '../kit/overlays.dart';
import '../kit/signal.dart';
import '../kit/surface.dart';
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
  late final HomeNavNotifier _nav;
  late final PrivacyService _privacy;
  bool _pinSecureHeld = false;

  // What re-arms the decision guard (DUO-23).
  Size? _lastSize;
  UiFrame? _lastFrame;
  TextScaler? _lastScaler;
  Brightness? _lastBrightness;
  bool? _lastKeyboard;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Read once: `ref` must not be used in dispose().
    _requests = ref.read(authRequestsProvider.notifier);
    _nav = ref.read(homeNavProvider.notifier);
    _privacy = ref.read(privacyServiceProvider);
    _decisions = DecisionController(ref: ref, vsync: this);
    // Polling + refresh burst on unlock (R3).
    _requests.resume();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openPendingIfAsked();
      _openDemoStartTab();
      _syncPinVisibility();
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
    if (_pinSecureHeld) unawaited(_privacy.setSecureScreen(false));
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
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A fold, unfold, rotation, resize, text-size, theme or keyboard change
    // moves the buttons: a tap aimed at the old layout must not land on the
    // new one.
    final size = MediaQuery.sizeOf(context);
    final frame = frameFor(AdaptiveScope.of(context));
    final scaler = MediaQuery.textScalerOf(context);
    final brightness = Theme.of(context).brightness;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (_lastSize != null &&
        (size != _lastSize ||
            frame != _lastFrame ||
            scaler != _lastScaler ||
            brightness != _lastBrightness ||
            keyboard != _lastKeyboard)) {
      _decisions.disarm();
    }
    _lastSize = size;
    _lastFrame = frame;
    _lastScaler = scaler;
    _lastBrightness = brightness;
    _lastKeyboard = keyboard;
  }

  /// DUO-58 / RD-49: an outside entry opens Requests, and Verify when exactly
  /// one request waits. Only on open events; never answers anything.
  void _openPendingIfAsked() {
    if (!mounted || !ref.read(openPendingRequestedProvider)) return;
    ref.read(openPendingRequestedProvider.notifier).state = false;
    final requests = ref.read(authRequestsProvider).valueOrNull ?? const [];
    if (requests.length == 1) {
      _nav.openVerify(requests.single.id);
      _decisions.disarm();
    } else {
      _nav.selectTab(HomeTab.requests);
      _nav.popToRoot(HomeTab.requests);
    }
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
      case DemoStartTab.settings:
        _nav.selectTab(HomeTab.settings);
    }
    _syncPinVisibility();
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
    if (ref.read(homeNavProvider).tab == t) {
      _nav.popToRoot(t);
    } else {
      Haptics.selection();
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

  void _back() {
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
    final choice = await showDsMenu<int>(anchorContext,
        anchor: dsAnchorRect(anchorContext),
        items: [DsMenuItem(l.histClear, 1, destructive: true)]);
    if (choice != 1 || !mounted) return;
    final ok = await showDsActionSheet<bool>(context,
        title: l.histClearTitle,
        message: l.histClearBody,
        actions: [DsSheetAction(l.histClearAction, true, destructive: true)],
        cancelLabel: l.cancel);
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
    });
    ref.listen(homeNavProvider.select((n) => n.tab), (_, __) => _syncPinVisibility());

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
    final waiting = (ref.watch(authRequestsProvider).valueOrNull ?? const []).length;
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
      String? selected, EdgeInsets? padding, bool emptyFace = true}) =>
      RequestsList(
        header: header,
        selectedId: selected,
        emptyFace: emptyFace,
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
      HistoryPage() => HistoryList(
          padding: pad,
          onOpen: (id) => _nav.push(HistoryDetailPage(id)),
        ),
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

    final pending = ref.watch(authRequestsProvider).valueOrNull ?? const [];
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

    final content = _compactPage(context, g, top,
        pad: EdgeInsets.fromLTRB(16, 8, 16, bottomPad),
        dockBottom: pad.bottom > 0 ? 8 : 16);

    return ColoredBox(
      color: bg,
      child: Stack(children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
              child: AnimatedSwitcher(
                duration: _reduce(context) ? DsMotion.reducedFade : DsMotion.paneSwap,
                child: KeyedSubtree(key: ValueKey(top), child: content),
              ),
            ),
          ),
        ]),
        if (tabs) ...[
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 96 + 32,
            child: Align(
              alignment: Alignment.topCenter,
              child: ScrollEdge(background: bg),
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
    final touchPending = top is VerifyPage && _decisions.isTouchIdPending(top.requestId);

    final page = _compactPage(context, g, top,
        pad: EdgeInsets.fromLTRB(16, title == null ? 12 : 4, 16, 16),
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
            child: AnimatedSwitcher(
              duration: _reduce(context) ? DsMotion.reducedFade : DsMotion.paneSwap,
              child: KeyedSubtree(key: ValueKey(top), child: content),
            ),
          ),
        ),
        // The strip: same surface as the page it serves (§4.2).
        Positioned.fromRect(
          rect: strip,
          child: ListenableBuilder(
            listenable: _decisions,
            builder: (context, _) => _Strip(
              top: g.stripTop,
              topLane: topLane,
              cue: touchPending,
              cueLabel: 'Touch ID',
              tabs: showTabs
                  ? StripTabs(
                      tabs: _tabs(l),
                      selected: nav.tab.index,
                      onSelect: (i) => _selectTab(HomeTab.values[i]),
                    )
                  : null,
              bottom: pad.bottom,
            ),
          ),
        ),
      ]),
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
    final stack = nav.stack;
    final top = nav.top;
    final listPage = stack.lastWhere((p) => p.isList, orElse: () => stack.first);
    final detail = top.isList ? null : top;

    Widget leftPage;
    Widget rightPage;
    const lp = EdgeInsets.fromLTRB(20, 16, 20, 24);
    final rp = const EdgeInsetsDirectional.only(start: 36, end: 16)
        .resolve(TextDirection.ltr);
    switch (nav.tab) {
      case HomeTab.pin:
        // The PIN section lays out its own inputs | result split.
        return ColoredBox(
          color: c.ground,
          child: Stack(children: [
            Positioned.fromRect(
              rect: Rect.fromLTRB(g.content.left, 0, g.content.right, bottom),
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
            Positioned.fromRect(rect: strip, child: _spreadStrip(l, nav, pad.bottom, c.ground)),
          ]),
        );
      case HomeTab.requests:
        final selected = detail is VerifyPage ? detail.requestId : null;
        if (listPage is HistoryPage) {
          final sel = detail is HistoryDetailPage ? detail.requestId : null;
          leftPage = HistoryList(
            padding: lp,
            selectedId: sel,
            header: _paneHeader(l, ds, l.histTitle, back: true, more: true),
            onOpen: (id) => _nav.showDetail(HistoryDetailPage(id)),
          );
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
              header: RequestsHeaderStyle.titled, selected: selected, padding: lp);
          final pending = ref.watch(authRequestsProvider).valueOrNull ?? const [];
          rightPage = detail is VerifyPage
              ? VerifyView(
                  key: ValueKey('verify_${detail.requestId}'),
                  requestId: detail.requestId,
                  ctx: _verifyCtx(UiFrame.spread, g),
                  contentPadding: rp,
                  dockBottom: 8,
                )
              : pending.length >= 2
                  ? _face(rp, const SignalTile(SignalKind.pace, size: 48),
                      l.reqChooseTitle, l.reqChooseBody(pending.length))
                  : _face(rp, const SignalTile(SignalKind.neutral, size: 48),
                      l.reqListeningTitle, l.reqEmptyBody);
        }
      case HomeTab.settings:
        final sub = detail is SettingsSubPage ? detail.id : 'security';
        leftPage = SettingsRootView(
          padding: lp,
          frame: UiFrame.spread,
          selectedCategory: sub,
          onOpen: (id) => _nav.showDetail(SettingsSubPage(id)),
        );
        rightPage = SettingsDetailView(
          id: sub,
          padding: rp.copyWith(top: 16),
          frame: UiFrame.spread,
          onOpen: (s) => _nav.push(SettingsSubPage(s)),
          onDone: _back,
        );
    }

    return ColoredBox(
      color: c.page,
      child: Stack(children: [
        Positioned.fromRect(
          rect: Rect.fromLTRB(0, 0, left.right, g.size.height),
          child: ColoredBox(color: c.ground),
        ),
        Positioned.fromRect(
          rect: Rect.fromLTRB(left.left, 0, left.right, bottom),
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            removeBottom: true,
            removeLeft: true,
            removeRight: true,
            child: KeyedSubtree(key: ValueKey(listPage), child: leftPage),
          ),
        ),
        Positioned.fromRect(
          rect: Rect.fromLTRB(right.left, 0, right.right, bottom),
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            removeBottom: true,
            removeLeft: true,
            removeRight: true,
            child: AnimatedSwitcher(
              duration: _reduce(context) ? DsMotion.reducedFade : DsMotion.paneSwap,
              child: KeyedSubtree(key: ValueKey(detail ?? nav.tab), child: rightPage),
            ),
          ),
        ),
        Positioned.fromRect(rect: strip, child: _spreadStrip(l, nav, pad.bottom, c.page)),
      ]),
    );
  }

  Widget _spreadStrip(AppLocalizations l, HomeNav nav, double bottom, Color bg) =>
      ColoredBox(
        color: bg,
        child: ListenableBuilder(
          listenable: _decisions,
          builder: (context, _) {
            final top = nav.top;
            return _Strip(
              top: 64,
              topLane: const [],
              cue: top is VerifyPage && _decisions.isTouchIdPending(top.requestId),
              cueLabel: 'Touch ID',
              tabs: StripTabs(
                tabs: _tabs(l),
                selected: nav.tab.index,
                onSelect: (i) => _selectTab(HomeTab.values[i]),
              ),
              bottom: bottom,
            );
          },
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

  Widget _face(EdgeInsets pad, Widget tile, String title, String? body) => Padding(
        padding: pad.copyWith(top: 96),
        child: Align(
          alignment: AlignmentDirectional.topStart,
          child: StatusFace(tile: tile, title: title, subtitle: body),
        ),
      );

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
    final title = switch (top) {
      VerifyPage() || RequestsRoot() => l.tabRequests,
      HistoryDetailPage() => l.histTitle,
      _ => _title(l, listPage) ?? l.tabRequests,
    };

    final bar = SizedBox(
      height: barH,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Row(children: [
          if (nav.canPop && top is! VerifyPage) ...[
            GlassCircle(
              glyph: AppGlyph.chevronBackward,
              semanticLabel: l.stripBack,
              semanticsIdentifier: 'btn_back',
              size: DsSize.glassCircleStand,
              onPressed: _back,
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Semantics(header: true, child: Text(title, style: ds.text.title3)),
          ),
          if (showTabs)
            StandTopTabs(
              tabs: _tabs(l),
              selected: nav.tab.index,
              onSelect: (i) => _selectTab(HomeTab.values[i]),
            ),
        ]),
      ),
    );

    final foldTop = fold.top - barTop - barH;
    final foldBottom = fold.bottom - barTop - barH;
    final bodyHeight = g.size.height - barTop - barH - pad.bottom;
    const zonePad = EdgeInsets.symmetric(horizontal: 24);

    Widget body;
    switch (nav.tab) {
      case HomeTab.pin:
        // The PIN area draws its own top bar (Back, title ⌄, Wipe; the tab
        // capsule on its root).
        return ColoredBox(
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
                standTabs: StandTopTabs(
                  tabs: _tabs(l),
                  selected: nav.tab.index,
                  onSelect: (i) => _selectTab(HomeTab.values[i]),
                ),
              ),
            ),
          ),
        );
      case HomeTab.settings:
        body = _compactPage(context, g, top,
            pad: const EdgeInsets.fromLTRB(24, 8, 24, 24), dockBottom: 20);
      case HomeTab.requests:
        final pending = ref.watch(authRequestsProvider).valueOrNull ?? const [];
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
                      onWasntMe: () => showSecureAccount(context, ref),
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
              child: HistoryList(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                selectedId: detail is HistoryDetailPage ? detail.requestId : null,
                onOpen: (id) => _nav.showDetail(HistoryDetailPage(id)),
              ),
            ),
          ]);
        } else {
          final topFace = pending.length >= 2
              ? StatusFace(
                  tile: const SignalTile(SignalKind.pace, size: 48),
                  title: l.reqChooseBelow,
                  subtitle: l.reqChooseBody(pending.length))
              : pending.isEmpty
                  ? StatusFace(
                      tile: const SignalTile(SignalKind.neutral, size: 48),
                      title: l.reqEmptyTitle,
                      subtitle: l.reqEmptyBody)
                  : StatusFace(
                      tile: const SignalTile(SignalKind.caution, size: 48),
                      title: l.reqChooseBelow);
          body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: foldTop,
              child: ColoredBox(
                color: c.page,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 0),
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
    return ColoredBox(
      color: c.ground,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
    );
  }

  bool _reduce(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;
}

/// The Duo strip's three lanes (§4.2): top lane capsules under the system
/// zone, the hardware lane with the Touch ID cue, the tab capsule at the
/// bottom. Its surface colour is the caller's.
class _Strip extends StatelessWidget {
  const _Strip({
    required this.top,
    required this.topLane,
    required this.cue,
    required this.cueLabel,
    required this.tabs,
    required this.bottom,
  });

  final double top;
  final List<Widget> topLane;
  final bool cue;
  final String cueLabel;
  final Widget? tabs;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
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
        if (cue) ...[
          // The cue sits on the hardware edge beside the side button [U].
          const Positioned(right: 0, top: 300, child: TouchIdCue()),
          Positioned(
            left: 0,
            right: 6,
            top: 304,
            child: Center(child: TouchIdCueLabel(label: cueLabel)),
          ),
        ],
        if (tabs != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: bottom > 0 ? bottom + 4 : 25,
            child: Center(child: tabs),
          ),
      ]);
    });
  }
}
