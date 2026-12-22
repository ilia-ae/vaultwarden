// State of the decision surface that must outlive layout switches (DESIGN.md
// §8.2): the selected request, the word to type per request, and what the
// signal grammar derives from history (§3.2).
import 'dart:async';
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
/// history changes and when the alert's ten minutes run out (the banner and
/// the extra friction go then, "while shown").
final accountAlertProvider = Provider<bool>((ref) {
  final history = ref.watch(historyProvider);
  final now = ref.watch(signalClockProvider)();
  final on = accountAlertAt(history, now);
  final ends = accountAlertEndsAt(history, now);
  if (on && ends != null) {
    final timer = Timer(ends.difference(now) + const Duration(milliseconds: 1),
        ref.invalidateSelf);
    ref.onDispose(timer.cancel);
  }
  return on;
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

/// The waiting requests that can still be answered at the request clock:
/// listed, with a creation date and inside their 5-minute window (F5, A2).
/// The badge, "WAITING · N", the pace banner and the pace strip count these,
/// not the raw list (a request whose window closed leaves them by the clock,
/// before the list drops it). Re-evaluated when the next window closes.
final answerableRequestsProvider = Provider<List<AuthRequest>>((ref) {
  final list =
      ref.watch(authRequestsProvider).valueOrNull ?? const <AuthRequest>[];
  final now = ref.watch(requestClockProvider)();
  final live = [
    for (final r in list)
      if (r.isActionableAt(now)) r,
  ];
  if (live.isNotEmpty) {
    var next = live.first.remaining(now);
    for (final r in live.skip(1)) {
      final left = r.remaining(now);
      if (left < next) next = left;
    }
    final timer =
        Timer(next + const Duration(milliseconds: 1), ref.invalidateSelf);
    ref.onDispose(timer.cancel);
  }
  return live;
}, dependencies: [authRequestsProvider, requestClockProvider]);

/// The last Deny all that sent nothing: its error, for the Requests list to
/// word ("Couldn't deny: …"); null when there is nothing to say.
final denyAllFailureProvider = StateProvider<Object?>((_) => null);
