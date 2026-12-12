// Plan DUO-58: the only URL that opens anything is vaultapprover://pending,
// without an id; every other URL of the scheme is still an entry from
// outside (it locks) but opens nothing; URLs of other schemes (Google
// sign-in) are not the app's. A repeated report is handled once.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_approver/services/link_service.dart';

const _link = MethodChannel(LinkService.channelName);
const _codec = StandardMethodCodec();

/// Sends a native `entry` call to the Dart side; returns its reply.
Future<Object?> _push(Object? args) async {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  Object? reply;
  await messenger.handlePlatformMessage(
    LinkService.channelName,
    _codec.encodeMethodCall(MethodCall('entry', args)),
    (data) {
      if (data != null) reply = _codec.decodeEnvelope(data);
    },
  );
  return reply;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('parseAppLink', () {
    test('vaultapprover://pending opens Pending', () {
      for (final url in [
        'vaultapprover://pending',
        'vaultapprover://pending/',
        'VaultApprover://PENDING',
      ]) {
        expect(parseAppLink(url), ExternalEntryTarget.pending, reason: url);
      }
    });

    test('a path with a request id is ignored (opens nothing)', () {
      for (final url in [
        'vaultapprover://pending/8e1c3a52-1f2b-4c7e-9d0a-5b6c7d8e9f00',
        'vaultapprover://request/8e1c3a52-1f2b-4c7e-9d0a-5b6c7d8e9f00',
        'vaultapprover://pending?id=8e1c3a52',
        'vaultapprover://pending#8e1c3a52',
        'vaultapprover:pending',
        'vaultapprover:///pending',
      ]) {
        expect(parseAppLink(url), ExternalEntryTarget.none, reason: url);
      }
    });

    test('another host, user info or port opens nothing', () {
      for (final url in [
        'vaultapprover://evil.example',
        'vaultapprover://pending.evil.example',
        'vaultapprover://user@pending',
        'vaultapprover://pending:443',
        'vaultapprover://',
        'vaultapprover:',
      ]) {
        expect(parseAppLink(url), ExternalEntryTarget.none, reason: url);
      }
    });

    test('URLs of other schemes are not the app\'s', () {
      for (final url in [
        'https://pending',
        'https://vault.example.com/#/login',
        'com.googleusercontent.apps.1048656681718-e7ghn5ope01s26bqbn1j2go3ao1p10os:/oauth2redirect',
        'vaultapprover2://pending',
        '',
      ]) {
        expect(parseAppLink(url), isNull, reason: url);
      }
    });
  });

  group('LinkService.decode', () {
    test('a well-formed report', () {
      expect(
        LinkService.decode({'seq': 3, 'url': 'vaultapprover://pending'}),
        const ExternalEntry(seq: 3, target: ExternalEntryTarget.pending),
      );
    });

    test('malformed reports and foreign URLs give nothing', () {
      for (final raw in <Object?>[
        null,
        'vaultapprover://pending',
        {'url': 'vaultapprover://pending'},
        {'seq': 0, 'url': 'vaultapprover://pending'},
        {'seq': '1', 'url': 'vaultapprover://pending'},
        {'seq': 1, 'url': 42},
        {'seq': 1, 'url': 'https://pending'},
      ]) {
        expect(LinkService.decode(raw), isNull, reason: '$raw');
      }
    });
  });

  group('LinkService over the channel', () {
    late List<MethodCall> calls;
    late Object? pendingAtStart;

    setUp(() {
      calls = [];
      pendingAtStart = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_link, (call) async {
        calls.add(call);
        if (call.method != 'take') return null;
        final pending = pendingAtStart;
        pendingAtStart = null;
        return pending;
      });
    });

    tearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_link, null));

    test('cold start: the entry that came first is collected by take',
        () async {
      pendingAtStart = {'seq': 1, 'url': 'vaultapprover://pending'};
      final service = LinkService(supported: true);
      addTearDown(service.dispose);
      final got = <ExternalEntry>[];
      service.entries.listen(got.add);
      await service.start();
      expect(calls.map((c) => c.method), ['take']);
      expect(got,
          [const ExternalEntry(seq: 1, target: ExternalEntryTarget.pending)]);
    });

    test('pushed entries arrive inside the call, once each', () async {
      final service = LinkService(supported: true);
      addTearDown(service.dispose);
      final got = <ExternalEntry>[];
      service.entries.listen(got.add);
      await service.start();

      final reply = await _push({'seq': 2, 'url': 'vaultapprover://pending'});
      expect(reply, isTrue);
      // Delivered synchronously, before the call returned.
      expect(got.single.target, ExternalEntryTarget.pending);
      // The same report again (take after a push, a resent call): once.
      await _push({'seq': 2, 'url': 'vaultapprover://pending'});
      expect(got, hasLength(1));
      // A repeated link is a new entry with a new seq: handled again.
      await _push({'seq': 3, 'url': 'vaultapprover://pending'});
      expect(got, hasLength(2));
      // A link naming a request locks but opens nothing.
      await _push({'seq': 4, 'url': 'vaultapprover://request/abc'});
      expect(got.last,
          const ExternalEntry(seq: 4, target: ExternalEntryTarget.none));
      // Junk is dropped.
      await _push({'seq': 5, 'url': 'https://pending'});
      await _push('vaultapprover://pending');
      expect(got, hasLength(3));
    });

    test('off iOS the channel is never touched', () async {
      final service = LinkService(supported: false);
      addTearDown(service.dispose);
      await service.start();
      expect(calls, isEmpty);
    });
  });
}
