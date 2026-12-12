import SwiftUI
import WidgetKit

/// Static launcher widgets (plan DUO-64): `accessoryCircular` for the Lock
/// Screen and `systemSmall` for the Home Screen and Today View. They hold no
/// data at all (the app never hands vault data or tokens to the extension),
/// never refresh, and a tap opens `PendingLink.url`.
struct LauncherWidget: Widget {
  static let kind = "com.vaultapprover.app.widgets.launcher"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: Self.kind, provider: LauncherProvider()) { _ in
      LauncherWidgetView()
    }
    .configurationDisplayName(Text("Login requests"))
    .description(Text("Opens the pending login requests in Vault Approver."))
    .supportedFamilies([.accessoryCircular, .systemSmall])
  }
}

/// One entry, forever: there is nothing to update.
struct LauncherProvider: TimelineProvider {
  struct Entry: TimelineEntry {
    let date: Date
  }

  func placeholder(in context: Context) -> Entry { Entry(date: Date()) }

  func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
    completion(Entry(date: Date()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
    completion(Timeline(entries: [Entry(date: Date())], policy: .never))
  }
}

struct LauncherWidgetView: View {
  @Environment(\.widgetFamily) private var family

  var body: some View {
    content
      .widgetURL(PendingLink.url)
  }

  @ViewBuilder
  private var content: some View {
    switch family {
    case .accessoryCircular:
      AccessoryLauncher()
    default:
      SmallLauncher()
    }
  }
}

/// Lock Screen: the glyph on the system's accessory backdrop. Monochrome by
/// nature, so Always-On dims it without artefacts.
private struct AccessoryLauncher: View {
  var body: some View {
    ZStack {
      AccessoryWidgetBackground()
        .accessibilityHidden(true)
      AppGlyph()
        .font(.title2)
        .widgetAccentable()
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text("Login requests"))
    .accessoryWidgetContainerBackground()
  }
}

/// Home Screen / Today View: glyph and "Login requests" on the opaque card.
private struct SmallLauncher: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      AppGlyph()
        .font(.largeTitle)
        .foregroundStyle(.primary)
      Spacer(minLength: 0)
      Text("Login requests")
        .font(.headline)
        .foregroundStyle(.primary)
        .lineLimit(2)
        .minimumScaleFactor(0.8)
      Text("Vault Approver")
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .padding(4)
    .accessibilityElement(children: .combine)
    .widgetCardBackground()
  }
}

extension View {
  /// Accessory widgets need a container background on iOS 17+ too; the
  /// system removes it on the Lock Screen.
  @ViewBuilder
  fileprivate func accessoryWidgetContainerBackground() -> some View {
    if #available(iOS 17.0, *) {
      containerBackground(for: .widget) { Color.clear }
    } else {
      self
    }
  }
}

#if DEBUG
  struct LauncherWidget_Previews: PreviewProvider {
    static var previews: some View {
      Group {
        LauncherWidgetView()
          .previewContext(WidgetPreviewContext(family: .systemSmall))
          .previewDisplayName("Small")
        LauncherWidgetView()
          .environment(\.locale, Locale(identifier: "ar"))
          .environment(\.layoutDirection, .rightToLeft)
          .previewContext(WidgetPreviewContext(family: .systemSmall))
          .previewDisplayName("Small, ar (RTL)")
        LauncherWidgetView()
          .previewContext(WidgetPreviewContext(family: .accessoryCircular))
          .previewDisplayName("Lock Screen circular")
      }
    }
  }
#endif
