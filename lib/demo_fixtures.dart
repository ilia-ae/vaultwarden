// Demo-mode fixture data for App Store screenshot capture.
//
// Activated via build-time flag:
//   flutter build ios --simulator --dart-define=DEMO_MODE=<mode>
//
// Modes:
//   off    — production behavior (default)
//   main   — logged in + unlocked: the three waiting requests and the
//            history of DESIGN.md §7, the client certificate of §7
//   lock   — logged in but locked (biometric prompt visible)
//   setup  — not logged in (SetupScreen visible)
//   totp   — not logged in, Setup opens on the code step (B22) with 481 typed
//
// Capture pipeline drives this from screenshots-capture, then runs Maestro
// flows that take simctl screenshots of each state.
//
// The runtime tester demo (5 taps on the build version) runs the whole UI in
// its own ProviderContainer with [runtimeDemoOverrides] (see App), so demo
// and real state never share a provider (F7).
//
// Every demo IP comes from the RFC 5737 documentation ranges (192.0.2.0/24,
// 198.51.100.0/24, 203.0.113.0/24): demo history must never colour a real
// LAN or public address (F13).
import 'dart:async';
import 'dart:io' show SecurityContext;
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'demo_runtime.dart';
import 'models/auth_request.dart';
import 'models/user_session.dart';
import 'providers/auth_requests_provider.dart';
import 'providers/session_provider.dart';
import 'providers/service_providers.dart' show clientCertServiceProvider;
import 'providers/verify_state.dart';
import 'services/client_cert_service.dart';
import 'services/shift_vectors.dart';
import 'ui/home/home_state.dart' show lastPendingExpiriesProvider;

// Re-export the demo flags so the many `import 'demo_fixtures.dart'` sites keep
// seeing demoMode/isDemoMode/demoActive/demoRuntime unchanged.
export 'demo_runtime.dart';

/// Overrides of the isolated runtime-demo container: fake session, fixture
/// requests and history (in memory only), unlocked, no user key. Everything
/// else (settings, services) is read from the parent container; the demo
/// notifiers never call the services.
List<Override> runtimeDemoOverrides() => [
      runtimeDemoScopeProvider.overrideWithValue(true),
      ..._demoClockOverrides(),
      sessionProvider.overrideWith(() => _DemoSessionNotifier(demoSession())),
      authRequestsProvider
          .overrideWith(() => _DemoAuthRequestsNotifier(demoPendingRequests())),
      historyProvider.overrideWith(
          (ref) => HistoryNotifier.inMemory(demoHistoryEntries())),
      isLockedProvider.overrideWith((ref) => false),
      userKeyProvider.overrideWith((ref) => null),
      sessionEndNoticeProvider.overrideWith((ref) => null),
      clientCertServiceProvider.overrideWith((ref) {
        final service = DemoClientCertService();
        ref.onDispose(service.dispose);
        return service;
      }),
      ..._demoShiftVectorOverrides(),
    ];

/// PIN Shift in a demo: saved vectors live in memory for this demo only,
/// never in the device keychain, and the vault reader is not offered.
List<Override> _demoShiftVectorOverrides() => [
      shiftVectorStoreProvider
          .overrideWith((ref) => InMemoryShiftVectorStore()),
      shiftVectorSourceProvider.overrideWith((ref) => null),
    ];

/// Provider overrides for the current demo mode.
/// Returns empty list when DEMO_MODE=off, so production builds are unaffected.
List<Override> demoModeOverrides() {
  switch (demoMode) {
    case 'main':
      return [..._mainOverrides(), ..._demoShiftVectorOverrides()];
    case 'lock':
      return [..._lockOverrides(), ..._demoShiftVectorOverrides()];
    case 'setup':
    case 'totp':
      return [..._setupOverrides(), ..._demoShiftVectorOverrides()];
    default:
      return const [];
  }
}

UserSession demoSession() => UserSession(
      email: 'alex@example.com',
      serverUrl: 'https://vault.example.com',
      accessToken: 'demo-access-token',
      refreshToken: 'demo-refresh-token',
      accessTokenExpiry: DateTime.now().add(const Duration(hours: 1)),
    );

/// The demo's wall clock (DESIGN.md §7: "9:41"): today at 09:41:00 plus
/// the time since the demo started, so the canonical copy ("You denied it
/// today at 09:40", the 4:32 / 3:05 / 0:48 timers) holds whatever the real
/// time is.
final DateTime _demoStart = DateTime.now();
DateTime demoNow() {
  final t = DateTime.now();
  return DateTime(t.year, t.month, t.day, 9, 41).add(t.difference(_demoStart));
}

/// Time left on a request created [left] before its 5-minute window ends.
DateTime _createdFor(Duration left) =>
    demoNow().toUtc().subtract(const Duration(minutes: 5) - left);

/// The three waiting requests of §7: A new IP, B seen before, C denied here
/// before (newest first).
List<AuthRequest> demoPendingRequests() => [
      AuthRequest(
        id: 'demo-a',
        publicKey: 'demo-public-key',
        requestDeviceType: 'Chrome macOS',
        requestIpAddress: '203.0.113.42',
        creationDate: _createdFor(const Duration(minutes: 4, seconds: 32)),
        fingerprint: 'lantern-tundra-unwrapped-quartz-meadow',
      ),
      AuthRequest(
        id: 'demo-b',
        publicKey: 'demo-public-key',
        requestDeviceType: 'Safari macOS',
        requestIpAddress: '192.0.2.50',
        creationDate: _createdFor(const Duration(minutes: 3, seconds: 5)),
        fingerprint: 'saffron-raven-willow-anchor-pebble',
      ),
      AuthRequest(
        id: 'demo-c',
        publicKey: 'demo-public-key',
        requestDeviceType: 'Firefox Windows',
        requestIpAddress: '198.51.100.18',
        creationDate: _createdFor(const Duration(seconds: 48)),
        fingerprint: 'marble-ember-violet-candle-harbor',
      ),
    ];

/// The masked word of each demo request (§7: A 3, B 2, C 4).
const Map<String, int> demoWordIndexes = {
  'demo-a': 3,
  'demo-b': 2,
  'demo-c': 4
};

/// The time left the demo gives a request again on "Check now": the §7
/// values for A, B and C, 4:00 for the ones a tester added.
const Map<String, Duration> _demoLeft = {
  'demo-a': Duration(minutes: 4, seconds: 32),
  'demo-b': Duration(minutes: 3, seconds: 5),
  'demo-c': Duration(seconds: 48),
};

/// Fixtures are static: a refresh winds their countdown back.
AuthRequest demoRestamp(AuthRequest r) => AuthRequest(
      id: r.id,
      publicKey: r.publicKey,
      requestDeviceType: r.requestDeviceType,
      requestIpAddress: r.requestIpAddress,
      creationDate: _createdFor(_demoLeft[r.id] ?? const Duration(minutes: 4)),
      fingerprint: r.fingerprint,
    );

// ── Runtime demo: the '+' action synthesises fresh incoming requests ──

final _demoRng = Random();

/// Sample devices for the '+' button. Some IPs match [demoHistoryEntries] so
/// the injected cards show varied trust frames (green/red/grey).
const _demoSampleDevices = <(String, String)>[
  ('Chrome on Windows', '198.51.100.18'), // denied before → red frame
  ('Safari on macOS', '192.0.2.50'), // approved before → green frame
  ('Firefox on Linux', '203.0.113.42'), // approved before → green frame
  ('Brave on macOS', '192.0.2.15'), // approved before → green frame
  ('Safari on iPhone', '192.0.2.22'), // approved before → green frame
  ('Edge on Windows', '198.51.100.79'), // new → grey frame
  ('Chrome on Android', '203.0.113.4'), // new → grey frame
  ('Vivaldi on Linux', '198.51.100.9'), // new → grey frame
];

const _demoWords = [
  'ocean',
  'mountain',
  'river',
  'cloud',
  'fox',
  'ember',
  'willow',
  'harbor',
  'copper',
  'lantern',
  'meadow',
  'quartz',
  'raven',
  'saffron',
  'tundra',
  'violet',
  'walnut',
  'zephyr',
  'cedar',
  'marble',
];

String _demoFingerprint() {
  final words = [..._demoWords]..shuffle(_demoRng);
  return words.take(5).join('-');
}

/// A single fresh incoming request for the runtime-demo '+' button.
AuthRequest demoRandomPending() {
  final (device, ip) =
      _demoSampleDevices[_demoRng.nextInt(_demoSampleDevices.length)];
  // The id needs to be unique, not on the demo clock.
  final stamp = DateTime.now().microsecondsSinceEpoch;
  return AuthRequest(
    id: 'demo-add-$stamp',
    publicKey: 'demo-public-key',
    requestDeviceType: device,
    requestIpAddress: ip,
    creationDate: demoNow().toUtc(),
    fingerprint: _demoFingerprint(),
  );
}

/// History of §7: today 09:40 Denied (Edge · Windows, 4 s, New IP at the
/// time), today 09:02 Approved (Safari · macOS, 3 s), yesterday 18:21
/// Approved (iPhone · Bitwarden app, 2 s), four days ago Expired (Chrome ·
/// Linux; "Dec 14" on the boards, whose clock is Dec 18), plus five
/// earlier approvals of 192.0.2.50 ("Approved here 6 times"). Every date is
/// relative to the demo clock, so the weekly line ("2 approved · 1 denied ·
/// 1 expired") holds on any day; the five earlier approvals are older than
/// History's 30-day window, so they count for the IP without showing in
/// the list (B09 shows the four entries of §7).
List<HistoryEntry> demoHistoryEntries() {
  final now = demoNow();
  DateTime at(int daysAgo, int h, int m) =>
      DateTime(now.year, now.month, now.day - daysAgo, h, m);
  HistoryEntry e(String id, String device, String ip, DateTime t, bool approved,
          {int secs = 3,
          String? phrase,
          String? signal,
          bool expired = false}) =>
      HistoryEntry(
        requestId: id,
        deviceType: device,
        ipAddress: ip,
        fingerprint: phrase,
        approved: approved,
        expired: expired,
        signal: signal,
        respondedAt: t,
        requestCreatedAt: t.toUtc().subtract(Duration(seconds: secs)),
        answerTime: expired ? null : Duration(seconds: secs),
      );
  return [
    e('demo-h-1', 'Edge Windows', '198.51.100.18', at(0, 9, 40), false,
        secs: 4, phrase: 'copper-lagoon-thistle-orbit-velvet', signal: 'newIp'),
    e('demo-h-2', 'Safari macOS', '192.0.2.50', at(0, 9, 2), true,
        phrase: 'pebble-raven-anchor-willow-saffron', signal: 'seenBefore'),
    e('demo-h-3', 'iOS', '192.0.2.15', at(1, 18, 21), true,
        secs: 2,
        phrase: 'harbor-cedar-walnut-zephyr-ember',
        signal: 'seenBefore'),
    e('demo-h-4', 'Chrome Linux', '203.0.113.9', at(4, 11, 5), false,
        expired: true, signal: 'newIp'),
    for (var i = 0; i < 5; i++)
      e('demo-h-b$i', 'Safari macOS', '192.0.2.50', at(31 + i, 8, 30), true,
          signal: 'seenBefore'),
  ];
}

List<Override> _demoClockOverrides() => [
      // What the demo shows and records runs on the demo clock (it never
      // sweeps or sends, F7); signalClockProvider follows it.
      requestClockProvider.overrideWithValue(demoNow),
      wordIndexProvider
          .overrideWithValue(const WordIndexer.fixed(demoWordIndexes)),
    ];

List<Override> _mainOverrides() => [
      ..._demoClockOverrides(),
      clientCertServiceProvider.overrideWith((ref) {
        final service = DemoClientCertService();
        ref.onDispose(service.dispose);
        return service;
      }),
      sessionProvider.overrideWith(() => _DemoSessionNotifier(demoSession())),
      authRequestsProvider
          .overrideWith(() => _DemoAuthRequestsNotifier(demoPendingRequests())),
      historyProvider
          .overrideWith((ref) => _DemoHistoryNotifier(demoHistoryEntries())),
      isLockedProvider.overrideWith((ref) => false),
    ];

List<Override> _lockOverrides() => [
      ..._demoClockOverrides(),
      sessionProvider.overrideWith(() => _DemoSessionNotifier(demoSession())),
      isLockedProvider.overrideWith((ref) => true),
      // B08 / B32 / B47 "3 requests waiting": what the shell would have seen
      // before the lock (the lock never reads the list itself, RD-60a).
      lastPendingExpiriesProvider.overrideWith((ref) {
        final now = demoNow();
        return [for (final r in demoPendingRequests()) now.add(r.remaining(now))];
      }),
    ];

List<Override> _setupOverrides() => [
      sessionProvider.overrideWith(() => _DemoSessionNotifier(null)),
      isLockedProvider.overrideWith((ref) => false),
    ];

class _DemoSessionNotifier extends SessionNotifier {
  _DemoSessionNotifier(this._fake);
  final UserSession? _fake;

  @override
  Future<UserSession?> build() async => _fake;
}

class _DemoAuthRequestsNotifier extends AuthRequestsNotifier {
  _DemoAuthRequestsNotifier(this._fake);
  final List<AuthRequest> _fake;

  // Synchronous: the fixtures are there in the demo's first frame.
  @override
  FutureOr<List<AuthRequest>> build() => _fake;

  @override
  void pause() {}

  @override
  void resume() {}
}

/// Screenshot history: fixed entries, in memory only, never changes.
class _DemoHistoryNotifier extends HistoryNotifier {
  _DemoHistoryNotifier(super.entries) : super.inMemory();

  @override
  Future<void> add(HistoryEntry e) async {}

  @override
  Future<void> removeAt(int i) async {}
}

/// The client certificate of DESIGN.md §7: `client.p12`, issued by Example
/// CA, 9 days left (B16 "Certificate valid", B18, B19).
ClientCertificateInfo demoClientCertificate() => ClientCertificateInfo(
      commonName: 'alex@example.com',
      issuer: 'CN=Example CA',
      notAfter: DateTime.now().toUtc().add(const Duration(days: 9, hours: 12)),
      fileName: 'client.p12',
    );

/// The demo's certificate store: the §7 certificate for the demo server, in
/// memory only. Nothing is read from or written to the keychain (F7), and
/// there is no TLS context: the demo never reaches a server.
class DemoClientCertService extends ClientCertService {
  DemoClientCertService();

  final _demoChanges = StreamController<String>.broadcast();
  final Map<String, StoredClientCertificate> _stored = {
    _demoOrigin: _stored0(),
  };

  static final String _demoOrigin =
      ClientCertService.originOf(demoSession().serverUrl);

  static StoredClientCertificate _stored0() => StoredClientCertificate(
        origin: _demoOrigin,
        pkcs12: Uint8List(0),
        password: '',
        info: demoClientCertificate(),
        importedAt: DateTime.now().toUtc(),
      );

  @override
  Stream<String> get changes => _demoChanges.stream;

  @override
  Future<StoredClientCertificate?> load(String url) async =>
      _stored[ClientCertService.originOf(url)];

  @override
  Future<ClientCertificateInfo> importCertificateFile({
    required String serverUrl,
    required Uint8List pkcs12,
    required String password,
    String? fileName,
  }) async {
    final info = (await inspectAsync(pkcs12, password)).withFileName(fileName);
    final origin = ClientCertService.originOf(serverUrl);
    _stored[origin] = StoredClientCertificate(
      origin: origin,
      pkcs12: Uint8List(0),
      password: '',
      info: info,
      importedAt: DateTime.now().toUtc(),
    );
    _demoChanges.add(origin);
    return info;
  }

  @override
  Future<void> remove(String url) async {
    final origin = ClientCertService.originOf(url);
    _stored.remove(origin);
    _demoChanges.add(origin);
  }

  @override
  Future<void> setTrustedCaPem(String url, String? pem) async {}

  @override
  Future<String?> trustedCaPem(String url) async => null;

  @override
  void clearCache() {}

  @override
  Future<SecurityContext?> securityContextFor(String url) async => null;

  @override
  void dispose() {
    _demoChanges.close();
    super.dispose();
  }
}
