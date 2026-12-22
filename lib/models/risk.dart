// The risk grammar of DESIGN.md §3.2 as pure functions over local history:
// per-IP trust, the level of a request (L0 / L1 / L2), pace, the account
// alert and the weekly line. No geo lookup, no server change.
import '../providers/auth_requests_provider.dart'
    show HistoryEntry, isNonPublicIp;
import 'auth_request.dart';

/// What local history knows about one IP.
class IpTrust {
  const IpTrust({this.approvals = 0, this.denials = 0, this.lastDenied});

  final int approvals;
  final int denials;

  /// The latest deny of this IP (for "You denied it today at 09:40").
  final DateTime? lastDenied;

  static const none = IpTrust();
}

/// Why the IP gives no trust signal at all.
enum IpGap {
  /// The server sent no IP.
  missing,

  /// A private / loopback / CGNAT address: it names a proxy or the LAN,
  /// not the device (R5).
  internal,
}

/// Counts approvals and denials of [ip] in [history]. Expired entries do not
/// count. A blank or non-public IP never matches (R5).
IpTrust ipTrustFor(String ip, Iterable<HistoryEntry> history) {
  final needle = ip.trim().toLowerCase();
  if (ipGapOf(needle) != null) return IpTrust.none;
  var a = 0, d = 0;
  DateTime? last;
  for (final e in history) {
    if (e.expired) continue;
    if (e.ipAddress.trim().toLowerCase() != needle) continue;
    if (e.approved) {
      a++;
    } else {
      d++;
      if (last == null || e.respondedAt.isAfter(last)) last = e.respondedAt;
    }
  }
  return IpTrust(approvals: a, denials: d, lastDenied: last);
}

/// Null when [ip] is a usable public address.
IpGap? ipGapOf(String ip) {
  final s = ip.trim();
  if (s.isEmpty) return IpGap.missing;
  if (isNonPublicIp(s)) return IpGap.internal;
  return null;
}

/// The level of a request (§3.2 table).
enum RiskLevel {
  /// L0: the IP has ≥ 1 approval and 0 denials.
  seenBefore,

  /// L1: the IP was never seen (or only expired).
  newIp,

  /// L2: the IP has ≥ 1 deny.
  deniedBefore,

  /// No usable IP (missing or internal): treated like L1 for friction, with
  /// its own reason.
  unknownIp,
}

/// The signal of one request at a moment.
class RequestSignal {
  const RequestSignal(this.level, this.trust, {this.gap});

  final RiskLevel level;
  final IpTrust trust;
  final IpGap? gap;

  /// L0 is the only level without the type-word step (unless pace or the
  /// account alert asks for it).
  bool get isRisky => level != RiskLevel.seenBefore;
}

RequestSignal signalFor(AuthRequest request, Iterable<HistoryEntry> history) =>
    signalForIp(request.requestIpAddress, history);

RequestSignal signalForIp(String ip, Iterable<HistoryEntry> history) {
  final gap = ipGapOf(ip);
  if (gap != null) {
    return RequestSignal(RiskLevel.unknownIp, IpTrust.none, gap: gap);
  }
  final t = ipTrustFor(ip, history);
  if (t.denials > 0) return RequestSignal(RiskLevel.deniedBefore, t);
  if (t.approvals > 0) return RequestSignal(RiskLevel.seenBefore, t);
  return RequestSignal(RiskLevel.newIp, t);
}

/// The repeated-denial alert (§3.2 "Account"): ≥ 3 denies in 10 minutes.
const int kAccountAlertDenials = 3;
const Duration kAccountAlertWindow = Duration(minutes: 10);

/// Denials in the alert window ending at [now]; the alert shows when this
/// reaches [kAccountAlertDenials].
int recentDenials(Iterable<HistoryEntry> history, DateTime now) {
  final from = now.subtract(kAccountAlertWindow);
  return history
      .where((e) => !e.approved && !e.expired && e.respondedAt.isAfter(from))
      .length;
}

bool accountAlertAt(Iterable<HistoryEntry> history, DateTime now) =>
    recentDenials(history, now) >= kAccountAlertDenials;

/// When the alert showing at [now] ends by itself: the moment the denials
/// inside the window drop below [kAccountAlertDenials]. Null when no alert
/// shows.
DateTime? accountAlertEndsAt(Iterable<HistoryEntry> history, DateTime now) {
  final from = now.subtract(kAccountAlertWindow);
  final times = [
    for (final e in history)
      if (!e.approved && !e.expired && e.respondedAt.isAfter(from))
        e.respondedAt,
  ]..sort((a, b) => b.compareTo(a)); // newest first
  if (times.length < kAccountAlertDenials) return null;
  // The alert holds while the newest three are inside the window.
  return times[kAccountAlertDenials - 1].add(kAccountAlertWindow);
}

/// Friction follows risk (§1.6): type word N for New IP, Denied before, an
/// unknown IP, 2+ pending at once, or while the account alert shows.
bool needsTypeWord({
  required RequestSignal signal,
  required int pendingCount,
  required bool accountAlert,
}) =>
    signal.isRisky || pendingCount >= 2 || accountAlert;

/// "Last 7 days · 2 approved · 1 denied · 1 expired".
class WeeklyStats {
  const WeeklyStats(this.approved, this.denied, this.expired);
  final int approved, denied, expired;
  bool get isEmpty => approved + denied + expired == 0;
}

WeeklyStats weeklyStats(Iterable<HistoryEntry> history, DateTime now) {
  final from = now.subtract(const Duration(days: 7));
  var a = 0, d = 0, x = 0;
  for (final e in history) {
    if (!e.respondedAt.isAfter(from)) continue;
    if (e.expired) {
      x++;
    } else if (e.approved) {
      a++;
    } else {
      d++;
    }
  }
  return WeeklyStats(a, d, x);
}
