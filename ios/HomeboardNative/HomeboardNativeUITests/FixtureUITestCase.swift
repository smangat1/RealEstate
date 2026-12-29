import XCTest

class FixtureUITestCase: XCTestCase {
  var app: XCUIApplication!
  override func setUpWithError() throws { continueAfterFailure = false }
  override func tearDownWithError() throws { app?.terminate() }

  func launchFixture(_ settings: [String: String] = [:], openChat: Bool = true) {
    app = XCUIApplication()
    app.launchArguments = ["-homeboard.resetForUITesting", "-homeboard.uiTestFixture"]
    app.launchEnvironment.merge(settings) { _, new in new }
    app.launch()
    XCTAssertTrue(app.descendants(matching: .any)["homeboard.fixture.diagnostics"].waitForExistence(timeout: 20))
    if settings["UITEST_ONBOARDING"] != "1" {
      XCTAssertTrue(app.tabBars.buttons["Group"].waitForExistence(timeout: 15))
      if openChat {
        let chatWidget = app.buttons["homeboard.group.chat-widget"]
        XCTAssertTrue(chatWidget.waitForExistence(timeout: 15))
        chatWidget.tap()
        XCTAssertTrue(app.textFields["homeboard.chat.field"].waitForExistence(timeout: 15))
      }
    }
  }
  func diagnostics() -> [String: Any] {
    let value = app.descendants(matching: .any)["homeboard.fixture.diagnostics"].value as? String ?? "{}"
    return (try? JSONSerialization.jsonObject(with: Data(value.utf8))) as? [String: Any] ?? [:]
  }
  func records(_ name: String) -> [[String: Any]] { diagnostics()[name] as? [[String: Any]] ?? [] }
  func wait(_ description: String, timeout: TimeInterval = 20, condition: @escaping () -> Bool) {
    let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
    let result = XCTWaiter.wait(for: [expectation], timeout: timeout)
    if result != .completed {
      let screenshot = XCTAttachment(screenshot: app.screenshot())
      screenshot.lifetime = .keepAlways
      add(screenshot)
      let state = XCTAttachment(string: "\(diagnostics())\n\(app.debugDescription)")
      state.lifetime = .keepAlways
      add(state)
    }
    XCTAssertEqual(result, .completed, description)
  }
  func reveal(_ element: XCUIElement, upwards: Bool = true, attempts: Int = 12) {
    // Ignore the card's horizontal tone/fact strips; use the foreground vertical sheet/page.
    let scroll = app.scrollViews.allElementsBoundByIndex.last(where: { $0.isHittable && $0.frame.height > 200 }) ?? app.scrollViews.firstMatch
    for _ in 0..<attempts {
      var viewport = scroll.frame.intersection(app.frame)
      let composer = app.textFields["homeboard.chat.field"]
      if composer.exists && composer.isHittable {
        viewport.size.height = max(0, min(viewport.maxY, composer.frame.minY - 10) - viewport.minY)
      }
      if app.keyboards.firstMatch.exists {
        viewport.size.height = max(0, min(viewport.maxY, app.keyboards.firstMatch.frame.minY - 100) - viewport.minY)
      }
      if element.exists && element.isHittable && (element.elementType == .staticText || viewport.contains(element.frame)) { return }
      let scrollUp: Bool
      if element.exists && element.frame.minY < viewport.minY { scrollUp = false }
      else if element.exists && element.frame.maxY > viewport.maxY { scrollUp = true }
      else { scrollUp = upwards }
      // SwiftUI may report the page's full frame underneath its safe-area composer
      // and keyboard. Keep the gesture inside the actually exposed content area.
      let origin = app.coordinate(withNormalizedOffset: .zero)
      let start = origin.withOffset(CGVector(dx: viewport.midX, dy: viewport.minY + viewport.height * (scrollUp ? 0.75 : 0.25)))
      let end = origin.withOffset(CGVector(dx: viewport.midX, dy: viewport.minY + viewport.height * (scrollUp ? 0.25 : 0.75)))
      start.press(forDuration: 0.05, thenDragTo: end)
    }
    XCTFail("Control remains offscreen: \(element)")
  }
  func dismissKeyboard() {
    guard app.keyboards.firstMatch.exists else { return }
    let done = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Done")).firstMatch
    if done.exists && done.isHittable { done.tap() }
    else if app.keyboards.buttons["Return"].exists { app.keyboards.buttons["Return"].tap() }
    else { app.scrollViews.allElementsBoundByIndex.last(where: { $0.isHittable && $0.frame.height > 200 })?.swipeDown() }
    wait("Keyboard did not dismiss") { !self.app.keyboards.firstMatch.exists }
  }
  func fill(_ field: XCUIElement, _ text: String) {
    XCTAssertTrue(field.waitForExistence(timeout: 10))
    wait("Field was not hittable") { field.isHittable }
    for _ in 0..<3 {
      field.tap()
      if app.keyboards.firstMatch.waitForExistence(timeout: 5) { break }
    }
    XCTAssertTrue(app.keyboards.firstMatch.exists, "Field did not receive keyboard focus")
    let current = field.value as? String ?? ""
    if !current.isEmpty && current != field.placeholderValue && !(field.placeholderValue ?? "").hasPrefix(current.replacingOccurrences(of: "...", with: "")) {
      field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
    }
    field.typeText(text)
  }
  func send(_ text: String, allowsImmediateFailureRestore: Bool = false) {
    let field = app.textFields["homeboard.chat.field"]
    fill(field, text)
    let button = app.buttons["homeboard.chat.send"]
    XCTAssertTrue(button.isEnabled)
    let postCount = diagnostics()["postCount"] as? Int ?? 0
    // After a long card is revealed, SwiftUI can still be settling the chat
    // scroll position when the keyboard appears. An XCUI tap can then land on
    // the old frame without activating the send action. Confirm that the
    // composer actually consumed the message and retry the tap only while the
    // exact unsent text is still present.
    for _ in 0..<3 {
      button.tap()
      let consumed = XCTNSPredicateExpectation(
        predicate: NSPredicate { _, _ in
          (field.value as? String) != text
            || (allowsImmediateFailureRestore
              && (self.diagnostics()["postCount"] as? Int ?? 0) > postCount)
        },
        object: nil
      )
      if XCTWaiter.wait(for: [consumed], timeout: 2) == .completed { return }
    }
    XCTFail("Send action did not consume the composer text")
  }
  func assertClean(file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue((diagnostics()["unexpected"] as? [String] ?? ["diagnostics missing"]).isEmpty, "Unexpected fixture request: \(diagnostics())", file: file, line: line)
    XCTAssertFalse(app.staticTexts["homeboard.chat.boardError"].exists, file: file, line: line)
    XCTAssertFalse(app.alerts.firstMatch.exists, file: file, line: line)
    XCTAssertEqual(app.state, .runningForeground, file: file, line: line)
  }
}
