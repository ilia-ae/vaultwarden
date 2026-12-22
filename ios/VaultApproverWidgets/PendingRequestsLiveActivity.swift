import ActivityKit
import SwiftUI
import WidgetKit

/// The shared "N sign-in requests" Live Activity (plan DUO-60, restyled per
/// DESIGN.md §9.7 board B55).
///
/// Shows only the number of waiting requests and a countdown to the soonest
/// expiry (§2 R10; see `AuthRequestActivityAttributes` for what is never
/// shown). Every presentation opens `PendingLink.url`; comparing the phrase
/// and deciding happen only in the app, after Touch ID or Face ID.
///
/// - Lock Screen (also StandBy, Apple Watch, Mac menu bar): the neutral
///   `tray` tile, "3 sign-in requests", "Check in the app · 4:32" and a
///   trailing ring with the same countdown inside. Opaque `page`, no blue,
///   no button.
/// - Dynamic Island compact: `tray` and the count leading, the ring
///   trailing.
/// - Minimal: the ring around the count.
/// - iPhone Duo strip (`isDynamicIslandLimitedInWidth`, iOS 27+): the same
///   at the strip's size, a smaller ring around the count; the compact
///   leading side is then the `tray` alone. Never `EmptyView` in a compact
///   or minimal region: it breaks the island's sizing on iOS 27.0 to 27.2
///   [R].
/// - Expanded: the tile, the title, "4:32 left" and a neutral "Open"
///   capsule, in one row under the camera.
/// - Stale (the soonest request ran out while the app was away): the
///   hourglass tile and "Sign-in request expired", until the app updates or
///   ends the activity.
struct PendingRequestsLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: AuthRequestActivityAttributes.self) { context in
      LockScreenActivityView(state: context.state, isStale: context.staleSafe)
        .activityBackgroundTint(WidgetStyle.page)
        .activitySystemActionForegroundColor(.primary)
        .widgetURL(PendingLink.url)
    } dynamicIsland: { context in
      let state = context.state
      let stale = context.staleSafe
      return DynamicIsland {
        DynamicIslandExpandedRegion(.bottom) {
          ExpandedIslandView(state: state, isStale: stale)
        }
      } compactLeading: {
        CompactLeadingView(state: state, isStale: stale)
      } compactTrailing: {
        CompactTrailingView(state: state, isStale: stale)
      } minimal: {
        MinimalIslandView(state: state, isStale: stale)
      }
      .widgetURL(PendingLink.url)
      .keylineTint(WidgetPalette.dark.control)
    }
  }
}

// MARK: - State

extension ActivityViewContext {
  /// `isStale` (iOS 16.2+; 16.1 has no stale date, the views then compare
  /// the expiry with the render time themselves).
  var staleSafe: Bool {
    if #available(iOS 16.2, *) { return isStale }
    return false
  }
}

extension AuthRequestActivityAttributes.ContentState {
  /// The soonest request ran out: the system said so (`isStale`) or this
  /// render happens after its window.
  fileprivate func isExpired(_ isStale: Bool) -> Bool {
    isStale || nearestExpiresAt <= Date()
  }
}

// MARK: - Text

// Every line here may scale down to fit its width, never its height: a
// container that offers less height than the text needs (a stack dividing
// its space, the island while it grows) must not shrink it.

/// "3 sign-in requests" (plural rules per language in the String Catalog).
private struct CountTitle: View {
  let count: Int

  var body: some View {
    Text("\(count) sign-in requests")
      .lineLimit(1)
      .minimumScaleFactor(0.75)
      .fixedSize(horizontal: false, vertical: true)
  }
}

/// "Sign-in request expired".
private struct ExpiredTitle: View {
  var body: some View {
    Text("Sign-in request expired")
      .lineLimit(2)
      .minimumScaleFactor(0.75)
      .fixedSize(horizontal: false, vertical: true)
  }
}

/// The second line under the title: "Check in the app · 4:32", "4:32 left".
private struct StatusLine: View {
  let text: Text

  var body: some View {
    text
      .lineLimit(1)
      .minimumScaleFactor(0.75)
      .fixedSize(horizontal: false, vertical: true)
  }
}

extension AuthRequestActivityAttributes.ContentState {
  /// The live countdown to the soonest expiry, "4:32". The window is five
  /// minutes, so hours never show; saying so keeps the text from reserving
  /// room for them.
  fileprivate var countdown: Text {
    Text(timerInterval: ringInterval, countsDown: true, showsHours: false)
      .monospacedDigit()
  }
}

// MARK: - Ring

/// The countdown ring over the soonest request's window (§5.4): the arc is
/// the time left, clockwise from 12 o'clock. Drawn by the system, the only
/// ring that moves without the app; never mirrored (§5.1).
struct CountdownRing: View {
  let state: AuthRequestActivityAttributes.ContentState
  /// The ring's outer diameter.
  let size: CGFloat
  let tint: Color

  var body: some View {
    ProgressView(timerInterval: state.ringInterval, countsDown: true) {
      Text("Time left")
    } currentValueLabel: {
      Text(timerInterval: state.ringInterval, countsDown: true, showsHours: false)
    }
    .progressViewStyle(.circular)
    .labelsHidden()
    .tint(tint)
    .frame(width: size, height: size)
    .environment(\.layoutDirection, .leftToRight)
    .accessibilityLabel(Text("Time left"))
  }
}

/// The ring around the count (minimal and the Duo strip): one element that
/// says how many and how long.
private struct CountRing: View {
  let state: AuthRequestActivityAttributes.ContentState
  /// 28 in the minimal island, 22 in the Duo strip.
  let size: CGFloat
  /// 13 and 11.
  let numeralSize: CGFloat

  @Environment(\.islandPalette) private var palette

  var body: some View {
    ZStack {
      CountdownRing(state: state, size: size, tint: palette.label)
      Text(state.count, format: .number)
        .font(.system(size: numeralSize, weight: .bold))
        .monospacedDigit()
        .foregroundStyle(palette.label)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(width: size * 0.6)
        .accessibilityLabel(Text("\(state.count) sign-in requests"))
    }
    .frame(width: size, height: size)
    .accessibilityElement(children: .combine)
  }
}

// MARK: - Lock Screen

/// The Lock Screen / StandBy / Watch / Mac menu bar presentation.
private struct LockScreenActivityView: View {
  let state: AuthRequestActivityAttributes.ContentState
  let isStale: Bool

  @Environment(\.widgetPalette) private var palette

  var body: some View {
    HStack(alignment: .center, spacing: 12) {
      if state.isExpired(isStale) {
        GlyphTile(kind: .time, size: 36)
        ExpiredTitle()
          .font(.headline)
          .foregroundStyle(palette.label2)
          .frame(maxWidth: .infinity, alignment: .leading)
      } else {
        GlyphTile(kind: .tray, size: 36)
        VStack(alignment: .leading, spacing: 0) {
          CountTitle(count: state.count)
            .font(.headline)
            .foregroundStyle(palette.label)
          StatusLine(text: Text("Check in the app · \(state.countdown)"))
            .font(.subheadline)
            .foregroundStyle(palette.label2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        LockScreenRing(state: state)
      }
    }
    // 84 pt (B55): the 40 pt ring, or as much for the expired row, and 22
    // above and below.
    .frame(minHeight: 40)
    .padding(.horizontal, 16)
    .padding(.vertical, 22)
    // The Lock Screen gives a Live Activity 160 pt at most: the text grows
    // with Dynamic Type up to the size that still fits two lines.
    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    .accessibilityElement(children: .combine)
  }
}

/// Ring 40 with the countdown inside (`monoTimer`). The line beside it reads
/// the same time aloud, so this one stays out of VoiceOver.
private struct LockScreenRing: View {
  let state: AuthRequestActivityAttributes.ContentState

  @Environment(\.widgetPalette) private var palette

  var body: some View {
    ZStack {
      CountdownRing(state: state, size: 40, tint: palette.label2)
      // No scale factor here: a timer text measures itself by its widest
      // value, and would shrink for no reason.
      Text(timerInterval: state.ringInterval, countsDown: true, showsHours: false)
        .font(.system(size: 13, weight: .semibold, design: .monospaced))
        .tracking(-0.5)
        .foregroundStyle(palette.label)
        .multilineTextAlignment(.center)
        .lineLimit(1)
        .frame(width: 40)
        .environment(\.layoutDirection, .leftToRight)
    }
    .frame(width: 40, height: 40)
    .accessibilityHidden(true)
  }
}

// MARK: - Dynamic Island

/// Compact leading: `tray` and the count ("3"); the `tray` alone in the
/// Duo strip, where the count sits inside the trailing ring. Once expired,
/// the dimmed `tray` (the trailing hourglass says why).
private struct CompactLeadingView: View {
  let state: AuthRequestActivityAttributes.ContentState
  let isStale: Bool

  @Environment(\.islandPalette) private var palette

  var body: some View {
    if state.isExpired(isStale) {
      SymbolGlyph(name: WidgetStyle.traySymbol, size: 16)
        .foregroundStyle(palette.label2)
        .accessibilityHidden(true)
    } else {
      DynamicIslandWidthReader { limited in
        HStack(spacing: 6) {
          SymbolGlyph(name: WidgetStyle.traySymbol, size: 16)
          if !limited {
            // A fixed size: the island's compact height does not grow with
            // Dynamic Type.
            Text(state.count, format: .number)
              .font(.system(size: 17, weight: .semibold))
              .monospacedDigit()
              .lineLimit(1)
          }
        }
        .foregroundStyle(palette.label)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(state.count) sign-in requests"))
      }
    }
  }
}

/// Compact trailing: the ring; in the Duo strip the smaller ring around the
/// count. Once expired, the hourglass.
private struct CompactTrailingView: View {
  let state: AuthRequestActivityAttributes.ContentState
  let isStale: Bool

  @Environment(\.islandPalette) private var palette

  var body: some View {
    if state.isExpired(isStale) {
      ExpiredGlyph(size: 16)
    } else {
      DynamicIslandWidthReader { limited in
        if limited {
          CountRing(state: state, size: 22, numeralSize: 11)
        } else {
          CountdownRing(state: state, size: 16, tint: palette.label)
        }
      }
    }
  }
}

/// Minimal: the ring around the count, 28 (22 in the Duo strip).
private struct MinimalIslandView: View {
  let state: AuthRequestActivityAttributes.ContentState
  let isStale: Bool

  var body: some View {
    if state.isExpired(isStale) {
      ExpiredGlyph(size: 16)
    } else {
      DynamicIslandWidthReader { limited in
        if limited {
          CountRing(state: state, size: 22, numeralSize: 11)
        } else {
          CountRing(state: state, size: 28, numeralSize: 13)
        }
      }
    }
  }
}

/// The hourglass, for the compact and minimal island once expired.
private struct ExpiredGlyph: View {
  let size: CGFloat

  @Environment(\.islandPalette) private var palette

  var body: some View {
    SymbolGlyph(name: WidgetStyle.hourglassSymbol, size: size)
      .foregroundStyle(palette.label2)
      .accessibilityLabel(Text("Sign-in request expired"))
  }
}

/// Expanded: one row under the camera — tile, title over "4:32 left", and
/// the neutral "Open" capsule. Nothing here answers a request.
private struct ExpandedIslandView: View {
  let state: AuthRequestActivityAttributes.ContentState
  let isStale: Bool

  @Environment(\.islandPalette) private var palette

  var body: some View {
    let expired = state.isExpired(isStale)
    HStack(alignment: .center, spacing: 12) {
      GlyphTile(kind: expired ? .time : .tray, size: 36, palette: palette)
      VStack(alignment: .leading, spacing: 0) {
        if expired {
          ExpiredTitle()
            .font(.headline)
            .foregroundStyle(palette.label2)
        } else {
          CountTitle(count: state.count)
            .font(.headline)
            .foregroundStyle(palette.label)
          StatusLine(text: Text("\(state.countdown) left"))
            .font(.subheadline)
            .foregroundStyle(palette.label2)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .combine)
      Link(destination: PendingLink.url) {
        Text("Open")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(palette.label)
          .lineLimit(1)
          .padding(.horizontal, 14)
          .frame(minHeight: 36)
          .background(Capsule().fill(palette.control))
      }
    }
    .padding(.horizontal, 4)
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
  }
}

// MARK: - Previews

#if DEBUG
  @available(iOS 16.2, *)
  struct PendingRequestsLiveActivity_Previews: PreviewProvider {
    static let attributes = AuthRequestActivityAttributes()
    static let waiting = AuthRequestActivityAttributes.ContentState(
      count: 3, nearestExpiresAt: Date().addingTimeInterval(272))
    static let single = AuthRequestActivityAttributes.ContentState(
      count: 1, nearestExpiresAt: Date().addingTimeInterval(48))
    static let expired = AuthRequestActivityAttributes.ContentState(
      count: 1, nearestExpiresAt: Date().addingTimeInterval(-5))

    static var previews: some View {
      Group {
        attributes.previewContext(waiting, viewKind: .content)
          .previewDisplayName("Lock Screen")
        attributes.previewContext(single, viewKind: .content)
          .previewDisplayName("Lock Screen, one request")
        attributes.previewContext(expired, isStale: true, viewKind: .content)
          .previewDisplayName("Lock Screen, expired")
        attributes.previewContext(waiting, viewKind: .dynamicIsland(.compact))
          .previewDisplayName("Compact")
        attributes.previewContext(waiting, viewKind: .dynamicIsland(.minimal))
          .previewDisplayName("Minimal")
        attributes.previewContext(waiting, viewKind: .dynamicIsland(.expanded))
          .previewDisplayName("Expanded")
        attributes.previewContext(expired, isStale: true, viewKind: .dynamicIsland(.expanded))
          .previewDisplayName("Expanded, expired")
        attributes.previewContext(waiting, viewKind: .content)
          .environment(\.colorScheme, .light)
          .previewDisplayName("Lock Screen, light")
        attributes.previewContext(waiting, viewKind: .content)
          .environment(\.locale, Locale(identifier: "ru"))
          .previewDisplayName("Lock Screen, ru")
        attributes.previewContext(waiting, viewKind: .content)
          .environment(\.locale, Locale(identifier: "ar"))
          .environment(\.layoutDirection, .rightToLeft)
          .previewDisplayName("Lock Screen, ar (RTL)")
        attributes.previewContext(waiting, viewKind: .content)
          .environment(\.locale, Locale(identifier: "zh-Hans"))
          .previewDisplayName("Lock Screen, zh-Hans")
        attributes.previewContext(waiting, viewKind: .content)
          .environment(\.dynamicTypeSize, .accessibility2)
          .previewDisplayName("Lock Screen, XXL text")
        attributes.previewContext(waiting, viewKind: .dynamicIsland(.expanded))
          .environment(\.locale, Locale(identifier: "ar"))
          .environment(\.layoutDirection, .rightToLeft)
          .previewDisplayName("Expanded, ar (RTL)")
      }
    }
  }
#endif
