// PIN 24's nickname list from a Ledger Passwords backup (DESIGN.md §5.19
// medium sheet; brief PN-2 "list sheet, replace confirm"): "From backup"
// opens it; it imports the file (only while no seed is typed or cached),
// lists the entries to choose from, forgets the list, and says why an
// import failed — never with anything read from the file.
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/ds.dart';
import '../../ui/kit/controls.dart';
import '../../ui/kit/surface.dart';
import '../../ui/pin/pin_kit.dart';
import 'nickname_backup.dart';
import 'pin_session.dart';
import 'pin_widgets.dart' show PinNotice, PinNoticeKind, ltrIsolate;

/// The height of the nickname list in the sheet: half the window, but at
/// least 240 pt (three rows stay visible on a short window: the iPhone
/// Duo's outer display in landscape, 678 × 466) and at most 480 (iPad).
/// Every iPhone in portrait gets exactly half its height, as before.
double pin24ChooserMaxHeight(Size window) =>
    (window.height * 0.5).clamp(240.0, 480.0);

/// What the sheet shows, read again on every change of PIN 24's state.
@immutable
class Pin24ImportState {
  const Pin24ImportState({
    required this.backup,
    required this.canImport,
    required this.importing,
    required this.error,
  });

  final NicknameBackup? backup;

  /// No seed typed or cached: the file picker may send the app away.
  final bool canImport;
  final bool importing;
  final NicknameBackupError? error;
}

/// Opens the sheet; completes with the entry the user chose (null when it
/// was dismissed, or closed by a wipe). [changes] fires whenever [state]
/// may say something new (an import finished, the list was forgotten).
Future<NicknameBackupEntry?> showPin24ImportSheet({
  required BuildContext context,
  required PinSession session,
  required Listenable changes,
  required Pin24ImportState Function() state,
  required VoidCallback onImport,
  required VoidCallback onForget,
  required String Function(int mask) charsetsOf,
}) =>
    showPinSheet<NicknameBackupEntry>(
      context: context,
      session: session,
      builder: (context) => PinSurface(
        onPage: true,
        child: ListenableBuilder(
          listenable: changes,
          builder: (context, _) => _ImportSheet(
            state: state(),
            onImport: onImport,
            onForget: onForget,
            charsetsOf: charsetsOf,
          ),
        ),
      ),
    );

class _ImportSheet extends StatelessWidget {
  const _ImportSheet({
    required this.state,
    required this.onImport,
    required this.onForget,
    required this.charsetsOf,
  });

  final Pin24ImportState state;
  final VoidCallback onImport;
  final VoidCallback onForget;
  final String Function(int mask) charsetsOf;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final backup = state.backup;
    final error = state.error;
    return Semantics(
      identifier: 'pin24_import_sheet',
      container: true,
      explicitChildNodes: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            namesRoute: true,
            child: Text(l.pin24ImportSheetTitle, style: ds.text.title3),
          ),
          const SizedBox(height: DsSize.s8),
          Text(l.pin24ImportHelpShort,
              style: ds.text.subhead.copyWith(color: c.label2)),
          const SizedBox(height: DsSize.s16),
          if (backup == null) ...[
            if (!state.canImport) ...[
              Semantics(
                identifier: 'pin24_import_blocked',
                container: true,
                child: PinNotice(l.pin24ImportBlocked),
              ),
              const SizedBox(height: DsSize.s12),
            ],
            DsButton.neutral(
              label: l.pin24ImportFile,
              busy: state.importing,
              maxWidth: DsButton.primaryMaxWidth,
              semanticsIdentifier: 'pin24_import_file',
              onPressed:
                  state.canImport && !state.importing ? onImport : null,
            ),
          ] else ...[
            Semantics(
              identifier: 'pin24_import_loaded',
              container: true,
              child: PinNotice(l.pin24ImportLoaded(backup.entries.length),
                  kind: PinNoticeKind.ok),
            ),
            if (backup.skipped > 0)
              Semantics(
                identifier: 'pin24_import_skipped',
                container: true,
                child: PinNotice(l.pin24ImportSkipped(backup.skipped),
                    kind: PinNoticeKind.warning),
              ),
            const SizedBox(height: DsSize.s8),
            const Hairline(),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: pin24ChooserMaxHeight(MediaQuery.sizeOf(context)),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: backup.entries.length,
                separatorBuilder: (_, __) => const Hairline(),
                itemBuilder: (context, i) => _EntryRow(
                  entry: backup.entries[i],
                  index: i,
                  charsets: charsetsOf(backup.entries[i].mask),
                ),
              ),
            ),
            const Hairline(),
            const SizedBox(height: DsSize.s8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: DsButton.text(
                label: l.pin24ImportForget,
                destructive: true,
                semanticsIdentifier: 'pin24_import_forget',
                onPressed: onForget,
              ),
            ),
          ],
          if (error != null) ...[
            const SizedBox(height: DsSize.s12),
            Semantics(
              identifier: 'pin24_import_error',
              container: true,
              liveRegion: true,
              child: PinNotice(
                switch (error) {
                  NicknameBackupError.tooLarge => l.pin24ImportErrorTooLarge,
                  NicknameBackupError.unreadable => l.pin24ImportErrorRead,
                  NicknameBackupError.empty => l.pin24ImportErrorEmpty,
                },
                kind: PinNoticeKind.error,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One entry: nickname (`body`) over its charsets (`footnote` `label2`,
/// an LTR isolate); a tap chooses it. Ruled, on the sheet's page.
class _EntryRow extends StatelessWidget {
  const _EntryRow({
    required this.entry,
    required this.index,
    required this.charsets,
  });

  final NicknameBackupEntry entry;
  final int index;
  final String charsets;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final shownCharsets = ltrIsolate(charsets);
    return Semantics(
      identifier: 'pin24_import_entry_$index',
      container: true,
      child: Pressable(
        onTap: () => Navigator.of(context).pop(entry),
        color: Colors.transparent,
        pressedColor: c.controlPressed,
        semanticLabel: '${entry.nickname}, $shownCharsets',
        excludeChildSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DsSize.rowSettings + 8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: DsSize.s8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entry.nickname,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ds.text.body.copyWith(color: c.label)),
                Text(shownCharsets,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ds.text.footnote.copyWith(color: c.label2)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
