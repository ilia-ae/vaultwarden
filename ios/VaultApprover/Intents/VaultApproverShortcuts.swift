import AppIntents

/// Siri and Spotlight: "Show login requests in Vault Approver" (plan DUO-63).
/// Phrases are localised in `<lang>.lproj/AppShortcuts.strings` (the app's
/// five languages; the String Catalog form needs iOS 17). The intent only
/// opens the pending list; see `OpenPendingIntent`.
@available(iOS 16.0, *)
struct VaultApproverShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: OpenPendingIntent(),
      phrases: [
        "Show login requests in \(.applicationName)",
        "Open login requests in \(.applicationName)",
      ],
      shortTitle: "Login requests",
      systemImageName: "lock.shield")
  }
}
