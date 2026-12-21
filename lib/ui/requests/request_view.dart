// What a request looks like in words (DESIGN.md §5.1, §5.10, §6): its device
// title, signal band copy, chip and the biometric wording of this phone.
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:local_auth/local_auth.dart' show BiometricType;

import '../../l10n/app_localizations.dart';
import '../../models/auth_request.dart';
import '../../models/risk.dart';
import '../../providers/service_providers.dart';
import '../../services/duo_geometry.dart';
import '../../theme/ds.dart';
import '../../widgets/device_icon.dart';
import '../kit/signal.dart';

/// Wraps [s] in an LTR isolate (IPs, hosts, emails, phrase words inside a
/// sentence of any locale, §3.4).
String ltr(String s) => '\u2066$s\u2069';

/// The biometric this phone asks for (R12, RD-15).
enum BiometricKind { touchId, faceId, fingerprint }

extension BiometricKindX on BiometricKind {
  /// "Touch ID" / "Face ID" / "fingerprint" (localized).
  String label(AppLocalizations l) => switch (this) {
        BiometricKind.touchId => 'Touch ID',
        BiometricKind.faceId => 'Face ID',
        BiometricKind.fingerprint => l.biometricFingerprint,
      };

  /// The same at the start of a sentence ("Fingerprint for every approval").
  String labelStart(AppLocalizations l) => this == BiometricKind.fingerprint
      ? l.biometricFingerprintStart
      : label(l);

  AppGlyph get glyph =>
      this == BiometricKind.faceId ? AppGlyph.faceid : AppGlyph.touchid;
}

/// Decides the wording from what the device enrolls: the iPhone Duo (a
/// hinge) is Touch ID only; a face sensor means Face ID; anything else on
/// iOS is Touch ID; Android says fingerprint.
BiometricKind biometricKindFor({
  required TargetPlatform platform,
  required bool hasHinge,
  required List<BiometricType> available,
}) {
  if (platform == TargetPlatform.iOS) {
    if (hasHinge) return BiometricKind.touchId;
    if (available.contains(BiometricType.face)) return BiometricKind.faceId;
    return BiometricKind.touchId;
  }
  return BiometricKind.fingerprint;
}

final _availableBiometricsProvider = FutureProvider<List<BiometricType>>(
  (ref) async {
    try {
      return await ref.watch(biometricServiceProvider).getAvailableBiometrics();
    } catch (_) {
      return const [];
    }
  },
);

/// The phone's biometric kind (Face ID until the platform answers on an
/// iPhone without a hinge).
final biometricKindProvider = Provider<BiometricKind>((ref) {
  final duo = ref.watch(duoGeometryServiceProvider);
  final hinge = duo.state.value?.hasHinge ?? false;
  final available = ref.watch(_availableBiometricsProvider).valueOrNull;
  final platform = defaultTargetPlatform;
  if (platform == TargetPlatform.iOS && available == null && !hinge) {
    return BiometricKind.faceId;
  }
  return biometricKindFor(
      platform: platform, hasHinge: hinge, available: available ?? const []);
});

/// "Chrome · macOS", "Chrome extension", "iPhone · Bitwarden app", "Desktop
/// app · Windows" — client first, then OS when known. No brand colours.
String deviceTitle(AppLocalizations l, String type, [int? typeValue]) {
  final d = describeDevice(type, typeValue);
  String? brand() => switch (d.brand) {
        BrowserBrand.chrome => 'Chrome',
        BrowserBrand.edge => 'Edge',
        BrowserBrand.safari => 'Safari',
        BrowserBrand.firefox => 'Firefox',
        BrowserBrand.opera => 'Opera',
        BrowserBrand.brave => 'Brave',
        BrowserBrand.vivaldi => 'Vivaldi',
        BrowserBrand.internetExplorer => 'Internet Explorer',
        BrowserBrand.duckDuckGo => 'DuckDuckGo',
        null => null,
      };
  String? os() => switch (d.os) {
        DesktopOs.windows => 'Windows',
        DesktopOs.macos => 'macOS',
        DesktopOs.linux => 'Linux',
        null => _osFromName(type),
      };
  String join(String a, String? b) => b == null ? a : '$a · $b';
  return switch (d.kind) {
    DeviceKind.browser => join(brand() ?? l.devBrowser, os()),
    DeviceKind.extension => join(l.devExtension(brand() ?? l.devBrowser), os()),
    DeviceKind.desktop => join(l.devDesktop, os()),
    DeviceKind.cli => join(l.devCli, os()),
    DeviceKind.ios => join(
        type.toLowerCase().contains('ipad') ? 'iPad' : 'iPhone', l.devBitwardenApp),
    DeviceKind.android => join('Android', l.devBitwardenApp),
    DeviceKind.server => l.devServer,
    DeviceKind.unknown => type.trim().isEmpty || type == 'Unknown'
        ? l.devUnknown
        : type.trim(),
  };
}

String? _osFromName(String name) {
  final s = name.toLowerCase();
  if (s.contains('windows')) return 'Windows';
  if (s.contains('macos') || s.contains('mac os')) return 'macOS';
  if (s.contains('linux')) return 'Linux';
  return null;
}

/// The device glyph (always monochrome label2, §3.2).
AppGlyph deviceGlyph(String type, [int? typeValue]) {
  final d = describeDevice(type, typeValue);
  return switch (d.kind) {
    DeviceKind.ios || DeviceKind.android => AppGlyph.iphone,
    DeviceKind.desktop => AppGlyph.desktopcomputer,
    _ => AppGlyph.laptopcomputer,
  };
}

/// The signal tile kind of a level.
SignalKind tileFor(RiskLevel level) => switch (level) {
      RiskLevel.seenBefore => SignalKind.neutral,
      RiskLevel.newIp || RiskLevel.unknownIp => SignalKind.caution,
      RiskLevel.deniedBefore => SignalKind.danger,
    };

/// The band level of a live request.
BandLevel bandFor(RiskLevel level) => switch (level) {
      RiskLevel.seenBefore => BandLevel.seenBefore,
      RiskLevel.newIp || RiskLevel.unknownIp => BandLevel.newIp,
      RiskLevel.deniedBefore => BandLevel.deniedBefore,
    };

/// Level word and reason of the band (§5.1 copy).
({String word, String reason}) bandCopy(
    AppLocalizations l, RequestSignal s, DateTime now, Locale locale) {
  switch (s.level) {
    case RiskLevel.seenBefore:
      return (word: l.bandSeenBefore, reason: l.bandSeenReason(s.trust.approvals));
    case RiskLevel.newIp:
      return (word: l.bandNewIp, reason: l.bandNewReason);
    case RiskLevel.unknownIp:
      return (
        word: l.bandUnknownIp,
        reason: s.gap == IpGap.internal ? l.bandInternalReason : l.bandMissingReason,
      );
    case RiskLevel.deniedBefore:
      final at = s.trust.lastDenied;
      if (at == null) return (word: l.bandDeniedBefore, reason: '');
      final local = at.toLocal();
      final sameDay = local.year == now.year &&
          local.month == now.month &&
          local.day == now.day;
      final tag = locale.toLanguageTag();
      return (
        word: l.bandDeniedBefore,
        reason: sameDay
            ? l.bandDeniedToday(DateFormat.Hm(tag).format(local))
            : l.bandDeniedOn(DateFormat.MMMd(tag).format(local)),
      );
  }
}

/// The row chip of a level (§5.12).
({ChipKind kind, String text}) chipFor(AppLocalizations l, RiskLevel level) =>
    switch (level) {
      RiskLevel.seenBefore => (kind: ChipKind.seenBefore, text: l.chipSeenBefore),
      RiskLevel.newIp => (kind: ChipKind.newIp, text: l.chipNewIp),
      RiskLevel.unknownIp => (kind: ChipKind.newIp, text: l.chipUnknownIp),
      RiskLevel.deniedBefore => (kind: ChipKind.deniedBefore, text: l.chipDeniedBefore),
    };

/// VoiceOver text of the band, read first.
String bandA11y(AppLocalizations l, RequestSignal s, String word, String reason,
    Duration? left) {
  final prefix = switch (s.level) {
    RiskLevel.newIp || RiskLevel.unknownIp => '${l.bandA11yCaution}. ',
    RiskLevel.deniedBefore => '${l.bandA11yWarning}. ',
    RiskLevel.seenBefore => '',
  };
  final time = left == null
      ? ''
      : ' ${l.bandTimeLeftA11y(left.inMinutes, left.inSeconds % 60)}.';
  return '$prefix$word. $reason.$time';
}

/// The phrase words of a request ("lantern-tundra-…" → five words).
List<String> phraseWords(String? fingerprint) {
  if (fingerprint == null || fingerprint.trim().isEmpty) return const [];
  return fingerprint
      .split(RegExp(r'[-\s]+'))
      .where((w) => w.isNotEmpty)
      .toList(growable: false);
}

/// Formats a request's IP for display ("—" when missing).
String ipText(AuthRequest r) =>
    r.requestIpAddress.trim().isEmpty ? '—' : r.requestIpAddress.trim();
