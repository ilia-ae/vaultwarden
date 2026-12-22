import AppIntents

/// Siri and Spotlight: "Show sign-in requests in Vault Approver" (plan DUO-63).
/// Phrases are localised in `<lang>.lproj/AppShortcuts.strings` (the app's
/// five languages; the String Catalog form needs iOS 17). The intent only
/// opens the requests; see `OpenPendingIntent`. The symbol is the `tray` of
/// the Requests tab (DESIGN.md §3.9), as on the widgets and the control.
@available(iOS 16.0, *)
struct VaultApproverShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: OpenPendingIntent(),
      phrases: [
        "Show sign-in requests in \(.applicationName)",
        "Open sign-in requests in \(.applicationName)",
      ],
      shortTitle: "Sign-in requests",
      systemImageName: "tray")
  }
}
