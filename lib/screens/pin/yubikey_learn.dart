// The Learn pages of the YubiKey tool (DESIGN.md §6: help on the page is
// at most two lines; the long texts live here): "Notes & limits" (the card
// limits table, YubiKey Bio, which rules the values follow, master-key
// derivation, OTP access codes, the master key, desktop only), "What this
// tool does" (the three sources, the applets, hidden values, the CSV) and
// "How Ledger values are made".
import 'package:flutter/widgets.dart';

import '../../l10n/app_localizations.dart';
import '../../pin_tools/yubikey_secrets.dart';
import '../../theme/ds.dart';
import '../../ui/pin/pin_kit.dart';
import 'pin_session.dart';

/// "Notes & limits".
Future<void> showYkNotes(BuildContext context, PinSession session) {
  final l = AppLocalizations.of(context)!;
  return showPinLearn(
    context: context,
    session: session,
    title: l.pinYkNotesTitle,
    identifier: 'yk_notes_page',
    children: (context) => [
      PinLearnText(l.pinYkHwTitle, heading: true),
      const YkHardwareTable(),
      PinLearnText(l.pinYkHwFidoNote, muted: true),
      PinLearnText(l.pinYkBioTitle, heading: true),
      Semantics(
        identifier: 'yk_bio_note',
        container: true,
        child: PinLearnText(l.pinYkBioNote),
      ),
      PinLearnText(l.pinYkPolicyTitle, heading: true),
      Semantics(
        identifier: 'yk_policy_note',
        container: true,
        child: PinLearnText(l.pinYkPolicyNote),
      ),
      PinLearnText(l.pinYkDerivedTitle, heading: true),
      PinLearnText(l.pinYkDerivedNote),
      PinLearnText(l.pinYkOtpTitle, heading: true),
      PinLearnText(l.pinYkOtpNote),
      PinLearnText(l.pinYkOtpFromSerialHelp),
      PinLearnText(l.pinYkMasterTitle, heading: true),
      PinLearnText(l.pinYkMasterHint),
      PinLearnText(l.pinYkMasterNeverStored),
      PinLearnText(l.pinHiddenLastCharNote, muted: true),
      PinLearnText(l.pinYkDesktopTitle, heading: true),
      Semantics(
        identifier: 'yk_desktop_note',
        container: true,
        child: PinLearnText(l.pinYkDesktopOnlyNote),
      ),
    ],
  );
}

/// "What this tool does".
Future<void> showYkAbout(BuildContext context, PinSession session) {
  final l = AppLocalizations.of(context)!;
  return showPinLearn(
    context: context,
    session: session,
    title: l.pinYkAboutTitle,
    identifier: 'yk_about_page',
    children: (context) => [
      PinLearnText(l.pinYkSummary),
      PinLearnText(l.pinYkSourceLedger, heading: true),
      PinLearnText(l.pinYkSourceLedgerHelp),
      PinLearnText(l.pinYkSourceMaster, heading: true),
      PinLearnText(l.pinYkSourceMasterHelp),
      PinLearnText(l.pinYkSourceRandom, heading: true),
      PinLearnText(l.pinYkSourceRandomHelp),
      PinLearnText(l.pinYkRandomWarning),
      PinLearnText(l.pinYkPhasesHelp),
      PinLearnText(l.pinYkValuesHiddenNote),
      PinLearnText(l.pinYkCopyCsvCaption),
    ],
  );
}

/// "How Ledger values are made".
Future<void> showYkLedgerLearn(BuildContext context, PinSession session) {
  final l = AppLocalizations.of(context)!;
  return showPinLearn(
    context: context,
    session: session,
    title: l.pinYkLedgerLearnTitle,
    identifier: 'yk_ledger_page',
    children: (context) => [
      PinLearnText(l.pinYkLedgerRule),
      PinLearnText(l.pinYkNeedSeed),
      PinLearnText(l.pinYkLedgerMask, heading: true),
      PinLearnText(l.pinYkLedgerMaskNonDefault),
      PinLearnText(l.pinYkSeparateAdmin, heading: true),
      PinLearnText(l.pinYkSeparateAdminHelp),
      PinLearnText(l.pinYkLedgerRest, heading: true),
      PinLearnText(l.pinYkLedgerRestHelp),
      PinLearnText(l.pinYkHandSetTitle, heading: true),
      PinLearnText(l.pinYkHandSetHelp),
      PinLearnText(l.pinYkOtpTitle, heading: true),
      PinLearnText(l.pinYkOtpFromSerialLedger),
    ],
  );
}

/// What each card accepts and what this tool generates for it, one row per
/// field (yubikey-fleet docs/BITWARDEN.md "Границы (факт)", ykman 5.9.0).
/// Wider than a phone at large text: it scrolls sideways.
class YkHardwareTable extends StatelessWidget {
  const YkHardwareTable({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    String alphabet(YkField f) => switch (f.alphabet.length) {
          10 => l.pinYkAlphaDigits,
          16 => l.pinYkAlphaHex,
          _ => l.pinYkAlphaAlnum,
        };
    String card(String f) => switch (f) {
          '00' || '14' => l.pinYkHwBytes(6, 8),
          '25' => l.pinYkHwChars(8, 127),
          '41' => l.pinYkHwChars(6, 128),
          '45' || '46' => l.pinYkHwExactHex(12),
          _ =>
            l.pinYkHwChars(ykHardwareLimits[f]!.min, ykHardwareLimits[f]!.max),
        };
    String generated(String f) {
      final spec = ykFields[f]!;
      final derived = ykDefaultLength(f, YkMode.derived);
      final random = ykDefaultLength(f, YkMode.random);
      return derived == random
          ? l.pinYkGenSame(derived, alphabet(spec))
          : l.pinYkGenModes(derived, random, alphabet(spec));
    }

    Widget cell(String text, {bool header = false, bool mono = false}) =>
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(0, 8, 16, 8),
          child: Text(
            text,
            style: header
                ? ds.text.footnoteStrong.copyWith(color: c.label2)
                : (mono
                    ? ds.text.monoDataRow.copyWith(color: c.label)
                    : ds.text.footnote.copyWith(color: c.label)),
          ),
        );
    return Semantics(
      identifier: 'yk_hw_limits',
      container: true,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          border: TableBorder(
              horizontalInside: BorderSide(color: c.separator, width: 0)),
          children: [
            TableRow(children: [
              cell(l.pinYkHwField, header: true),
              cell(l.pinYkHwCard, header: true),
              cell(l.pinYkHwApp, header: true),
            ]),
            for (final f in ykFields.keys)
              TableRow(children: [
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: cell('$f ${ykFields[f]!.name}', mono: true),
                ),
                cell(card(f)),
                cell(generated(f)),
              ]),
          ],
        ),
      ),
    );
  }
}
