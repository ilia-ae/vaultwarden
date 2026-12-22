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
import '../../services/privacy_service.dart' show privacyServiceProvider;
import '../../theme/ds.dart';
import '../../utils/error_formatter.dart';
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

/// Decides the wording. On iOS the sensor the system reports ([hardware],
/// `LAContext.biometryType`: right also before anything is enrolled) wins;
/// without it, from what is enrolled: the iPhone Duo (a hinge) is Touch ID
/// only; a face means Face ID; anything else is Touch ID. Android says
/// fingerprint.
BiometricKind biometricKindFor({
  required TargetPlatform platform,
  required bool hasHinge,
  required List<BiometricType> available,
  String? hardware,
}) {
  if (platform == TargetPlatform.iOS) {
    if (hardware == 'faceID') return BiometricKind.faceId;
    if (hardware == 'touchID') return BiometricKind.touchId;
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

/// The sensor iOS reports, also before anything is enrolled (null on
/// Android and where the native side does not answer).
final _biometryHardwareProvider = FutureProvider<String?>((ref) async {
  if (defaultTargetPlatform != TargetPlatform.iOS) return null;
  return ref.watch(privacyServiceProvider).biometryType();
});

/// The phone's biometric kind (Face ID until the platform answers on an
/// iPhone without a hinge).
final biometricKindProvider = Provider<BiometricKind>((ref) {
  final duo = ref.watch(duoGeometryServiceProvider);
  final hinge = duo.state.value?.hasHinge ?? false;
  final available = ref.watch(_availableBiometricsProvider).valueOrNull;
  final hardware = ref.watch(_biometryHardwareProvider).valueOrNull;
  final platform = defaultTargetPlatform;
  if (platform == TargetPlatform.iOS &&
      hardware == null &&
      available == null &&
      !hinge) {
    return BiometricKind.faceId;
  }
  return biometricKindFor(
      platform: platform,
      hasHinge: hinge,
      available: available ?? const [],
      hardware: hardware);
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
        type.toLowerCase().contains('ipad') ? 'iPad' : 'iPhone',
        l.devBitwardenApp),
    DeviceKind.android => join('Android', l.devBitwardenApp),
    DeviceKind.server => l.devServer,
    DeviceKind.unknown =>
      type.trim().isEmpty || type == 'Unknown' ? l.devUnknown : type.trim(),
  };
}

String? _osFromName(String name) {
  final s = name.toLowerCase();
  if (s.contains('windows')) return 'Windows';
  if (s.contains('macos') || s.contains('mac os')) return 'macOS';
  if (s.contains('linux')) return 'Linux';
  return null;
}

/// The device glyph (always monochrome label2, §3.2): phones, the desktop
/// apps, and a browser or extension on Windows (§7: "Firefox · Windows" is
/// `desktopcomputer`) are what they are; everything else, a Mac browser
/// included, is a laptop.
AppGlyph deviceGlyph(String type, [int? typeValue]) {
  final d = describeDevice(type, typeValue);
  final windows = (d.os ?? _osOf(type)) == DesktopOs.windows;
  return switch (d.kind) {
    DeviceKind.ios || DeviceKind.android => AppGlyph.iphone,
    DeviceKind.desktop => AppGlyph.desktopcomputer,
    DeviceKind.browser ||
    DeviceKind.extension when windows =>
      AppGlyph.desktopcomputer,
    _ => AppGlyph.laptopcomputer,
  };
}

DesktopOs? _osOf(String name) => switch (_osFromName(name)) {
      'Windows' => DesktopOs.windows,
      'macOS' => DesktopOs.macos,
      'Linux' => DesktopOs.linux,
      _ => null,
    };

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
      return (
        word: l.bandSeenBefore,
        reason: l.bandSeenReasonN(s.trust.approvals)
      );
    case RiskLevel.newIp:
      return (word: l.bandNewIp, reason: l.bandNewReason);
    case RiskLevel.unknownIp:
      return (
        word: l.bandUnknownIp,
        reason: s.gap == IpGap.internal
            ? l.bandInternalReason
            : l.bandMissingReason,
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
      RiskLevel.seenBefore => (
          kind: ChipKind.seenBefore,
          text: l.chipSeenBefore
        ),
      RiskLevel.newIp => (kind: ChipKind.newIp, text: l.chipNewIp),
      RiskLevel.unknownIp => (kind: ChipKind.newIp, text: l.chipUnknownIp),
      RiskLevel.deniedBefore => (
          kind: ChipKind.deniedBefore,
          text: l.chipDeniedBefore
        ),
    };

/// [s] as a sentence: a full stop added unless it already ends one.
String _sentence(String s) {
  final t = s.trimRight();
  if (t.isEmpty) return t;
  const ends = ['.', '…', '?', '!', '。', '؟', '？', '！'];
  return ends.any(t.endsWith) ? t : '$t.';
}

/// "4 minutes 32 seconds left" (§5.1: spelled out for screen readers).
String timeLeftA11y(AppLocalizations l, Duration left) {
  final m = left.inMinutes;
  final s = left.inSeconds % 60;
  final time = m == 0
      ? l.a11ySeconds(s)
      : s == 0
          ? l.a11yMinutes(m)
          : '${l.a11yMinutes(m)} ${l.a11ySeconds(s)}';
  return l.a11yTimeLeft(time);
}

/// VoiceOver text of the band, read first: "Caution. New IP. First sign-in
/// from this IP. 4 minutes 32 seconds left." An outcome, vanished or
/// expired band ([outcome]) has no risk word and no time.
String bandA11y(AppLocalizations l, RequestSignal s, String word, String reason,
    Duration? left,
    {bool outcome = false}) {
  final prefix = outcome
      ? ''
      : switch (s.level) {
          RiskLevel.newIp || RiskLevel.unknownIp => '${l.bandA11yCaution}. ',
          RiskLevel.deniedBefore => '${l.bandA11yWarning}. ',
          RiskLevel.seenBefore => '',
        };
  final parts = [
    _sentence(word),
    if (reason.trim().isNotEmpty) _sentence(reason),
    if (left != null && !outcome) _sentence(timeLeftA11y(l, left)),
  ];
  return '$prefix${parts.join(' ')}';
}

/// The phrase words of a request ("lantern-tundra-…" → five words).
List<String> phraseWords(String? fingerprint) {
  if (fingerprint == null || fingerprint.trim().isEmpty) return const [];
  return fingerprint
      .split(RegExp(r'[-\s]+'))
      .where((w) => w.isNotEmpty)
      .toList(growable: false);
}

/// A deny error in words: never a raw exception (the dock's hint, the
/// Requests list after a Deny all that sent nothing).
String denyErrorText(AppLocalizations l, Object error) {
  var text = formatError(error, l);
  // What formatError cannot name stays technical: say what the user can do.
  if (RegExp(r'Exception|Error\b|^[A-Z]\w+:').hasMatch(text)) {
    text = l.errorCannotConnect;
  }
  return l.denyFailedMessage(text);
}

/// Formats a request's IP for display ("—" when missing).
String ipText(AuthRequest r) =>
    r.requestIpAddress.trim().isEmpty ? '—' : r.requestIpAddress.trim();
