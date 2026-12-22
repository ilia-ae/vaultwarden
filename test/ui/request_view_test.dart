// What a request looks like in words (lib/ui/requests/request_view.dart and
// agoText of requests_list.dart): device titles (plan RD-41a), the risk
// grammar's copy (DESIGN.md §3.2, §5.1, §5.12, plan RD-21, RD-21a), the
// biometric wording (R12, RD-15) and the watch line's "12 s ago" (§5.13).
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:local_auth/local_auth.dart' show BiometricType;
import 'package:vault_approver/demo_fixtures.dart'
    show demoHistoryEntries, demoNow;
import 'package:vault_approver/l10n/app_localizations.dart';
import 'package:vault_approver/models/auth_request.dart';
import 'package:vault_approver/models/risk.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart'
    show HistoryEntry, HistoryNotifier;
import 'package:vault_approver/theme/ds.dart';
import 'package:vault_approver/ui/kit/signal.dart';
import 'package:vault_approver/ui/requests/request_view.dart';
import 'package:vault_approver/ui/requests/requests_list.dart' show agoText;

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));
final AppLocalizations _ru = lookupAppLocalizations(const Locale('ru'));

/// The demo clock of DESIGN.md §7: Friday, December 18, 9:41 (local).
final DateTime _now = DateTime(2026, 12, 18, 9, 41);

HistoryEntry _entry(
  String ip, {
  bool approved = true,
  bool expired = false,
  required DateTime at,
}) =>
    HistoryEntry(
      requestId: 'h-$ip-${at.microsecondsSinceEpoch}-$approved',
      deviceType: 'Chrome',
      ipAddress: ip,
      approved: approved,
      expired: expired,
      respondedAt: at,
      requestCreatedAt: at.subtract(const Duration(seconds: 3)),
    );

AuthRequest _request(String ip) => AuthRequest(
      id: 'r',
      publicKey: 'pk',
      requestDeviceType: 'Chrome',
      requestIpAddress: ip,
      creationDate: _now.subtract(const Duration(seconds: 28)),
      fingerprint: 'lantern-tundra-unwrapped-quartz-meadow',
    );

/// B of §7: six approvals of 192.0.2.50.
List<HistoryEntry> _sixApprovals() => [
      for (var i = 0; i < 6; i++)
        _entry('192.0.2.50', at: _now.subtract(Duration(days: i, minutes: 39))),
    ];

/// Bitwarden `DeviceType` (bitwarden/server Core/Enums/DeviceType.cs): the
/// value, the display name the server sends with it, and what the app
/// calls the device.
const List<(int, String, String)> _deviceTypes = [
  (0, 'Android', 'Android · Bitwarden app'),
  (1, 'iOS', 'iPhone · Bitwarden app'),
  (2, 'Chrome Extension', 'Chrome extension'),
  (3, 'Firefox Extension', 'Firefox extension'),
  (4, 'Opera Extension', 'Opera extension'),
  (5, 'Edge Extension', 'Edge extension'),
  (6, 'Windows', 'Desktop app · Windows'),
  (7, 'macOS', 'Desktop app · macOS'),
  (8, 'Linux', 'Desktop app · Linux'),
  (9, 'Chrome', 'Chrome'),
  (10, 'Firefox', 'Firefox'),
  (11, 'Opera', 'Opera'),
  (12, 'Edge', 'Edge'),
  (13, 'Internet Explorer', 'Internet Explorer'),
  (14, 'Unknown Browser', 'Browser'),
  (15, 'Android', 'Android · Bitwarden app'),
  (16, 'UWP', 'Desktop app · Windows'),
  (17, 'Safari', 'Safari'),
  (18, 'Vivaldi', 'Vivaldi'),
  (19, 'Vivaldi Extension', 'Vivaldi extension'),
  (20, 'Safari Extension', 'Safari extension'),
  (21, 'SDK', 'Server'),
  (22, 'Server', 'Server'),
  (23, 'Windows CLI', 'Command line · Windows'),
  (24, 'MacOs CLI', 'Command line · macOS'),
  (25, 'Linux CLI', 'Command line · Linux'),
  (26, 'DuckDuckGo', 'DuckDuckGo'),
  (27, 'DuckDuckGo Extension', 'DuckDuckGo extension'),
];

void main() {
  setUpAll(initializeDateFormatting);

  group('deviceTitle (RD-41a: client first, then the OS when known)', () {
    test('every Bitwarden DeviceType value', () {
      for (final (value, name, title) in _deviceTypes) {
        // bitwarden.com sends the number and the name.
        expect(deviceTitle(_en, name, value), title, reason: '$value $name');
        // The number alone decides: a name the app cannot read changes
        // nothing.
        expect(deviceTitle(_en, 'Unknown', value), title,
            reason: '$value without a usable name');
      }
    });

    test('Vaultwarden sends only the name', () {
      for (final (value, name, title) in _deviceTypes) {
        expect(deviceTitle(_en, name), title, reason: '$value $name');
      }
      const more = {
        'macOS CLI': 'Command line · macOS',
        'iPhone iOS': 'iPhone · Bitwarden app',
        'iPad': 'iPad · Bitwarden app',
        'Brave': 'Brave',
        'Chromium': 'Chrome',
      };
      more.forEach((name, title) {
        expect(deviceTitle(_en, name), title, reason: name);
      });
    });

    test('a browser with a known OS reads "Client · OS" (§7)', () {
      const cases = {
        'Chrome macOS': 'Chrome · macOS',
        'Safari macOS': 'Safari · macOS',
        'Firefox Windows': 'Firefox · Windows',
        'Edge Windows': 'Edge · Windows',
        'Chrome Linux': 'Chrome · Linux',
        'Chrome on Windows': 'Chrome · Windows',
        'Brave on macOS': 'Brave · macOS',
        'Vivaldi on Linux': 'Vivaldi · Linux',
        'macOS Browser': 'Browser · macOS',
        'Firefox Extension on Mac OS': 'Firefox extension · macOS',
      };
      cases.forEach((name, title) {
        expect(deviceTitle(_en, name), title, reason: name);
      });
      // The name's OS completes a numeric browser type too.
      expect(deviceTitle(_en, 'Chrome on Windows', 9), 'Chrome · Windows');
    });

    test('a browser without a known OS is the client alone', () {
      for (final name in [
        'Chrome',
        'Safari',
        'Firefox',
        'Edge',
        'Chrome on Android',
        'Safari on iPhone',
      ]) {
        expect(deviceTitle(_en, name), isNot(contains('·')), reason: name);
      }
      expect(deviceTitle(_en, 'Chrome on Android'), 'Chrome');
      expect(deviceTitle(_en, 'Safari on iPhone'), 'Safari');
    });

    test('the numeric type wins over the name; an unknown number does not',
        () {
      expect(deviceTitle(_en, 'Firefox', 12), 'Edge');
      expect(deviceTitle(_en, 'Windows', 24), 'Command line · macOS');
      expect(deviceTitle(_en, 'Firefox', 999), 'Firefox');
      expect(deviceTitle(_en, 'Firefox', null), 'Firefox');
    });

    test('a device the app cannot name', () {
      expect(deviceTitle(_en, 'Unknown'), 'Unknown device');
      expect(deviceTitle(_en, ''), 'Unknown device');
      expect(deviceTitle(_en, '   '), 'Unknown device');
      // The server's own word is shown as it came, trimmed.
      expect(deviceTitle(_en, ' Toaster '), 'Toaster');
    });

    test('the words around the brand are localized, the brand is not', () {
      expect(deviceTitle(_ru, 'Chrome macOS'), 'Chrome · macOS');
      expect(deviceTitle(_ru, 'iOS'), 'iPhone · ${_ru.devBitwardenApp}');
      expect(deviceTitle(_ru, 'Windows'), '${_ru.devDesktop} · Windows');
      expect(deviceTitle(_ru, 'Linux CLI'), '${_ru.devCli} · Linux');
      expect(deviceTitle(_ru, 'Firefox Extension'), _ru.devExtension('Firefox'));
      expect(deviceTitle(_ru, 'Unknown Browser'), _ru.devBrowser);
      expect(deviceTitle(_ru, 'Unknown'), _ru.devUnknown);
      expect(_ru.devBitwardenApp, isNot(_en.devBitwardenApp));
    });
  });

  group('deviceGlyph (§3.2: laptop / desktop / iphone, never a brand)', () {
    test('every Bitwarden DeviceType value', () {
      for (final (value, name, _) in _deviceTypes) {
        final expected = switch (value) {
          0 || 1 || 15 => AppGlyph.iphone,
          6 || 7 || 8 || 16 => AppGlyph.desktopcomputer,
          _ => AppGlyph.laptopcomputer,
        };
        expect(deviceGlyph(name, value), expected, reason: '$value $name');
        expect(deviceGlyph(name), expected, reason: 'by name: $name');
      }
    });

    test('phones, and what the app cannot classify', () {
      expect(deviceGlyph('iPad'), AppGlyph.iphone);
      expect(deviceGlyph('Android'), AppGlyph.iphone);
      expect(deviceGlyph('Toaster'), AppGlyph.laptopcomputer);
      expect(deviceGlyph(''), AppGlyph.laptopcomputer);
    });

    test('§7: the Mac browsers of the demo are laptops', () {
      expect(deviceGlyph('Chrome macOS'), AppGlyph.laptopcomputer);
      expect(deviceGlyph('Safari macOS'), AppGlyph.laptopcomputer);
    });

    test('§7: Firefox · Windows is a desktop computer', () {
      expect(deviceGlyph('Firefox Windows'), AppGlyph.desktopcomputer);
      expect(deviceGlyph('Edge Windows'), AppGlyph.desktopcomputer);
    });
  });

  group('risk level → tile, band, chip (§3.2, §5.12)', () {
    test('tiles: neutral / caution / danger; an unknown IP is a caution', () {
      expect(tileFor(RiskLevel.seenBefore), SignalKind.neutral);
      expect(tileFor(RiskLevel.newIp), SignalKind.caution);
      expect(tileFor(RiskLevel.deniedBefore), SignalKind.danger);
      expect(tileFor(RiskLevel.unknownIp), SignalKind.caution);
      // §1.5: no green before a decision.
      for (final level in RiskLevel.values) {
        expect(tileFor(level), isNot(SignalKind.approved), reason: '$level');
      }
    });

    test('bands follow the level; an unknown IP uses the caution band', () {
      expect(bandFor(RiskLevel.seenBefore), BandLevel.seenBefore);
      expect(bandFor(RiskLevel.newIp), BandLevel.newIp);
      expect(bandFor(RiskLevel.deniedBefore), BandLevel.deniedBefore);
      expect(bandFor(RiskLevel.unknownIp), BandLevel.newIp);
    });

    test('chips: plain "Seen before", caution "New IP", danger "Denied before"',
        () {
      expect(chipFor(_en, RiskLevel.seenBefore),
          (kind: ChipKind.seenBefore, text: 'Seen before'));
      expect(chipFor(_en, RiskLevel.newIp),
          (kind: ChipKind.newIp, text: 'New IP'));
      expect(chipFor(_en, RiskLevel.deniedBefore),
          (kind: ChipKind.deniedBefore, text: 'Denied before'));
      // No usable IP: the caution chip, in its own words (never "New IP",
      // never "Seen before").
      final unknown = chipFor(_en, RiskLevel.unknownIp);
      expect(unknown.kind, ChipKind.newIp);
      expect(unknown.text, _en.chipUnknownIp);
      expect(unknown.text, isNot('New IP'));
      expect(unknown.text, isNot('Seen before'));
    });

    test('Russian short forms of §5.12', () {
      expect(chipFor(_ru, RiskLevel.seenBefore).text, 'Знакомый');
      expect(chipFor(_ru, RiskLevel.newIp).text, 'Новый IP');
      expect(chipFor(_ru, RiskLevel.deniedBefore).text, 'Отклоняли');
    });
  });

  group('bandCopy (§5.1, §6 levels and reasons)', () {
    const locale = Locale('en');

    test('L0: Seen before, with the number of approvals', () {
      final s = signalFor(_request('192.0.2.50'), _sixApprovals());
      expect(s.level, RiskLevel.seenBefore);
      final copy = bandCopy(_en, s, _now, locale);
      expect(copy.word, 'Seen before');
      expect(copy.reason, _en.bandSeenReasonN(6));
      expect(copy.reason, contains('6'));
    });

    test('L0 reason is the copy deck\'s "Approved here 6 times"', () {
      final s = signalFor(_request('192.0.2.50'), _sixApprovals());
      expect(bandCopy(_en, s, _now, locale).reason, 'Approved here 6 times');
      expect(bandCopy(_ru, s, _now, const Locale('ru')).reason,
          'Одобряли отсюда 6 раз');
    });

    test('L1: New IP, first sign-in from this IP', () {
      final s = signalFor(_request('203.0.113.42'), _sixApprovals());
      expect(s.level, RiskLevel.newIp);
      expect(bandCopy(_en, s, _now, locale),
          (word: 'New IP', reason: 'First sign-in from this IP'));
      expect(bandCopy(_ru, s, _now, const Locale('ru')),
          (word: 'Новый IP', reason: 'Первый вход с этого IP'));
    });

    test('L1 too when the IP only ever timed out', () {
      final s = signalFor(_request('203.0.113.42'), [
        _entry('203.0.113.42',
            approved: false,
            expired: true,
            at: _now.subtract(const Duration(hours: 2))),
      ]);
      expect(bandCopy(_en, s, _now, locale).word, 'New IP');
    });

    test('L2: Denied here before, with today\'s time of the last deny', () {
      final s = signalFor(_request('198.51.100.18'), [
        // An older deny and an approval do not change the reason.
        _entry('198.51.100.18',
            approved: false, at: _now.subtract(const Duration(minutes: 1))),
        _entry('198.51.100.18',
            approved: false, at: _now.subtract(const Duration(hours: 3))),
        _entry('198.51.100.18', at: _now.subtract(const Duration(hours: 5))),
      ]);
      expect(s.level, RiskLevel.deniedBefore);
      expect(
          bandCopy(_en, s, _now, locale),
          (
            word: 'Denied here before',
            reason: 'You denied it today at 09:40',
          ));
      expect(
          bandCopy(_ru, s, _now, const Locale('ru')),
          (
            word: 'С этого IP уже отклоняли',
            reason: 'Вы отклонили его сегодня в 09:40',
          ));
    });

    test('L2 on another day names the date, not "today"', () {
      final s = signalFor(_request('198.51.100.18'), [
        _entry('198.51.100.18',
            approved: false, at: DateTime(2026, 12, 14, 23, 59)),
      ]);
      final copy = bandCopy(_en, s, _now, locale);
      expect(copy.word, 'Denied here before');
      expect(copy.reason, 'You denied it on Dec 14');
      expect(copy.reason, isNot(contains('today')));
      // Yesterday evening is not today either.
      final y = signalFor(_request('198.51.100.18'), [
        _entry('198.51.100.18',
            approved: false, at: DateTime(2026, 12, 17, 23, 59)),
      ]);
      expect(bandCopy(_en, y, _now, locale).reason, 'You denied it on Dec 17');
    });

    test('RD-21a: no IP and an internal IP get their own reasons', () {
      final history = [
        _entry('', at: _now.subtract(const Duration(hours: 1))),
        _entry('10.0.0.7', at: _now.subtract(const Duration(hours: 1))),
        _entry('10.0.0.7',
            approved: false, at: _now.subtract(const Duration(hours: 2))),
      ];
      final missing = signalFor(_request('  '), history);
      expect(missing.level, RiskLevel.unknownIp);
      final m = bandCopy(_en, missing, _now, locale);
      expect(m.word, _en.bandUnknownIp);
      expect(m.reason, _en.bandMissingReason);

      for (final ip in [
        '10.0.0.7',
        '192.168.1.20',
        '172.16.0.1',
        '100.64.0.9',
        '127.0.0.1',
        '169.254.1.1',
        '::1',
        'fd00::1',
        '::ffff:10.0.0.7',
      ]) {
        final internal = signalFor(_request(ip), history);
        expect(internal.level, RiskLevel.unknownIp, reason: ip);
        final i = bandCopy(_en, internal, _now, locale);
        expect(i.word, _en.bandUnknownIp, reason: ip);
        expect(i.reason, _en.bandInternalReason, reason: ip);
      }
      // Neither claims a first sign-in, an approval or a denial (R5).
      for (final reason in [_en.bandMissingReason, _en.bandInternalReason]) {
        expect(reason, isNot(_en.bandNewReason));
        expect(reason, isNot(contains('denied')));
      }
      expect(_en.bandMissingReason, isNot(_en.bandInternalReason));
    });
  });

  group('bandA11y (§5.1: one element, read first)', () {
    const locale = Locale('en');
    const left = Duration(minutes: 4, seconds: 32);

    String label(RequestSignal s, Duration? left) {
      final copy = bandCopy(_en, s, _now, locale);
      return bandA11y(_en, s, copy.word, copy.reason, left);
    }

    test('L1 starts with "Caution" and ends with the time left', () {
      final s = signalFor(_request('203.0.113.42'), const []);
      expect(
          label(s, left),
          'Caution. New IP. First sign-in from this IP. '
          '4 minutes 32 seconds left.');
    });

    test('L2 starts with "Warning"', () {
      final s = signalFor(_request('198.51.100.18'), [
        _entry('198.51.100.18',
            approved: false, at: _now.subtract(const Duration(minutes: 1))),
      ]);
      expect(
          label(s, const Duration(seconds: 48)),
          'Warning. Denied here before. You denied it today at 09:40. '
          '48 seconds left.');
    });

    test('L0 has no alarm word', () {
      final s = signalFor(_request('192.0.2.50'), _sixApprovals());
      final text = label(s, const Duration(minutes: 3, seconds: 5));
      expect(text, startsWith('Seen before. '));
      expect(text, isNot(contains(_en.bandA11yCaution)));
      expect(text, isNot(contains(_en.bandA11yWarning)));
      expect(text, endsWith('3 minutes 5 seconds left.'));
    });

    test('an unknown IP is a caution with its own reason', () {
      final s = signalFor(_request(''), const []);
      expect(label(s, left),
          startsWith('Caution. ${_en.bandUnknownIp}. ${_en.bandMissingReason}.'));
    });

    test('without a timer nothing is said about time', () {
      final s = signalFor(_request('203.0.113.42'), const []);
      expect(label(s, null), 'Caution. New IP. First sign-in from this IP.');
    });

    test('the time left is spelled out as in §5.1', () {
      final s = signalFor(_request('203.0.113.42'), const []);
      expect(
          label(s, left),
          'Caution. New IP. First sign-in from this IP. '
          '4 minutes 32 seconds left.');
    });
  });

  group('biometricKindFor (R12, RD-15)', () {
    test('the iPhone Duo (a hinge) is Touch ID, whatever is enrolled', () {
      for (final available in [
        <BiometricType>[],
        [BiometricType.fingerprint],
        [BiometricType.face],
        [BiometricType.face, BiometricType.fingerprint],
        [BiometricType.strong],
      ]) {
        expect(
            biometricKindFor(
                platform: TargetPlatform.iOS,
                hasHinge: true,
                available: available),
            BiometricKind.touchId,
            reason: '$available');
      }
    });

    test('an iPhone with a face sensor is Face ID, another one Touch ID', () {
      expect(
          biometricKindFor(
              platform: TargetPlatform.iOS,
              hasHinge: false,
              available: [BiometricType.face]),
          BiometricKind.faceId);
      for (final available in [
        <BiometricType>[],
        [BiometricType.fingerprint],
        [BiometricType.strong, BiometricType.weak],
      ]) {
        expect(
            biometricKindFor(
                platform: TargetPlatform.iOS,
                hasHinge: false,
                available: available),
            BiometricKind.touchId,
            reason: '$available');
      }
    });

    test('Android says fingerprint, never an Apple name', () {
      for (final hinge in [false, true]) {
        for (final available in [
          <BiometricType>[],
          [BiometricType.face],
          [BiometricType.fingerprint],
          [BiometricType.strong],
        ]) {
          expect(
              biometricKindFor(
                  platform: TargetPlatform.android,
                  hasHinge: hinge,
                  available: available),
              BiometricKind.fingerprint,
              reason: 'hinge $hinge, $available');
        }
      }
    });

    test('words and glyphs', () {
      expect(BiometricKind.touchId.label(_en), 'Touch ID');
      expect(BiometricKind.faceId.label(_en), 'Face ID');
      expect(BiometricKind.fingerprint.label(_en), 'fingerprint');
      expect(BiometricKind.fingerprint.labelStart(_en), 'Fingerprint');
      expect(BiometricKind.touchId.labelStart(_en), 'Touch ID');
      expect(BiometricKind.faceId.labelStart(_en), 'Face ID');
      // The product names are not translated; the common noun is.
      expect(BiometricKind.touchId.label(_ru), 'Touch ID');
      expect(BiometricKind.faceId.label(_ru), 'Face ID');
      expect(BiometricKind.fingerprint.label(_ru), _ru.biometricFingerprint);
      expect(_ru.biometricFingerprint, isNot('fingerprint'));
      // R12: `faceid` only for Face ID.
      expect(BiometricKind.faceId.glyph, AppGlyph.faceid);
      expect(BiometricKind.touchId.glyph, AppGlyph.touchid);
      expect(BiometricKind.fingerprint.glyph, AppGlyph.touchid);
    });
  });

  group('phraseWords', () {
    test('five words from the server\'s dashed phrase', () {
      expect(phraseWords('lantern-tundra-unwrapped-quartz-meadow'),
          ['lantern', 'tundra', 'unwrapped', 'quartz', 'meadow']);
    });

    test('no phrase, no words (A1)', () {
      expect(phraseWords(null), isEmpty);
      expect(phraseWords(''), isEmpty);
      expect(phraseWords('   '), isEmpty);
    });

    test('spaces, doubled and stray separators', () {
      expect(phraseWords('alpha bravo  charlie'), ['alpha', 'bravo', 'charlie']);
      expect(phraseWords('-alpha--bravo-'), ['alpha', 'bravo']);
      expect(phraseWords(' alpha - bravo '), ['alpha', 'bravo']);
    });

    test('the words keep their order and spelling', () {
      final words = phraseWords('Zeta-alpha-Zeta');
      expect(words, ['Zeta', 'alpha', 'Zeta']);
    });
  });

  group('ipText and ltr', () {
    test('the IP as sent, trimmed; a dash when the server sent none', () {
      expect(ipText(_request('203.0.113.42')), '203.0.113.42');
      expect(ipText(_request('  203.0.113.42 ')), '203.0.113.42');
      expect(ipText(_request('2001:db8::1')), '2001:db8::1');
      expect(ipText(_request('')), '—');
      expect(ipText(_request('   ')), '—');
    });

    test('ltr wraps in a left-to-right isolate (§3.4)', () {
      expect(ltr('203.0.113.42'), '\u2066203.0.113.42\u2069');
      expect(ltr(''), '\u2066\u2069');
    });
  });

  group('agoText (§5.13 watch line)', () {
    DateTime before(Duration d) => _now.subtract(d);

    test('seconds, then whole minutes', () {
      expect(agoText(_en, before(const Duration(seconds: 12)), _now), '12 s ago');
      expect(agoText(_en, before(const Duration(seconds: 5)), _now), '5 s ago');
      expect(agoText(_en, before(const Duration(seconds: 59)), _now), '59 s ago');
      expect(agoText(_en, before(const Duration(seconds: 60)), _now), '1 min ago');
      expect(agoText(_en, before(const Duration(seconds: 119)), _now), '1 min ago');
      expect(agoText(_en, before(const Duration(minutes: 2)), _now), '2 min ago');
      expect(agoText(_en, before(const Duration(minutes: 45)), _now), '45 min ago');
    });

    test('a check moments ago is "just now"', () {
      expect(agoText(_en, _now, _now), _en.reqAgoNow);
      expect(agoText(_en, before(const Duration(seconds: 4)), _now), _en.reqAgoNow);
      expect(_en.reqAgoNow, 'just now');
    });

    test('a clock that stepped back never shows a negative time', () {
      final future = _now.add(const Duration(minutes: 3));
      expect(agoText(_en, future, _now), _en.reqAgoNow);
      expect(agoText(_en, future, _now), isNot(contains('-')));
    });

    test('the watch lines of the copy deck (§6)', () {
      final t12 = before(const Duration(seconds: 12));
      final t2m = before(const Duration(minutes: 2, seconds: 10));
      expect(_en.reqListening('vault.example.com', agoText(_en, t12, _now)),
          'Listening · vault.example.com · 12 s ago');
      expect(_en.reqOffline(agoText(_en, t2m, _now)),
          'Offline · last checked 2 min ago');
      expect(_ru.reqListening('vault.example.com', agoText(_ru, t12, _now)),
          'На связи · vault.example.com · 12 с назад');
      expect(_ru.reqOffline(agoText(_ru, t2m, _now)),
          'Нет связи · проверено 2 мин назад');
    });
  });

  group('demo data (§7, B03, B04, B09)', () {
    test(
        'every date follows the demo clock: the weekly line holds on any '
        'day, 192.0.2.50 has 6 approvals, History shows the four of §7', () {
      final now = demoNow();
      final history = demoHistoryEntries();
      final week = weeklyStats(history, now);
      expect((week.approved, week.denied, week.expired), (2, 1, 1));
      expect(ipTrustFor('192.0.2.50', history).approvals, 6);
      expect(bandCopy(_en, signalForIp('192.0.2.50', history), now,
              const Locale('en'))
          .reason, 'Approved here 6 times');
      // The earlier approvals are older than what History keeps.
      final from = now.subtract(HistoryNotifier.retention);
      expect([
        for (final e in history)
          if (e.respondedAt.isAfter(from)) e.requestId
      ], ['demo-h-1', 'demo-h-2', 'demo-h-3', 'demo-h-4']);
    });
  });
}
