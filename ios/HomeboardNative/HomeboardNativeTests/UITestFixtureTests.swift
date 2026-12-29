#if DEBUG
import XCTest
@testable import HomeboardNative

final class UITestFixtureTests: XCTestCase {
  @MainActor
  func testUnknownRouteFailsClosed() throws {
    let state = UITestFixtureState()
    let request = URLRequest(url: URL(string: "https://homeboard-fixture.invalid/unhandled")!)
    let (status, _) = try state.respond(request, body: Data())
    XCTAssertEqual(status, 599)
    XCTAssertEqual(state.unexpected, ["GET /unhandled"])
    let wrongOrigin = URLRequest(url: URL(string: "https://example.com/api/health")!)
    XCTAssertEqual(try state.respond(wrongOrigin, body: Data()).0, 599)
  }
}
#endif
