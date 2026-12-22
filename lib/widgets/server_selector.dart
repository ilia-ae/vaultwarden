import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/server_environment.dart';
import '../theme/ds.dart';
import '../theme/ds_setup.dart';
import '../ui/setup/setup_frame.dart';
import '../ui/setup/setup_rows.dart';

/// Localised name of a server region ("bitwarden.com", "bitwarden.eu",
/// "Self-hosted").
String serverRegionLabel(ServerRegion region, AppLocalizations l) =>
    switch (region) {
      ServerRegion.us => l.serverRegionUs,
      ServerRegion.eu => l.serverRegionEu,
      ServerRegion.selfHosted => l.serverRegionSelfHosted,
    };

/// The line under a region's name ("Bitwarden cloud · United States").
String serverRegionHint(ServerRegion region, AppLocalizations l) =>
    switch (region) {
      ServerRegion.us => l.setupUiCloudUs,
      ServerRegion.eu => l.setupUiCloudEu,
      ServerRegion.selfHosted => l.setupUiSelfHostedHint,
    };

/// The Setup server choice (F16, DESIGN.md B18): Bitwarden cloud US / EU or
/// a self-hosted server, as three 52 pt option rows in one group — the
/// name (`headline`), where it is (`footnote` `label2`) and a `tint`
/// checkmark on the chosen one. A selection haptic on change.
class ServerSelector extends StatelessWidget {
  const ServerSelector({
    super.key,
    required this.region,
    required this.onChanged,
    this.enabled = true,
  });

  final ServerRegion region;
  final ValueChanged<ServerRegion> onChanged;
  final bool enabled;

  /// Semantics identifiers (Maestro flows / tests).
  static const identifiers = {
    ServerRegion.us: 'server_us',
    ServerRegion.eu: 'server_eu',
    ServerRegion.selfHosted: 'server_self_hosted',
  };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    return Semantics(
      label: l.serverSection,
      explicitChildNodes: true,
      child: SetupGroup(children: [
        for (final r in ServerRegion.values)
          SetupRow(
            identifier: identifiers[r],
            minHeight: DsSetupSize.optionRow,
            selected: r == region,
            selectionHaptic: true,
            dimWhenInactive: false,
            onTap: enabled ? () => onChanged(r) : null,
            title: Text(serverRegionLabel(r, l),
                style: ds.text.headline.copyWith(color: c.label)),
            subtitle: Text(serverRegionHint(r, l),
                style: ds.text.footnote.copyWith(color: c.label2)),
            trailing: SetupCheck(visible: r == region),
          ),
      ]),
    );
  }
}
