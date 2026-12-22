// State of the decision surface that must outlive layout switches (DESIGN.md
// §8.2): the selected request, the word to type per request, and what the
// signal grammar derives from history (§3.2).
import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app.dart' show settingsServiceProvider;
import '../models/auth_request.dart';
import '../models/risk.dart';
import '../services/settings_service.dart';
import 'auth_requests_provider.dart';

/// The last pending list seen, so a selected request that vanished can be
/// shown as "No longer pending" in place (no auto-advance, R9).
final lastSeenRequestsProvider = StateProvider<Map<String, AuthRequest>>(
  (_) => const {},
);

/// Which word (1–5) each request asks to type (§5.6): random per request,
/// the same across fold, rotate and relaunch. Derived from the request id
/// and a random per-install salt, so it needs no state change while a
/// screen builds and nothing to clean up.
final wordIndexProvider = Provider<WordIndexer>((ref) {
  final settings = ref.watch(settingsServiceProvider);
  return WordIndexer(settings.wordSalt ?? _newSalt(settings));
}, dependencies: [settingsServiceProvider]);

String _newSalt(SettingsService settings) {
  final r = Random.secure();
  final salt = base64Url.encode(List<int>.generate(16, (_) => r.nextInt(256)));
  settings.setWordSalt(salt);
  return salt;
}

class WordIndexer {
  const WordIndexer(this.salt, {this.fixed = const {}});

  /// The demo's §7 words; never persisted.
  const WordIndexer.fixed(this.fixed) : salt = '';

  final String salt;
  final Map<String, int> fixed;

  /// The 1-based word index for [requestId].
  int indexFor(String requestId, {int wordCount = 5}) {
    final count = wordCount < 1 ? 1 : wordCount;
    final f = fixed[requestId];
    if (f != null && f <= count) return f;
    // FNV-1a 64 over salt + id.
    var h = 0xcbf29ce484222325;
    for (final b in utf8.encode('$salt|$requestId')) {
      h ^= b;
      h = (h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }
    return 1 + (h.toUnsigned(63) % count);
  }
}

/// The local clock for history-derived signals (tests pin it).
final signalClockProvider = Provider<DateTime Function()>(
  (ref) => ref.watch(requestClockProvider),
  dependencies: [requestClockProvider],
);

/// The signal of a request from local history.
RequestSignal requestSignal(Ref ref, AuthRequest r) =>
    signalFor(r, ref.watch(historyProvider));

/// ≥ 3 denies in the last 10 minutes (§3.2 "Account"). Recomputed when
/// history changes; the screen re-reads it on its own ticks.
final accountAlertProvider = Provider<bool>((ref) {
  final history = ref.watch(historyProvider);
  final now = ref.watch(signalClockProvider)();
  return accountAlertAt(history, now);
}, dependencies: [historyProvider, signalClockProvider]);

/// "Last 7 days · …" on the empty Requests screen (A1 #8).
final weeklyStatsProvider = Provider<WeeklyStats>((ref) {
  final history = ref.watch(historyProvider);
  return weeklyStats(history, ref.watch(signalClockProvider)());
}, dependencies: [historyProvider, signalClockProvider]);

/// Whether Verify of [r] must ask for word N first.
bool typeWordRequired(Ref ref, AuthRequest r, int pendingCount) =>
    needsTypeWord(
      signal: requestSignal(ref, r),
      pendingCount: pendingCount,
      accountAlert: ref.watch(accountAlertProvider),
    );
