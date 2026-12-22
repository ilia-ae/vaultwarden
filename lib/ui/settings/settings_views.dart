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
import '../../services/duo_geometry.dart';
import '../../services/live_activity_service.dart';
import '../../services/settings_sync.dart';
import '../../theme/ds.dart';
import '../../utils/error_formatter.dart' show describeCloudSyncError;
import '../../widgets/client_cert_section.dart';
import '../../widgets/cloud_account_delete_button.dart';
import '../frame.dart';
import '../kit/controls.dart';
import '../kit/overlays.dart';
import '../kit/rows.dart';
import '../kit/surface.dart';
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
/// owner (biometrics or passcode). The demo skips the owner check.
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
      destructive: true);
  if (!ok) return false;
  if (demoActive || ref.read(runtimeDemoScopeProvider)) return true;
  _turnOffPending = true;
  final biometric = ref.read(biometricServiceProvider);
  try {
    if (!await biometric.isDeviceSupported()) return true;
    return await biometric.authenticateOwner(
      reason: l.securityTurnOffReason,
      alerts: BiometricAlerts(lockedOut: l.biometricLockedOutAlert, ok: l.ok),
    );
  } catch (_) {
    return false;
  } finally {
    _turnOffPending = false;
  }
}

Future<void> confirmLogout(BuildContext context, WidgetRef ref) async {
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
      cancelLabel: l.cancel);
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
  });

  final void Function(String id) onOpen;
  final UiFrame frame;
  final EdgeInsets padding;

  /// Spread: the category shown on the right page.
  final String? selectedCategory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final session = ref.watch(sessionProvider).valueOrNull;
    final email = session?.email ?? '';
    final host = session == null ? '' : Uri.tryParse(session.serverUrl)?.host ?? '';
    final account = AccountRow(
      initial: email.isEmpty ? '?' : email.characters.first.toUpperCase(),
      email: email,
      subtitle: '${ltr(host)} · ${l.setCertValid}',
      compact: frame == UiFrame.cover || frame == UiFrame.spread,
      identifier: 'text_server_info',
      onTap: () => onOpen('account'),
    );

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

    return ListView(padding: padding, children: [
      InsetBox(children: [account]),
      ..._securityGroup(context, ref, l, onOpen),
      ..._requestsGroup(context, ref, l, onOpen),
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
      InsetBox(children: [
        NavRow(label: l.setPinTools, onTap: () => onOpen('pinTools')),
        NavRow(label: l.setAbout, onTap: () => onOpen('about')),
      ]),
      const SizedBox(height: 24),
      InsetBox(children: [
        DestructiveRow(
            label: l.setLogout,
            identifier: 'btn_logout',
            onTap: () => confirmLogout(context, ref)),
      ]),
    ]);
  }
}

List<Widget> _securityGroup(BuildContext context, WidgetRef ref,
    AppLocalizations l, void Function(String) onOpen,
    {bool header = true}) {
  final kind = ref.watch(biometricKindProvider);
  final method = kind.label(l);
  final methodStart = kind.labelStart(l);
  final approveBio = ref.watch(approveBiometricProvider);
  final hinge = _hasHinge(ref);
  return [
    if (header) ...[const SizedBox(height: 24), SectionHeader(l.setSecurity)],
    InsetBox(children: [
      SwitchRow(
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
        label: l.setAutoLock,
        value: timeoutLabel(l, ref.watch(lockTimeoutProvider)),
        weakened: ref.watch(lockTimeoutProvider) == -1,
        identifier: 'setting_auto_lock',
        onTap: () => onOpen('autoLock'),
      ),
      if (hinge) ...[
        SwitchRow(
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
          label: l.setWipeClosed,
          value: ref.watch(wipePinOnFoldProvider),
          identifier: 'setting_wipe_pin_on_fold',
          onChanged: (v) => ref.read(wipePinOnFoldProvider.notifier).state = v,
        ),
        SwitchRow(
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
    SectionFooter(approveBio ? l.setApproveFooter : l.setWeakened),
  ];
}

List<Widget> _requestsGroup(BuildContext context, WidgetRef ref,
    AppLocalizations l, void Function(String) onOpen,
    {bool header = true}) {
  final laSupported = ref.watch(liveActivitySupportedProvider).valueOrNull ?? false;
  return [
    if (header) ...[const SizedBox(height: 24), SectionHeader(l.setRequests)],
    InsetBox(children: [
      ValueRow(
        label: l.setCheckRequests,
        value: l.setEvery(pollLabel(l, ref.watch(pollIntervalProvider))),
        identifier: 'setting_poll',
        onTap: () => onOpen('poll'),
      ),
      if (laSupported)
        SwitchRow(
          label: l.setLiveActivity,
          value: ref.watch(liveActivitiesEnabledProvider),
          identifier: 'setting_live_activity',
          onChanged: (v) => ref.read(liveActivitiesEnabledProvider.notifier).set(v),
        ),
    ]),
    if (laSupported) SectionFooter(l.setLiveActivityFooter),
  ];
}

List<Widget> _appearanceGroup(BuildContext context, WidgetRef ref,
    AppLocalizations l, void Function(String) onOpen,
    {bool header = true}) {
  return [
    if (header) ...[const SizedBox(height: 24), SectionHeader(l.setAppearance)],
    InsetBox(children: [
      ValueRow(
        label: l.setTheme,
        value: themeLabel(l, ref.watch(themeModeProvider)),
        identifier: 'setting_theme',
        onTap: () => onOpen('theme'),
      ),
      ValueRow(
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
  });

  final String id;
  final void Function(String id) onOpen;
  final VoidCallback onDone;
  final UiFrame frame;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final spread = frame == UiFrame.spread;
    final title = spread
        ? [
            Semantics(
                header: true,
                child: Text(settingsTitle(l, id), style: ds.text.title3)),
            const SizedBox(height: 16),
          ]
        : const <Widget>[];

    List<Widget> picker<T>(List<({T value, String label})> options, T current,
        void Function(T) set, {T? weakened}) {
      return [
        InsetBox(children: [
          for (final o in options)
            OptionRow(
              label: o.label,
              chosen: o.value == current,
              identifier: 'option_${o.value}',
              onTap: () => set(o.value),
            ),
        ]),
      ];
    }

    final children = switch (id) {
      'security' => _securityGroup(context, ref, l, onOpen, header: false),
      'requests' => _requestsGroup(context, ref, l, onOpen, header: false),
      'appearance' => _appearanceGroup(context, ref, l, onOpen, header: false),
      'autoLock' => [
          ...picker<int>([
            for (final s in const [0, 15, 60, 300, 900, -1])
              (value: s, label: timeoutLabel(l, s)),
          ], ref.watch(lockTimeoutProvider),
              (v) => ref.read(lockTimeoutProvider.notifier).state = v),
          if (ref.watch(lockTimeoutProvider) == -1) SectionFooter(l.setWeakened),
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
      'account' => _account(context, ref, l),
      'sync' => [const _SyncPage()],
      'about' => [const _About()],
      'pinTools' => [
          InsetBox(children: [
            InfoRow(label: l.pinToolsTitle, value: ''),
          ]),
        ],
      _ => const <Widget>[],
    };
    return ListView(padding: padding, children: [...title, ...children]);
  }

  List<Widget> _account(BuildContext context, WidgetRef ref, AppLocalizations l) {
    final session = ref.watch(sessionProvider).valueOrNull;
    if (session == null) return const [];
    ServerEnvironment? env;
    try {
      env = session.environment;
    } on FormatException {
      env = null;
    }
    return [
      InsetBox(children: [
        InfoRow(
            label: l.setServer,
            value: env == null ? session.serverUrl : Uri.parse(env.baseUrl).host),
        InfoRow(label: l.setAccount, value: session.email),
      ]),
      if (env != null && !env.isCloud && !demoActive) ...[
        const SizedBox(height: 24),
        SectionHeader(l.setClientCert),
        ClientCertificateSection(serverUrl: env.baseUrl),
      ],
      const SizedBox(height: 24),
      InsetBox(children: [
        DestructiveRow(
            label: l.setLogout,
            identifier: 'btn_logout',
            onTap: () => confirmLogout(context, ref)),
      ]),
    ];
  }
}

class _About extends StatelessWidget {
  const _About();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return FutureBuilder<PackageInfo>(
      future: PackageInfo.fromPlatform(),
      builder: (context, snap) {
        final v = snap.data == null
            ? ''
            : '${snap.data!.version} (${snap.data!.buildNumber})';
        return InsetBox(children: [
          InfoRow(label: l.setVersion, value: v),
          NavRow(
            label: l.setLicenses,
            onTap: () => showLicensePage(context: context, applicationVersion: v),
          ),
        ]);
      },
    );
  }
}

/// Settings sync (Firebase): sign in with Google / Apple, link Apple, sign
/// out, delete the sync account. Results are a line under the buttons.
class _SyncPage extends ConsumerStatefulWidget {
  const _SyncPage();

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
        const CloudAccountDeleteButton(),
      ],
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (user != null)
        InsetBox(children: [
          InfoRow(label: l.setAccount, value: user.email ?? user.displayName ?? ''),
        ]),
      SectionFooter(user == null ? l.cloudSyncSignedOutHint : l.cloudSyncSignedInHint),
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
