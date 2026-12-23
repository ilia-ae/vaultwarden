// Settings (DESIGN.md §5.16, §8.3, §9 B16, B23, B37, B45): one root list on
// compact frames, categories | detail on the spread; pickers are pushed
// checkmark lists (R13). Protections turn off only through an alert with no
// default and the device owner's check.
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../app.dart';
import '../../demo_fixtures.dart' show demoActive;
import '../../l10n/app_localizations.dart';
import '../../models/server_environment.dart';
import '../../providers/service_providers.dart';
import '../../providers/session_provider.dart';
import '../../services/biometric_service.dart' show BiometricAlerts;
import '../../services/client_cert_service.dart' show ClientCertificateInfo;
import '../../services/duo_geometry.dart';
import '../../services/live_activity_service.dart';
import '../../services/settings_sync.dart';
import '../../theme/ds.dart';
import '../../utils/error_formatter.dart' show describeCloudSyncError;
import '../../widgets/client_cert_section.dart';
import '../../widgets/cloud_account_delete_button.dart';
import '../frame.dart';
import '../home/home_state.dart' show ownerCheckPendingProvider;
import '../kit/controls.dart';
import '../kit/faces.dart' show AppMark;
import '../kit/overlays.dart';
import '../kit/rows.dart';
import '../kit/surface.dart';
import '../pin/pin_settings.dart';
import '../requests/request_view.dart';

/// Desk keep-awake (local only, off by default; A1 #11).
final deskKeepAwakeProvider = StateProvider<bool>(
  (ref) => ref.watch(settingsServiceProvider).deskKeepAwake,
  dependencies: [settingsServiceProvider],
);

/// The title of a settings page.
String settingsTitle(AppLocalizations l, String id) => switch (id) {
      'security' => l.setSecurity,
      'requests' => l.setRequests,
      'appearance' => l.setAppearance,
      'sync' => l.setSync,
      'pinTools' => l.setPinTools,
      'about' => l.setAbout,
      'account' => l.setAccountServer,
      'autoLock' => l.setAutoLock,
      'poll' => l.setCheckRequests,
      'theme' => l.setTheme,
      'language' => l.setLanguage,
      _ => l.tabSettings,
    };

/// The categories of the spread's left page (§5.16).
const _categories = {'security', 'requests', 'appearance', 'sync', 'pinTools', 'about', 'account'};

/// Whether [id] is a category page (not a picker pushed from one).
bool isSettingsCategory(String id) => _categories.contains(id);

/// The category a page belongs to: a picker keeps its category marked on
/// the spread (R13, B45).
String settingsCategoryOf(String id) => switch (id) {
      'autoLock' => 'security',
      'poll' => 'requests',
      'theme' || 'language' => 'appearance',
      _ => id,
    };

/// Stand / Desk: where the fold band lies in the view (from its top).
typedef SettingsStandSplit = ({double foldTop, double foldBottom});

/// R8 on Stand / Desk: [top] scrolls above the fold band, [bottom] below
/// it, so no row or text is ever inside the band.
Widget _standSplitView(SettingsStandSplit split, EdgeInsets padding,
        List<Widget> top, List<Widget> bottom) =>
    Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: split.foldTop,
        child: ListView(
            padding: padding.copyWith(bottom: DsSize.s16), children: top),
      ),
      SizedBox(height: split.foldBottom - split.foldTop),
      Expanded(
        child: ListView(
            padding: padding.copyWith(top: DsSize.s16), children: bottom),
      ),
    ]);

/// A stored client certificate that is still valid for [url] (the account
/// card says "Certificate valid" only then, B16).
final _certValidProvider =
    FutureProvider.autoDispose.family<bool, String>((ref, url) async {
  final service = ref.watch(clientCertServiceProvider);
  final ClientCertificateInfo? info = await service.info(url);
  if (info == null) return false;
  final end = info.notAfter;
  return end == null || end.isAfter(DateTime.now().toUtc());
});

/// The server as the user typed it: host, and the port when it is not the
/// scheme's default ("vault.example.com:2053").
String serverLabel(String url) {
  final u = Uri.tryParse(url);
  if (u == null || u.host.isEmpty) return url;
  return u.hasPort ? '${u.host}:${u.port}' : u.host;
}

/// "Box on ground, rule on page" (§5.15): the spread's right page shows
/// its groups as ruled rows at the content edge (B45); elsewhere a box.
Widget _box(bool onPage, List<Widget> rows) =>
    onPage ? RuledRows(children: rows) : InsetBox(children: rows);

/// A row's inner padding: none on page (the text starts at the content
/// left, B45), 16 inside a box.
EdgeInsetsDirectional _rowPadFor(bool onPage) => onPage
    ? EdgeInsetsDirectional.zero
    : const EdgeInsetsDirectional.symmetric(horizontal: DsSize.s16);

/// A footer under its group: at the content left on page, 16 in on ground.
Widget _footer(bool onPage, String text) =>
    SectionFooter(text, inset: onPage ? 0 : DsSize.s16);

String timeoutLabel(AppLocalizations l, int s) => switch (s) {
      0 => l.timeoutImmediately,
      15 => l.setSeconds(15),
      60 => l.setMinutes(1),
      300 => l.setMinutes(5),
      900 => l.setMinutes(15),
      -1 => l.timeoutNever,
      _ => s < 60 ? l.setSeconds(s) : l.setMinutes(s ~/ 60),
    };

String pollLabel(AppLocalizations l, int s) =>
    s < 60 ? l.setSeconds(s) : l.setMinutes(s ~/ 60);

String themeLabel(AppLocalizations l, ThemeMode m) => switch (m) {
      ThemeMode.dark => l.setThemeDark,
      ThemeMode.light => l.setThemeLight,
      ThemeMode.system => l.setThemeSystem,
    };

String languageLabel(AppLocalizations l, Locale? locale) {
  for (final o in appLanguageOptions(l)) {
    if (o.value == locale) return o.label;
  }
  return l.languageSystem;
}

bool _hasHinge(WidgetRef ref) =>
    ref.watch(duoGeometryServiceProvider).state.value?.hasHinge ?? false;

/// Turning a protection off: an alert without a default, then the device
/// owner (biometrics or passcode). The demo skips the owner check. On the
/// spread the alert opens on the page of the switch ([context]'s, R8).
bool _turnOffPending = false;
Future<bool> _confirmTurnOff(BuildContext context, WidgetRef ref,
    {required String title, required String body}) async {
  final l = AppLocalizations.of(context)!;
  if (_turnOffPending) return false;
  final ok = await showDsAlert(context,
      title: title,
      message: body,
      cancelLabel: l.cancel,
      actionLabel: l.setTurnOff,
      destructive: true,
      anchorPoint: dsTriggerAnchor(context));
  if (!ok) return false;
  if (demoActive || ref.read(runtimeDemoScopeProvider)) return true;
  _turnOffPending = true;
  final biometric = ref.read(biometricServiceProvider);
  final pending = ref.read(ownerCheckPendingProvider.notifier);
  try {
    if (!await biometric.isDeviceSupported()) return true;
    // §5.24: the shell shows the Touch ID cue while the owner is asked.
    pending.state = true;
    return await biometric.authenticateOwner(
      reason: l.securityTurnOffReason,
      alerts: BiometricAlerts(lockedOut: l.biometricLockedOutAlert, ok: l.ok),
    );
  } catch (_) {
    return false;
  } finally {
    _turnOffPending = false;
    if (pending.mounted) pending.state = false;
  }
}

/// Log out, after an action sheet. On the spread it opens at [anchorPoint],
/// by default on the page that holds [context] (the categories' or
/// Account's, R8).
Future<void> confirmLogout(BuildContext context, WidgetRef ref,
    {Offset? anchorPoint}) async {
  final l = AppLocalizations.of(context)!;
  final session = ref.read(sessionProvider).valueOrNull;
  final host = session == null ? '' : Uri.tryParse(session.serverUrl)?.host ?? '';
  final ok = await showDsActionSheet<bool>(context,
      title: l.setLogoutTitle(ltr(host)),
      message: l.setLogoutBody,
      actions: [
        DsSheetAction(l.setLogout, true,
            destructive: true, semanticsIdentifier: 'btn_logout_confirm'),
      ],
      cancelLabel: l.cancel,
      anchorPoint: anchorPoint ?? dsTriggerAnchor(context));
  if (ok == true) await ref.read(sessionProvider.notifier).logout();
}

// ── Root ──

class SettingsRootView extends ConsumerWidget {
  const SettingsRootView({
    super.key,
    required this.onOpen,
    required this.frame,
    this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 24),
    this.selectedCategory,
    this.standSplit,
  });

  final void Function(String id) onOpen;
  final UiFrame frame;
  final EdgeInsets padding;

  /// Spread: the category shown on the right page.
  final String? selectedCategory;

  /// Stand / Desk: the fold band to keep clear (R8).
  final SettingsStandSplit? standSplit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    // Spread: marked while Account fills the right page, as the shown
    // category is (B45; §0 rule 5: the nearest specified board).
    final account = _accountCard(context, ref, l, frame, onOpen,
        selected: frame == UiFrame.spread
            ? selectedCategory == 'account'
            : null);

    if (frame == UiFrame.spread) {
      Widget cat(String id, AppGlyph g) => CategoryRow(
            glyph: g,
            label: settingsTitle(l, id),
            selected: selectedCategory == id,
            identifier: 'setting_category_$id',
            onTap: () => onOpen(id),
          );
      return ListView(padding: padding, children: [
        Semantics(header: true, child: Text(l.tabSettings, style: ds.text.title3)),
        const SizedBox(height: 16),
        InsetBox(children: [account]),
        const SizedBox(height: 16),
        InsetBox(dividerIndent: 56, children: [
          cat('security', AppGlyph.lock),
          cat('requests', AppGlyph.tray),
          cat('appearance', AppGlyph.eye),
          if (firebaseReady) cat('sync', AppGlyph.server),
          cat('pinTools', AppGlyph.keyHorizontal),
          cat('about', AppGlyph.infoCircle),
        ]),
        const SizedBox(height: 16),
        InsetBox(children: [
          DestructiveRow(
              label: l.setLogout,
              identifier: 'btn_logout',
              onTap: () => confirmLogout(context, ref)),
        ]),
      ]);
    }

    // B16: account; SECURITY; REQUESTS; APPEARANCE; SYNC; PIN TOOLS; About;
    // Log out.
    final head = [
      InsetBox(children: [account]),
      ..._securityGroup(context, ref, l, onOpen),
    ];
    final rest = [
      ..._requestsGroup(context, ref, l, onOpen, frame: frame),
      ..._appearanceGroup(context, ref, l, onOpen),
      if (firebaseReady) ...[
        const SizedBox(height: 24),
        SectionHeader(l.setSync),
        InsetBox(children: [
          ValueRow(
            label: l.setSettingsSync,
            value: ref.watch(authStateProvider).valueOrNull == null
                ? l.setSyncOff
                : l.setSyncOn,
            onTap: () => onOpen('sync'),
          ),
        ]),
      ],
      const SizedBox(height: 24),
      SectionHeader(l.setPinTools),
      const PinToolsSettings(),
      const SizedBox(height: 24),
      InsetBox(children: [
        NavRow(label: l.setAbout, onTap: () => onOpen('about')),
      ]),
      const SizedBox(height: 24),
      InsetBox(children: [
        DestructiveRow(
            label: l.setLogout,
            identifier: 'btn_logout',
            onTap: () => confirmLogout(context, ref)),
      ]),
    ];
    final split = standSplit;
    if (split != null) return _standSplitView(split, padding, head, rest);
    return ListView(padding: padding, children: [...head, ...rest]);
  }
}

/// The account card (§5.16, B16): email, server and the certificate's
/// real state ("Certificate valid" only for a stored, unexpired one).
/// [selected]: see [AccountRow.selected].
Widget _accountCard(BuildContext context, WidgetRef ref, AppLocalizations l,
    UiFrame frame, void Function(String) onOpen, {bool? selected}) {
  final session = ref.watch(sessionProvider).valueOrNull;
  final email = session?.email ?? '';
  final host = session == null ? '' : Uri.tryParse(session.serverUrl)?.host ?? '';
  var certValid = false;
  if (session != null && !demoActive) {
    try {
      final env = session.environment;
      if (!env.isCloud) {
        certValid =
            ref.watch(_certValidProvider(env.baseUrl)).valueOrNull ?? false;
      }
    } on FormatException {
      certValid = false;
    }
  }
  return AccountRow(
    initial: email.isEmpty ? '?' : email.characters.first.toUpperCase(),
    email: email,
    subtitle: certValid ? '${ltr(host)} · ${l.setCertValid}' : ltr(host),
    compact: frame == UiFrame.cover || frame == UiFrame.spread,
    selected: selected,
    identifier: 'text_server_info',
    onTap: () => onOpen('account'),
  );
}

List<Widget> _securityGroup(BuildContext context, WidgetRef ref,
    AppLocalizations l, void Function(String) onOpen,
    {bool header = true, UiFrame? frame, bool onPage = false}) {
  final kind = ref.watch(biometricKindProvider);
  final method = kind.label(l);
  final methodStart = kind.labelStart(l);
  final approveBio = ref.watch(approveBiometricProvider);
  final hinge = _hasHinge(ref);
  return [
    if (header) ...[const SizedBox(height: 24), SectionHeader(l.setSecurity)],
    _box(onPage, [
      SwitchRow(
        padding: _rowPadFor(onPage),
        label: l.setApproveWith(methodStart),
        value: approveBio,
        weakened: !approveBio,
        weakenedLabel: l.setWeakened,
        identifier: 'setting_approve_biometric',
        onChanged: (v) async {
          if (!v &&
              !await _confirmTurnOff(context, ref,
                  title: l.setTurnOffTitle(method), body: l.setTurnOffBody)) {
            return;
          }
          ref.read(approveBiometricProvider.notifier).state = v;
        },
      ),
      ValueRow(
        padding: _rowPadFor(onPage),
        label: l.setAutoLock,
        value: timeoutLabel(l, ref.watch(lockTimeoutProvider)),
        weakened: ref.watch(lockTimeoutProvider) == -1,
        identifier: 'setting_auto_lock',
        onTap: () => onOpen('autoLock'),
      ),
      if (hinge) ...[
        SwitchRow(
        padding: _rowPadFor(onPage),
          label: l.setLockClosed,
          value: ref.watch(lockOnFoldProvider),
          identifier: 'setting_lock_on_fold',
          onChanged: (v) async {
            if (!v &&
                !await _confirmTurnOff(context, ref,
                    title: l.setTurnOffLockTitle, body: l.setTurnOffLockBody)) {
              return;
            }
            ref.read(lockOnFoldProvider.notifier).state = v;
          },
        ),
        SwitchRow(
        padding: _rowPadFor(onPage),
          label: l.setWipeClosed,
          value: ref.watch(wipePinOnFoldProvider),
          identifier: 'setting_wipe_pin_on_fold',
          onChanged: (v) => ref.read(wipePinOnFoldProvider.notifier).state = v,
        ),
        SwitchRow(
        padding: _rowPadFor(onPage),
          label: l.setDeskAwake,
          value: ref.watch(deskKeepAwakeProvider),
          identifier: 'setting_desk_awake',
          onChanged: (v) {
            ref.read(deskKeepAwakeProvider.notifier).state = v;
            ref.read(settingsServiceProvider).setDeskKeepAwake(v);
          },
        ),
      ],
    ]),
    // B16 / B37: "Asked right before each approval."; B45 (the spread's
    // Security page) names the method.
    _footer(onPage, approveBio
        ? (frame == UiFrame.spread
            ? l.setApproveFooterMethod(methodStart)
            : l.setApproveFooter)
        : l.setWeakened),
  ];
}

List<Widget> _requestsGroup(BuildContext context, WidgetRef ref,
    AppLocalizations l, void Function(String) onOpen,
    {bool header = true, UiFrame? frame, bool onPage = false}) {
  final poll = pollLabel(l, ref.watch(pollIntervalProvider));
  final laSupported = ref.watch(liveActivitySupportedProvider).valueOrNull ?? false;
  return [
    if (header) ...[const SizedBox(height: 24), SectionHeader(l.setRequests)],
    _box(onPage, [
      ValueRow(
        padding: _rowPadFor(onPage),
        label: l.setCheckRequests,
        // B37: the cover's narrow row says "15 s"; elsewhere "Every 15 s".
        value: frame == UiFrame.cover ? poll : l.setEvery(poll),
        identifier: 'setting_poll',
        onTap: () => onOpen('poll'),
      ),
      if (laSupported)
        SwitchRow(
        padding: _rowPadFor(onPage),
          label: l.setLiveActivity,
          value: ref.watch(liveActivitiesEnabledProvider),
          identifier: 'setting_live_activity',
          onChanged: (v) => ref.read(liveActivitiesEnabledProvider.notifier).set(v),
        ),
    ]),
    if (laSupported) _footer(onPage, l.setLiveActivityFooter),
  ];
}

List<Widget> _appearanceGroup(BuildContext context, WidgetRef ref,
    AppLocalizations l, void Function(String) onOpen,
    {bool header = true, bool onPage = false}) {
  return [
    if (header) ...[const SizedBox(height: 24), SectionHeader(l.setAppearance)],
    _box(onPage, [
      ValueRow(
        padding: _rowPadFor(onPage),
        label: l.setTheme,
        value: themeLabel(l, ref.watch(themeModeProvider)),
        identifier: 'setting_theme',
        onTap: () => onOpen('theme'),
      ),
      ValueRow(
        padding: _rowPadFor(onPage),
        label: l.setLanguage,
        value: languageLabel(l, ref.watch(localeProvider)),
        identifier: 'setting_language',
        onTap: () => onOpen('language'),
      ),
    ]),
  ];
}

// ── Detail pages ──

class SettingsDetailView extends ConsumerWidget {
  const SettingsDetailView({
    super.key,
    required this.id,
    required this.onOpen,
    required this.onDone,
    required this.frame,
    this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 24),
    this.onBack,
    this.standSplit,
  });

  final String id;
  final void Function(String id) onOpen;
  final VoidCallback onDone;
  final UiFrame frame;
  final EdgeInsets padding;

  /// Spread: a pushed picker's Back, in the page's own header (§4.3, B43).
  final VoidCallback? onBack;

  /// Stand / Desk: the fold band to keep clear (R8): the page scrolls in
  /// the part above it.
  final SettingsStandSplit? standSplit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final spread = frame == UiFrame.spread;
    final back = onBack;
    final heading = Semantics(
        header: true,
        child: Text(settingsTitle(l, id), style: ds.text.title3));
    final title = spread
        ? [
            if (back == null)
              heading
            else
              SizedBox(
                height: DsSize.glassCircle,
                child: Row(children: [
                  GlassCircle(
                    glyph: AppGlyph.chevronBackward,
                    semanticLabel: l.stripBack,
                    semanticsIdentifier: 'btn_back',
                    onPressed: back,
                  ),
                  const SizedBox(width: DsSize.s12),
                  Expanded(child: heading),
                ]),
              ),
            const SizedBox(height: 16),
          ]
        : const <Widget>[];

    List<Widget> picker<T>(List<({T value, String label})> options, T current,
        void Function(T) set, {T? weakened}) {
      return [
        _box(spread, [
          for (final o in options)
            OptionRow(
              padding: _rowPadFor(spread),
              label: o.label,
              chosen: o.value == current,
              identifier: 'option_${o.value}',
              // §8.3 "Never ▲": the choice that weakens a protection is
              // marked before it is made (the footer words it once chosen;
              // the row's name stays the option's own).
              weakened: weakened != null && o.value == weakened,
              onTap: () => set(o.value),
            ),
        ]),
      ];
    }

    final children = switch (id) {
      'security' =>
        _securityGroup(context, ref, l, onOpen,
            header: false, frame: frame, onPage: spread),
      'requests' =>
        _requestsGroup(context, ref, l, onOpen,
            header: false, frame: frame, onPage: spread),
      'appearance' => _appearanceGroup(context, ref, l, onOpen,
          header: false, onPage: spread),
      'autoLock' => [
          ...picker<int>([
            for (final s in const [0, 15, 60, 300, 900, -1])
              (value: s, label: timeoutLabel(l, s)),
          ], ref.watch(lockTimeoutProvider),
              (v) => ref.read(lockTimeoutProvider.notifier).state = v,
              weakened: -1),
          if (ref.watch(lockTimeoutProvider) == -1)
            _footer(spread, l.setWeakened),
        ],
      'poll' => picker<int>([
          for (final s in const [5, 15, 30, 60]) (value: s, label: pollLabel(l, s)),
        ], ref.watch(pollIntervalProvider),
            (v) => ref.read(pollIntervalProvider.notifier).state = v),
      'theme' => picker<ThemeMode>([
          (value: ThemeMode.dark, label: l.setThemeDarkDefault),
          (value: ThemeMode.light, label: l.setThemeLight),
          (value: ThemeMode.system, label: l.setThemeSystem),
        ], ref.watch(themeModeProvider),
            (v) => ref.read(themeModeProvider.notifier).state = v),
      'language' => picker<Locale?>(appLanguageOptions(l),
          ref.watch(localeProvider), (v) => ref.read(localeProvider.notifier).state = v),
      'account' => _account(context, ref, l, onPage: spread),
      'sync' => [_SyncPage(onPage: spread)],
      'about' => [_About(onPage: spread)],
      // B16 "PIN TOOLS", RD-62: the PIN preferences ("Show legacy tools").
      'pinTools' => [PinToolsSettings(onPage: spread)],
      _ => const <Widget>[],
    };
    final split = standSplit;
    if (split != null) {
      return _standSplitView(split, padding, children, const []);
    }
    return ListView(padding: padding, children: [...title, ...children]);
  }

  List<Widget> _account(BuildContext context, WidgetRef ref, AppLocalizations l,
      {bool onPage = false}) {
    final session = ref.watch(sessionProvider).valueOrNull;
    if (session == null) return const [];
    ServerEnvironment? env;
    try {
      env = session.environment;
    } on FormatException {
      env = null;
    }
    return [
      _box(onPage, [
        InfoRow(
            padding: _rowPadFor(onPage),
            label: l.setServer,
            value: serverLabel(env == null ? session.serverUrl : env.baseUrl)),
        InfoRow(
            padding: _rowPadFor(onPage),
            label: l.setAccount,
            value: session.email),
      ]),
      if (env != null && !env.isCloud && !demoActive) ...[
        const SizedBox(height: 24),
        SectionHeader(l.setClientCert),
        ClientCertificateSection(serverUrl: env.baseUrl),
      ],
      const SizedBox(height: 24),
      _box(onPage, [
        DestructiveRow(
            padding: _rowPadFor(onPage),
            label: l.setLogout,
            identifier: 'btn_logout',
            onTap: () => confirmLogout(context, ref)),
      ]),
    ];
  }
}

class _About extends StatelessWidget {
  const _About({this.onPage = false});

  final bool onPage;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return FutureBuilder<PackageInfo>(
      future: PackageInfo.fromPlatform(),
      builder: (context, snap) {
        final v = snap.data == null
            ? ''
            : '${snap.data!.version} (${snap.data!.buildNumber})';
        // §3.10: the app mark on About.
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AppMark(size: 56, semanticLabel: l.appTitle),
          const SizedBox(height: DsSize.s16),
          _box(onPage, [
            InfoRow(
                padding: _rowPadFor(onPage), label: l.setVersion, value: v),
            NavRow(
              padding: _rowPadFor(onPage),
              label: l.setLicenses,
              onTap: () =>
                  showLicensePage(context: context, applicationVersion: v),
            ),
          ]),
        ]);
      },
    );
  }
}

/// Settings sync (Firebase): sign in with Google / Apple, link Apple, sign
/// out, delete the sync account. Results are a line under the buttons.
class _SyncPage extends ConsumerStatefulWidget {
  const _SyncPage({this.onPage = false});

  final bool onPage;

  @override
  ConsumerState<_SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends ConsumerState<_SyncPage> {
  String? _result;
  bool _busy = false;

  Future<void> _run(Future<Object?> Function() action) async {
    final l = AppLocalizations.of(context)!;
    setState(() {
      _busy = true;
      _result = null;
    });
    try {
      await action().timeout(const Duration(seconds: 30));
      if (mounted) setState(() => _result = l.cloudSyncSignInSuccessBody);
    } catch (e) {
      if (!mounted) return;
      final message = describeCloudSyncError(e, l);
      setState(() => _result = message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final user = ref.watch(authStateProvider).valueOrNull;
    final apple = defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
    final auth = ref.read(authServiceProvider);
    final buttons = <Widget>[
      if (user == null) ...[
        DsButton.neutral(
            label: l.cloudSyncContinueGoogle,
            expand: true,
            busy: _busy,
            onPressed: () => _run(auth.signInWithGoogle)),
        if (apple)
          DsButton.neutral(
              label: l.cloudSyncContinueApple,
              expand: true,
              onPressed: _busy ? null : () => _run(auth.signInWithApple)),
      ] else ...[
        if (apple && !_hasApple(user))
          DsButton.neutral(
              label: l.cloudSyncConnectApple,
              expand: true,
              onPressed: _busy ? null : () => _run(auth.signInWithApple)),
        DsButton.neutral(
            label: l.cloudSyncSignOut,
            expand: true,
            onPressed: () => auth.signOut()),
        CloudAccountDeleteButton(
            onResult: (line) {
              if (mounted) setState(() => _result = line);
            }),
      ],
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (user != null)
        _box(widget.onPage, [
          InfoRow(
              padding: _rowPadFor(widget.onPage),
              label: l.setAccount,
              value: user.email ?? user.displayName ?? ''),
        ]),
      _footer(widget.onPage,
          user == null ? l.cloudSyncSignedOutHint : l.cloudSyncSignedInHint),
      const SizedBox(height: 16),
      for (var i = 0; i < buttons.length; i++) ...[
        if (i > 0) const SizedBox(height: 12),
        buttons[i],
      ],
      if (_result != null) ...[
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: Text(_result!, style: ds.text.footnote.copyWith(color: ds.colors.label2)),
        ),
      ],
    ]);
  }

  bool _hasApple(User user) => user.providerData.any((p) => p.providerId == 'apple.com');
}
