import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../services/settings_sync.dart';
import '../ui/kit/overlays.dart';
import '../ui/kit/rows.dart';
import '../ui/kit/surface.dart';
import '../utils/error_formatter.dart';
import '../utils/external_picker.dart';

/// "Delete account" for the cloud-sync account (App Store guideline
/// 5.1.1(v)). After the app's alert — no default, the action named (§5.19)
/// — [SettingsSyncCoordinator.deleteAccount] confirms the identity again
/// with Apple or Google and deletes the account and its settings document.
/// The vault account and on-device data are not touched.
///
/// The outcome is said in place, never in a dialog waiting for "OK"
/// (RD-17): [onResult] gets the line to show; the Settings sync page keeps
/// it when this row leaves the tree (signed out).
class CloudAccountDeleteButton extends ConsumerStatefulWidget {
  const CloudAccountDeleteButton({super.key, this.onResult});

  /// "Account deleted. …" / "Account not deleted. …".
  final ValueChanged<String>? onResult;

  @override
  ConsumerState<CloudAccountDeleteButton> createState() =>
      _CloudAccountDeleteButtonState();
}

class _CloudAccountDeleteButtonState
    extends ConsumerState<CloudAccountDeleteButton> {
  bool _busy = false;

  Future<void> _delete() async {
    if (_busy) return;
    final l = AppLocalizations.of(context)!;
    final onResult = widget.onResult;
    final confirmed = await showDsAlert(context,
        title: l.cloudSyncDeleteTitle,
        message: l.cloudSyncDeleteBody,
        cancelLabel: l.cancel,
        actionLabel: l.cloudSyncDeleteAccount,
        destructive: true,
        actionIdentifier: 'btn_confirm_delete_account',
        // R8: on the spread, the page of this button.
        anchorPoint: dsTriggerAnchor(context));
    if (!confirmed || !mounted) return;

    setState(() => _busy = true);
    Object? error;
    try {
      // On Android the Google sheet can send the app to the background: keep
      // the auto-lock from closing this page while it is up.
      await runExternalPicker(
          () => ref.read(settingsSyncCoordinatorProvider).deleteAccount());
    } catch (e) {
      error = e;
    }
    if (mounted) setState(() => _busy = false);

    final String title;
    final String? body;
    if (error == null) {
      title = l.cloudSyncDeleteDoneTitle;
      body = l.cloudSyncDeleteDoneBody;
    } else {
      title = l.cloudSyncDeleteFailedTitle;
      body = describeCloudDeleteError(error, l);
    }
    if (body == null) return; // the confirming sign-in was cancelled
    onResult?.call('$title. $body');
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    // §5.16: a destructive row in its own box.
    return InsetBox(children: [
      DestructiveRow(
        label: _busy ? l.cloudSyncDeleting : l.cloudSyncDeleteAccount,
        identifier: 'btn_delete_cloud_account',
        onTap: _busy ? null : _delete,
      ),
    ]);
  }
}
