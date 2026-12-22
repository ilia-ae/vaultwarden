// Settings → PIN tools (DESIGN.md §8.3 "Settings sub-pages", plan RD-62,
// RD-77): the PIN preferences that are not part of a tool page. Stored on
// this device only ([PinPrefs]: never synced, never a secret).
//
//   SwitchRow "Show legacy tools"   — adds Legacy mask to the tool list
//   SwitchRow "Vectors from the Bitwarden vault (experimental)"
//                                   — only where the app wires a vault
//                                     source and the saved-vector store
//
// "Wipe PIN tools when closed" belongs to Settings → Security (the shell
// passes it to the PIN area as `wipeOnFold`).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../screens/pin/pin_prefs.dart';
import '../../screens/pin/pin_session.dart';
import '../../services/shift_vectors.dart';
import '../../theme/ds.dart';
import '../kit/rows.dart';
import '../kit/surface.dart';

/// The rows of the Settings → "PIN tools" page.
class PinToolsSettings extends ConsumerStatefulWidget {
  const PinToolsSettings({super.key, this.onPage = false});

  /// On `page` (the spread's right page): ruled rows; on ground: boxes.
  final bool onPage;

  @override
  ConsumerState<PinToolsSettings> createState() => _PinToolsSettingsState();
}

class _PinToolsSettingsState extends ConsumerState<PinToolsSettings> {
  bool? _vaultRead;

  Widget _group(List<Widget> rows) {
    if (!widget.onPage) return InsetBox(children: rows);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [const Hairline(), RuledRows(children: rows), const Hairline()],
    );
  }

  EdgeInsetsDirectional get _rowPad => widget.onPage
      ? EdgeInsetsDirectional.zero
      : const EdgeInsetsDirectional.symmetric(horizontal: DsSize.s16);

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final prefs = ref.watch(pinPrefsProvider).valueOrNull;
    if (prefs == null) return const SizedBox.shrink();
    final showLegacy =
        ref.watch(pinShowLegacyProvider) ?? prefs.showLegacyTools;
    final vaultOffered = ref.watch(shiftVectorSourceProvider) != null &&
        ref.watch(shiftVectorStoreProvider) != null;
    final vaultRead = _vaultRead ?? prefs.pinShiftVaultRead;
    final footerInset = widget.onPage ? 0.0 : DsSize.s16;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _group([
          SwitchRow(
            label: l.pinShowLegacy,
            value: showLegacy,
            identifier: 'pin_show_legacy',
            padding: _rowPad,
            onChanged: (v) {
              unawaited(prefs.setShowLegacyTools(v));
              ref.read(pinShowLegacyProvider.notifier).state = v;
            },
          ),
        ]),
        SectionFooter(l.pinSettingsLegacyFooter, inset: footerInset),
        if (vaultOffered) ...[
          const SizedBox(height: DsSize.s24),
          _group([
            SwitchRow(
              label: l.pinShiftVaultReadLabel,
              value: vaultRead,
              identifier: 'pin_shift_vault_read',
              padding: _rowPad,
              onChanged: (v) {
                unawaited(prefs.setPinShiftVaultRead(v));
                setState(() => _vaultRead = v);
              },
            ),
          ]),
          SectionFooter(l.pinSettingsVaultFooter, inset: footerInset),
        ],
      ],
    );
  }
}
