import XCTest

@testable import VaultApprover

/// What the shared Live Activity hands to ActivityKit (plan DUO-60): the
/// count and the soonest expiry, nothing else, well under ActivityKit's
/// 4 KB limit.
@available(iOS 16.1, *)
final class LiveActivityPayloadTests: XCTestCase {

  func testContentStateEncodesOnlyCountAndNearestExpiry() throws {
    let state = AuthRequestActivityAttributes.ContentState(
      count: 3, nearestExpiresAt: Date(timeIntervalSince1970: 1_800_000_000))
    let data = try JSONEncoder().encode(state)
    let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertEqual(Set(object.keys), ["count", "nearestExpiresAt"])
    XCTAssertLessThan(data.count, 4096)
  }

  func testStaticAttributesAreEmpty() throws {
    let data = try JSONEncoder().encode(AuthRequestActivityAttributes())
    let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertTrue(object.isEmpty)
  }

  func testChannelArgumentsParse() {
    let state = LiveActivityChannel.state(from: [
      "count": NSNumber(value: 2), "nearestExpiresAt": NSNumber(value: 1_800_000_000_000.0),
    ])
    XCTAssertEqual(state?.count, 2)
    XCTAssertEqual(state?.nearestExpiresAt, Date(timeIntervalSince1970: 1_800_000_000))
  }

  func testChannelRejectsMalformedArguments() {
    XCTAssertNil(LiveActivityChannel.state(from: nil))
    XCTAssertNil(LiveActivityChannel.state(from: ["count": 0, "nearestExpiresAt": 1.0]))
    XCTAssertNil(LiveActivityChannel.state(from: ["count": 1]))
    XCTAssertNil(LiveActivityChannel.state(from: ["count": 1, "nearestExpiresAt": Double.nan]))
  }

  func testRingSpansTheActionableWindow() {
    let end = Date(timeIntervalSince1970: 1_800_000_000)
    let state = AuthRequestActivityAttributes.ContentState(count: 1, nearestExpiresAt: end)
    XCTAssertEqual(state.ringInterval.upperBound, end)
    XCTAssertEqual(
      state.ringInterval.upperBound.timeIntervalSince(state.ringInterval.lowerBound), 300)
  }

  func testPendingLinkCarriesNoData() {
    XCTAssertEqual(PendingLink.url.absoluteString, "vaultapprover://pending")
  }
}
