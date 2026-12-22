// The sheets around a decision (DESIGN.md §8.3, §9 B07, B10, B24, B39, B48):
// the Deny follow-up, "Secure your account" and the Deny all action sheet.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/app_localizations.dart';
import '../../models/server_environment.dart';
import '../../providers/session_provider.dart';
import '../../theme/ds.dart';
import '../kit/controls.dart';
import '../kit/overlays.dart';
import '../kit/signal.dart';
import '../kit/surface.dart';
import 'request_view.dart';

/// Web vault pages for "Secure your account" — built only from the
/// session's own server URL, never from request data.
enum SecureLink { changePassword, devices, deauthorize }

Uri secureLinkUri(String serverUrl, SecureLink link) {
  final base = ServerEnvironment.fromUrl(serverUrl)
      .baseUrl
      .replaceAll(RegExp(r'/+$'), '');
  final fragment = switch (link) {
    SecureLink.changePassword => '/settings/security/change-password',
    SecureLink.devices => '/settings/security/device-management',
    SecureLink.deauthorize => '/settings/account',
  };
  return Uri.parse('$base/#$fragment');
}

/// "Did someone else try to sign in?" — true when the user says it wasn't
/// them; swipe-down / "No, it was me" = false (the safe choice).
Future<bool> showDenyFollowUp(
  BuildContext context, {
  required String body,
  Offset? anchorPoint,
}) async {
  final l = AppLocalizations.of(context)!;
  final r = await showDsSheet<bool>(
    context,
    anchorPoint: anchorPoint,
    dismissLabel: l.denyFollowNo,
    builder: (context) => DsSheetBody(
      title: l.denyFollowTitle,
      message: body,
      buttons: [
        DsButton.neutral(
          label: l.denyFollowYes,
          glyph: AppGlyph.shieldCheck,
          expand: true,
          semanticsIdentifier: 'btn_deny_follow_yes',
          onPressed: () => Navigator.of(context).pop(true),
        ),
        DsButton.neutral(
          label: l.denyFollowNo,
          expand: true,
          semanticsIdentifier: 'btn_deny_follow_no',
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ],
      footer: l.denyFollowSwipe,
    ),
  );
  return r ?? false;
}

/// The large "Secure your account" sheet (B10): a header row with the Close
/// glass circle, the danger tile 48, title, body, three links to the web
/// vault, the footer, and Done 8 above the safe area. The content scrolls
/// when its half is short (Stand / Desk: one half of the inner display,
/// R8); Done stays at the bottom.
Future<void> showSecureAccount(BuildContext context, WidgetRef ref,
    {Offset? anchorPoint}) {
  final l = AppLocalizations.of(context)!;
  final session = ref.read(sessionProvider).valueOrNull;
  final server = session?.serverUrl ?? '';
  final host = Uri.tryParse(server)?.host ?? '';
  // Header: the Close circle at x 16 (B10); the rest of the content at 20.
  const edge = DsSize.s16;
  const inner = DsSize.s20 - edge;
  return showDsSheet<void>(
    context,
    large: true,
    anchorPoint: anchorPoint,
    dismissLabel: l.stripClose,
    padding: const EdgeInsetsDirectional.fromSTEB(edge, 7, edge, DsSize.s8),
    builder: (context) {
      final ds = Ds.of(context);
      final c = ds.colors;
      Widget link(AppGlyph g, String label, SecureLink which) => Pressable(
            onTap: server.isEmpty
                ? null
                : () => launchUrl(secureLinkUri(server, which),
                    mode: LaunchMode.externalApplication),
            semanticLabel: label,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Glyph(g, size: 20, color: c.label),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: ds.text.headline),
                        Text(ltr(host),
                            style: ds.text.footnote.copyWith(color: c.label2)),
                      ],
                    ),
                  ),
                  Glyph(AppGlyph.arrowUpRight, size: 17, color: c.label2),
                ]),
              ),
            ),
          );
      final ios = Theme.of(context).platform == TargetPlatform.iOS;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: GlassCircle(
            glyph: AppGlyph.xmark,
            semanticLabel: l.stripClose,
            semanticsIdentifier: 'btn_secure_close',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: inner),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 16),
                const Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: SignalTile(SignalKind.danger, size: 48),
                ),
                const SizedBox(height: 12),
                Text(l.secureTitle, style: ds.text.title2),
                const SizedBox(height: 4),
                Text(l.secureBody,
                    style: ds.text.subhead.copyWith(color: c.label2)),
                const SizedBox(height: 16),
                // B11: ruled above the first row and under the last.
                const Hairline(),
                RuledRows(children: [
                  link(AppGlyph.lock, l.secureChangePassword,
                      SecureLink.changePassword),
                  link(AppGlyph.laptopcomputer, l.secureReviewDevices,
                      SecureLink.devices),
                  link(AppGlyph.circleX, l.secureDeauthorize,
                      SecureLink.deauthorize),
                ]),
                const Hairline(),
                const SizedBox(height: 8),
                Text(ios ? l.secureFooterSafari : l.secureFooter,
                    style: ds.text.footnote.copyWith(color: c.label2)),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: inner),
          child: DsButton.neutral(
            label: l.done,
            expand: true,
            semanticsIdentifier: 'btn_secure_done',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
      ]);
    },
  );
}

/// "Deny all N requests?" — true when confirmed.
Future<bool> showDenyAllSheet(BuildContext context, int count,
    {Offset? anchorPoint}) async {
  final l = AppLocalizations.of(context)!;
  final r = await showDsActionSheet<bool>(
    context,
    title: l.denyAllTitleN(count),
    message: l.denyAllBody,
    actions: [
      DsSheetAction(l.denyAllActionN(count), true,
          destructive: true, semanticsIdentifier: 'btn_deny_all_confirm'),
    ],
    cancelLabel: l.cancel,
    anchorPoint: anchorPoint,
  );
  return r ?? false;
}
