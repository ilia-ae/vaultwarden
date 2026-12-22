import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vault_approver/models/risk.dart';
import 'package:vault_approver/providers/auth_requests_provider.dart';
import 'package:vault_approver/providers/verify_state.dart';
import 'package:vault_approver/services/settings_service.dart';

final now = DateTime(2026, 12, 18, 9, 41);

HistoryEntry e(String ip,
        {bool approved = true, bool expired = false, Duration ago = const Duration(hours: 1)}) =>
    HistoryEntry(
      requestId: 'r${ip.hashCode}${ago.inSeconds}$approved$expired',
      deviceType: 'Chrome',
      ipAddress: ip,
      approved: approved,
      expired: expired,
      respondedAt: now.subtract(ago),
      requestCreatedAt: now.subtract(ago + const Duration(seconds: 4)),
    );

void main() {
  group('IP levels (DESIGN.md §3.2)', () {
    test('L0 needs ≥1 approval and 0 denials', () {
      final h = [e('192.0.2.50'), e('192.0.2.50')];
      final s = signalForIp('192.0.2.50', h);
      expect(s.level, RiskLevel.seenBefore);
      expect(s.trust.approvals, 2);
      expect(s.isRisky, isFalse);
    });

    test('one deny ever makes it L2, even after approvals', () {
      final h = [
        e('198.51.100.18'),
        e('198.51.100.18', approved: false, ago: const Duration(minutes: 1)),
      ];
      final s = signalForIp('198.51.100.18', h);
      expect(s.level, RiskLevel.deniedBefore);
      expect(s.trust.lastDenied, now.subtract(const Duration(minutes: 1)));
    });

    test('never seen or only expired is L1', () {
      expect(signalForIp('203.0.113.42', const []).level, RiskLevel.newIp);
      expect(signalForIp('203.0.113.42', [e('203.0.113.42', approved: false, expired: true)]).level,
          RiskLevel.newIp);
    });

    test('blank and non-public IPs never match (R5) and get their own reason', () {
      final h = [e('10.0.0.7'), e('')];
      final internal = signalForIp('10.0.0.7', h);
      expect(internal.level, RiskLevel.unknownIp);
      expect(internal.gap, IpGap.internal);
      expect(internal.trust.approvals, 0);
      final missing = signalForIp('  ', h);
      expect(missing.gap, IpGap.missing);
      expect(missing.isRisky, isTrue);
    });

    test('matching ignores case and whitespace', () {
      expect(signalForIp(' 2001:DB8::1 ', [e('2001:db8::1')]).level, RiskLevel.seenBefore);
    });
  });

  group('friction and alerts', () {
    test('type word for risky, 2+ pending, or account alert', () {
      final l0 = signalForIp('192.0.2.50', [e('192.0.2.50')]);
      final l1 = signalForIp('203.0.113.42', const []);
      expect(needsTypeWord(signal: l0, pendingCount: 1, accountAlert: false), isFalse);
      expect(needsTypeWord(signal: l1, pendingCount: 1, accountAlert: false), isTrue);
      expect(needsTypeWord(signal: l0, pendingCount: 2, accountAlert: false), isTrue);
      expect(needsTypeWord(signal: l0, pendingCount: 1, accountAlert: true), isTrue);
    });

    test('account alert: 3 denies inside 10 minutes, expired do not count', () {
      final two = [
        e('a', approved: false, ago: const Duration(minutes: 1)),
        e('b', approved: false, ago: const Duration(minutes: 9)),
      ];
      expect(accountAlertAt(two, now), isFalse);
      expect(accountAlertAt([...two, e('c', approved: false, ago: const Duration(minutes: 11))], now),
          isFalse);
      expect(accountAlertAt([...two, e('c', approved: false, expired: true)], now), isFalse);
      expect(accountAlertAt([...two, e('c', approved: false, ago: const Duration(minutes: 5))], now),
          isTrue);
    });

    test('weekly line counts approved, denied and expired of 7 days', () {
      final w = weeklyStats([
        e('a'),
        e('b', ago: const Duration(days: 1)),
        e('c', approved: false),
        e('d', approved: false, expired: true, ago: const Duration(days: 4)),
        e('e', ago: const Duration(days: 8)),
      ], now);
      expect((w.approved, w.denied, w.expired), (2, 1, 1));
    });
  });

  group('history entries', () {
    test('old entries (no new fields) still read', () {
      final old = HistoryEntry.fromJson(jsonDecode(
          '{"requestId":"x","deviceType":"Chrome","ipAddress":"1.2.3.4","approved":true,'
          '"respondedAt":"2026-12-01T10:00:00.000","requestCreatedAt":"2026-12-01T09:59:56.000Z"}'));
      expect(old.expired, isFalse);
      expect(old.signal, isNull);
      expect(old.answerTime, isNull);
    });

    test('new fields round-trip; answer time is the server-clock age', () {
      final a = HistoryEntry(
        requestId: 'x',
        deviceType: 'Chrome',
        ipAddress: '1.2.3.4',
        approved: false,
        expired: true,
        signal: 'newIp',
        deviceTypeValue: 9,
        answerTime: const Duration(seconds: 3),
        respondedAt: now,
        requestCreatedAt: now,
      );
      final b = HistoryEntry.fromJson(jsonDecode(jsonEncode(a.toJson())));
      expect(b.expired, isTrue);
      expect(b.signal, 'newIp');
      expect(b.deviceTypeValue, 9);
      expect(b.responseTime, const Duration(seconds: 3));
    });
  });

  group('word index (§5.6)', () {
    test('random per request, stable for a salt, 1–5, fixed map wins', () {
      const a = WordIndexer('salt-a');
      final n = a.indexFor('A');
      expect(n, inInclusiveRange(1, 5));
      expect(const WordIndexer('salt-a').indexFor('A'), n, reason: 'kept across relaunch');
      final spread = {for (var i = 0; i < 200; i++) a.indexFor('req-$i')};
      expect(spread, {1, 2, 3, 4, 5}, reason: 'every word gets picked');
      final other = {for (var i = 0; i < 50; i++) const WordIndexer('salt-b').indexFor('req-$i')};
      expect(other.length, greaterThan(1));
      expect(const WordIndexer.fixed({'A': 3}).indexFor('A'), 3);
      expect(a.indexFor('A', wordCount: 2), inInclusiveRange(1, 2));
    });

    test('the salt is created once and kept', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsService(await SharedPreferences.getInstance());
      expect(settings.wordSalt, isNull);
      await settings.setWordSalt('x');
      expect(SettingsService(await SharedPreferences.getInstance()).wordSalt, 'x');
    });
  });
}
