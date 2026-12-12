import ActivityKit
import SwiftUI
import WidgetKit

/// The shared "Login requests: N" Live Activity (plan DUO-60).
///
/// Shows only the number of waiting requests and a countdown to the soonest
/// expiry (see `AuthRequestActivityAttributes` for what is never shown).
/// Every presentation opens `PendingLink.url`; checking the phrase and
/// deciding happen only in the app, after Touch ID.
///
/// - Lock Screen (also StandBy, Apple Watch, Mac menu bar): glyph, title,
///   "Awaiting approval", the countdown ring with `Text(timerInterval:)` and
///   the note that checking and deciding happen only in the app.
/// - Dynamic Island compact: glyph | count and ring. On the iPhone Duo's
///   reduced-width island (`isDynamicIslandLimitedInWidth`, iOS 27+) the
///   trailing side is the ring alone. Never `EmptyView` there: it breaks the
///   island's sizing on iOS 27.0 to 27.2 [R].
/// - Minimal: the ring.
/// - Expanded: glyph, title, countdown, the note and "Open".
/// - Stale (the soonest request ran out while the app was away): "Expired"
///   and a grey ring, until the app updates or ends the activity.
struct PendingRequestsLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: AuthRequestActivityAttributes.self) { context in
      LockScreenActivityView(state: context.state, isStale: context.staleSafe)
        .activityBackgroundTint(WidgetStyle.background)
        .activitySystemActionForegroundColor(.primary)
        .widgetURL(PendingLink.url)
    } dynamicIsland: { context in
      let state = context.state
      let stale = context.staleSafe
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          AppGlyph()
            .font(.title2)
            .foregroundStyle(.white)
            .padding(.leading, 4)
        }
        DynamicIslandExpandedRegion(.trailing) {
          CountdownRing(state: state, isStale: stale, lineWidth: 3)
            .frame(width: 28, height: 28)
            .padding(.trailing, 4)
        }
        DynamicIslandExpandedRegion(.center) {
          VStack(alignment: .leading, spacing: 2) {
            CountTitle(count: state.count)
              .font(.headline)
            StatusLine(state: state, isStale: stale)
              .font(.subheadline)
              .foregroundStyle(.white.opacity(0.7))
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .accessibilityElement(children: .combine)
        }
        DynamicIslandExpandedRegion(.bottom) {
          HStack(alignment: .center, spacing: 8) {
            Text("Verify and decide only in the app")
              .font(.caption)
              .foregroundStyle(.white.opacity(0.7))
              .frame(maxWidth: .infinity, alignment: .leading)
            Link(destination: PendingLink.url) {
              Text("Open")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Capsule().fill(.white))
            }
            .accessibilityLabel(Text("Open"))
          }
        }
      } compactLeading: {
        AppGlyph()
          .foregroundStyle(.white)
      } compactTrailing: {
        DynamicIslandWidthReader { limited in
          if limited {
            CountdownRing(state: state, isStale: stale, lineWidth: 2.5)
              .frame(width: 18, height: 18)
          } else {
            HStack(spacing: 4) {
              Text("\(state.count)")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .accessibilityLabel(Text("Login requests: \(state.count)"))
              CountdownRing(state: state, isStale: stale, lineWidth: 2.5)
                .frame(width: 18, height: 18)
            }
          }
        }
      } minimal: {
        CountdownRing(state: state, isStale: stale, lineWidth: 2.5)
          .frame(width: 18, height: 18)
      }
      .widgetURL(PendingLink.url)
      .keylineTint(.white)
    }
  }
}

// MARK: - Pieces

extension ActivityViewContext {
  /// `isStale` (iOS 16.2+; 16.1 has no stale date, the views then compare
  /// the expiry with the render time themselves).
  var staleSafe: Bool {
    if #available(iOS 16.2, *) { return isStale }
    return false
  }
}

/// "Login requests: N".
private struct CountTitle: View {
  let count: Int

  var body: some View {
    Text("Login requests: \(count)")
      .lineLimit(1)
      .minimumScaleFactor(0.8)
  }
}

/// "Awaiting approval · 4:12", or "Expired" once stale.
private struct StatusLine: View {
  let state: AuthRequestActivityAttributes.ContentState
  let isStale: Bool

  var body: some View {
    if isStale || state.nearestExpiresAt <= Date() {
      Text("Expired")
    } else {
      HStack(spacing: 4) {
        Text("Awaiting approval")
          .lineLimit(1)
        Text(verbatim: "·")
          .accessibilityHidden(true)
        Text(timerInterval: state.ringInterval, countsDown: true)
          .monospacedDigit()
          .accessibilityLabel(Text("Time left"))
      }
    }
  }
}

/// Neutral countdown ring over the soonest request's window. Grey and full
/// once stale or expired.
struct CountdownRing: View {
  let state: AuthRequestActivityAttributes.ContentState
  let isStale: Bool
  var lineWidth: CGFloat = 3

  var body: some View {
    Group {
      if isStale || state.nearestExpiresAt <= Date() {
        Circle()
          .stroke(Color.gray.opacity(0.6), lineWidth: lineWidth)
          .accessibilityLabel(Text("Expired"))
      } else {
        ProgressView(timerInterval: state.ringInterval, countsDown: true) {
          Text("Time left")
        } currentValueLabel: {
          Text(timerInterval: state.ringInterval, countsDown: true)
        }
        .progressViewStyle(.circular)
        .labelsHidden()
        .tint(.gray)
        .accessibilityLabel(Text("Time left"))
      }
    }
  }
}

/// The Lock Screen / StandBy / Watch / Mac menu bar presentation.
private struct LockScreenActivityView: View {
  let state: AuthRequestActivityAttributes.ContentState
  let isStale: Bool

  var body: some View {
    HStack(alignment: .center, spacing: 12) {
      AppGlyph()
        .font(.title2)
        .foregroundStyle(.primary)
      VStack(alignment: .leading, spacing: 2) {
        CountTitle(count: state.count)
          .font(.headline)
          .foregroundStyle(.primary)
        StatusLine(state: state, isStale: isStale)
          .font(.subheadline)
          .foregroundStyle(.secondary)
        Text("Verify and decide only in the app")
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(2)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      CountdownRing(state: state, isStale: isStale, lineWidth: 4)
        .frame(width: 36, height: 36)
    }
    .padding(16)
    .accessibilityElement(children: .combine)
  }
}

// MARK: - Previews

#if DEBUG
  @available(iOS 16.2, *)
  struct PendingRequestsLiveActivity_Previews: PreviewProvider {
    static let attributes = AuthRequestActivityAttributes()
    static let waiting = AuthRequestActivityAttributes.ContentState(
      count: 2, nearestExpiresAt: Date().addingTimeInterval(212))
    static let expired = AuthRequestActivityAttributes.ContentState(
      count: 1, nearestExpiresAt: Date().addingTimeInterval(-5))

    static var previews: some View {
      Group {
        attributes.previewContext(waiting, viewKind: .content)
          .previewDisplayName("Lock Screen")
        attributes.previewContext(expired, viewKind: .content)
          .previewDisplayName("Lock Screen, expired")
        attributes.previewContext(waiting, viewKind: .dynamicIsland(.compact))
          .previewDisplayName("Compact")
        attributes.previewContext(waiting, viewKind: .dynamicIsland(.minimal))
          .previewDisplayName("Minimal")
        attributes.previewContext(waiting, viewKind: .dynamicIsland(.expanded))
          .previewDisplayName("Expanded")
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
