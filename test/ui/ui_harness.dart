// Shared harness for the tests of the new UI (lib/ui, DESIGN.md): pumps the
// signed-in shell in a chosen frame with fake services, and offers the
// helpers the tests share. Files that need more add private helpers of their
// own; this file stays small and stable.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart' show BiometricType;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/layout/adaptive.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/models/risk.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/providers/service_providers.dart';
import 'package:vault_approver/providers/verify_state.dart';
import 'package:vault_approver/screens/pin/pin_session.dart';
import 'package:vault_approver/services/biometric_service.dart';
import 'package:vault_approver/services/duo_geometry.dart';
import 'package:vault_approver/ui/home/home_shell.dart';
import 'package:vault_approver/ui/home/home_state.dart';

import '../providers/provider_fakes.dart';
import '../screens/pin/pin_harness.dart';

export '../providers/provider_fakes.dart' show Harness, testRequest;
export '../screens/pin/pin_harness.dart'
    show byId, mockPrivacyChannel, sendPrivacyEvent, setLifecycle;

/// English strings, for expectations.
final AppLocalizations en = lookupAppLocalizations(const Locale('en'));

/// A window to pump the app in: logical size, safe-area insets and what the
/// Duo bridge reports for it (null = no bridge: iPhone, Android, iPad).
class UiWindow {
  const UiWindow(this.name, this.size, this.padding, [this.geometry]);

  final String name;
  final Size size;
  final EdgeInsets padding;
  final DuoGeometry? geometry;

  @override
  String toString() => name;
}

/// iPhone (DESIGN.md §4: PH, 402×874).
const phone = UiWindow(
    'phone 402×874', Size(402, 874), EdgeInsets.only(top: 54, bottom: 34));

/// iPhone Duo cover (OUT, 466×678): a 91 pt vertical system bar on the right.
const cover = UiWindow(
  'cover 466×678',
  Size(466, 678),
  EdgeInsets.only(right: 91, bottom: 21),
  DuoGeometry(
      verticalBarEdge: VerticalBarEdge.trailing, hinge: HingeStatus.closed),
);

/// iPhone Duo inner display, landscape (INL, 951×669): fold at x ≈ 475.5.
const spread = UiWindow(
  'spread 951×669',
  Size(951, 669),
  EdgeInsets.only(right: 84, bottom: 20),
  DuoGeometry(
    fold: Rect.fromLTRB(455.5, 0, 495.5, 669),
    verticalBarEdge: VerticalBarEdge.trailing,
    hinge: HingeStatus.flat,
  ),
);

/// iPhone Duo inner display, portrait (INP, 669×951): fold at y ≈ 475.5.
const stand = UiWindow(
  'stand 669×951',
  Size(669, 951),
  EdgeInsets.only(top: 40, bottom: 20),
  DuoGeometry(
      fold: Rect.fromLTRB(0, 455.5, 669, 495.5), hinge: HingeStatus.flat),
);

/// The same, half-open on a table (DESK).
const desk = UiWindow(
  'desk 669×951',
  Size(669, 951),
  EdgeInsets.only(top: 40, bottom: 20),
  DuoGeometry(
      fold: Rect.fromLTRB(0, 455.5, 669, 495.5), hinge: HingeStatus.halfOpen),
);

/// iPad in landscape: wide, no bridge.
const ipadLandscape = UiWindow('iPad 1180×820', Size(1180, 820),
    EdgeInsets.only(top: 24, bottom: 20));

/// Every Duo and phone frame of the design.
const allWindows = [phone, cover, spread, stand, desk];

/// Biometrics with scripted answers; records the prompts.
class UiBio extends Fake implements BiometricService {
  UiBio({
    this.available = true,
    this.answer = true,
    this.deviceSupported = true,
    this.ownerAnswer = true,
    this.types = const [BiometricType.fingerprint],
  });

  bool available;

  /// A passcode is set (the device can confirm its owner).
  bool deviceSupported;

  /// The answer of the next prompts: a bool, an Exception to throw, or a
  /// `Completer<bool>` the test completes.
  Object? answer;
  Object? ownerAnswer;
  List<BiometricType> types;

  final reasons = <String>[];
  final ownerReasons = <String>[];

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> isDeviceSupported() async => deviceSupported;

  @override
  Future<List<BiometricType>> getAvailableBiometrics() async => types;

  @override
  Future<bool> authenticate({
    String reason = 'Authenticate to access Vault Approver',
    BiometricAlerts? alerts,
  }) async {
    reasons.add(reason);
    return _answer(answer);
  }

  @override
  Future<bool> authenticateOwner({
    required String reason,
    BiometricAlerts? alerts,
  }) async {
    ownerReasons.add(reason);
    return _answer(ownerAnswer);
  }

  static Future<bool> _answer(Object? a) async {
    if (a is Completer<bool>) return a.future;
    if (a is Exception) throw a;
    return a == true;
  }
}

/// Pending requests under the test's control. Records the decisions instead
/// of calling the server; by default an answered request leaves the list
/// and lands in history, as with the real notifier.
class SpyRequests extends AuthRequestsNotifier {
  SpyRequests(List<AuthRequest> items) : _items = [...items];

  List<AuthRequest> _items;
  final approved = <String>[];
  final denied = <String>[];
  int pauses = 0;
  int resumes = 0;
  int refreshes = 0;

  /// Thrown by the next approve / deny instead of answering.
  Object? approveError;
  Object? denyError;

  /// Holds approve until the test completes it.
  Completer<void>? approveGate;

  /// An answered request leaves the list and is written to history.
  bool resolveOnAnswer = true;

  @override
  Future<List<AuthRequest>> build() async => _items;

  @override
  void pause() => pauses++;

  @override
  void resume() => resumes++;

  @override
  Future<void> refresh() async => refreshes++;

  /// Replaces the pending list (an arrival, a request that vanished).
  void setItems(List<AuthRequest> items) {
    _items = [...items];
    state = AsyncData(_items);
  }

  @override
  Future<void> approve(AuthRequest request) async {
    if (approveGate != null) await approveGate!.future;
    final error = approveError;
    if (error != null) throw error;
    approved.add(request.id);
    if (resolveOnAnswer) _resolve(request, approved: true);
  }

  @override
  Future<void> deny(AuthRequest request) async {
    final error = denyError;
    if (error != null) throw error;
    denied.add(request.id);
    if (resolveOnAnswer) _resolve(request, approved: false);
  }

  void _resolve(AuthRequest r, {required bool approved}) {
    final history = ref.read(historyProvider);
    final now = ref.read(requestClockProvider)();
    ref.read(historyProvider.notifier).add(HistoryEntry(
          requestId: r.id,
          deviceType: r.requestDeviceType,
          ipAddress: r.requestIpAddress,
          fingerprint: r.fingerprint,
          approved: approved,
          respondedAt: now,
          requestCreatedAt: r.creationDate,
          signal: signalFor(r, history).level.name,
          answerTime: r.age(now),
        ));
    setItems(_items.where((x) => x.id != r.id).toList());
  }
}

/// A pending request with [left] on its 5-minute clock.
AuthRequest pendingRequest(
  String id, {
  String ip = '203.0.113.9',
  String device = 'Chrome',
  Duration left = const Duration(minutes: 4, seconds: 30),
  String? fingerprint = 'alpha-bravo-charlie-delta-echo',
  DateTime? now,
}) =>
    AuthRequest(
      id: id,
      publicKey: 'test-public-key',
      requestDeviceType: device,
      requestIpAddress: ip,
      creationDate: (now ?? DateTime.now())
          .toUtc()
          .subtract(const Duration(minutes: 5) - left),
      fingerprint: fingerprint,
    );

/// A history entry answered [ago] before now.
HistoryEntry answered(
  String id, {
  String ip = '203.0.113.9',
  String device = 'Chrome',
  bool approved = true,
  bool expired = false,
  Duration ago = const Duration(hours: 1),
  String? fingerprint = 'alpha-bravo-charlie-delta-echo',
  String? signal,
  Duration answerTime = const Duration(seconds: 3),
  DateTime? now,
}) {
  final t = (now ?? DateTime.now()).subtract(ago);
  return HistoryEntry(
    requestId: id,
    deviceType: device,
    ipAddress: ip,
    fingerprint: fingerprint,
    approved: approved,
    expired: expired,
    signal: signal,
    respondedAt: t,
    requestCreatedAt: t.toUtc().subtract(answerTime),
    answerTime: expired ? null : answerTime,
  );
}

/// What [pumpShell] returns.
class Ui {
  Ui(this.h, this.spy, this.bio, this.geometry, this.privacy);

  final Harness h;
  final SpyRequests spy;
  final UiBio bio;

  /// What the Duo bridge reports; set it (with the view) through
  /// [setWindow] to fold, unfold or rotate.
  final ValueNotifier<DuoGeometry?> geometry;
  final PrivacyChannelLog privacy;

  ProviderContainer get c => h.container;
  HomeNav get nav => c.read(homeNavProvider);
  HomeNavNotifier get navigator => c.read(homeNavProvider.notifier);
}

void _applyView(WidgetTester tester, UiWindow w) {
  tester.view.physicalSize = w.size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(
    left: w.padding.left * 3,
    top: w.padding.top * 3,
    right: w.padding.right * 3,
    bottom: w.padding.bottom * 3,
  );
}

/// Pumps the signed-in, unlocked shell ([HomeShell]) in [window].
///
/// [requests] default to one request `r1`. [words] fixes the word each
/// request asks to type (request id → 1-based index); other ids get the
/// app's own pick (`ui.c.read(wordIndexProvider).indexFor(id)`).
/// [settle] waits past the first load's decision guard (500 ms).
Future<Ui> pumpShell(
  WidgetTester tester, {
  UiWindow window = phone,
  List<AuthRequest>? requests,
  List<HistoryEntry> history = const [],
  UiBio? bio,
  Map<String, Object> prefs = const {},
  Map<String, int> words = const {},
  Locale locale = const Locale('en'),
  Brightness brightness = Brightness.dark,
  double textScale = 1,
  bool reduceMotion = false,
  bool highContrast = false,
  HomeNav? nav,
  List<Override> overrides = const [],
  bool settle = true,
}) async {
  _applyView(tester, window);
  addTearDown(tester.view.reset);
  if (textScale != 1) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  if (reduceMotion || highContrast) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(
            disableAnimations: reduceMotion, highContrast: highContrast);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  PackageInfo.setMockInitialValues(
    appName: 'Vault Approver',
    packageName: 'com.vaultapprover.app',
    version: '1.2.0',
    buildNumber: '43',
    buildSignature: '',
  );
  final privacy = mockPrivacyChannel(tester);
  final spy = SpyRequests(requests ?? [pendingRequest('r1')]);
  final b = bio ?? UiBio();
  final h = await Harness.create(prefs: prefs, overrides: [
    authRequestsProvider.overrideWith(() => spy),
    historyProvider.overrideWith((ref) => HistoryNotifier.inMemory(history)),
    biometricServiceProvider.overrideWithValue(b),
    pinComputeRunnerProvider.overrideWithValue(inlineRunner),
    if (words.isNotEmpty)
      wordIndexProvider.overrideWithValue(WordIndexer.fixed(words)),
    if (nav != null)
      homeNavProvider.overrideWith((ref) => HomeNavNotifier(nav)),
    ...overrides,
  ]);
  await h.signIn();
  final geometry = ValueNotifier<DuoGeometry?>(window.geometry);
  addTearDown(geometry.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: h.container,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      themeMode:
          brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      highContrastTheme: appTheme(Brightness.light, highContrast: true),
      highContrastDarkTheme: appTheme(Brightness.dark, highContrast: true),
      builder: (context, child) =>
          AppFrame(duoGeometry: geometry, child: child!),
      home: const HomeShell(),
    ),
  ));
  await tester.pump();
  if (settle) await tester.pump(const Duration(milliseconds: 700));
  return Ui(h, spy, b, geometry, privacy);
}

/// Folds, unfolds or rotates: the view and the bridge's report change to
/// [window] in one frame.
Future<void> setWindow(WidgetTester tester, Ui ui, UiWindow window) async {
  _applyView(tester, window);
  ui.geometry.value = window.geometry;
  await tester.pump();
}

/// Unmounts the tree and disposes the container.
Future<void> finish(WidgetTester tester, Ui ui) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  ui.h.dispose();
}

/// Taps the control with Semantics identifier [id], then lets it act.
Future<void> tapId(WidgetTester tester, String id) async {
  await tester.tap(byId(id).first, warnIfMissed: false);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// The native side reports that the screen is (no longer) recorded,
/// mirrored or AirPlayed.
Future<void> capture(WidgetTester tester, bool captured) async {
  await sendPrivacyEvent(tester, captured);
  await tester.pump();
}

/// A Duo bridge that reports a hinge (so the app says "Touch ID" on iOS and
/// shows the fold settings). Use as an override; needs an iOS
/// `TargetPlatformVariant` for the Touch ID wording.
Override duoBridge(WidgetTester tester, {String hinge = 'fullyOpen'}) {
  const channel = MethodChannel(DuoGeometryService.channelName);
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    channel,
    (call) async => call.method == 'start'
        ? {
            'seq': 1,
            'hinge': hinge,
            'window': [466.0, 678.0],
          }
        : null,
  );
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return duoGeometryServiceProvider.overrideWith((ref) {
    final service = DuoGeometryService(supported: true);
    service.start();
    ref.onDispose(service.dispose);
    return service;
  });
}
