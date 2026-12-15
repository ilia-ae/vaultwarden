import 'dart:async';
import 'dart:math' as math;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app.dart';
import '../demo_runtime.dart';
import '../glass.dart';
import '../l10n/app_localizations.dart';
import '../layout/adaptive.dart';
import '../layout/panes.dart';
import '../models/auth_request.dart';
import '../models/server_environment.dart';
import '../providers/auth_requests_provider.dart';
import '../providers/service_providers.dart';
import '../providers/session_provider.dart';
import '../services/biometric_service.dart' show BiometricAlerts;
import '../services/duo_geometry.dart';
import '../services/link_service.dart';
import '../services/live_activity_service.dart';
import '../services/privacy_service.dart';
import '../services/settings_sync.dart';
import '../utils/error_formatter.dart';
import '../widgets/auth_request_card.dart';
import '../widgets/client_cert_section.dart';
import '../widgets/cloud_account_delete_button.dart';
import '../widgets/control_id.dart';
import '../widgets/decision_guard.dart';
import '../widgets/device_icon.dart';
import '../widgets/server_selector.dart';
import '../widgets/glass_side_rail.dart';
import '../widgets/glass_top_bar.dart';
import '../widgets/option_pills.dart';
import '../widgets/segmented_tabs.dart';
import '../widgets/verify_pane.dart';
import 'pin/pin_section.dart';
import 'pin/pin_widgets.dart' show PinSwitchRow;
import '../theme/app_tokens.dart';

/// What the Vault tab shows, switched by the segmented tabs at its top.
enum VaultView { pending, history }

/// Where the requests screen opens in a demo build (`DEMO_TAB`, see
/// [demoStartTab]); taken once: the screen clears it when it got there.
final demoStartTabProvider =
    StateProvider<DemoStartTab?>((ref) => demoStartTab);

/// The main screen: a Vault tab (login-with-device requests, with its
/// Pending/History segmented tabs) and the PIN tools tab.
///
/// On a phone (and the iPhone Duo's outer display) the Vault tab is one
/// list of request cards. In the two-pane tiers ([AdaptiveScope]) it is a
/// list and a Verify pane on either side of the fold — side by side in
/// landscape (mirrored in RTL), "read on top, decide below" in portrait —
/// and the PIN tools put their result beside (or under) their inputs.
///
/// The selected request is this screen's own state, not a provider: a lock
/// unmounts the screen and so clears it. It never moves to another request
/// by itself; a selected request that disappears shows "No longer pending"
/// without buttons. Approve and Deny take no taps for [kDecisionGuard]
/// after the tier, the window size or the selection changed.
///
/// Approve also needs a fresh biometric check, unless the user turned that
/// off (plan DUO-69), and is unavailable while the screen is being captured
/// or mirrored ([ApproveBlock], DUO-66). Deny needs neither.
/// Whether Approve's biometric check can show its prompt on this device
/// (biometrics enrolled and not locked out). Re-read when the app comes
/// back (Settings may have changed it meanwhile).
final approvePromptAvailableProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(biometricServiceProvider).isAvailable(),
);

class RequestsScreen extends ConsumerStatefulWidget {
  const RequestsScreen({super.key});

  @override
  ConsumerState<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends ConsumerState<RequestsScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  String? _loadingRequestId;
  late final TabController _tabController =
      TabController(length: 2, vsync: this);

  /// Index of the Vault tab (the requests, first and default).
  static const _vaultTab = 0;

  /// Index of the PIN tools tab (2nd tab, inside the unlock shell).
  static const _pinTab = 1;
  int _tabIndex = _vaultTab;

  /// The Vault tab's segment. Kept here, not in the tab's page, so it survives
  /// a visit to the PIN tab (the page itself is not kept alive); a new
  /// screen (unlock, next launch) starts on Pending.
  VaultView _vaultView = VaultView.pending;

  /// Keeps the Vault picker's state (its gliding droplet) while the list
  /// under it is swapped: Pending and History are different lists, each
  /// with the picker as its first item.
  final _vaultPickerKey = GlobalKey(debugLabel: 'vault_picker');

  /// The Vault and PIN pages keep their state (selection, scroll, PIN
  /// values) when a resize moves them to another layout.
  final _vaultKey = GlobalKey(debugLabel: 'vault_tab');
  final _pinKey = GlobalKey(debugLabel: 'pin_section');

  /// The request selected for the Verify pane (two-pane tiers), and its
  /// last known state, shown as "No longer pending" once it is gone.
  String? _selectedRequestId;
  AuthRequest? _selectedSnapshot;

  /// Approve/Deny ignore taps for a moment after a layout or selection
  /// change (DUO-23).
  final _decisions = DecisionGuard();
  Size? _lastSize;
  LayoutTier? _lastTier;
  EdgeInsets? _lastContentPadding;
  AppStyle? _lastStyle;
  TextScaler? _lastTextScaler;

  /// Whether this screen holds a FLAG_SECURE request for the PIN tab.
  bool _pinSecureHeld = false;
  late final PrivacyService _privacy = ref.read(privacyServiceProvider);

  /// The screen is being recorded, mirrored or AirPlayed (iOS): Approve is
  /// unavailable meanwhile (DUO-66).
  bool _captured = false;
  StreamSubscription<PrivacyEvent>? _privacyEvents;

  /// An approval is waiting for its biometric check (DUO-69).
  bool _confirming = false;

  /// Read once: `ref` must not be used in dispose().
  late final AuthRequestsNotifier _requests =
      ref.read(authRequestsProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tabController.addListener(_onTabChanged);
    _tabController.animation!.addListener(_onTabChanged);
    // Start polling + refresh burst on unlock (the provider's first build
    // already connected the hub and is fetching — no second connect).
    _requests.resume();
    _privacyEvents = _privacy.events.listen(_onPrivacyEvent);
    // An entry from outside asked for Pending (DUO-58); it locked the app,
    // so this is the screen's first appearance after the unlock.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openPendingIfAsked();
      _openDemoStartTab();
    });
  }

  /// Screenshot builds (`DEMO_TAB`): open the tab, view or Settings asked
  /// for, once.
  void _openDemoStartTab() {
    if (!mounted) return;
    final tab = ref.read(demoStartTabProvider);
    if (tab == null) return;
    ref.read(demoStartTabProvider.notifier).state = null;
    switch (tab) {
      case DemoStartTab.vault:
      case DemoStartTab.settings:
        _tabController.index = _vaultTab;
        setState(() => _vaultView = VaultView.pending);
      case DemoStartTab.history:
        _tabController.index = _vaultTab;
        setState(() => _vaultView = VaultView.history);
      case DemoStartTab.pin:
        _tabController.index = _pinTab;
    }
    if (tab == DemoStartTab.settings) _showSettings();
  }

  void _onPrivacyEvent(PrivacyEvent event) {
    if (!mounted) return;
    if (event case CaptureChanged(:final captured) when captured != _captured) {
      // The buttons change under the finger: wait again before acting.
      _decisions.disarm();
      setState(() => _captured = captured);
    }
  }

  /// DUO-58: Vault › Pending, and the request selected when it is the only
  /// one (two-pane tiers). Never answers anything.
  void _openPendingIfAsked() {
    if (!mounted || !ref.read(openPendingRequestedProvider)) return;
    ref.read(openPendingRequestedProvider.notifier).state = false;
    if (_tabController.index != _vaultTab) _tabController.index = _vaultTab;
    final requests = ref.read(authRequestsProvider).valueOrNull;
    final only =
        requests != null && requests.length == 1 ? requests.single : null;
    setState(() {
      _vaultView = VaultView.pending;
      if (only != null && only.id != _selectedRequestId) {
        _selectedRequestId = only.id;
        _decisions.disarm();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A fold, unfold, rotation or Split View resize moves the buttons:
    // a tap aimed at the old layout must not land on the new one.
    // So does a side rail that comes, goes or changes the content's width.
    final size = MediaQuery.sizeOf(context);
    final layout = AdaptiveScope.of(context);
    final tier = layout.tier;
    final content = layout.contentPadding;
    // A style change (here or synced from another device) or a text-size
    // change moves them too: Daylight stacks Approve above Deny where the
    // other styles put them side by side.
    final style = AppTokens.of(context).style;
    final textScaler = MediaQuery.textScalerOf(context);
    if (_lastSize != null &&
        (size != _lastSize ||
            tier != _lastTier ||
            content != _lastContentPadding ||
            style != _lastStyle ||
            textScaler != _lastTextScaler)) {
      _decisions.disarm();
    }
    _lastSize = size;
    _lastTier = tier;
    _lastContentPadding = content;
    _lastStyle = style;
    _lastTextScaler = textScaler;
  }

  void _select(String requestId) {
    if (requestId == _selectedRequestId) return;
    HapticFeedback.selectionClick();
    _decisions.disarm();
    setState(() => _selectedRequestId = requestId);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tabController.animation!.removeListener(_onTabChanged);
    _tabController.removeListener(_onTabChanged);
    // Locked or logged out: stop polling and the WebSocket (R3).
    _requests.pause();
    _tabController.dispose();
    _decisions.dispose();
    unawaited(_privacyEvents?.cancel());
    if (_pinSecureHeld) unawaited(_privacy.setSecureScreen(false));
    super.dispose();
  }

  /// Title/actions follow the selected tab; FLAG_SECURE is on while any part
  /// of the PIN tab is on screen (including mid-swipe).
  void _onTabChanged() {
    final index = _tabController.index;
    final pinVisible =
        index == _pinTab || _tabController.animation!.value > _pinTab - 1;
    if (pinVisible != _pinSecureHeld) {
      _pinSecureHeld = pinVisible;
      unawaited(_privacy.setSecureScreen(pinVisible));
      pinTabVisible.value = pinVisible; // leaving the tab wipes it
    }
    if (index != _tabIndex) setState(() => _tabIndex = index);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _requests.pause();
    } else if (state == AppLifecycleState.resumed) {
      _requests.resume();
      ref.invalidate(approvePromptAvailableProvider);
    }
  }

  /// DUO-69: a fresh biometric check right before an approval is sent,
  /// unless the user turned it off. False (with a message saying nothing was
  /// sent) when it fails, is cancelled or biometrics are unavailable.
  ///
  /// The demo (screenshots, the tester demo) skips it: it has no real key
  /// and its requests reach no server.
  Future<bool> _confirmApproval() async {
    if (demoActive || ref.read(runtimeDemoScopeProvider)) return true;
    if (!ref.read(approveBiometricProvider)) return true;
    final l = AppLocalizations.of(context)!;
    final biometric = ref.read(biometricServiceProvider);
    String? failure;
    try {
      if (!await biometric.isAvailable()) {
        // local_auth cannot tell a lockout (too many tries) from a device
        // without biometric hardware: both read "unavailable" while the
        // passcode still works. With a passcode, say how to clear a
        // lockout instead of pushing the user to turn the protection off;
        // without one, biometrics cannot be set up at all.
        failure = await biometric.isDeviceSupported()
            ? l.approveBiometricLockedOut
            : l.approveBiometricUnavailable;
      } else if (await biometric.authenticate(
        reason: l.approveBiometricReason,
        alerts: _biometricAlerts(l),
      )) {
        return true;
      }
    } catch (_) {
      // Cancelled, locked out, not enrolled: nothing is sent.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failure ?? l.approveBiometricFailed)),
      );
    }
    return false;
  }

  Future<void> _approve(String requestId) async {
    if (!_decisions.armed || _captured || _confirming) return;
    final split = AdaptiveScope.of(context).isSplit;
    HapticFeedback.lightImpact();
    setState(() => _loadingRequestId = requestId);
    try {
      _confirming = true;
      final confirmed = await _confirmApproval();
      _confirming = false;
      // Locked, captured or gone meanwhile: nothing is sent.
      if (!confirmed || !mounted || _captured) return;
      final requests = ref.read(authRequestsProvider).value ?? [];
      final request = requests.firstWhere((r) => r.id == requestId);
      await ref.read(authRequestsProvider.notifier).approve(request);
      // The Verify pane ends the approval with its check mark.
      if (split) HapticFeedback.mediumImpact();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(AppLocalizations.of(context)!.requestApproved)),
        );
      }
    } catch (e) {
      if (mounted) {
        final l = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l.approveFailedMessage(formatError(e, l))),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      _confirming = false;
      if (mounted) setState(() => _loadingRequestId = null);
    }
  }

  Future<void> _deny(String requestId) async {
    if (!_decisions.armed) return;
    HapticFeedback.lightImpact();
    setState(() => _loadingRequestId = requestId);
    try {
      final requests = ref.read(authRequestsProvider).value ?? [];
      final request = requests.firstWhere((r) => r.id == requestId);
      await ref.read(authRequestsProvider.notifier).deny(request);
    } catch (e) {
      if (mounted) {
        final l = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l.denyFailedMessage(formatError(e, l))),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingRequestId = null);
    }
  }

  Future<void> _logout() async {
    // The Settings sheet can outlive this screen (session ended meanwhile).
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context)!.logoutTitle),
        content: Text(
          AppLocalizations.of(context)!.logoutConfirmation,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(AppLocalizations.of(context)!.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(AppLocalizations.of(context)!.logout),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(sessionProvider.notifier).logout();
    }
  }

  void _showSettings() {
    // Two panes: a side panel over the second pane, clear of the fold —
    // a bottom sheet would run across it.
    if (AdaptiveScope.of(context).isSplit) {
      Navigator.of(context, rootNavigator: true).push(_SettingsPanelRoute(
        barrierLabel:
            MaterialLocalizations.of(context).modalBarrierDismissLabel,
        instant: MediaQuery.disableAnimationsOf(context),
        barrierColor: AppTokens.of(context).palette.panelBarrier,
        onLogout: _logout,
      ));
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent, // let the glass show through
      builder: (context) => DraggableScrollableSheet(
        // Open tall enough that all settings are visible without dragging.
        initialChildSize: 0.92,
        minChildSize: 0.4,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scrollController) => ChromeSurface(
          clipBehavior: Clip.antiAlias,
          settings: AppTokens.of(context).chrome.overlayGlass,
          child: _SettingsSheet(
            onLogout: _logout,
            scrollController: scrollController,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final layout = AdaptiveScope.of(context);
    // A request that appears, disappears or moves can put a different one
    // under the finger (a card built anew where another just was): the
    // buttons wait again, in every layout. A first load after the spinner
    // or an error counts too (no previous list = an empty one).
    ref.listen<AsyncValue<List<AuthRequest>>>(authRequestsProvider,
        (prev, next) {
      final after = next.valueOrNull?.map((r) => r.id).toList();
      if (after == null || after.isEmpty) return;
      final before =
          prev?.valueOrNull?.map((r) => r.id).toList() ?? const <String>[];
      if (!listEquals(before, after)) _decisions.disarm();
    });
    // The style setting changes the buttons' layout before the theme
    // reaches this screen (cloud sync can switch it under the finger).
    ref.listen<AppStyle>(appStyleProvider, (_, __) => _decisions.disarm());
    ref.listen<bool>(openPendingRequestedProvider, (_, asked) {
      if (asked) {
        WidgetsBinding.instance
            .addPostFrameCallback((_) => _openPendingIfAsked());
      }
    });
    AuthRequest? selected;
    AuthRequest? vanished;
    if (layout.isSplit) {
      final requests = ref.watch(authRequestsProvider).valueOrNull;
      if (requests != null) {
        if (_selectedRequestId == null && requests.isNotEmpty) {
          // The first request is shown when nothing is selected yet. Later
          // the selection never moves by itself (see the class comment).
          // Also on the first frame: on unlock the cached list is already
          // there while the Verify pane is still fading in.
          _selectedRequestId = requests.first.id;
          _decisions.disarm();
        }
        for (final r in requests) {
          if (r.id == _selectedRequestId) selected = r;
        }
        if (selected != null) {
          _selectedSnapshot = selected;
        } else if (_selectedRequestId != null) {
          vanished = _selectedSnapshot;
        }
      }
    }
    final rail = layout.rail;
    // Demo-only: a '+' to inject fresh incoming requests into the list —
    // only where that list is, Vault › Pending; not in store screenshots.
    final showFab = demoActive &&
        !storeScreenshotBuild &&
        _tabIndex == _vaultTab &&
        _vaultView == VaultView.pending;
    final demoFab = showFab
        ? Semantics(
            identifier: 'btn_add_demo',
            child: FloatingActionButton(
              heroTag: 'demo_add',
              tooltip: l.demoAddRequest,
              // Neutral: the accent is kept for Approve.
              backgroundColor:
                  Theme.of(context).colorScheme.surfaceContainerHighest,
              foregroundColor: Theme.of(context).colorScheme.onSurface,
              onPressed: () =>
                  ref.read(authRequestsProvider.notifier).addDemoRequest(),
              child: const Icon(Icons.add),
            ),
          )
        : null;
    final scaffold = Scaffold(
      // Content scrolls UNDER the glass bar — the bar refracts it.
      extendBodyBehindAppBar: true,
      appBar: GlassTopBar(
        title: _tabIndex == _pinTab ? l.pinTitle : l.authRequestsTitle,
        controller: _tabController,
        tabs: [l.vaultTab, l.pinTab],
        tabIdentifiers: const ['tab_vault', 'tab_pin'],
        // The iPhone Duo's vertical bar: tabs and actions on the side rail.
        navigationOnRail: rail != null,
        actions: [
          if (_tabIndex != _pinTab)
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: () =>
                  ref.read(authRequestsProvider.notifier).refresh(),
            ),
          Semantics(
            identifier: 'btn_open_settings',
            child: IconButton(
              icon: const Icon(Icons.settings),
              onPressed: () => _showSettings(),
            ),
          ),
        ],
      ),
      // One pane: Material's corner. Two panes: in the list's pane
      // ([_VaultTab.listFab]), never over Verify and its buttons.
      floatingActionButton: layout.isCompact ? demoFab : null,
      // After the top bar for screen readers (see [kScreenOrder]).
      body: Semantics(
        container: true,
        explicitChildNodes: true,
        sortKey: const OrdinalSortKey(1, name: kScreenOrder),
        child: TabBarView(
          controller: _tabController,
          children: [
            _VaultTab(
              key: _vaultKey,
              layout: layout,
              selected: selected,
              vanished: vanished,
              selectedRequestId: _selectedRequestId,
              onSelect: _select,
              pickerKey: _vaultPickerKey,
              view: _vaultView,
              onViewChanged: (view) {
                if (view == _vaultView) return;
                // Deny and Approve leave or come back (two panes): wait
                // again before they take a tap.
                _decisions.disarm();
                setState(() => _vaultView = view);
              },
              loadingRequestId: _loadingRequestId,
              onApprove: _approve,
              onDeny: _deny,
              onDecisionMoved: _decisions.disarm,
              listFab: layout.isSplit ? demoFab : null,
            ),
            PinSection(
              key: _pinKey,
              twoPane: layout.isSplit,
              // Asked only when the phone is closed (DUO-56).
              wipeOnFold: () => ref.read(wipePinOnFoldProvider),
            ),
          ],
        ),
      ),
    );
    // Always the same shape, rail or not, so the scaffold (and its pages)
    // keep their state when the rail comes or goes (rotation, fold).
    return ApproveBlock(
      captured: _captured,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // The side rail (navigation) before the screen for screen
          // readers, the top bar before the content inside it.
          Semantics(
            container: true,
            explicitChildNodes: true,
            sortKey: const OrdinalSortKey(1, name: kScreenOrder),
            child:
                _ContentInsets(padding: layout.contentPadding, child: scaffold),
          ),
          if (rail != null)
            Positioned.fill(
              child: Semantics(
                container: true,
                explicitChildNodes: true,
                sortKey: const OrdinalSortKey(0, name: kScreenOrder),
                child: GlassSideRail(
                  rail: rail,
                  controller: _tabController,
                  // Under the title-only top bar where the rail has a column
                  // of its own; in the system's strip the status is lower.
                  clearTop: MediaQuery.paddingOf(context).top +
                      GlassTopBar.toolbarHeight +
                      kSideRailGap,
                  // HIG order: no Back/Close at this level; the primary action
                  // first, then the tabs, then the rest.
                  primary: [
                    SideRailItem(
                      icon: Icons.refresh,
                      label: l.railRefresh,
                      identifier: 'btn_refresh',
                      // Stays in place on the PIN tab (dimmed) so the tabs do
                      // not jump when switching.
                      onPressed: _tabIndex == _pinTab
                          ? null
                          : () =>
                              ref.read(authRequestsProvider.notifier).refresh(),
                    ),
                  ],
                  tabs: [
                    SideRailItem(
                      icon: Icons.shield_outlined,
                      label: l.vaultTab,
                      identifier: 'tab_vault',
                    ),
                    SideRailItem(
                      icon: Icons.dialpad,
                      label: l.pinTab,
                      identifier: 'tab_pin',
                    ),
                  ],
                  secondary: [
                    SideRailItem(
                      icon: Icons.settings,
                      label: l.settings,
                      identifier: 'btn_open_settings',
                      onPressed: _showSettings,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The scaffold's view of the window: the window's [MediaQuery] with
/// [padding] as its safe-area insets — the window's own, or wider on the
/// side where a side rail takes a column of its own
/// ([AdaptiveLayout.contentPadding]). One [MediaQuery] in either case, so
/// the subtree keeps its state when the rail comes and goes.
class _ContentInsets extends StatelessWidget {
  const _ContentInsets({required this.padding, required this.child});

  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final data = MediaQuery.of(context);
    if (data.padding == padding) {
      return MediaQuery(data: data, child: child);
    }
    EdgeInsets atLeast(EdgeInsets a) => EdgeInsets.fromLTRB(
          math.max(a.left, padding.left),
          math.max(a.top, padding.top),
          math.max(a.right, padding.right),
          math.max(a.bottom, padding.bottom),
        );
    return MediaQuery(
      data: data.copyWith(
          padding: padding, viewPadding: atLeast(data.viewPadding)),
      child: child,
    );
  }
}

/// The Vault tab: Pending/History segmented tabs at the top (where the PIN
/// tab has its tool picker, the same control) over the selected list. They
/// scroll with the list, like the PIN picker, so the list still slides under
/// the glass bar.
///
/// Pending shows how many requests can still be answered ("Pending 1"),
/// only while there are any. The count drops by itself when a request's
/// 5-minute window closes (a timer to the next expiry: the demo list keeps
/// expired requests, and the live list only sweeps them a moment later).
class _VaultTab extends ConsumerStatefulWidget {
  const _VaultTab({
    super.key,
    required this.layout,
    required this.selected,
    required this.vanished,
    required this.selectedRequestId,
    required this.onSelect,
    required this.pickerKey,
    required this.view,
    required this.onViewChanged,
    required this.loadingRequestId,
    required this.onApprove,
    required this.onDeny,
    required this.onDecisionMoved,
    this.listFab,
  });

  /// Two panes: the demo's "+", floating at the bottom end corner of the
  /// list's pane (the Scaffold's own would sit over the Verify pane, and
  /// lift SnackBars above it); null = none.
  final Widget? listFab;

  /// The window's layout: one list, or list and Verify pane.
  final AdaptiveLayout layout;

  /// The selected request while pending, or its last state once gone
  /// (two-pane tiers only).
  final AuthRequest? selected;
  final AuthRequest? vanished;
  final String? selectedRequestId;
  final ValueChanged<String> onSelect;

  final GlobalKey pickerKey;
  final VaultView view;
  final ValueChanged<VaultView> onViewChanged;
  final String? loadingRequestId;
  final Future<void> Function(String) onApprove;
  final Future<void> Function(String) onDeny;

  /// Deny and Approve moved to the other pane (the stacked layout): they
  /// take no taps for a moment, as after any layout change.
  final VoidCallback onDecisionMoved;

  @override
  ConsumerState<_VaultTab> createState() => _VaultTabState();
}

class _VaultTabState extends ConsumerState<_VaultTab> {
  Timer? _expiry;

  /// Stacked layout: whether the selected request (everything above its
  /// buttons) fits in the upper pane. While it does, Deny and Approve sit
  /// right under the fold; when it does not (large text, long words) they
  /// follow the phrase in the upper pane, so they are never reachable
  /// before the whole phrase has been on screen.
  bool _readFits = true;

  void _onReadFit(bool fits) {
    if (!mounted || fits == _readFits) return;
    setState(() => _readFits = fits);
    widget.onDecisionMoved();
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  /// Requests still inside their window; re-arms the rebuild at the next
  /// expiry among them.
  int _actionableCount() {
    final requests = ref.watch(authRequestsProvider).valueOrNull ?? const [];
    final now = ref.read(requestClockProvider)();
    var count = 0;
    Duration? next;
    for (final r in requests) {
      if (!r.isActionableAt(now)) continue;
      count++;
      final left = r.remaining(now);
      if (next == null || left < next) next = left;
    }
    _expiry?.cancel();
    _expiry = next == null
        ? null
        : Timer(next + const Duration(milliseconds: 50), () {
            if (mounted) setState(() {});
          });
    return count;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final pending = _actionableCount();
    final picker = SegmentedTabs<VaultView>(
      key: widget.pickerKey,
      segments: [
        (value: VaultView.pending, label: l.pendingTab),
        (value: VaultView.history, label: l.historyTab),
      ],
      counts: {VaultView.pending: pending},
      // The store screenshot flows tap these (they were the tabs' ids).
      identifiers: const ['tab_pending', 'tab_history'],
      selected: widget.view,
      onSelected: widget.onViewChanged,
    );
    // Pending: which server, and how many sign-ins wait (the mockups'
    // list header), in every style and layout — under the picker, which
    // stays where the PIN tab's tool picker is.
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [picker, _ListTitle(waiting: pending)],
    );
    final layout = widget.layout;
    if (layout.isCompact) {
      return switch (widget.view) {
        VaultView.pending => _PendingView(
            header: header,
            loadingRequestId: widget.loadingRequestId,
            onApprove: widget.onApprove,
            onDeny: widget.onDeny,
          ),
        // Beside a side rail the column is narrower than the phone the
        // cards were made for (295 pt where the rail takes its own column):
        // their rows flex as in a pane. Without a rail (every phone, the
        // compact baseline) they stay exactly as they were.
        VaultView.history =>
          _HistoryView(header: picker, inPane: layout.rail != null),
      };
    }

    final listView = switch (widget.view) {
      VaultView.pending => _PendingView(
          header: header,
          loadingRequestId: widget.loadingRequestId,
          onApprove: widget.onApprove,
          onDeny: widget.onDeny,
          selectedRequestId: widget.selectedRequestId,
          onSelect: widget.onSelect,
        ),
      VaultView.history => _HistoryView(header: picker, inPane: true),
    };
    // The demo's "+" over the list, at its pane's bottom end corner; the
    // list keeps room for it at its foot.
    final fab = widget.listFab;
    final list = Stack(
      children: [
        Positioned.fill(child: listView),
        if (fab != null)
          Builder(builder: (context) {
            // Inside the pane's own safe area (the seam side has none).
            final padding = MediaQuery.paddingOf(context);
            final rtl = Directionality.of(context) == TextDirection.rtl;
            return PositionedDirectional(
              end: 16 + (rtl ? padding.left : padding.right),
              bottom: 16 + padding.bottom,
              child: fab,
            );
          }),
      ],
    );
    final stacked = layout.tier == LayoutTier.splitHorizontal;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // History in the list: the Verify side has nothing to decide (no
    // Deny, no Approve), only what the list is.
    final history = widget.view == VaultView.history;
    final verify = history
        ? const _HistoryPanePlaceholder()
        : _VerifyArea(
            selected: widget.selected,
            vanished: widget.vanished,
            loadingRequestId: widget.loadingRequestId,
            onApprove: widget.onApprove,
            onDeny: widget.onDeny,
            showDecision: !stacked || !_readFits,
            stacked: stacked,
            onFitChanged: stacked ? _onReadFit : null,
            seamSide: stacked ? const Offset(0, 1) : Offset(rtl ? 1 : -1, 0),
          );
    // The Verify half as a pane of its own (a style with a pane tint,
    // STY-04): a fill from the seam to the window's edge and a seam line,
    // under both panes.
    final palette = AppTokens.of(context).palette;
    Widget tinted(Widget panes) =>
        palette.paneTint == null && palette.seamLine == null
            ? panes
            : Stack(
                children: [
                  Positioned.fill(
                    child: PaneTint(
                      layout: layout,
                      pane: stacked || rtl ? 0 : 1,
                      fill: palette.paneTint,
                      line: palette.seamLine,
                    ),
                  ),
                  Positioned.fill(child: panes),
                ],
              );
    if (!stacked) {
      // Side by side: the list on the reading side's start, Verify next to
      // it (mirrored in RTL).
      return tinted(SplitPanes(
        layout: layout,
        first: rtl ? verify : list,
        second: rtl ? list : verify,
      ));
    }
    // Stacked: read on top, decide below — the buttons right under the
    // seam, the queue under them.
    return tinted(SplitPanes(
      layout: layout,
      first: verify,
      second: LayoutBuilder(
        builder: (context, constraints) => Column(
          children: [
            if (!history)
              ConstrainedBox(
                constraints:
                    BoxConstraints(maxHeight: constraints.maxHeight / 2),
                child: SingleChildScrollView(
                  child: _VerifyArea(
                    selected: widget.selected,
                    vanished: widget.vanished,
                    loadingRequestId: widget.loadingRequestId,
                    onApprove: widget.onApprove,
                    onDeny: widget.onDeny,
                    decisionOnly: true,
                    // In the upper pane instead (see [_readFits]).
                    showDecision: _readFits,
                  ),
                ),
              ),
            Expanded(child: list),
          ],
        ),
      ),
    ));
  }
}

/// The Verify side while the list shows History: a quiet placeholder,
/// nothing to approve.
class _HistoryPanePlaceholder extends StatelessWidget {
  const _HistoryPanePlaceholder();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Semantics(
      identifier: 'verify_history_placeholder',
      container: true,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.history,
                size: 48,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(l.historyTab,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(
                l.historyPaneHint,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The Verify side of the two-pane Vault: the selected request in full
/// ([VerifyPane]), or only its Deny/Approve ([decisionOnly], the stacked
/// layout's lower pane; nothing there when [showDecision] is false).
class _VerifyArea extends ConsumerWidget {
  const _VerifyArea({
    required this.selected,
    required this.vanished,
    required this.loadingRequestId,
    required this.onApprove,
    required this.onDeny,
    this.decisionOnly = false,
    this.showDecision = true,
    this.stacked = false,
    this.onFitChanged,
    this.seamSide = const Offset(-1, 0),
  });

  final AuthRequest? selected;
  final AuthRequest? vanished;
  final String? loadingRequestId;
  final Future<void> Function(String) onApprove;
  final Future<void> Function(String) onDeny;
  final bool decisionOnly;
  final bool showDecision;
  final bool stacked;
  final ValueChanged<bool>? onFitChanged;
  final Offset seamSide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = selected;
    final clock = ref.read(requestClockProvider);
    void approve() {
      if (live != null) onApprove(live.id);
    }

    void deny() {
      if (live != null) onDeny(live.id);
    }

    final loading = live != null && loadingRequestId == live.id;
    if (decisionOnly) {
      return VerifyDecisionBar(
        request: showDecision ? live : null,
        isLoading: loading,
        onApprove: approve,
        onDeny: deny,
        clock: clock,
      );
    }
    final history = ref.watch(historyProvider);
    final gone = vanished;
    HistoryEntry? outcome;
    if (gone != null) {
      for (final h in history) {
        if (h.requestId == gone.id) {
          outcome = h;
          break;
        }
      }
    }
    // What Approve asks for (DUO-69), said under the buttons: Touch ID on
    // the iPhone Duo (a hinge), biometrics elsewhere — only when that
    // prompt really comes ([_confirmApproval]): the check is on, this is
    // not a demo, and the device can show it.
    final l = AppLocalizations.of(context)!;
    final duo = ref.watch(duoGeometryServiceProvider);
    final asks = ref.watch(approveBiometricProvider) &&
        !demoActive &&
        !ref.watch(runtimeDemoScopeProvider) &&
        (ref.watch(approvePromptAvailableProvider).valueOrNull ?? false);
    return ValueListenableBuilder<DuoState?>(
      valueListenable: duo.state,
      builder: (context, state, _) => _pane(
        live,
        gone,
        outcome,
        history,
        loading,
        approve,
        deny,
        clock,
        !asks
            ? null
            : (state?.hasHinge ?? false)
                ? l.approveAsksTouchId
                : l.approveAsksBiometrics,
      ),
    );
  }

  Widget _pane(
    AuthRequest? live,
    AuthRequest? gone,
    HistoryEntry? outcome,
    List<HistoryEntry> history,
    bool loading,
    VoidCallback approve,
    VoidCallback deny,
    DateTime Function() clock,
    String? caption,
  ) {
    return VerifyPane(
      approveCaption: caption,
      request: live,
      vanished: gone,
      outcome: outcome,
      ipTrust:
          live == null ? null : ipTrustStatus(live.requestIpAddress, history),
      isLoading: loading,
      onApprove: approve,
      onDeny: deny,
      clock: clock,
      showDecision: showDecision,
      stacked: stacked,
      onFitChanged: onFitChanged,
      seamSide: seamSide,
    );
  }
}

/// Padding of a tab's list. The body extends behind the glass bar, so the
/// top clears the bar; left/right add the safe-area insets (the Dynamic
/// Island / cutout in landscape) under the cards' own 16/20 pt gutters, and
/// the bottom adds the home-indicator inset to [bottom].
///
/// On a wide window (iPhone Duo inner display, iPad, landscape) the column
/// is at most [kContentMaxWidth], centred in the safe area; the list itself
/// stays full width, so it scrolls from anywhere. Up to 560 pt (every
/// iPhone in portrait) this is exactly the safe-area insets.
EdgeInsets _listPadding(
  BuildContext context, {
  required double width,
  required double bottom,
}) {
  final padding = MediaQuery.paddingOf(context);
  final sides = _columnSides(context, width);
  return EdgeInsets.fromLTRB(
    sides.left,
    padding.top + 8,
    sides.right,
    padding.bottom + bottom,
  );
}

/// Left/right padding of a scroll view [width] pt wide (its own box, from
/// a LayoutBuilder, not the window: in a pane the box is narrower) whose
/// content is the centred [kContentMaxWidth] column, safe-area insets
/// included. The insets are the [MediaQuery]'s: a pane that does not touch
/// a window edge must remove that side's inset (MediaQuery.removePadding).
EdgeInsets _columnSides(BuildContext context, double width) =>
    centeredColumnInsets(width, MediaQuery.paddingOf(context));

/// Where a list's pull-to-refresh indicator appears: right under the
/// glass top bar. Inside the scaffold's body (which extends behind the bar)
/// the top inset IS the bar's bottom: the status-bar inset plus the bar's
/// height — 100 pt, or 52 when the tabs and actions are on the side rail
/// (DUO-31). Read on every build, so it follows the bar, the rail and a
/// growing Dynamic Island (DUO-68) by itself. Horizontally the indicator
/// centres on the list, which keeps clear of the rail's column.
double refreshEdgeOffset(BuildContext context) =>
    MediaQuery.paddingOf(context).top;

/// Room under the last card for the demo '+' FAB: its height (56), the
/// margin the Scaffold keeps below it (16, on top of the home-indicator
/// inset that [_listPadding] adds anyway) and a 16 pt gap above it.
const double _fabClearance = 56 + 16 + 16;

/// The list's title above the Vault picker: the server's host and how many
/// sign-ins wait (mockups B, C), read as one line.
class _ListTitle extends ConsumerWidget {
  const _ListTitle({required this.waiting});

  final int waiting;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final t = AppTokens.of(context);
    final url = ref.watch(sessionProvider).valueOrNull?.serverUrl;
    final host = url == null ? null : Uri.tryParse(url)?.host;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return MergeSemantics(
      child: Semantics(
        identifier: 'text_list_title',
        header: true,
        child: Padding(
          // Under the picker's tap margin; the text 14 pt above the first
          // card, as the picker was.
          padding:
              const EdgeInsets.fromLTRB(20, 4, 20, SegmentedTabs.tapMargin),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (host != null && host.isNotEmpty)
                Text(
                  host,
                  // A host reads left to right, at the line's start.
                  textDirection: TextDirection.ltr,
                  textAlign: rtl ? TextAlign.right : TextAlign.left,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: t.text.semibold),
                ),
              Text(
                l.listWaiting(waiting),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The Vault picker as a list's first item. The visible gap from its track
/// to the first card (the picker's own tap margin, this padding and the
/// card's vertical [cardMargin]) is 14 pt, as under the PIN tab's tool
/// picker.
class _ListHeader extends StatelessWidget {
  const _ListHeader(this.header, {required this.cardMargin});

  final Widget header;
  final double cardMargin;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(
          bottom: math.max(0, 14 - cardMargin - SegmentedTabs.tapMargin),
        ),
        child: header,
      );
}

/// Empty/error/loading placeholder anchored to the exact SCREEN center on
/// both Vault views, under the Vault picker ([header]) at the spot where the
/// lists show them. The body fills the whole scaffold
/// (extendBodyBehindAppBar), so centering in the full viewport height puts
/// the child at the screen's vertical middle — identical on Pending and
/// History, no bar-height offset. Where the middle would run into the picker
/// (landscape, large text) the child sits right below them instead and the
/// placeholder grows. Stays scrollable so pull-to-refresh keeps working.
class _CenteredPlaceholder extends StatelessWidget {
  const _CenteredPlaceholder({required this.header, required this.child});

  final Widget header;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return LayoutBuilder(
      builder: (context, constraints) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        // A null padding makes ListView auto-inset MediaQuery.padding.top —
        // which, under extendBodyBehindAppBar, is the app bar + status bar
        // (~150pt). That shoved the centred child well below the screen
        // middle. Zero padding keeps the box at least the viewport height so
        // the child lands on the true screen centre. Side insets only: they
        // keep the text clear of the Dynamic Island / cutout in landscape.
        // On a wide window the placeholder (and the picker above it) keep
        // to the centred content column, like the lists.
        padding: _columnSides(context, constraints.maxWidth),
        children: [
          _HeaderedCenter(
            // Same spot as the lists' first item (see [_listPadding]).
            top: padding.top + 8,
            height: constraints.maxHeight,
            header: header,
            child: child,
          ),
        ],
      ),
    );
  }
}

/// [header] at [top], full width; [child] centred in [height] (the
/// viewport), but never higher than 16 pt under the header. Grows past
/// [height] when the child does not fit there.
class _HeaderedCenter extends MultiChildRenderObjectWidget {
  _HeaderedCenter({
    required this.top,
    required this.height,
    required Widget header,
    required Widget child,
  }) : super(children: [header, child]);

  final double top;
  final double height;

  @override
  _RenderHeaderedCenter createRenderObject(BuildContext context) =>
      _RenderHeaderedCenter(top: top, height: height);

  @override
  void updateRenderObject(
      BuildContext context, _RenderHeaderedCenter renderObject) {
    renderObject
      ..top = top
      ..height = height;
  }
}

class _HeaderedCenterParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderHeaderedCenter extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _HeaderedCenterParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _HeaderedCenterParentData> {
  _RenderHeaderedCenter({required double top, required double height})
      : _top = top,
        _height = height;

  static const double _gap = 16;

  double _top;
  set top(double value) {
    if (value == _top) return;
    _top = value;
    markNeedsLayout();
  }

  double _height;
  set height(double value) {
    if (value == _height) return;
    _height = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _HeaderedCenterParentData) {
      child.parentData = _HeaderedCenterParentData();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final header = firstChild!;
    final child = childAfter(header)!;
    header.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
    child.layout(BoxConstraints(maxWidth: width), parentUsesSize: true);
    final lowest = _top + header.size.height + _gap;
    final y = math.max((_height - child.size.height) / 2, lowest);
    (header.parentData! as _HeaderedCenterParentData).offset = Offset(0, _top);
    (child.parentData! as _HeaderedCenterParentData).offset =
        Offset((width - child.size.width) / 2, y);
    size = constraints.constrain(
        Size(width, math.max(_height, y + child.size.height + _gap)));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// Vault › Pending: the requests waiting for an answer, under [header].
class _PendingView extends ConsumerWidget {
  /// The Vault picker: the list's first item, above every state.
  final Widget header;
  final String? loadingRequestId;
  final Future<void> Function(String) onApprove;
  final Future<void> Function(String) onDeny;

  /// Two-pane tiers: the list shows [RequestRow]s that select a request
  /// for the Verify pane ([onSelect]) instead of full cards.
  final String? selectedRequestId;
  final ValueChanged<String>? onSelect;

  const _PendingView({
    required this.header,
    required this.loadingRequestId,
    required this.onApprove,
    required this.onDeny,
    this.selectedRequestId,
    this.onSelect,
  });

  /// Check last history entry for this IP: true=approved, false=denied,
  /// null=unknown (always for an empty IP, R5).
  bool? _ipTrustStatus(String ip, List<HistoryEntry> history) =>
      ipTrustStatus(ip, history);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requestsAsync = ref.watch(authRequestsProvider);
    final history = ref.watch(historyProvider);

    return requestsAsync.when(
      loading: () => _CenteredPlaceholder(
        header: header,
        child: const CircularProgressIndicator(),
      ),
      error: (error, _) {
        final l = AppLocalizations.of(context)!;
        final isNetwork = isNetworkError(error);
        final isAuth = isAuthError(error);

        return RefreshIndicator(
          edgeOffset: refreshEdgeOffset(context),
          onRefresh: () => ref.read(authRequestsProvider.notifier).refresh(),
          child: _CenteredPlaceholder(
            header: header,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isNetwork
                        ? Icons.cloud_off_outlined
                        : isAuth
                            ? Icons.lock_clock_outlined
                            : Icons.error_outline,
                    size: 64,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    isNetwork ? l.errorNoConnection : formatError(error, l),
                    style: Theme.of(context).textTheme.titleMedium,
                    textAlign: TextAlign.center,
                  ),
                  if (isNetwork) ...[
                    const SizedBox(height: 8),
                    Text(
                      l.errorNoConnectionSubtitle,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    l.pullDownToRefresh,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: () =>
                        ref.read(authRequestsProvider.notifier).refresh(),
                    icon: const Icon(Icons.refresh, size: 18),
                    label: Text(l.retry),
                  ),
                ],
              ),
            ),
          ),
        );
      },
      data: (requests) {
        if (requests.isEmpty) {
          return RefreshIndicator(
            edgeOffset: refreshEdgeOffset(context),
            onRefresh: () => ref.read(authRequestsProvider.notifier).refresh(),
            child: _CenteredPlaceholder(
              header: header,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    size: 64,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    AppLocalizations.of(context)!.noPendingRequests,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    AppLocalizations.of(context)!.pullDownToRefresh,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          );
        }

        final select = onSelect;
        if (select != null) {
          return RefreshIndicator(
            edgeOffset: refreshEdgeOffset(context),
            onRefresh: () => ref.read(authRequestsProvider.notifier).refresh(),
            child: _PaneList(
              header: header,
              requests: requests,
              selectedRequestId: selectedRequestId,
              onSelect: select,
              ipTrust: (r) => _ipTrustStatus(r.requestIpAddress, history),
              clock: ref.read(requestClockProvider),
            ),
          );
        }

        return RefreshIndicator(
          // Body extends behind the glass bar; start the spinner below it.
          edgeOffset: refreshEdgeOffset(context),
          onRefresh: () => ref.read(authRequestsProvider.notifier).refresh(),
          child: LayoutBuilder(
            builder: (context, constraints) => ListView.builder(
              // Keeps its scroll offset across a fold or resize (DUO-24).
              key: const PageStorageKey<String>('vault_pending'),
              padding: _listPadding(
                context,
                width: constraints.maxWidth,
                // The demo '+' FAB floats over the list: let the last card
                // scroll clear of it (portrait and landscape).
                bottom: demoActive ? _fabClearance : 16,
              ),
              // The picker first, then the cards.
              itemCount: requests.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) return _ListHeader(header, cardMargin: 8);
                final request = requests[index - 1];
                return AuthRequestCard(
                  request: request,
                  clock: ref.read(requestClockProvider),
                  isLoading: loadingRequestId == request.id,
                  ipTrust: _ipTrustStatus(request.requestIpAddress, history),
                  onApprove: () => onApprove(request.id),
                  onDeny: () => onDeny(request.id),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// The pending list in a pane (two-pane tiers): the Vault picker, the
/// requests as [RequestRow]s (under [RequestTableHeader] in a table
/// style), and at the pane's foot the reminder that requests expire and
/// that only a request you started yourself may be approved.
class _PaneList extends StatelessWidget {
  const _PaneList({
    required this.header,
    required this.requests,
    required this.selectedRequestId,
    required this.onSelect,
    required this.ipTrust,
    required this.clock,
  });

  final Widget header;
  final List<AuthRequest> requests;
  final String? selectedRequestId;
  final ValueChanged<String> onSelect;
  final bool? Function(AuthRequest) ipTrust;
  final DateTime Function() clock;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final table =
        AppTokens.of(context).components.requestList == RequestListLayout.table;
    return LayoutBuilder(
      builder: (context, constraints) {
        final padding = _listPadding(
          context,
          width: constraints.maxWidth,
          bottom: demoActive ? _fabClearance : 16,
        );
        return CustomScrollView(
          // Keeps its scroll offset across a fold or resize (DUO-24).
          key: const PageStorageKey<String>('vault_pending'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: padding.copyWith(bottom: 0),
              sliver: SliverList.list(
                children: [
                  _ListHeader(header, cardMargin: 8),
                  if (table) const RequestTableHeader(),
                  for (var i = 0; i < requests.length; i++)
                    RequestRow(
                      request: requests[i],
                      index: i,
                      selected: requests[i].id == selectedRequestId,
                      ipTrust: ipTrust(requests[i]),
                      clock: clock,
                      onTap: () => onSelect(requests[i].id),
                    ),
                ],
              ),
            ),
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  padding.left + RequestRow.gutter + 4,
                  16,
                  padding.right + RequestRow.gutter + 4,
                  padding.bottom,
                ),
                child: Align(
                  alignment: AlignmentDirectional.bottomStart,
                  child: Semantics(
                    identifier: 'text_requests_expire_hint',
                    child: Text(
                      AppLocalizations.of(context)!.requestsExpireHint,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.5,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Vault › History: the answered requests, under [header].
class _HistoryView extends ConsumerWidget {
  const _HistoryView({required this.header, this.inPane = false});

  /// The Vault picker: the list's first item, above the empty state too.
  final Widget header;

  /// In a pane (two-pane tiers) or beside a side rail the cards' rows let
  /// their texts wrap, so the narrower column never overflows at large
  /// text. A phone keeps the cards exactly as they were.
  final bool inPane;

  Future<void> _clearHistory(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(
          Icons.delete_outline,
          color: Theme.of(context).colorScheme.error,
        ),
        title: Text(AppLocalizations.of(context)!.clearHistoryTitle),
        content: Text(
          AppLocalizations.of(context)!.clearHistoryConfirmation,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(AppLocalizations.of(context)!.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(AppLocalizations.of(context)!.clear),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(historyProvider.notifier).clear();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(historyProvider);
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);

    if (history.isEmpty) {
      return _CenteredPlaceholder(
        header: header,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.history,
              size: 64,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              AppLocalizations.of(context)!.noHistoryYet,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              AppLocalizations.of(context)!.historyEmptySubtitle,
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      );
    }

    final table = tokens.components.requestList == RequestListLayout.table;
    // The picker, history.length entries, a "Clear All" footer.
    return LayoutBuilder(
      builder: (context, constraints) => ListView.builder(
        // Keeps its scroll offset across a fold or resize (DUO-24).
        key: const PageStorageKey<String>('vault_history'),
        padding: _listPadding(context, width: constraints.maxWidth, bottom: 32),
        itemCount: history.length + 2,
        itemBuilder: (context, item) {
          if (item == 0) {
            // A table style: the history under column titles, like the
            // pending list (mockup B).
            if (!table) return _ListHeader(header, cardMargin: 6);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ListHeader(header, cardMargin: 6),
                const HistoryTableHeader(),
              ],
            );
          }
          final index = item - 1;
          // Last item = "Clear All" button
          if (index == history.length) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
                onPressed: () => _clearHistory(context, ref),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: Text(AppLocalizations.of(context)!.clearAll),
              ),
            );
          }

          final entry = history[index];
          final ago = _timeAgo(context, entry.respondedAt);
          final responseSeconds = entry.responseTime.inSeconds;
          final l = AppLocalizations.of(context)!;
          final responseStr = responseSeconds < 60
              ? l.responseTimeSeconds(responseSeconds)
              : l.responseTimeMinutes(
                  entry.responseTime.inMinutes, responseSeconds % 60);

          final dismissKey =
              ValueKey(entry.requestId + entry.respondedAt.toIso8601String());
          if (table) {
            return Dismissible(
              key: dismissKey,
              direction: DismissDirection.endToStart,
              background: Container(
                alignment: AlignmentDirectional.centerEnd,
                padding: const EdgeInsetsDirectional.only(end: 20),
                color: theme.colorScheme.error,
                child: Icon(Icons.delete, color: tokens.palette.onDangerFill),
              ),
              onDismissed: (_) {
                ref.read(historyProvider.notifier).removeAt(index);
              },
              child: HistoryTableRow(entry: entry, ago: ago),
            );
          }
          return Dismissible(
            key: dismissKey,
            direction: DismissDirection.endToStart,
            // Directional: the swipe runs end-to-start, so the delete icon is
            // revealed at the END edge — the left in RTL.
            background: Container(
              alignment: AlignmentDirectional.centerEnd,
              padding: const EdgeInsetsDirectional.only(end: 20),
              margin: tokens.density.listCardMargin,
              decoration: ShapeDecoration(
                color: theme.colorScheme.error,
                shape: tokens.shapes.rounded(tokens.shapes.card),
              ),
              child: Icon(Icons.delete, color: tokens.palette.onDangerFill),
            ),
            onDismissed: (_) {
              ref.read(historyProvider.notifier).removeAt(index);
            },
            child: ContentCard(
              margin: tokens.density.listCardMargin,
              padding: tokens.density.historyCardPadding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        entry.approved ? Icons.check_circle : Icons.cancel,
                        color: entry.approved
                            ? tokens.palette.approvedMark
                            : theme.colorScheme.error,
                        size: 24,
                      ),
                      const SizedBox(width: 8),
                      _fit(
                        Text(
                          entry.approved
                              ? AppLocalizations.of(context)!.approved
                              : AppLocalizations.of(context)!.denied,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: entry.approved
                                ? tokens.palette.approvedMark
                                : theme.colorScheme.error,
                          ),
                        ),
                        expand: true,
                      ),
                      if (inPane) const SizedBox(width: 8) else const Spacer(),
                      _fit(
                        Text(
                          ago,
                          textAlign: inPane ? TextAlign.end : null,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // Wraps instead of overflowing: a long IPv6 address moves to
                  // its own line (and is ellipsized only if even that is short).
                  Wrap(
                    spacing: 16,
                    runSpacing: 4,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(deviceIconFor(entry.deviceType),
                              size: 16,
                              color: theme.colorScheme.onSurfaceVariant),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              entry.deviceType,
                              style: theme.textTheme.bodyMedium,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.language,
                              size: 16,
                              color: theme.colorScheme.onSurfaceVariant),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              entry.ipAddress,
                              style: theme.textTheme.bodyMedium,
                              textDirection: TextDirection.ltr,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(Icons.timer_outlined,
                          size: 16, color: theme.colorScheme.onSurfaceVariant),
                      const SizedBox(width: 6),
                      _fit(
                        Text(
                          AppLocalizations.of(context)!
                              .respondedIn(responseStr),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        expand: true,
                      ),
                    ],
                  ),
                  if (entry.fingerprint != null) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(Icons.fingerprint,
                            size: 16,
                            color: theme.colorScheme.onSurfaceVariant),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            entry.fingerprint!,
                            style: tokens.text.weighted(
                              (theme.textTheme.bodySmall ?? const TextStyle())
                                  .copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontFamily: tokens.text.mono,
                                fontSize: tokens.text.footnote,
                              ),
                            ),
                            // Wraps, never cut: the whole phrase stays
                            // readable at 2.0x text (DUO-35).
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// In a pane, [text] takes a share of its row and wraps ([expand]: all
  /// the rest of it); on a phone it stays as it was.
  Widget _fit(Widget text, {bool expand = false}) {
    if (!inPane) return text;
    return expand ? Expanded(child: text) : Flexible(child: text);
  }

  String _timeAgo(BuildContext context, DateTime dt) {
    final l = AppLocalizations.of(context)!;
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return l.justNow;
    if (diff.inMinutes < 60) return l.minutesAgo(diff.inMinutes);
    if (diff.inHours < 24) return l.hoursAgo(diff.inHours);
    if (diff.inDays < 30) return l.daysAgo(diff.inDays);
    return '${dt.day}.${dt.month}.${dt.year}';
  }
}

/// The Settings side panel's route: a light dimming barrier and the panel
/// sliding 24 pt in from its edge, both on [appSpring] (instant under
/// Reduce Motion). Tapping beside the panel closes it.
class _SettingsPanelRoute extends RawDialogRoute<void> {
  _SettingsPanelRoute({
    required String barrierLabel,
    required bool instant,
    required Color barrierColor,
    required this.onLogout,
  }) : super(
          barrierDismissible: true,
          barrierLabel: barrierLabel,
          barrierColor: barrierColor,
          transitionDuration:
              instant ? Duration.zero : const Duration(milliseconds: 450),
          pageBuilder: (context, _, __) => _SettingsPanel(onLogout: onLogout),
          transitionBuilder: (context, animation, _, child) {
            final t = appSpring.transform(animation.value);
            return Opacity(
              opacity: t.clamp(0.0, 1.0),
              // VoiceOver keeps the panel while it slides.
              alwaysIncludeSemantics: true,
              child: Transform.translate(
                offset: _SettingsPanel.enterFrom(context) * (24 * (1 - t)),
                child: child,
              ),
            );
          },
        );

  final VoidCallback onLogout;

  @override
  Curve get barrierCurve => appSpring;

  /// The page fills the window: [_SettingsPanel] places itself in window
  /// coordinates, clear of the fold. [RawDialogRoute] would put it in a
  /// [DisplayFeatureSubScreen] — the half of the window on the reading
  /// side of the Duo's fold, with a half-size [MediaQuery] — which pushed
  /// the panel out of its route's box, over the system's bar: every tap on
  /// it fell through to the barrier and closed it.
  @override
  Widget buildPage(BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation) =>
      Semantics(
        scopesRoute: true,
        explicitChildNodes: true,
        child: _SettingsPanel(onLogout: onLogout),
      );
}

/// Settings as a side panel over the second pane (two-pane tiers): a glass
/// edge over a nearly opaque backing (it holds content, so nothing behind it
/// reads through), kept clear of the fold. It follows the
/// window: folded while open, it becomes a panel along the bottom.
class _SettingsPanel extends StatefulWidget {
  const _SettingsPanel({required this.onLogout});

  final VoidCallback onLogout;

  /// Direction from the panel's place towards where it slides in from: the
  /// window's trailing side next to two panes side by side, the bottom
  /// otherwise.
  static Offset enterFrom(BuildContext context) {
    final layout = AdaptiveScope.of(context);
    if (layout.tier != LayoutTier.splitVertical) return const Offset(0, 1);
    return Directionality.of(context) == TextDirection.rtl
        ? const Offset(-1, 0)
        : const Offset(1, 0);
  }

  /// The panel's rect in the window.
  static Rect rectFor(BuildContext context) {
    final layout = AdaptiveScope.of(context);
    final size = MediaQuery.sizeOf(context);
    // The content's insets: a side rail with a column of its own (a vertical
    // bar narrower than the rail) is kept clear too.
    final safe = layout.contentPadding.deflateRect(Offset.zero & size);
    const margin = 8.0;
    if (layout.isCompact) {
      final height = safe.height * 0.92;
      return Rect.fromLTRB(safe.left + margin, safe.bottom - height,
          safe.right - margin, safe.bottom);
    }
    final (first, second) = paneRegions(layout, size);
    // The second pane: Verify's side (the trailing one side by side, so the
    // left in RTL), the lower pane when stacked.
    final region = layout.tier == LayoutTier.splitVertical &&
            Directionality.of(context) == TextDirection.rtl
        ? first
        : second;
    final inside = region.intersect(safe);
    return Rect.fromLTRB(inside.left + margin, inside.top + margin,
        inside.right - margin, inside.bottom - margin);
  }

  @override
  State<_SettingsPanel> createState() => _SettingsPanelState();
}

/// The Settings side panel's opaque backing (see [overlayBackingColor]).
@visibleForTesting
const Key settingsPanelBackingKey = ValueKey('settings_panel_backing');

class _SettingsPanelState extends State<_SettingsPanel> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rect = _SettingsPanel.rectFor(context);
    final tokens = AppTokens.of(context);
    final glass = tokens.chrome.overlayGlass;
    return Stack(
      children: [
        Positioned.fromRect(
          rect: rect,
          child: Semantics(
            identifier: 'settings_panel',
            container: true,
            explicitChildNodes: true,
            child: ChromeSurface(
              clipBehavior: Clip.antiAlias,
              settings: glass,
              // A content surface: the panel's own tint, nearly opaque, so
              // what is behind it (the blue Approve button) does not read
              // through; a hairline keeps the glass edge.
              child: DecoratedBox(
                key: settingsPanelBackingKey,
                decoration: ShapeDecoration(
                  color: overlayBackingColor(tokens.chrome),
                  shape: tokens.shapes.rounded(
                    tokens.shapes.overlay,
                    side: BorderSide(
                      width: 0.5,
                      color: tokens.palette.panelHairline,
                    ),
                  ),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  // The panel sits inside the safe area: no insets of its
                  // own.
                  child: MediaQuery.removePadding(
                    context: context,
                    removeLeft: true,
                    removeTop: true,
                    removeRight: true,
                    removeBottom: true,
                    child: _SettingsSheet(
                      onLogout: widget.onLogout,
                      scrollController: _scroll,
                      panel: true,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The Settings side panel's title row (its hairline shows once the
/// settings scroll, FIN-P8).
const Key settingsHeaderKey = ValueKey('settings_panel_header');

class _SettingsSheet extends ConsumerWidget {
  final VoidCallback onLogout;
  final ScrollController scrollController;

  /// In the side panel: a title row with a close button, no drag handle.
  final bool panel;

  const _SettingsSheet({
    required this.onLogout,
    required this.scrollController,
    this.panel = false,
  });

  static List<({int value, String label})> _timeoutOptions(
          AppLocalizations l) =>
      [
        (value: 0, label: l.timeoutImmediately),
        (value: 15, label: l.timeoutFifteenSeconds),
        (value: 60, label: l.timeoutOneMinute),
        (value: 300, label: l.timeoutFiveMinutes),
        (value: 900, label: l.timeoutFifteenMinutes),
        (value: -1, label: l.timeoutNever),
      ];

  static List<({int value, String label})> _pollOptions(AppLocalizations l) => [
        (value: 5, label: l.pollFiveSeconds),
        (value: 15, label: l.pollFifteenSeconds),
        (value: 30, label: l.pollThirtySeconds),
        (value: 60, label: l.pollOneMinute),
      ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final l = AppLocalizations.of(context)!;
    final currentTimeout = ref.watch(lockTimeoutProvider);
    final currentTheme = ref.watch(themeModeProvider);
    final currentStyle = ref.watch(appStyleProvider);
    final currentPoll = ref.watch(pollIntervalProvider);
    final currentLocale = ref.watch(localeProvider);

    // In the side panel the title row with its close button stays put
    // while the settings scroll under it: the panel can always be closed
    // where it was opened, however far down the list is.
    final header = Padding(
      padding: const EdgeInsetsDirectional.only(top: 16, start: 16, end: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(l.settings, style: theme.textTheme.titleLarge),
          ),
          const ControlId('btn_close_settings', child: CloseButton()),
        ],
      ),
    );
    final list = ListView(
      controller: scrollController,
      // The sheet's SafeArea covers top/left/right; the bottom is ours, so
      // Log out never sits under the home indicator.
      padding: EdgeInsets.only(
        top: panel ? 20 : 16,
        bottom: 16 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        if (!panel) ...[
          // Handle
          Center(
            child: Container(
              width: 32,
              height: 4,
              decoration: BoxDecoration(
                color: theme.colorScheme.onSurfaceVariant
                    .withValues(alpha: tokens.palette.handleAlpha),
                borderRadius: BorderRadius.circular(tokens.shapes.indicator),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(l.settings, style: theme.textTheme.titleLarge),
          ),
          const SizedBox(height: 20),
        ],

        // Server (read-only) + client certificate of this server
        ..._serverSection(context, ref, theme, l),

        // Style (plan STY-03): restyles at once, nothing restarts.
        SectionHeader(l.styleSection),
        const SizedBox(height: 4),
        OptionPills<AppStyle>(
          options: kAppStyleOptions,
          identifiers: [
            for (final o in kAppStyleOptions) 'setting_style_${o.value.name}',
          ],
          selected: currentStyle,
          onSelected: (v) => ref.read(appStyleProvider.notifier).state = v,
        ),
        const SizedBox(height: 20),

        // Theme
        SectionHeader(l.themeSection),
        const SizedBox(height: 4),
        OptionPills<ThemeMode>(
          options: [
            (value: ThemeMode.system, label: l.themeAuto),
            (value: ThemeMode.light, label: l.themeLight),
            (value: ThemeMode.dark, label: l.themeDark),
          ],
          selected: currentTheme,
          onSelected: (v) => ref.read(themeModeProvider.notifier).state = v,
        ),
        const SizedBox(height: 20),

        // Language
        SectionHeader(l.languageSection),
        const SizedBox(height: 4),
        OptionPills<Locale?>(
          options: appLanguageOptions(l),
          selected: currentLocale,
          onSelected: (v) => ref.read(localeProvider.notifier).state = v,
        ),
        const SizedBox(height: 20),

        // Lock timeout
        SectionHeader(l.lockTimeoutSection),
        const SizedBox(height: 4),
        OptionPills<int>(
          options: _timeoutOptions(l),
          selected: currentTimeout,
          onSelected: (v) => ref.read(lockTimeoutProvider.notifier).state = v,
        ),
        const SizedBox(height: 20),

        // Poll interval
        SectionHeader(l.autoRefreshSection),
        const SizedBox(height: 4),
        OptionPills<int>(
          options: _pollOptions(l),
          selected: currentPoll,
          onSelected: (v) => ref.read(pollIntervalProvider.notifier).state = v,
        ),
        const SizedBox(height: 20),

        // Security (DUO-69; DUO-56/57 only where there is a hinge)
        ..._securitySection(ref, l),

        // Live Activity (iOS 16.1+ only)
        ..._liveActivitySection(ref, theme, l),

        if (firebaseReady) _accountSection(context, ref, theme),

        const Divider(height: 32),

        // Logout
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: theme.colorScheme.error,
                side: BorderSide(
                    color: theme.colorScheme.error.withValues(
                        alpha:
                            AppTokens.of(context).palette.dangerOutlineAlpha)),
              ),
              onPressed: () {
                Navigator.pop(context);
                onLogout();
              },
              icon: const Icon(Icons.logout, size: 18),
              label: Text(l.logout),
            ),
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
    if (!panel) return list;
    // A hairline under the title row once the settings scroll under it.
    final hairline = AppTokens.of(context).palette.panelHairline;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListenableBuilder(
          listenable: scrollController,
          builder: (context, child) {
            final scrolled = scrollController.hasClients &&
                scrollController.position.hasPixels &&
                scrollController.offset > 0;
            return DecoratedBox(
              key: settingsHeaderKey,
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: scrolled ? hairline : Colors.transparent,
                  ),
                ),
              ),
              child: child,
            );
          },
          child: header,
        ),
        Expanded(child: list),
      ],
    );
  }

  // ── Security ──

  /// Biometrics for every approval, and on the iPhone Duo (a hinge
  /// reported by the bridge) what closing the phone does. Local settings,
  /// never cloud-synced.
  List<Widget> _securitySection(WidgetRef ref, AppLocalizations l) {
    final duo = ref.watch(duoGeometryServiceProvider);
    // Watched here, in the sheet's own build (not in the builder below).
    final values = {
      approveBiometricProvider: ref.watch(approveBiometricProvider),
      lockOnFoldProvider: ref.watch(lockOnFoldProvider),
      wipePinOnFoldProvider: ref.watch(wipePinOnFoldProvider),
    };
    Widget row({
      required String id,
      required IconData icon,
      required String label,
      required String caption,
      required StateProvider<bool> provider,
      bool confirmOff = false,
    }) =>
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: PinSwitchRow(
            identifier: id,
            icon: icon,
            label: label,
            caption: caption,
            value: values[provider]!,
            onChanged: (v) async {
              if (!v && confirmOff) {
                if (!await _confirmTurnOff(ref, l)) return;
                // The sheet closed during the prompt: change nothing.
                if (!ref.context.mounted) return;
              }
              ref.read(provider.notifier).state = v;
            },
          ),
        );
    return [
      SectionHeader(l.securitySection),
      const SizedBox(height: 4),
      row(
        id: 'setting_approve_biometric',
        icon: Icons.fingerprint,
        label: l.approveBiometricSetting,
        caption: l.approveBiometricSettingHelp,
        provider: approveBiometricProvider,
        confirmOff: true,
      ),
      ValueListenableBuilder<DuoState?>(
        valueListenable: duo.state,
        builder: (context, state, _) {
          if (state == null || !state.hasHinge) return const SizedBox.shrink();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              row(
                id: 'setting_lock_on_fold',
                icon: Icons.lock_outline,
                label: l.lockOnFoldSetting,
                caption: l.lockOnFoldSettingHelp,
                provider: lockOnFoldProvider,
                confirmOff: true,
              ),
              row(
                id: 'setting_wipe_pin_on_fold',
                icon: Icons.dialpad,
                label: l.wipePinOnFoldSetting,
                caption: l.wipePinOnFoldSettingHelp,
                provider: wipePinOnFoldProvider,
              ),
            ],
          );
        },
      ),
    ];
  }

  // ── Live Activity ──

  /// The shared "Login requests: N" Live Activity (plan DUO-61): on or off,
  /// with what it shows. Only where the device supports it (iOS 16.1+).
  List<Widget> _liveActivitySection(
    WidgetRef ref,
    ThemeData theme,
    AppLocalizations l,
  ) {
    final supported =
        ref.watch(liveActivitySupportedProvider).valueOrNull ?? false;
    if (!supported) return const [];
    return [
      const SizedBox(height: 20),
      SectionHeader(l.liveActivitySection),
      const SizedBox(height: 4),
      OptionPills<bool>(
        options: [
          (value: true, label: l.settingOn),
          (value: false, label: l.settingOff),
        ],
        identifiers: const ['live_activity_on', 'live_activity_off'],
        selected: ref.watch(liveActivitiesEnabledProvider),
        onSelected: (v) =>
            ref.read(liveActivitiesEnabledProvider.notifier).set(v),
      ),
      const SizedBox(height: 8),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Text(
          l.liveActivityCaption,
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ),
    ];
  }

  /// A prompt in progress: a second tap on a switch while it is up is
  /// dropped rather than stacking prompts.
  static bool _turnOffPending = false;

  /// Turning a protection off (biometrics for every approval, lock on
  /// fold) needs the device owner: biometrics, or the device passcode when
  /// biometrics are locked out or absent. Otherwise anyone holding the
  /// unlocked app could switch it off and approve without a check.
  ///
  /// A device without a passcode has no owner check at all (and no
  /// biometrics, which need one), so the switch turns off as before; the
  /// demo skips the prompt as [_RequestsScreenState] does for approvals.
  /// False on cancel, failure or error.
  static Future<bool> _confirmTurnOff(
    WidgetRef ref,
    AppLocalizations l,
  ) async {
    if (demoActive || ref.read(runtimeDemoScopeProvider)) return true;
    if (_turnOffPending) return false;
    _turnOffPending = true;
    final biometric = ref.read(biometricServiceProvider);
    try {
      if (!await biometric.isDeviceSupported()) return true;
      return await biometric.authenticateOwner(
        reason: l.securityTurnOffReason,
        alerts: _biometricAlerts(l),
      );
    } catch (_) {
      return false;
    } finally {
      _turnOffPending = false;
    }
  }

  // ── Server ──

  /// Where this session signs in (read-only) and, for a self-hosted server,
  /// its client certificate (view / replace / remove, F1 + A14). The demo
  /// shows no certificate row: nothing in it may touch the real keychain.
  List<Widget> _serverSection(
    BuildContext context,
    WidgetRef ref,
    ThemeData theme,
    AppLocalizations l,
  ) {
    final session = ref.watch(sessionProvider).valueOrNull;
    if (session == null) return const [];
    ServerEnvironment? env;
    try {
      env = session.environment;
    } on FormatException {
      env = null;
    }
    final secondary = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return [
      SectionHeader(l.serverSection),
      const SizedBox(height: 8),
      Semantics(
        identifier: 'text_server_info',
        container: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                env?.isCloud ?? false
                    ? Icons.cloud_outlined
                    : Icons.dns_outlined,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      env == null
                          ? session.serverUrl
                          : serverRegionLabel(env.region, l),
                      style: theme.textTheme.bodyMedium,
                    ),
                    if (env != null) Text(env.baseUrl, style: secondary),
                    Text(l.signedInAs(session.email), style: secondary),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      if (env != null && !env.isCloud && !demoActive) ...[
        const SizedBox(height: 12),
        ClientCertificateSection(
          serverUrl: env.baseUrl,
          margin: const EdgeInsets.symmetric(horizontal: 16),
        ),
      ],
      const SizedBox(height: 20),
    ];
  }

  // ── Cloud sync (Firebase) account section ──

  Widget _accountSection(BuildContext context, WidgetRef ref, ThemeData theme) {
    final authState = ref.watch(authStateProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 32),
        SectionHeader(AppLocalizations.of(context)!.cloudSyncSection),
        const SizedBox(height: 8),
        authState.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(
              height: 20,
              width: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
          error: (_, __) => const SizedBox.shrink(),
          data: (user) => user == null
              ? _signedOut(context, ref, theme)
              : _signedIn(context, ref, theme, user),
        ),
      ],
    );
  }

  Widget _signedOut(BuildContext context, WidgetRef ref, ThemeData theme) {
    // Google works on both platforms and is the reliable path. Apple is shown
    // additionally on iOS/macOS (required by App Store rule 4.8 when a
    // third-party login is offered). Sync identity is per-provider, so use the
    // same provider on all your devices for them to stay in sync.
    final isApplePlatform = defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            AppLocalizations.of(context)!.cloudSyncSignedOutHint,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => _handleSignIn(context,
                  () => ref.read(authServiceProvider).signInWithGoogle()),
              icon: const Icon(Icons.login, size: 18),
              label:
                  Text(AppLocalizations.of(context)!.cloudSyncContinueGoogle),
            ),
          ),
          if (isApplePlatform) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _handleSignIn(context,
                    () => ref.read(authServiceProvider).signInWithApple()),
                icon: const Icon(Icons.apple, size: 18),
                label:
                    Text(AppLocalizations.of(context)!.cloudSyncContinueApple),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _signedIn(
      BuildContext context, WidgetRef ref, ThemeData theme, User user) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.cloud_done,
                  size: 18, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  user.email ??
                      user.displayName ??
                      AppLocalizations.of(context)!.cloudSyncSignedIn,
                  style: theme.textTheme.bodyMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            AppLocalizations.of(context)!.cloudSyncSignedInHint,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          // Offer linking the platform-native provider to THIS account, so the
          // user can sign in either way later while keeping one uid (and one
          // synced settings document).
          if ((defaultTargetPlatform == TargetPlatform.iOS ||
                  defaultTargetPlatform == TargetPlatform.macOS) &&
              !user.providerData.any((p) => p.providerId == 'apple.com')) ...[
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _handleSignIn(context,
                    () => ref.read(authServiceProvider).signInWithApple()),
                icon: const Icon(Icons.apple, size: 18),
                label:
                    Text(AppLocalizations.of(context)!.cloudSyncConnectApple),
              ),
            ),
            const SizedBox(height: 8),
          ],
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => ref.read(authServiceProvider).signOut(),
              icon: const Icon(Icons.logout, size: 18),
              label: Text(AppLocalizations.of(context)!.cloudSyncSignOut),
            ),
          ),
          const SizedBox(height: 4),
          const CloudAccountDeleteButton(),
        ],
      ),
    );
  }

  Future<void> _handleSignIn(
      BuildContext context, Future<Object?> Function() action) async {
    // Diagnostic: show the real outcome in a persistent dialog (SnackBars
    // vanish and debugPrint is a no-op in profile/release builds). A 30s
    // timeout surfaces a hung Firebase credential exchange as an error.
    try {
      await action().timeout(const Duration(seconds: 30));
      if (context.mounted) {
        final l = AppLocalizations.of(context)!;
        _showResultDialog(context, l.cloudSyncSignInSuccessTitle,
            l.cloudSyncSignInSuccessBody);
      }
    } catch (e) {
      if (!context.mounted) return;
      final l = AppLocalizations.of(context)!;
      final message = describeCloudSyncError(e, l);
      if (message == null) return; // cancelled: nothing to report
      _showResultDialog(context, l.cloudSyncSignInResultTitle, message);
    }
  }

  void _showResultDialog(BuildContext context, String title, String body) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SelectableText(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(AppLocalizations.of(ctx)!.ok),
          ),
        ],
      ),
    );
  }
}

/// The localized texts of local_auth's own iOS alerts (the lockout alert).
BiometricAlerts _biometricAlerts(AppLocalizations l) =>
    BiometricAlerts(lockedOut: l.biometricLockedOutAlert, ok: l.ok);
