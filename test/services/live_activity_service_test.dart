// Plan DUO-60/61: the shared "Login requests: N" Live Activity. What it
// carries (only the count and the soonest expiry), the channel service
// (silent off iOS and below iOS 16.1) and the controller that starts,
// updates and ends it from the app's state, against a mocked native side.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/app.dart';
import 'package:vault_approver/demo_runtime.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/models/user_session.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/providers/session_provider.dart';
import 'package:vault_approver/services/live_activity_service.dart';
import 'package:vault_approver/services/settings_service.dart';
import 'package:vault_approver/utils/constants.dart';

const _channel = MethodChannel(LiveActivityService.channelName);

TestDefaultBinaryMessenger get _messenger =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

final _t0 = DateTime(2026, 12, 12, 10);

AuthRequest _request(String id, {required Duration age, DateTime? at}) =>
    AuthRequest(
      id: id,
      publicKey: 'pk',
      requestDeviceType: 'Chrome',
      requestIpAddress: '203.0.113.9',
      creationDate: (at ?? _t0).subtract(age),
      fingerprint: 'alpha-bravo-charlie-delta-echo',
    );

final _session = UserSession(
  email: 'user@example.com',
  serverUrl: 'https://vault.example.com',
  accessToken: 'access',
  refreshToken: 'refresh',
  accessTokenExpiry: DateTime(2100),
);

class _Session extends SessionNotifier {
  _Session(this._initial);
  final UserSession? _initial;

  @override
  Future<UserSession?> build() async => _initial;

  void set(UserSession? session) => state = AsyncData(session);
}

class _Requests extends AuthRequestsNotifier {
  _Requests(this._initial);
  final List<AuthRequest> _initial;

  @override
  Future<List<AuthRequest>> build() async => _initial;

  void set(List<AuthRequest> requests) => state = AsyncData(requests);

  void fail(Object error) => state = AsyncError(error, StackTrace.empty);
}

/// The mocked native side: records every call and answers `show` with
/// [showResult].
class _Native {
  _Native() {
    _messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'isSupported':
          return true;
        case 'show':
          return showResult;
        default:
          return null;
      }
    });
  }

  final calls = <MethodCall>[];
  bool showResult = true;

  List<String> get log => [
        for (final c in calls)
          switch (c.method) {
            'show' => 'show:${(c.arguments as Map)['count']}',
            'end' => 'end:${(c.arguments as Map)['reason']}',
            _ => c.method,
          }
      ];

  void clear() => calls.clear();
}

class _Harness {
  _Harness._(this.container, this.session, this.requests, this.native);

  final ProviderContainer container;
  final _Session session;
  final _Requests requests;
  final _Native native;
  DateTime now = _t0;

  static Future<_Harness> create({
    UserSession? session,
    List<AuthRequest> requests = const [],
    bool unlocked = false,
    bool? enabled,
    LiveActivityService? service,
  }) async {
    SharedPreferences.setMockInitialValues({
      if (enabled != null) 'settings.live_activities': enabled,
    });
    final settings = SettingsService(await SharedPreferences.getInstance());
    final native = _Native();
    final fakeSession = _Session(session);
    final fakeRequests = _Requests(requests);
    late final _Harness harness;
    final container = ProviderContainer(overrides: [
      settingsServiceProvider.overrideWithValue(settings),
      sessionProvider.overrideWith(() => fakeSession),
      authRequestsProvider.overrideWith(() => fakeRequests),
      requestClockProvider.overrideWithValue(() => harness.now),
      liveActivityServiceProvider.overrideWithValue(
        service ?? LiveActivityService(supported: true),
      ),
    ]);
    harness = _Harness._(container, fakeSession, fakeRequests, native);
    addTearDown(container.dispose);
    await container.read(sessionProvider.future);
    if (unlocked) container.read(userKeyProvider.notifier).state = _key();
    container.read(liveActivityControllerProvider);
    await harness.settle();
    return harness;
  }

  LiveActivityController get controller =>
      container.read(liveActivityControllerProvider);

  /// Lets every listener fire and every queued channel call finish.
  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
      await controller.settled;
    }
  }

  void unlock() => container.read(userKeyProvider.notifier).state = _key();
}

Uint8List _key() => Uint8List.fromList(List.filled(64, 7));

void _setLifecycle(AppLifecycleState target) {
  const order = [
    AppLifecycleState.resumed,
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ];
  final binding = TestWidgetsFlutterBinding.instance;
  var i = order.indexOf(binding.lifecycleState ?? order.first);
  if (i < 0) i = 0;
  final j = order.indexOf(target);
  while (i != j) {
    i += i < j ? 1 : -1;
    binding.handleAppLifecycleStateChanged(order[i]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => _setLifecycle(AppLifecycleState.resumed));
  tearDown(() {
    _messenger.setMockMethodCallHandler(_channel, null);
    _setLifecycle(AppLifecycleState.resumed);
    demoRuntime.value = false;
  });

  group('LiveActivitySnapshot', () {
    test('counts only answerable requests; the soonest expiry wins', () {
      final snapshot = LiveActivitySnapshot.fromRequests([
        _request('a', age: const Duration(minutes: 1)),
        _request('b', age: const Duration(minutes: 3, seconds: 30)),
        _request('expired', age: const Duration(minutes: 6)),
      ], _t0)!;
      expect(snapshot.count, 2);
      // b was created 3:30 ago: 1:30 of its 5 minutes are left.
      expect(snapshot.nearestExpiresAt,
          _t0.add(const Duration(minutes: 1, seconds: 30)));
    });

    test('answered requests do not count', () {
      final answered = AuthRequest(
        id: 'x',
        publicKey: 'pk',
        requestDeviceType: 'Chrome',
        requestIpAddress: '203.0.113.9',
        creationDate: _t0,
        requestApproved: true,
      );
      expect(LiveActivitySnapshot.fromRequests([answered], _t0), isNull);
    });

    test('null when nothing can be answered', () {
      expect(LiveActivitySnapshot.fromRequests(const [], _t0), isNull);
      expect(
        LiveActivitySnapshot.fromRequests(
            [_request('old', age: const Duration(minutes: 5))], _t0),
        isNull,
      );
    });

    test('the expiry is rounded to whole seconds', () {
      final snapshot = LiveActivitySnapshot.fromRequests(
          [_request('a', age: const Duration(milliseconds: 1400))], _t0)!;
      expect(snapshot.nearestExpiresAt.millisecondsSinceEpoch % 1000, 0);
    });

    test('the channel payload is the count and the expiry, nothing else', () {
      final snapshot = LiveActivitySnapshot(
        count: 2,
        nearestExpiresAt: DateTime.fromMillisecondsSinceEpoch(1800000000000),
      );
      final args = snapshot.toArguments();
      expect(args.keys.toSet(), {'count', 'nearestExpiresAt'});
      expect(args['count'], 2);
      expect(args['nearestExpiresAt'], 1800000000000);
      // ActivityKit allows 4 KB of state.
      expect(utf8.encode(jsonEncode(args)).length, lessThan(4096));
    });

    test('sameAs tolerates two seconds of clock jitter', () {
      final a = LiveActivitySnapshot(count: 1, nearestExpiresAt: _t0);
      expect(
          a.sameAs(LiveActivitySnapshot(
              count: 1, nearestExpiresAt: _t0.add(const Duration(seconds: 2)))),
          isTrue);
      expect(
          a.sameAs(LiveActivitySnapshot(
              count: 1, nearestExpiresAt: _t0.add(const Duration(seconds: 3)))),
          isFalse);
      expect(a.sameAs(LiveActivitySnapshot(count: 2, nearestExpiresAt: _t0)),
          isFalse);
    });
  });

  group('the Swift side agrees', () {
    final swift = File(
      'ios/VaultApproverWidgets/Shared/AuthRequestActivityAttributes.swift',
    ).readAsStringSync();

    test('ContentState has exactly count and nearestExpiresAt', () {
      final body = RegExp(r'struct ContentState[^{]*\{([^}]*)\}')
          .firstMatch(swift)!
          .group(1)!;
      final fields = RegExp(r'\b(?:var|let)\s+(\w+)\s*:')
          .allMatches(body)
          .map((m) => m.group(1))
          .toSet();
      expect(fields, {'count', 'nearestExpiresAt'});
    });

    test('the static attributes hold no stored data', () {
      // Every stored property outside ContentState: only the static window.
      final outside =
          swift.replaceAll(RegExp(r'struct ContentState[^{]*\{[^}]*\}'), '');
      // (A computed property has a body: `var ringInterval: … {`.)
      final stored =
          RegExp(r'^\s*(?:var|let)\s+\w+\s*:[^{\n]*$', multiLine: true)
              .allMatches(outside)
              .toList();
      expect(stored, isEmpty);
    });

    test('the ring window matches kAuthRequestActionableWindow', () {
      final window = RegExp(r'actionableWindow: TimeInterval = (\d+)')
          .firstMatch(swift)!
          .group(1);
      expect(int.parse(window!), kAuthRequestActionableWindow.inSeconds);
    });

    test('every surface opens vaultapprover://pending and nothing else', () {
      expect(swift, contains('URL(string: "vaultapprover://pending")!'));
      final sources = Directory('ios/VaultApproverWidgets')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.swift'))
          .map((f) => f.readAsStringSync())
          .join('\n');
      final urls = RegExp(r'vaultapprover://[^"\s]*')
          .allMatches(sources)
          .map((m) => m.group(0))
          .toSet();
      expect(urls, {'vaultapprover://pending'});
    });

    test('Flutter deep linking is off, so a tap does not push a route', () {
      // With the key missing the engine treats deep linking as on and turns
      // vaultapprover://pending into pushNamed('/'): a second home route.
      final plist = File('ios/VaultApprover/Info.plist').readAsStringSync();
      expect(
        RegExp(r'<key>FlutterDeepLinkingEnabled</key>\s*<false\s*/>')
            .hasMatch(plist),
        isTrue,
      );
    });
  });

  group('LiveActivityService', () {
    test('off iOS it never touches the channel', () async {
      final native = _Native();
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final service = LiveActivityService();
      expect(service.mayBeSupported, isFalse);
      expect(await service.isSupported(), isFalse);
      expect(
          await service
              .show(LiveActivitySnapshot(count: 1, nearestExpiresAt: _t0)),
          isFalse);
      await service.end(LiveActivityEndReason.empty);
      expect(native.calls, isEmpty);
    });

    test('below iOS 16.1 (no native handler) it goes silent', () async {
      var calls = 0;
      _messenger.setMockMethodCallHandler(_channel, (call) async {
        calls++;
        throw MissingPluginException();
      });
      final service = LiveActivityService(supported: true);
      expect(await service.isSupported(), isFalse);
      expect(service.mayBeSupported, isFalse);
      expect(
          await service
              .show(LiveActivitySnapshot(count: 1, nearestExpiresAt: _t0)),
          isFalse);
      await service.end(LiveActivityEndReason.empty);
      expect(calls, 1);
    });

    test('a native error is not thrown', () async {
      _messenger.setMockMethodCallHandler(_channel, (call) async {
        throw PlatformException(code: 'boom');
      });
      final service = LiveActivityService(supported: true);
      expect(
          await service
              .show(LiveActivitySnapshot(count: 1, nearestExpiresAt: _t0)),
          isFalse);
      expect(service.mayBeSupported, isTrue);
    });

    test('iOS 16.1+: sends show and end with their arguments', () async {
      final native = _Native();
      final service = LiveActivityService(supported: true);
      expect(await service.isSupported(), isTrue);
      expect(
          await service
              .show(LiveActivitySnapshot(count: 3, nearestExpiresAt: _t0)),
          isTrue);
      await service.end(LiveActivityEndReason.locked);
      expect(native.calls.map((c) => c.method), ['isSupported', 'show', 'end']);
      expect(native.calls[1].arguments, {
        'count': 3,
        'nearestExpiresAt': _t0.millisecondsSinceEpoch,
      });
      expect(native.calls[2].arguments, {'reason': 'locked'});
    });
  });

  group('LiveActivityController', () {
    test('at launch it ends what an earlier run left behind, once', () async {
      final h = await _Harness.create();
      expect(h.native.log, ['end:signedOut']);
      h.session.set(_session);
      await h.settle();
      expect(h.native.log, ['end:signedOut'], reason: 'locked: nothing new');
    });

    test('unlocked with pending requests: starts, then follows N', () async {
      final h = await _Harness.create(
        session: _session,
        requests: [_request('a', age: const Duration(minutes: 1))],
        unlocked: true,
      );
      expect(h.native.log, ['show:1']);
      expect((h.native.calls.single.arguments as Map)['nearestExpiresAt'],
          _t0.add(const Duration(minutes: 4)).millisecondsSinceEpoch);

      h.requests.set([
        _request('a', age: const Duration(minutes: 1)),
        _request('b', age: Duration.zero),
      ]);
      await h.settle();
      expect(h.native.log, ['show:1', 'show:2']);

      // A poll with the same list (and a little clock drift): no update.
      h.now = _t0.add(const Duration(milliseconds: 900));
      h.requests.set([
        _request('a', age: const Duration(minutes: 1)),
        _request('b', age: Duration.zero),
      ]);
      await h.settle();
      expect(h.native.log, ['show:1', 'show:2']);
    });

    test('never reads the request list while locked', () async {
      final h = await _Harness.create(session: _session);
      expect(h.container.exists(authRequestsProvider), isFalse);
      expect(h.native.log, ['end:locked']);
      h.unlock();
      await h.settle();
      expect(h.container.exists(authRequestsProvider), isTrue);
    });

    group('ends', () {
      Future<_Harness> shown() async {
        final h = await _Harness.create(
          session: _session,
          requests: [_request('a', age: const Duration(minutes: 1))],
          unlocked: true,
        );
        expect(h.native.log, ['show:1']);
        h.native.clear();
        return h;
      }

      test('when the list is empty (answered here or elsewhere)', () async {
        final h = await shown();
        h.requests.set(const []);
        await h.settle();
        expect(h.native.log, ['end:empty']);
      });

      test('when the last request runs out', () async {
        final h = await shown();
        h.now = _t0.add(const Duration(minutes: 4, seconds: 1));
        h.requests.set([_request('a', age: const Duration(minutes: 1))]);
        await h.settle();
        expect(h.native.log, ['end:empty']);
      });

      test('on logout or when the server ends the session', () async {
        final h = await shown();
        h.container.read(userKeyProvider.notifier).state = null;
        h.session.set(null);
        await h.settle();
        expect(h.native.log, ['end:signedOut']);
      });

      test('on lock (key wiped: timeout, fold lock)', () async {
        final h = await shown();
        h.container.read(sessionProvider.notifier).lock();
        await h.settle();
        expect(h.native.log, ['end:locked']);
      });

      test('when the setting is turned off, and starts again when on',
          () async {
        final h = await shown();
        h.container.read(liveActivitiesEnabledProvider.notifier).set(false);
        await h.settle();
        expect(h.native.log, ['end:disabled']);
        expect(
            h.container.read(settingsServiceProvider).liveActivities, isFalse);
        h.container.read(liveActivitiesEnabledProvider.notifier).set(true);
        await h.settle();
        expect(h.native.log, ['end:disabled', 'show:1']);
      });

      test('when the tester demo resets the live state', () async {
        final h = await shown();
        demoRuntime.value = true;
        h.container.read(sessionProvider.notifier).lock();
        await h.settle();
        expect(h.native.log, ['end:reset']);
      });

      test('only once', () async {
        final h = await shown();
        h.requests.set(const []);
        await h.settle();
        h.container.read(sessionProvider.notifier).lock();
        h.session.set(null);
        await h.settle();
        expect(h.native.log, ['end:empty']);
      });
    });

    test('the setting is on by default and remembered off', () async {
      final h = await _Harness.create(enabled: false);
      expect(h.container.read(liveActivitiesEnabledProvider), isFalse);
      expect(h.native.log, ['end:disabled']);
      final fresh = await _Harness.create();
      expect(fresh.container.read(liveActivitiesEnabledProvider), isTrue);
    });

    test(
        'starts only in the foreground; a running one updates in the '
        'background', () async {
      final h = await _Harness.create(session: _session, unlocked: true);
      h.native.clear();
      _setLifecycle(AppLifecycleState.paused);
      h.requests.set([_request('a', age: const Duration(minutes: 1))]);
      await h.settle();
      expect(h.native.log, isEmpty, reason: 'ActivityKit would refuse');

      _setLifecycle(AppLifecycleState.resumed);
      await h.settle();
      expect(h.native.log, ['show:1']);

      _setLifecycle(AppLifecycleState.paused);
      h.requests.set([
        _request('a', age: const Duration(minutes: 1)),
        _request('b', age: Duration.zero),
      ]);
      await h.settle();
      expect(h.native.log, ['show:1', 'show:2']);
    });

    test('back in the foreground: requests that ran out meanwhile end it',
        () async {
      final h = await _Harness.create(
        session: _session,
        requests: [_request('a', age: const Duration(minutes: 1))],
        unlocked: true,
      );
      _setLifecycle(AppLifecycleState.paused);
      await h.settle();
      h.native.clear();
      // The app slept past the expiry; its list still holds the request.
      h.now = _t0.add(const Duration(minutes: 10));
      _setLifecycle(AppLifecycleState.resumed);
      await h.settle();
      expect(h.native.log, ['end:empty']);
    });

    test('back in the foreground: an unchanged snapshot is sent again',
        () async {
      final h = await _Harness.create(
        session: _session,
        requests: [_request('a', age: const Duration(minutes: 1))],
        unlocked: true,
      );
      h.native.showResult = false; // e.g. turned off in iOS Settings
      _setLifecycle(AppLifecycleState.paused);
      _setLifecycle(AppLifecycleState.resumed);
      await h.settle();
      expect(h.native.log, ['show:1', 'show:1']);
    });

    test(
        'refused by iOS (off in Settings, dismissed): still ended later, '
        'so the native side forgets the dismissal', () async {
      final h = await _Harness.create(session: _session, unlocked: true);
      h.native
        ..showResult = false
        ..clear();
      h.requests.set([_request('a', age: const Duration(minutes: 1))]);
      await h.settle();
      h.requests.set(const []);
      await h.settle();
      expect(h.native.log, ['show:1', 'end:empty']);
    });

    test('a loading or failed list keeps what is shown', () async {
      final h = await _Harness.create(
        session: _session,
        requests: [_request('a', age: const Duration(minutes: 1))],
        unlocked: true,
      );
      h.native.clear();
      h.requests.fail(const SocketException('offline'));
      await h.settle();
      expect(h.native.log, isEmpty);
    });

    test('no native side (Android, iOS < 16.1): no calls at all', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final h = await _Harness.create(
        session: _session,
        requests: [_request('a', age: const Duration(minutes: 1))],
        unlocked: true,
        service: LiveActivityService(),
      );
      h.container.read(sessionProvider.notifier).lock();
      h.unlock();
      _setLifecycle(AppLifecycleState.paused);
      _setLifecycle(AppLifecycleState.resumed);
      await h.settle();
      expect(h.native.calls, isEmpty);
      expect(h.container.exists(authRequestsProvider), isFalse);
    });
  });
}
