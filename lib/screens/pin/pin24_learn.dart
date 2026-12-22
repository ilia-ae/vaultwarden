// PIN 24's Learn pages (DESIGN.md §6: help ≤ 2 lines on the page, anything
// longer here): why the tool is recovery only, the threat model and
// recovery checklist, how it works, and the special-characters sets.
import 'package:flutter/widgets.dart';

import '../../l10n/app_localizations.dart';
import '../../pin_tools/ledger_pin24.dart' show kCharsets;
import '../../ui/pin/pin_kit.dart';
import 'pin_session.dart';
import 'pin_widgets.dart' show pinClipboardPrivacyNote;

/// "Why" on the banner: the full recovery-only warning, when to use the
/// tool and when not to.
Future<void> showPin24Why(BuildContext context, PinSession session) {
  final l = AppLocalizations.of(context)!;
  return showPinLearn(
    context: context,
    session: session,
    title: l.pin24WhyTitle,
    identifier: 'pin24_why_page',
    children: (context) => [
      PinLearnText(l.pin24Banner),
      PinLearnText(l.pin24ThreatUseTitle, heading: true),
      PinLearnText(l.pin24ThreatUseBody),
      PinLearnText(l.pin24ThreatDontTitle, heading: true),
      PinLearnText(l.pin24ThreatDontBody),
    ],
  );
}

/// Threat model and recovery checklist (what the screen protects, what it
/// cannot, the steps of a real recovery and the cleanup after it).
Future<void> showPin24ThreatModel(BuildContext context, PinSession session) {
  final l = AppLocalizations.of(context)!;
  return showPinLearn(
    context: context,
    session: session,
    title: l.pin24ThreatTitle,
    identifier: 'pin24_threat_page',
    children: (context) => [
      PinLearnText(l.pin24ThreatProtectsTitle, heading: true),
      PinLearnText(
          '${l.pin24ThreatProtectsBody}\n• ${pinClipboardPrivacyNote(l)}'),
      PinLearnText(l.pin24ThreatCannotTitle, heading: true),
      PinLearnText('${l.pin24ThreatCannotBody}\n• ${l.pinHiddenLastCharNote}'),
      PinLearnText(l.pin24ThreatStepsTitle, heading: true),
      PinLearnText(l.pin24ThreatStepsBody),
      PinLearnText(l.pin24CleanupTitle, heading: true),
      PinLearnText(l.pin24CleanupCaption),
    ],
  );
}

/// About PIN 24: what it reproduces, and the longer notes of its fields
/// (nickname, passphrase, full password, engine check).
Future<void> showPin24About(BuildContext context, PinSession session) {
  final l = AppLocalizations.of(context)!;
  return showPinLearn(
    context: context,
    session: session,
    title: l.pin24AboutTitle,
    identifier: 'pin24_about_page',
    children: (context) => [
      PinLearnText(l.pin24Summary),
      PinLearnText(l.pin24Bullets, muted: true),
      PinLearnText(l.pin24Caption),
      PinLearnText(l.pin24NicknameLabel, heading: true),
      PinLearnText(l.pin24NicknameHelp),
      PinLearnText(l.pin24PassphraseTitle, heading: true),
      PinLearnText(l.pin24PassphraseCaption),
      PinLearnText(l.pin24ShowFullShort, heading: true),
      PinLearnText(l.pin24FullHelp),
      PinLearnText(l.pin24SelfTest, heading: true),
      PinLearnText(l.pin24SelfTestCaption),
    ],
  );
}

/// Special characters: the specials toggle draws from both sets 6 and 7.
Future<void> showPin24Specials(BuildContext context, PinSession session) {
  final l = AppLocalizations.of(context)!;
  return showPinLearn(
    context: context,
    session: session,
    title: l.pin24SpecialsTitle,
    identifier: 'pin24_specials',
    doneIdentifier: 'pin24_specials_ok',
    children: (context) => [
      PinLearnText(l.pin24SpecialsBody),
      PinCodeBlock(kCharsets[6], identifier: 'pin24_specials_set6'),
      PinCodeBlock(kCharsets[7], identifier: 'pin24_specials_set7'),
    ],
  );
}
