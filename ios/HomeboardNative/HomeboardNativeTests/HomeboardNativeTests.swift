import XCTest
@testable import HomeboardNative

@MainActor
final class HomeboardNativeTests: XCTestCase {
  private let appModelPersistenceKeys = [
    "homeboard.native.state",
    "homeboard.native.account-session",
    "homeboard.native.profile",
    "homeboard.native.boards-listings",
    "homeboard.native.onboarding",
    "homeboard.native.pending-operations",
  ]

  func testSignOutPurgesModerationStateAndDiagnosticConsent() {
    let model = AppModel()
    model.blockedUsers = [BlockedUser(userId: "fixture", displayName: "Example", blockedAt: "today")]
    model.blockedUsersError = "old error"
    model.isBlockedUsersLoading = true
    UserDefaults.standard.set(true, forKey: PendingNativeDiagnostics.consentKey)
    PendingNativeDiagnostics.append(["example"])
    model.signOut()
    XCTAssertTrue(model.blockedUsers.isEmpty)
    XCTAssertNil(model.blockedUsersError)
    XCTAssertFalse(model.isBlockedUsersLoading)
    XCTAssertFalse(PendingNativeDiagnostics.enabled)
    XCTAssertTrue(PendingNativeDiagnostics.snapshot().isEmpty)
  }

  func testDelayedBlockListCannotPopulateAnotherAccount() async {
    let previous = MockBoardURLProtocol.response
    MockBoardURLProtocol.response = { _ in
      .init(status: 200, body: #"{"blocks":[{"userId":"old","displayName":"First user","blockedAt":"today"}]}"#, delay: 0.2)
    }
    defer { MockBoardURLProtocol.response = previous }
    let model = makeTestModel(userID: "first", boardID: "board-a")
    let pending = Task { await model.loadBlockedUsers() }
    try? await Task.sleep(nanoseconds: 40_000_000)
    model.signOut()
    await pending.value
    XCTAssertTrue(model.blockedUsers.isEmpty)
    XCTAssertNil(model.blockedUsersError)
  }

  func testDeletionNoticeDistinguishesIncompleteCleanup() {
    let pending = AccountDeletionResult(ok: true, authCleanupPending: true, appleRevoked: false, appleRevocationRequired: true)
    XCTAssertTrue(pending.notice(usedApple: false).contains("pending"))
    XCTAssertTrue(pending.notice(usedApple: true).contains("Sign in with Apple"))
    let done = AccountDeletionResult(ok: true, authCleanupPending: false, appleRevoked: true, appleRevocationRequired: true)
    XCTAssertFalse(done.notice(usedApple: true).contains("pending"))
    XCTAssertFalse(done.notice(usedApple: true).contains("Sign in with Apple"))
  }

  func testApplicationPreparationChoicesRoundTripWithoutClobberingNotes() throws {
    let readiness = RentalReadiness(
      hasOfferLetter: false,
      needsGuarantor: true,
      hasProofOfIncome: false,
      notes: "Keep the verified leasing contact note.",
      incomeProofType: "tax_returns",
      documentStatus: "can_request",
      usesGuarantor: true
    )

    let data = try JSONEncoder().encode(readiness)
    let restored = try JSONDecoder().decode(RentalReadiness.self, from: data)

    XCTAssertEqual(restored, readiness)
    XCTAssertEqual(restored.notes, "Keep the verified leasing contact note.")
    XCTAssertEqual(restored.incomeProofType, "tax_returns")
    XCTAssertEqual(restored.documentStatus, "can_request")
    XCTAssertEqual(restored.usesGuarantor, true)
  }

  func testExpenseSaveImmediatelyRefreshesSharedBoardLedger() async throws {
    let model = makeExpenseTestModel(boardID: "board-a")
    MockBoardURLProtocol.response = { request in
      XCTAssertTrue(request.url?.path.contains("/board-a/expenses") == true)
      if request.httpMethod == "POST" {
        return .init(status: 200, body: Self.expenseLedgerJSON(totalCents: 2_500, entryID: "saved-expense"))
      }
      return .init(status: 200, body: Self.expenseLedgerJSON(totalCents: 1_000, entryID: "loaded-expense"))
    }

    _ = await model.loadBoardExpenses()
    XCTAssertEqual(model.currentBoardExpenseLedger?.totalCents, 1_000)

    let saved = await model.addBoardExpense(
      description: "Application fee",
      category: "application_fee",
      amountCents: 1_500
    )

    XCTAssertEqual(saved?.expenses.first?.id, "saved-expense")
    XCTAssertEqual(model.currentBoardExpenseLedger?.totalCents, 2_500)
  }

  func testFailedExpenseSaveKeepsThePreviouslyLoadedLedger() async throws {
    let model = makeExpenseTestModel(boardID: "board-a")
    MockBoardURLProtocol.response = { request in
      if request.httpMethod == "POST" {
        return .init(status: 503, body: #"{"error":"Temporarily unavailable"}"#)
      }
      return .init(status: 200, body: Self.expenseLedgerJSON(totalCents: 1_000, entryID: "existing-expense"))
    }

    _ = await model.loadBoardExpenses()
    let beforeSave = model.currentBoardExpenseLedger
    let saved = await model.addBoardExpense(
      description: "Holding deposit",
      category: "holding_deposit",
      amountCents: 500
    )

    XCTAssertNil(saved)
    XCTAssertEqual(model.currentBoardExpenseLedger, beforeSave)
    XCTAssertNotNil(model.boardError)
  }

  func testLateExpenseResponseCannotLeakAcrossBoardChange() async throws {
    let model = makeExpenseTestModel(boardID: "board-a")
    MockBoardURLProtocol.response = { request in
      if request.url?.path.contains("/board-a/expenses") == true {
        return .init(
          status: 200,
          body: Self.expenseLedgerJSON(totalCents: 9_900, entryID: "board-a-expense"),
          delay: 0.2
        )
      }
      return .init(status: 200, body: Self.expenseLedgerJSON(totalCents: 2_200, entryID: "board-b-expense"))
    }

    let firstLoad = Task { await model.loadBoardExpenses() }
    try? await Task.sleep(nanoseconds: 30_000_000)
    model.board.id = "board-b"
    XCTAssertNil(model.currentBoardExpenseLedger)

    _ = await model.loadBoardExpenses()
    await firstLoad.value

    XCTAssertEqual(model.boardExpenseLedgerBoardID, "board-b")
    XCTAssertEqual(model.currentBoardExpenseLedger?.totalCents, 2_200)
    XCTAssertEqual(model.currentBoardExpenseLedger?.expenses.first?.id, "board-b-expense")
  }

  func testLegacyReadinessPayloadStillDecodesWithoutNewPreparationFields() throws {
    let data = Data(#"{"hasOfferLetter":true,"needsGuarantor":false,"hasProofOfIncome":true,"notes":"Legacy note"}"#.utf8)
    let restored = try JSONDecoder().decode(RentalReadiness.self, from: data)

    XCTAssertTrue(restored.hasOfferLetter)
    XCTAssertFalse(restored.needsGuarantor)
    XCTAssertTrue(restored.hasProofOfIncome)
    XCTAssertEqual(restored.notes, "Legacy note")
    XCTAssertNil(restored.incomeProofType)
    XCTAssertNil(restored.documentStatus)
    XCTAssertNil(restored.usesGuarantor)
  }

  func testFinanceAmountParserValidatesFormatAndRangeBeforeIntegerConversion() throws {
    XCTAssertEqual(try FinanceAmountParser.cents(from: "$1,234.56").get(), 123_456)
    XCTAssertEqual(try FinanceAmountParser.cents(from: ".50").get(), 50)
    XCTAssertEqual(try FinanceAmountParser.cents(from: "100000").get(), 10_000_000)

    assertAmountFailure("", equals: .empty)
    assertAmountFailure("nan", equals: .invalidFormat)
    assertAmountFailure("inf", equals: .invalidFormat)
    assertAmountFailure("1e100", equals: .invalidFormat)
    assertAmountFailure("1.999", equals: .invalidFormat)
    assertAmountFailure("0", equals: .outOfRange)
    assertAmountFailure("100000.01", equals: .outOfRange)
    assertAmountRejected(String(repeating: "9", count: 400))
  }

  func testOldBoardMessageJSONDecodesWithoutReplyField() throws {
    let data = Data(#"{"id":"message-old","role":"user","authorName":"Sam","content":"Still available?","createdAt":"2026-10-05T12:00:00Z"}"#.utf8)
    let message = try JSONDecoder().decode(BoardMessage.self, from: data)

    XCTAssertEqual(message.id, "message-old")
    XCTAssertNil(message.replyToMessageId)
    XCTAssertNil(message.authorUserId)
  }

  func testBoardMessageDecodesAppUserAuthorID() throws {
    let data = Data(#"{"id":"message-new","role":"user","authorUserId":"app-user-2","authorName":"Alex","content":"Still available?","createdAt":"2026-10-22T12:00:00Z"}"#.utf8)
    let message = try JSONDecoder().decode(BoardMessage.self, from: data)

    XCTAssertEqual(message.authorUserId, "app-user-2")
  }

  func testChatModerationUsesApplicationUserIDAndHidesLocally() {
    let other = BoardMessage(
      id: "other-message", role: "user", authorUserId: "app-user-2", authorName: "Alex",
      content: "Tour Saturday?", createdAt: "2026-10-22T12:00:00Z"
    )
    let own = BoardMessage(
      id: "own-message", role: "user", authorUserId: "app-user-1", authorName: "Sam",
      content: "Yes", createdAt: "2026-10-22T12:01:00Z"
    )
    let reply = BoardMessage(
      id: "reply", role: "user", authorUserId: "app-user-3", authorName: "Jordan",
      content: "I can join", createdAt: "2026-10-22T12:02:00Z", replyToMessageId: "other-message"
    )

    XCTAssertTrue(ChatModerationPolicy.canModerate(other, currentAppUserId: "app-user-1"))
    XCTAssertFalse(ChatModerationPolicy.canModerate(own, currentAppUserId: "app-user-1"))
    // A Supabase auth ID is intentionally not the own-message comparison key.
    XCTAssertTrue(ChatModerationPolicy.canModerate(own, currentAppUserId: "supabase-auth-user-1"))

    let afterReport = ChatModerationPolicy.hidingMessage(
      id: "other-message",
      from: [other, own, reply]
    )
    XCTAssertEqual(afterReport.map(\.id), ["own-message", "reply"])
    XCTAssertNil(afterReport.last?.replyToMessageId)

    let afterBlock = ChatModerationPolicy.hidingMessages(
      authoredBy: "app-user-2",
      from: [other, own, reply]
    )
    XCTAssertEqual(afterBlock.map(\.id), ["own-message", "reply"])
    XCTAssertNil(afterBlock.last?.replyToMessageId)
  }

  func testBoardNotificationPolicyAllowsBoardAlertsOnly() {
    XCTAssertTrue(NativeNotificationPresentationPolicy.shouldPresent(type: "board_chat"))
    XCTAssertTrue(NativeNotificationPresentationPolicy.shouldRouteToBoard(type: "listing_change"))
    XCTAssertFalse(NativeNotificationPresentationPolicy.shouldPresent(type: "advisor_digest"))
    XCTAssertFalse(NativeNotificationPresentationPolicy.shouldRouteToBoard(type: "advisor_follow_up"))
  }

  func testBoardMessageRequestEncodesReplyTargetWithoutCopyingQuotedText() async throws {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockBoardURLProtocol.self]
    MockBoardURLProtocol.response = { request in
      let body = MockBoardURLProtocol.bodyData(for: request)
      let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
      XCTAssertEqual(json?["content"] as? String, "Make it shorter")
      XCTAssertEqual(json?["replyToMessageId"] as? String, "advisor-message")
      XCTAssertNil(json?["quotedText"])
      XCTAssertFalse(String(data: body, encoding: .utf8)?.contains("income 90000") == true)
      return .init(status: 500, body: #"{"error":"Expected test failure"}"#)
    }
    let api = HomeboardAPI(session: URLSession(configuration: configuration))

    do {
      _ = try await api.sendBoardMessage(
        accessToken: "token", boardId: "board-a", content: "Make it shorter",
        messageId: "new-message", replyToMessageId: "advisor-message"
      )
      XCTFail("Expected the test transport failure")
    } catch {
      XCTAssertTrue(true)
    }
  }

  func testHTMLServerErrorsAreSafeForTheChatFeed() {
    let error = HomeboardAPIError.response(
      endpoint: "GET /api/mobile/boards/board-1/preference-proposals",
      status: 404,
      contentType: "text/html; charset=utf-8",
      bodyExcerpt: "<!DOCTYPE html><html>private deployment details</html>",
      message: "Request failed."
    )
    XCTAssertTrue(error.isMissingEndpoint("/preference-proposals"))
    XCTAssertTrue(error.errorDescription?.contains("newer Homeboard server") == true)
    XCTAssertFalse(error.errorDescription?.contains("<!DOCTYPE") == true)
    XCTAssertTrue(error.diagnosticDescription.contains("<!DOCTYPE"))
  }

  func testListingRankingDiffReportsMovesWithoutChangingScoreMath() {
    let downtown = ListingPreview(
      id: "downtown", title: "Downtown", location: "SoHo", priceLine: "$3,200",
      commuteLine: "15 min", summary: "Doorman", fitLabel: "", highlights: ["Elevator"], openRisks: []
    )
    let uptown = ListingPreview(
      id: "uptown", title: "Uptown", location: "Harlem", priceLine: "$2,700",
      commuteLine: "35 min", summary: "Parking", fitLabel: "", highlights: ["Parking"], openRisks: []
    )
    var old = RentalProfile()
    old.budgetMax = "3000"
    old.minCommuteMinutes = "10"
    old.maxCommuteMinutes = "20"
    old.neighborhoods = ["SoHo"]
    var updated = old
    updated.maxCommuteMinutes = "40"
    updated.neighborhoods = ["Harlem"]
    updated.mustHaves = ["parking"]

    let result = ListingRanker.diff(listings: [downtown, uptown], oldProfile: old, newProfile: updated)
    XCTAssertEqual(result.changes.count, 2)
    XCTAssertEqual(result.topListingTitle, "Uptown")
    XCTAssertTrue(result.message.contains("2 listings moved"))
  }

  func testListingRankingDiffReportsNoChangeAndPreservesHardFailureFlag() {
    var listing = ListingPreview(
      id: "same", title: "Same", location: "SoHo", priceLine: "$2,500",
      commuteLine: "20 min", summary: "Elevator", fitLabel: "", highlights: [], openRisks: []
    )
    listing.analysis = GroupListingAnalysis(
      overallScore: 40, lowestRoommateScore: 20, disagreement: 10, fairnessScore: 30,
      hardFailureCount: 1, rankingLabel: "Review", verdict: "Hard limit", confidence: "high",
      confidenceReason: "Known", nextActions: [], members: []
    )
    let profile = RentalProfile()
    let unchanged = ListingRanker.diff(listings: [listing], oldProfile: profile, newProfile: profile)
    XCTAssertTrue(unchanged.changes.isEmpty)
    XCTAssertEqual(unchanged.message, "Scores updated: no ranking change.")

    var updated = profile
    updated.mustHaves = ["elevator"]
    let scoreOnly = ListingRanker.diff(listings: [listing], oldProfile: profile, newProfile: updated)
    XCTAssertTrue(scoreOnly.changes.isEmpty, "A score change without a rank change must not claim movement")
    XCTAssertEqual(ListingRanker.score(listing, profile: updated), 1)
    XCTAssertEqual(listing.analysis?.hardFailureCount, 1)
  }

  func testLegacySessionResponseDecodesWithoutForcingOnboarding() throws {
    let response = try JSONDecoder().decode(
      MobileSessionResponse.self,
      from: Data(
        #"{"user":{"id":"app-user-1","email":"user@example.com","displayName":"Sam"},"boards":[{"id":"board-1","title":"Shared search","city":"New York, NY","createdAt":"2026-09-01T00:00:00.000Z","updatedAt":"2026-09-12T00:00:00.000Z"}],"activeBoard":null}"#.utf8
      )
    )

    XCTAssertEqual(response.boards.map(\.id), ["board-1"])
    XCTAssertNil(response.membershipState)
  }

  func testPollVoteIdentityDoesNotConfuseMembersWithTheSameName() throws {
    let decision = ListingDecisionSummary(id: "tour", type: "request_viewing", votes: [
      ListingDecisionVote(name: "Sam", choice: "no", userId: "first-sam"),
      ListingDecisionVote(name: "Sam", choice: "yes", userId: "second-sam")
    ])
    XCTAssertEqual(decision.choice(for: "second-sam"), "yes")
    XCTAssertNil(decision.choice(for: nil))
    XCTAssertNil(decision.choice(for: "unknown"))

    let legacy = try JSONDecoder().decode(ListingDecisionVote.self, from: Data(#"{"name":"Sam","choice":"yes"}"#.utf8))
    XCTAssertNil(legacy.userId)
    XCTAssertEqual(legacy.choice, "yes")
  }

  func testGroupDecisionProgressRequiresEveryoneAndDecodesLegacyPayloads() throws {
    let pending = ListingDecisionSummary(
      id: "tour",
      type: "request_viewing",
      votes: [ListingDecisionVote(name: "Sam", choice: "yes", userId: "sam")],
      resolvedCount: 1,
      requiredCount: 3,
      remainingMemberNames: ["Maya", "Alex"]
    )
    XCTAssertEqual(pending.groupResolvedCount, 1)
    XCTAssertEqual(pending.groupRequiredCount, 3)
    XCTAssertFalse(pending.isGroupResolved)

    let complete = ListingDecisionSummary(
      id: "apply",
      type: "apply",
      votes: [],
      resolvedCount: 3,
      requiredCount: 3
    )
    XCTAssertTrue(complete.isGroupResolved)

    let legacy = try JSONDecoder().decode(
      ListingDecisionSummary.self,
      from: Data(#"{"id":"old","type":"shortlist","closedAt":null,"votes":[]}"#.utf8)
    )
    XCTAssertEqual(legacy.groupResolvedCount, 0)
    XCTAssertEqual(legacy.groupRequiredCount, 2)
    XCTAssertFalse(legacy.isGroupResolved)
  }

  func testOpenPollLookupExcludesClosedDecisionsAndOtherPollTypes() {
    var listing = ListingPreview(
      title: "123 Example Street", location: "New York", priceLine: "$2,000",
      commuteLine: "Compare routes", summary: "", fitLabel: "", highlights: [], openRisks: []
    )
    listing.decisions = [
      ListingDecisionSummary(id: "closed-tour", type: "request_viewing", closedAt: "2026-09-04", votes: []),
      ListingDecisionSummary(id: "apply", type: "apply", votes: []),
      ListingDecisionSummary(id: "open-tour", type: "request_viewing", votes: [])
    ]
    XCTAssertEqual(listing.openDecision(for: .requestViewing)?.id, "open-tour")
    XCTAssertNil(listing.openDecision(for: .shortlist))
  }

  func testPassedShortlistFilterHandlesBothStatusesAndDoesNotLeakIntoTouring() {
    var listing = ListingPreview(
      title: "123 Example Street", location: "New York", priceLine: "$2,000",
      commuteLine: "Compare routes", summary: "", fitLabel: "", highlights: [], openRisks: []
    )
    listing.workflowStatus = "viewing"
    for status in ["passed", "rejected", "REJECTED"] {
      listing.status = status
      XCTAssertTrue(SharedListingFilter.passed.includes(listing))
      XCTAssertTrue(SharedListingFilter.all.includes(listing))
      XCTAssertFalse(SharedListingFilter.active.includes(listing))
      XCTAssertFalse(SharedListingFilter.touring.includes(listing))
    }
    listing.status = "interested"
    XCTAssertTrue(SharedListingFilter.touring.includes(listing))
    XCTAssertFalse(SharedListingFilter.passed.includes(listing))
  }

  func testProfileCompletionTracksEveryRequiredField() {
    var profile = RentalProfile()
    XCTAssertEqual(profile.percentComplete, 0)
    XCTAssertEqual(profile.missingFields.count, 8)

    profile.name = "Sam"
    profile.city = "New York City"
    profile.moveInDate = "August"
    profile.budgetMax = "1700"
    profile.commuteTarget = "350 5th Ave, New York, NY 10118"
    profile.minCommuteMinutes = "5"
    profile.maxCommuteMinutes = "45"
    profile.mustHaves = ["Laundry"]
    profile.dealbreakers = ["Over budget"]
    profile.priorities = ["Commute", "Price"]

    XCTAssertTrue(profile.isBoardReady)
    XCTAssertEqual(profile.percentComplete, 100)
    XCTAssertTrue(profile.missingFields.isEmpty)
  }

  func testCommuteScoreIsEqualInsideTheChosenBand() {
    XCTAssertEqual(
      SharedComparisonMath.commuteScore(
        minutes: 10,
        preferredMinutes: 10,
        maximumMinutes: 35
      ),
      100
    )
    XCTAssertEqual(
      SharedComparisonMath.commuteScore(
        minutes: 22,
        preferredMinutes: 10,
        maximumMinutes: 35
      ),
      100
    )
    XCTAssertEqual(
      SharedComparisonMath.commuteScore(
        minutes: 35,
        preferredMinutes: 10,
        maximumMinutes: 35
      ),
      100
    )
    XCTAssertLessThan(
      SharedComparisonMath.commuteScore(
        minutes: 5,
        preferredMinutes: 10,
        maximumMinutes: 35
      ),
      100
    )
    XCTAssertLessThan(
      SharedComparisonMath.commuteScore(
        minutes: 45,
        preferredMinutes: 10,
        maximumMinutes: 35
      ),
      100
    )
  }

  func testLongCommuteScoreRespectsTheChosenMaximum() {
    XCTAssertEqual(
      SharedComparisonMath.commuteScore(
        minutes: 180,
        preferredMinutes: 30,
        maximumMinutes: 120
      ),
      0
    )
    XCTAssertEqual(
      SharedComparisonMath.commuteScore(
        minutes: 180,
        preferredMinutes: 30,
        maximumMinutes: 180
      ),
      100
    )
  }

  func testListingCoordinatesSurvivePersistenceRoundTrip() throws {
    let listing = ListingPreview(
      title: "21-18 31st Avenue",
      address: "21-18 31st Avenue, Astoria, NY 11106",
      location: "Astoria, Queens, NY 11106",
      priceLine: "$4,650",
      commuteLine: "Compare routes",
      summary: "Sample",
      fitLabel: "Strong shared fit",
      highlights: [],
      openRisks: [],
      latitude: 40.7685,
      longitude: -73.9253
    )

    let data = try JSONEncoder().encode(listing)
    let restored = try JSONDecoder().decode(ListingPreview.self, from: data)

    XCTAssertEqual(try XCTUnwrap(restored.latitude), 40.7685, accuracy: 0.000_001)
    XCTAssertEqual(try XCTUnwrap(restored.longitude), -73.9253, accuracy: 0.000_001)
    XCTAssertEqual(restored.address, "21-18 31st Avenue, Astoria, NY 11106")
  }

  func testScannerDoesNotMistakeListingTitleForCapturedAddress() async {
    let analysis = await HomeboardListingIntelligence.analyze(message: [
      "pageTitle": "900 Broadway, New York, NY 10003 | Similar rentals",
      "address": "1 Meadowlands Pkwy, Secaucus, NJ 07094",
      "city": "Secaucus",
      "region": "NJ",
      "postalCode": "07094"
    ], allowSystemModel: false)

    XCTAssertEqual(analysis.facts.address, "1 Meadowlands Pkwy, Secaucus, NJ 07094")
  }

  func testMapGeocodesVerifiedAddressWithoutTitleOrBoardCity() {
    let listing = ListingPreview(
      title: "Secaucus: Meadowlands apartments",
      address: "1 Meadowlands Pkwy, Secaucus, NJ 07094",
      location: "Secaucus",
      priceLine: "$2,750",
      commuteLine: "Compare routes",
      summary: "Sample",
      fitLabel: "New",
      highlights: [],
      openRisks: []
    )

    XCTAssertEqual(
      SharedListingLocation.geocodingQuery(for: listing),
      "1 Meadowlands Pkwy, Secaucus, NJ 07094"
    )
  }

  func testSafariListingCapturePreservesEnrichedFacts() throws {
    let capture = HomeboardSharedImportStore.PendingImport(
      url: "https://www.zillow.com/homedetails/123-Main-St-4B/123_zpid/",
      canonicalURL: "https://www.zillow.com/homedetails/123-Main-St-4B/123_zpid/",
      boardId: "board-1",
      sourceName: "Zillow",
      pageTitle: "123 Main Street #4B",
      address: "123 Main Street, New York, NY 10001",
      unit: "4B",
      city: "New York",
      neighborhood: "Chelsea",
      latitude: 40.7465,
      longitude: -74.0014,
      price: 4_800,
      bedrooms: 2,
      bathrooms: 1.5,
      squareFeet: 920,
      availableDate: "Aug 15",
      imageURL: "https://photos.example.com/cover.jpg",
      summary: "Bright two-bedroom close to the train.",
      amenities: ["pet friendly", "free laundry"],
      modelInsights: [
        HomeboardListingInsight(
          category: "interior",
          label: "Double vanity",
          sentiment: 0.7,
          confidence: 0.91,
          evidence: "double-sink bathroom vanity"
        )
      ],
      listingScope: "unit",
      extractionConfidence: "high"
    )

    let data = try JSONEncoder().encode(capture)
    let restored = try JSONDecoder().decode(
      HomeboardSharedImportStore.PendingImport.self,
      from: data
    )

    XCTAssertEqual(restored.sourceName, "Zillow")
    XCTAssertEqual(restored.unit, "4B")
    XCTAssertEqual(restored.price, 4_800)
    XCTAssertEqual(restored.bathrooms, 1.5)
    XCTAssertEqual(try XCTUnwrap(restored.latitude), 40.7465, accuracy: 0.000_001)
    XCTAssertEqual(try XCTUnwrap(restored.longitude), -74.0014, accuracy: 0.000_001)
    XCTAssertEqual(restored.squareFeet, 920)
    XCTAssertEqual(restored.availableDate, "Aug 15")
    XCTAssertEqual(restored.amenities, ["pet friendly", "free laundry"])
    XCTAssertEqual(restored.modelInsights.first?.label, "Double vanity")
    XCTAssertEqual(restored.extractionConfidence, "high")
  }

  func testOlderURLOnlyCaptureStillDecodes() throws {
    let data = Data(
      #"{"url":"https://example.com/listing","boardId":"board-1","createdAt":0}"#.utf8
    )
    let restored = try JSONDecoder().decode(
      HomeboardSharedImportStore.PendingImport.self,
      from: data
    )

    XCTAssertEqual(restored.url, "https://example.com/listing")
    XCTAssertEqual(restored.boardId, "board-1")
    XCTAssertNil(restored.price)
    XCTAssertNil(restored.latitude)
    XCTAssertNil(restored.longitude)
    XCTAssertTrue(restored.modelInsights.isEmpty)
  }

  func testListingIntelligenceKeepsBuildingUnitsSeparate() async {
    let evidence = """
      219 Kent Avenue
      Unit 2A · $4,800 · 2 beds · 2 baths
      Unit 5C · $5,250 · 3 beds · 2 baths
      """
    let analysis = await HomeboardListingIntelligence.analyze(message: [
      "listingScope": "building",
      "address": "219 Kent Avenue",
      "pageEvidence": evidence,
      "unitOptions": [
        [
          "id": "2A",
          "label": "Unit 2A",
          "unit": "2A",
          "price": 4_800,
          "bedrooms": 2,
          "bathrooms": 2
        ],
        [
          "id": "5C",
          "label": "Unit 5C",
          "unit": "5C",
          "price": 5_250,
          "bedrooms": 3,
          "bathrooms": 2
        ]
      ]
    ], allowSystemModel: false)

    XCTAssertEqual(analysis.scope, "building")
    XCTAssertEqual(analysis.options.count, 2)
    XCTAssertEqual(analysis.options[0].unit, "2A")
    XCTAssertEqual(analysis.options[0].price, 4_800)
    XCTAssertEqual(analysis.options[1].unit, "5C")
    XCTAssertEqual(analysis.options[1].price, 5_250)
  }

  func testSafariSharePipelineFindsTenUnitsFromTwoInitialCandidates() async {
    let evidence = "Available units\nAll (10)\n" + (1...10).map { index in
      "\(index)A\n2 beds, 1 bath\n850\nNow\n$\(3000 + (index - 1) * 100)"
    }.joined(separator: "\n")
    let scan = await HomeboardListingIntelligence.analyzeWithOneRescan(message: [
      "listingScope": "building",
      "address": "123 Main Street",
      "availabilityPageEvidence": evidence,
      "semanticPageEvidence": evidence,
      "secondaryPageEvidence": evidence,
      "unitOptions": [
        ["unit": "1A", "label": "1A", "price": 3000, "bedrooms": 2, "bathrooms": 1],
        ["unit": "2A", "label": "2A", "price": 3100, "bedrooms": 2, "bathrooms": 1]
      ]
    ], allowSystemModel: false)
    XCTAssertEqual(scan.analysis.options.map(\.unit), (1...10).map { "\($0)A" })
    XCTAssertEqual(scan.analysis.options.map(\.price), (0..<10).map { Double(3000 + $0 * 100) })
    XCTAssertTrue(scan.analysis.options.allSatisfy { $0.bedrooms == 2 && $0.bathrooms == 1 && $0.squareFeet == 850 })
  }

  func testSafariSharePipelineRejectsExtraCandidatesAndUsesEachRowsPrice() async {
    let evidence = "1A\n2 beds, 1 bath\n850\nNow\n$3000\n2A\n2 beds, 1 bath\n850\nNow\n$3100"
    let candidates = (1...5).map { index -> [String: Any] in
      ["unit": "\(index)A", "label": "\(index)A", "price": 3100, "bedrooms": 2, "bathrooms": 1]
    }
    let scan = await HomeboardListingIntelligence.analyzeWithOneRescan(message: [
      "listingScope": "building", "address": "123 Main Street",
      "availabilityPageEvidence": evidence,
      "pageEvidence": "Recommended unit 3A 2 beds 1 bath $3100. Unavailable unit 4A 2 beds 1 bath $3100. Unit 5A 2 beds 1 bath $3100",
      "unitOptions": candidates
    ], allowSystemModel: false)
    XCTAssertEqual(scan.analysis.options.map(\.unit), ["1A", "2A"])
    XCTAssertEqual(scan.analysis.options.map(\.price), [3000, 3100])
  }

  func testSafariEmptyAvailabilityRejectsCandidatesFromGeneralPageCopy() async {
    let scan = await HomeboardListingIntelligence.analyzeWithOneRescan(message: [
      "listingScope": "building", "address": "123 Main Street",
      "availabilityPageEvidence": "", "structuredUnitEvidence": "",
      "pageEvidence": "Unit 3A 2 beds 1 bath $3100",
      "unitOptions": [["unit": "3A", "label": "3A", "price": 3100, "bedrooms": 2, "bathrooms": 1]]
    ], allowSystemModel: false)
    XCTAssertTrue(scan.analysis.options.isEmpty)
  }

  func testPartialBuildingOptionsStillRequestResolution() async {
    let evidence = "Available units\nAll (10)\n1A\n2 beds, 1 bath\n850\nNow\n$3000"
    let message: [String: Any] = ["listingScope": "building", "address": "123 Main Street", "availabilityPageEvidence": evidence]
    let analysis = await HomeboardListingIntelligence.analyze(message: message, allowSystemModel: false)
    XCTAssertEqual(analysis.options.count, 1)
    let plan = HomeboardListingIntelligence.systemModelResolutionPlan(message: message, facts: analysis.facts, options: analysis.options)
    XCTAssertTrue(plan.fields.contains("options"))
  }

  func testSafariGesturePracticeRequiresLeftRightThenDown() {
    var step = SafariGesturePracticeStep.swipeLeft
    step.record(.down)
    step.record(.right)
    XCTAssertEqual(step, .swipeLeft)
    step.record(.left)
    XCTAssertEqual(step, .swipeRight)
    step.record(.down)
    XCTAssertEqual(step, .swipeRight)
    step.record(.right)
    XCTAssertEqual(step, .swipeDown)
    step.record(.left)
    XCTAssertEqual(step, .swipeDown)
    step.record(.down)
    XCTAssertEqual(step, .complete)
  }

  func testListingIntelligenceParsesZillowStyleAvailabilityRows() async {
    let evidence = """
      Unit
      Sqft
      Avail.
      Base rent
      1923
      Studio, 1 ba
      392
      Oct 13
      $2,232
      807
      Studio, 1 ba
      422
      Aug 11
      $2,403
      607
      Studio, 1 ba
      422
      Now
      $2,403
      1806
      Studio, 1 ba
      437
      Now
      $2,488
      506
      Studio, 1 ba
      437
      Aug 25
      $2,488
      """
    let analysis = await HomeboardListingIntelligence.analyze(message: [
      "listingScope": "building",
      "address": "Example apartment building",
      "pageEvidence": evidence
    ], allowSystemModel: false)

    XCTAssertEqual(analysis.scope, "building")
    XCTAssertEqual(analysis.options.map(\.unit), ["1923", "807", "607", "1806", "506"])
    XCTAssertEqual(analysis.options[0].bedrooms, 0)
    XCTAssertEqual(analysis.options[0].bathrooms, 1)
    XCTAssertEqual(analysis.options[0].squareFeet, 392)
    XCTAssertEqual(analysis.options[0].availableDate, "Oct 13")
    XCTAssertEqual(analysis.options[0].price, 2_232)
    XCTAssertEqual(analysis.options[2].availableDate, "Now")
    XCTAssertEqual(analysis.options[4].price, 2_488)
  }

  func testBuildingAddressIsSharedWithoutBorrowingFactsAcrossUnitRows() async {
    let analysis = await HomeboardListingIntelligence.analyze(message: [
      "listingScope": "building",
      "pageTitle": "The Junction Apartments",
      "sharedPageEvidence": """
        The Junction Apartments
        300 Main Street, Jersey City, NJ 07302
        """,
      "pageEvidence": """
        Unit
        Sqft
        Avail.
        Base rent
        1A
        Studio, 1 ba
        405
        Now
        2B
        1 bed, 1 ba
        710
        Aug 15
        $2,650
        """
    ], allowSystemModel: false)

    XCTAssertEqual(analysis.scope, "building")
    XCTAssertEqual(analysis.facts.address, "300 Main Street, Jersey City, NJ 07302")
    XCTAssertNil(analysis.facts.unit)
    XCTAssertNil(analysis.facts.price)
    XCTAssertNil(analysis.facts.bedrooms)
    XCTAssertEqual(analysis.options.count, 1)
    XCTAssertEqual(analysis.options[0].unit, "2B")
    XCTAssertEqual(analysis.options[0].price, 2_650)
    XCTAssertEqual(analysis.options[0].squareFeet, 710)
    XCTAssertEqual(analysis.options[0].availableDate, "Aug 15")
  }

  func testAddressRankingPrefersStructuredListingAddressOverNearbyHomes() {
    let address = HomeboardListingIntelligence.bestStreetAddress(from: [
      HomeboardAddressEvidence(
        text: "Similar homes near 88 Wrong Street, Brooklyn, NY 11201",
        source: "addressNode"
      ),
      HomeboardAddressEvidence(
        text: "300 Main Street, Jersey City, NJ 07302",
        source: "jsonld"
      ),
      HomeboardAddressEvidence(
        text: "The Junction | 300 Main Street, Jersey City, NJ 07302",
        source: "title"
      )
    ])

    XCTAssertEqual(address, "300 Main Street, Jersey City, NJ 07302")
  }

  func testAddressRankingUsesAgreementAndKeepsBuildingUnitSeparate() {
    let address = HomeboardListingIntelligence.bestStreetAddress(from: [
      HomeboardAddressEvidence(
        text: "219 Kent Avenue Apt 5C",
        source: "h1"
      ),
      HomeboardAddressEvidence(
        text: "219 Kent Avenue, Brooklyn, NY 11249",
        source: "itemprop"
      ),
      HomeboardAddressEvidence(
        text: "219-Kent-Avenue-5C-Brooklyn-NY-11249",
        source: "canonical"
      )
    ])

    XCTAssertEqual(address, "219 Kent Avenue, Brooklyn, NY 11249")
  }

  func testAddressRankingJoinsStreetAndLocalityAcrossLines() {
    let address = HomeboardListingIntelligence.bestStreetAddress(from: [
      HomeboardAddressEvidence(
        text: """
          625 West 57th Street
          New York, NY 10019
          """,
        source: "addressNode"
      )
    ])

    XCTAssertEqual(address, "625 West 57th Street, New York, NY 10019")
  }

  func testFullAddressEnrichesHigherConfidenceStreetOnlyEvidence() {
    let address = HomeboardListingIntelligence.bestStreetAddress(from: [
      HomeboardAddressEvidence(
        text: "625 West 57th Street",
        source: "itemprop"
      ),
      HomeboardAddressEvidence(
        text: "Rent at 625 West 57th Street, New York, NY 10019",
        source: "title"
      )
    ])

    XCTAssertEqual(address, "625 West 57th Street, New York, NY 10019")
  }

  func testSupportingRecommendationCannotReplacePrimaryListingPrice() async {
    let analysis = await HomeboardListingIntelligence.analyze(message: [
      "primaryPageEvidence": """
        625 West 57th Street, New York, NY 10019
        $4,800 per month · 2 beds · 2 baths
        """,
      "pageEvidence": """
        [PRIMARY]
        625 West 57th Street, New York, NY 10019
        $4,800 per month · 2 beds · 2 baths

        [SUPPORTING]
        Similar homes
        88 Wrong Street
        $2,200 per month · Studio · 1 bath
        """
    ], allowSystemModel: false)

    XCTAssertEqual(analysis.facts.price, 4_800)
    XCTAssertEqual(analysis.facts.bedrooms, 2)
    XCTAssertEqual(analysis.facts.bathrooms, 2)
    XCTAssertEqual(
      analysis.facts.address,
      "625 West 57th Street, New York, NY 10019"
    )
  }

  func testSupportingRecommendationCannotSupplyMissingMainRent() async {
    let analysis = await HomeboardListingIntelligence.analyze(message: [
      "primaryPageEvidence": "625 West 57th Street, New York, NY 10019",
      "pageEvidence": """
        [SUPPORTING]
        Similar homes
        $2,200 per month · Studio · 1 bath
        """
    ], allowSystemModel: false)

    XCTAssertNil(analysis.facts.price)
    XCTAssertNil(analysis.facts.bedrooms)
    XCTAssertNil(analysis.facts.bathrooms)
  }

  func testTrustedPageFactsSupplyRentAndBathroomsBelowFirstViewport() async {
    let analysis = await HomeboardListingIntelligence.analyze(message: [
      "primaryPageEvidence": """
        625 West 57th Street, New York, NY 10019
        """,
      "bedrooms": 2,
      "primaryFactEvidence": """
        Monthly rent $4,800
        Bathrooms: 1.5
        """,
      "semanticPageEvidence": """
        Similar homes
        $2,200 per month
        Studio, 1 bath
        """
    ], allowSystemModel: false)

    XCTAssertEqual(analysis.facts.price, 4_800)
    XCTAssertEqual(analysis.facts.bathrooms, 1.5)
    XCTAssertEqual(analysis.facts.bedrooms, 2)
  }

  func testTrustedBaseRentWithoutDollarSignIsRecognized() async {
    let analysis = await HomeboardListingIntelligence.analyze(message: [
      "primaryFactEvidence": """
        Base rent: 2650
        2 bathrooms
        """
    ], allowSystemModel: false)

    XCTAssertEqual(analysis.facts.price, 2_650)
    XCTAssertEqual(analysis.facts.bathrooms, 2)
  }

  func testBedroomAndBathroomAbbreviationsAreRecognized() async {
    let analysis = await HomeboardListingIntelligence.analyze(message: [
      "primaryFactEvidence": """
        $3,950 per month
        2 bd · 1.5 ba
        """
    ], allowSystemModel: false)

    XCTAssertEqual(analysis.facts.price, 3_950)
    XCTAssertEqual(analysis.facts.bedrooms, 2)
    XCTAssertEqual(analysis.facts.bathrooms, 1.5)
  }

  func testBedroomAbbreviationCanBeReadWithoutAdjacentBathroom() async {
    let analysis = await HomeboardListingIntelligence.analyze(message: [
      "primaryFactEvidence": """
        Bedrooms: 3
        3 bd
        """
    ], allowSystemModel: false)

    XCTAssertEqual(analysis.facts.bedrooms, 3)
  }

  func testSelectiveSystemModelTargetsInsightsForCompleteListing() {
    let facts = HomeboardListingFacts(
      address: "625 West 57th Street, New York, NY 10019",
      unit: "4B",
      city: "New York",
      neighborhood: "Hell's Kitchen",
      price: 4_800,
      bedrooms: 2,
      bathrooms: 2,
      squareFeet: 900,
      imageURL: nil,
      summary: nil,
      amenities: []
    )
    let plan = HomeboardListingIntelligence.systemModelResolutionPlan(
      message: [
        "listingScope": "unit",
        "primaryPageEvidence": """
          625 West 57th Street, New York, NY 10019
          Unit 4B · $4,800 per month · 2 bd · 2 ba
          """
      ],
      facts: facts,
      options: []
    )

    XCTAssertTrue(plan.shouldRun)
    XCTAssertEqual(plan.fields, ["insights"])
  }

  func testSelectiveSystemModelTargetsMissingAndConflictingFields() {
    let facts = HomeboardListingFacts(
      address: "625 West 57th Street, New York, NY 10019",
      unit: "4B",
      city: "New York",
      neighborhood: nil,
      price: 4_800,
      bedrooms: 2,
      bathrooms: nil,
      squareFeet: nil,
      imageURL: nil,
      summary: nil,
      amenities: []
    )
    let plan = HomeboardListingIntelligence.systemModelResolutionPlan(
      message: [
        "listingScope": "unit",
        "primaryPageEvidence": """
          625 West 57th Street, New York, NY 10019
          Unit 4B · $4,800 per month · 2 bd
          Rent: $5,100 · 3 bd · 1.5 ba
          """
      ],
      facts: facts,
      options: []
    )

    XCTAssertTrue(plan.shouldRun)
    XCTAssertTrue(plan.fields.contains("price"))
    XCTAssertTrue(plan.fields.contains("bedrooms"))
    XCTAssertTrue(plan.fields.contains("bathrooms"))
  }

  func testResolvedBuildingOptionsDoNotTriggerCoreFieldModelPass() {
    let facts = HomeboardListingFacts(
      address: "219 Kent Avenue, Brooklyn, NY 11249",
      unit: nil,
      city: "Brooklyn",
      neighborhood: nil,
      price: nil,
      bedrooms: nil,
      bathrooms: nil,
      squareFeet: nil,
      imageURL: nil,
      summary: nil,
      amenities: []
    )
    let option = HomeboardUnitOption(
      id: "3B",
      label: "Unit 3B",
      unit: "3B",
      price: 4_800,
      bedrooms: 3,
      bathrooms: 2,
      squareFeet: 1_100,
      availableDate: nil,
      evidenceSummary: nil
    )
    let plan = HomeboardListingIntelligence.systemModelResolutionPlan(
      message: [
        "listingScope": "building",
        "primaryPageEvidence": "Unit 3B · $4,800 · 3 bd · 2 ba"
      ],
      facts: facts,
      options: [option]
    )

    XCTAssertEqual(plan.fields, ["insights"])
  }

  func testAddressComponentsCompleteAStreetOnlyCapture() async {
    let analysis = await HomeboardListingIntelligence.analyze(message: [
      "address": "625 West 57th Street",
      "city": "New York",
      "region": "NY",
      "postalCode": "10019"
    ], allowSystemModel: false)

    XCTAssertEqual(
      analysis.facts.address,
      "625 West 57th Street, New York, NY 10019"
    )
  }

  func testAddressCompositionAddsPostalCodeToCityAndStateAddress() {
    XCTAssertEqual(
      HomeboardListingIntelligence.composedAddress(
        "625 West 57th Street, New York, NY",
        city: "New York",
        region: "NY",
        postalCode: "10019"
      ),
      "625 West 57th Street, New York, NY 10019"
    )
  }

  func testListingIntelligenceRejectsOptionMissingFromEvidence() async {
    let analysis = await HomeboardListingIntelligence.analyze(message: [
      "listingScope": "building",
      "address": "219 Kent Avenue",
      "pageEvidence": "Unit 2A · $4,800 · 2 beds · 2 baths",
      "unitOptions": [
        [
          "id": "9Z",
          "label": "Unit 9Z",
          "unit": "9Z",
          "price": 9_999,
          "bedrooms": 4,
          "bathrooms": 4
        ]
      ]
    ], allowSystemModel: false)

    XCTAssertTrue(analysis.options.isEmpty)
  }

  func testListingIntelligenceAsksForOnlyUnresolvedFacts() async {
    let analysis = await HomeboardListingIntelligence.analyze(message: [
      "listingScope": "unit",
      "address": "123 Main Street",
      "unit": "4B",
      "pageEvidence": "123 Main Street Unit 4B"
    ], allowSystemModel: false)

    XCTAssertEqual(
      analysis.message,
      "We weren’t able to figure this listing out. Would you mind filling in a few blanks?"
    )
    XCTAssertEqual(
      Set(analysis.missingFields),
      Set(["monthly rent", "bedrooms", "bathrooms"])
    )
  }

  func testListingIntelligenceAllowsMissingUnitAndFindsPositiveAmenities() async {
    let analysis = await HomeboardListingIntelligence.analyze(message: [
      "listingScope": "unit",
      "address": "123 Main Street",
      "price": 3_200,
      "bedrooms": 2,
      "bathrooms": 1,
      "pageEvidence": """
        123 Main Street
        $3,200 per month · 2 beds · 1 bath
        Pet friendly with free laundry and a dishwasher.
        """
    ], allowSystemModel: false)

    XCTAssertTrue(analysis.missingFields.isEmpty)
    XCTAssertNil(analysis.facts.unit)
    XCTAssertEqual(
      Set(analysis.facts.amenities),
      Set(["pet friendly", "free laundry", "dishwasher"])
    )
  }

  func testListingIntelligenceDoesNotPromoteNegatedAmenities() async {
    let analysis = await HomeboardListingIntelligence.analyze(message: [
      "pageEvidence": "No pets allowed. No dishwasher. Paid laundry is available."
    ], allowSystemModel: false)

    XCTAssertFalse(analysis.facts.amenities.contains("pet friendly"))
    XCTAssertFalse(analysis.facts.amenities.contains("dishwasher"))
    XCTAssertFalse(analysis.facts.amenities.contains("free laundry"))
  }

  func testMissingCoreFieldsTriggerOneSecondaryScan() async {
    let result = await HomeboardListingIntelligence.analyzeWithOneRescan(
      message: [
        "address": "219 Kent Avenue",
        "city": "Brooklyn",
        "region": "NY",
        "postalCode": "11249",
        "secondaryPageEvidence": "$4,800 per month · 3 bd · 2 ba"
      ],
      allowSystemModel: false
    )

    XCTAssertTrue(result.performedRescan)
    XCTAssertEqual(
      Set(result.initialMissingFields),
      Set(["monthly rent", "bedrooms", "bathrooms"])
    )
    XCTAssertTrue(result.analysis.missingFields.isEmpty)
    XCTAssertEqual(result.analysis.facts.price, 4_800)
    XCTAssertEqual(result.analysis.facts.bedrooms, 3)
    XCTAssertEqual(result.analysis.facts.bathrooms, 2)
  }

  func testSecondaryScanReportsFieldsThatRemainMissing() async {
    let result = await HomeboardListingIntelligence.analyzeWithOneRescan(
      message: [
        "address": "219 Kent Avenue",
        "price": 4_800,
        "bedrooms": 3,
        "secondaryPageEvidence": "Monthly rent $4,800. Three bedrooms."
      ],
      allowSystemModel: false
    )

    XCTAssertTrue(result.performedRescan)
    XCTAssertEqual(result.initialMissingFields, ["bathrooms"])
    XCTAssertEqual(result.analysis.missingFields, ["bathrooms"])
    XCTAssertEqual(
      result.analysis.message,
      "Homeboard took a second look. Still missing: bathrooms."
    )
  }

  func testCompleteFirstScanSkipsSecondaryScan() async {
    let result = await HomeboardListingIntelligence.analyzeWithOneRescan(
      message: [
        "address": "219 Kent Avenue",
        "price": 4_800,
        "bedrooms": 3,
        "bathrooms": 2,
        "secondaryPageEvidence": "This should not be needed."
      ],
      allowSystemModel: false
    )

    XCTAssertFalse(result.performedRescan)
    XCTAssertTrue(result.initialMissingFields.isEmpty)
    XCTAssertTrue(result.analysis.missingFields.isEmpty)
  }

  func testShareTriggeredImportWaitsForReviewEvenWhenFactsAreComplete() {
    let pending = HomeboardSharedImportStore.PendingImport(
      url: "https://example.com/listing/3b",
      address: "219 Kent Avenue, Brooklyn, NY 11249",
      price: 4_800,
      bedrooms: 3,
      bathrooms: 2,
      extractionConfidence: "needs-review"
    )

    XCTAssertTrue(pending.requiresReview)
  }

  @MainActor
  func testRemoveListingUsesServerBoardWhenLocalOverlayIsEmpty() {
    let previousState = isolateAppModelPersistence()
    defer { restoreAppModelPersistence(previousState) }

    let listing = ListingPreview(
      id: "board-listing-1",
      listingId: "listing-1",
      title: "625 West 57th Street",
      location: "New York, NY 10019",
      priceLine: "$4,800",
      commuteLine: "Compare routes",
      summary: "Sample",
      fitLabel: "Shortlisted",
      highlights: [],
      openRisks: []
    )
    let model = AppModel()
    model.authSession = nil
    model.board = .empty
    model.board.id = "board-removal-test"
    model.board.shortlist = [listing]
    model.localShortlistsByBoard["board-removal-test"] = []

    model.removeManualListing(id: listing.id)

    XCTAssertTrue(model.board.shortlist.isEmpty)
    XCTAssertEqual(model.boardFeedback, "Listing moved to Recently Deleted.")
    XCTAssertNil(model.boardError)
  }

  @MainActor
  func testLocalListingInsertionAndDeletionSurviveRelaunch() {
    let previousState = isolateAppModelPersistence()
    defer { restoreAppModelPersistence(previousState) }

    let model = AppModel()
    model.authSession = nil
    model.board = .empty
    model.board.id = "local-persistence-test"
    model.addManualListing(
      title: "1 Meadowlands Parkway, Secaucus, NJ 07094",
      location: "Secaucus, NJ 07094",
      priceLine: "$2,750 / month",
      commuteLine: "Compare routes",
      summary: "Saved from Safari",
      fitLabel: "New",
      sourceURL: "https://www.zillow.com/example",
      unit: "4B",
      bedrooms: "2",
      bathrooms: "2"
    )

    let restoredAfterInsert = AppModel()
    XCTAssertEqual(restoredAfterInsert.board.shortlist.count, 1)
    XCTAssertEqual(restoredAfterInsert.board.shortlist.first?.unit, "4B")

    model.addManualListing(
      title: "1 Meadowlands Parkway, Secaucus, NJ 07094",
      location: "Secaucus, NJ 07094",
      priceLine: "$2,750 / month",
      commuteLine: "Compare routes",
      summary: "Duplicate",
      fitLabel: "New",
      sourceURL: "https://www.zillow.com/example",
      unit: "4B",
      bedrooms: "2",
      bathrooms: "2"
    )
    XCTAssertEqual(model.board.shortlist.count, 1)

    let listingID = try? XCTUnwrap(model.board.shortlist.first?.id)
    if let listingID { model.removeManualListing(id: listingID) }
    let restoredAfterDelete = AppModel()
    XCTAssertTrue(restoredAfterDelete.board.shortlist.isEmpty)
  }

  @MainActor
  func testAppModelInitWithExistingLocalBoardsDoesNotTriggerExclusivityViolation() {
    let previousState = isolateAppModelPersistence()
    defer { restoreAppModelPersistence(previousState) }

    let model = AppModel()
    var sampleBoard = MobileBoard.empty
    sampleBoard.id = "local-exclusivity-test"
    sampleBoard.recentlyDeleted = [
      ListingPreview(
        id: "del-1",
        title: "Deleted Listing",
        location: "NYC",
        priceLine: "$2,000",
        commuteLine: "15 min",
        summary: "test",
        fitLabel: "test",
        highlights: [],
        openRisks: [],
        deletedAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-10 * 24 * 60 * 60))
      )
    ]
    model.localBoardsById["local-exclusivity-test"] = sampleBoard
    model.persist()

    let reinitialized = AppModel()
    XCTAssertNotNil(reinitialized.localBoardsById["local-exclusivity-test"])
    XCTAssertTrue(reinitialized.localBoardsById["local-exclusivity-test"]?.recentlyDeleted?.isEmpty ?? false)
  }

  private func isolateAppModelPersistence() -> [(key: String, data: Data?)] {
    let defaults = UserDefaults.standard
    let previousState = appModelPersistenceKeys.map { key in
      (key: key, data: defaults.data(forKey: key))
    }
    appModelPersistenceKeys.forEach(defaults.removeObject(forKey:))
    return previousState
  }

  private func restoreAppModelPersistence(_ previousState: [(key: String, data: Data?)]) {
    let defaults = UserDefaults.standard
    for record in previousState {
      if let data = record.data {
        defaults.set(data, forKey: record.key)
      } else {
        defaults.removeObject(forKey: record.key)
      }
    }
  }

  func testSharedListingActiveOfferDetectionAndScaling() {
    // 1 month free
    let offer1 = SharedListingActiveOffer.detect(
      highlights: ["1 month free on 12-month lease"],
      summary: "",
      fitLabel: "",
      priceLine: "$3,000",
      amenities: [],
      title: "Nice apartment"
    )
    XCTAssertNotNil(offer1)
    XCTAssertEqual(offer1?.bonusPoints, 10)
    XCTAssertEqual(offer1?.title, "1 Month Free Special")
    XCTAssertEqual(offer1?.badgeLabel, "1 Mo Free")

    // 2 months free
    let offer2 = SharedListingActiveOffer.detect(
      highlights: [],
      summary: "Move in now and receive 2 months free concession",
      fitLabel: "",
      priceLine: "$4,000",
      amenities: [],
      title: "Modern 2BR"
    )
    XCTAssertNotNil(offer2)
    XCTAssertEqual(offer2?.bonusPoints, 18)
    XCTAssertEqual(offer2?.title, "2 Months Free Special")

    // No broker fee
    let offerNoFee = SharedListingActiveOffer.detect(
      highlights: [],
      summary: "",
      fitLabel: "",
      priceLine: "$2,800",
      amenities: ["No broker fee", "Elevator"],
      title: "Spacious studio"
    )
    XCTAssertNotNil(offerNoFee)
    XCTAssertEqual(offerNoFee?.bonusPoints, 8)
    XCTAssertEqual(offerNoFee?.title, "No Broker Fee")

    // Cash credit $1500
    let offerCredit = SharedListingActiveOffer.detect(
      highlights: ["$1,500 move-in bonus for immediate move-ins"],
      summary: "",
      fitLabel: "",
      priceLine: "$3,500",
      amenities: [],
      title: "Luxury unit"
    )
    XCTAssertNotNil(offerCredit)
    XCTAssertEqual(offerCredit?.bonusPoints, 8)

    // Waived deposit
    let offerDeposit = SharedListingActiveOffer.detect(
      highlights: [],
      summary: "Zero deposit required on approved credit",
      fitLabel: "",
      priceLine: "$2,500",
      amenities: [],
      title: "Cozy 1BR"
    )
    XCTAssertNotNil(offerDeposit)
    XCTAssertEqual(offerDeposit?.bonusPoints, 5)

    // Stacking: 1 month free + no broker fee -> 10 + 8 = 18 pts
    let offerStacked = SharedListingActiveOffer.detect(
      highlights: ["1 month free", "No fee"],
      summary: "",
      fitLabel: "",
      priceLine: "$3,200",
      amenities: [],
      title: "Great deal"
    )
    XCTAssertNotNil(offerStacked)
    XCTAssertEqual(offerStacked?.bonusPoints, 18)
    XCTAssertEqual(offerStacked?.title, "1 Month Free + No Broker Fee")

    // Cap at 25 points maximum
    let offerCapped = SharedListingActiveOffer.detect(
      highlights: ["3 months free", "No broker fee", "$2,000 move-in credit"],
      summary: "",
      fitLabel: "",
      priceLine: "$5,000",
      amenities: [],
      title: "Penthouse"
    )
    XCTAssertNotNil(offerCapped)
    XCTAssertEqual(offerCapped?.bonusPoints, 25)
  }

  func testSharedComparisonMathOfferBonusAndPriceAdjustment() {
    let offer = SharedListingActiveOffer(kinds: [.monthsFree(count: 1.0)], rawEvidence: "1 month free")
    let bonus = SharedComparisonMath.offerBonusPoints(for: offer)
    XCTAssertEqual(bonus, 10)

    // Base score 75 boosted by 10 points -> 85
    let adjusted = SharedComparisonMath.adjustedPriceScore(baseScore: 75, bonusPoints: bonus)
    XCTAssertEqual(adjusted, 85)

    // Score clamped at 100
    let clamped = SharedComparisonMath.adjustedPriceScore(baseScore: 96, bonusPoints: bonus)
    XCTAssertEqual(clamped, 100)
  }

  func testListingPreviewActiveOfferIntegration() {
    let listing = ListingPreview(
      id: "test-offer",
      title: "Offer listing",
      location: "New York",
      priceLine: "$3,000",
      commuteLine: "20 min",
      summary: "Sample summary",
      fitLabel: "Great fit",
      highlights: ["1 month free on 12-month lease"],
      openRisks: []
    )
    XCTAssertNotNil(listing.activeOffer)
    XCTAssertEqual(listing.activeOffer?.bonusPoints, 10)
    XCTAssertEqual(listing.activeOffer?.badgeLabel, "1 Mo Free")
  }

  private func makeTestModel(
    userID: String,
    boardID: String,
    token: String = "wallet-token"
  ) -> AppModel {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockBoardURLProtocol.self]
    let model = AppModel(
      api: HomeboardAPI(session: URLSession(configuration: configuration))
    )
    model.authSession = NativeAuthSession(
      accessToken: token,
      refreshToken: "wallet-refresh",
      userId: userID,
      email: "\(userID)@example.com",
      displayName: "Wallet User"
    )
    model.board = .empty
    model.board.id = boardID
    return model
  }

  private func makeExpenseTestModel(boardID: String) -> AppModel {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockBoardURLProtocol.self]
    let model = AppModel(
      api: HomeboardAPI(session: URLSession(configuration: configuration))
    )
    model.authSession = NativeAuthSession(
      accessToken: "expense-token",
      refreshToken: "expense-refresh",
      userId: "user-a",
      email: "user-a@example.com",
      displayName: "User A"
    )
    model.board = .empty
    model.board.id = boardID
    return model
  }

  private func assertAmountFailure(
    _ value: String,
    equals expected: FinanceAmountValidationError,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    switch FinanceAmountParser.cents(from: value) {
    case .success(let cents):
      XCTFail("Expected \(value) to fail, got \(cents) cents", file: file, line: line)
    case .failure(let error):
      XCTAssertEqual(error, expected, file: file, line: line)
    }
  }

  private func assertAmountRejected(
    _ value: String,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    if case .success(let cents) = FinanceAmountParser.cents(from: value) {
      XCTFail("Expected \(value) to fail, got \(cents) cents", file: file, line: line)
    }
  }

  private static func expenseLedgerJSON(totalCents: Int, entryID: String) -> String {
    """
    {
      "totalCents": \(totalCents),
      "splitMode": "equal",
      "expenses": [{
        "id": "\(entryID)",
        "description": "Application fee",
        "category": "application_fee",
        "amountCents": \(totalCents),
        "paidAt": "2026-10-19T12:00:00.000Z",
        "paidByUserId": "user-a",
        "paidByName": "User A"
      }],
      "balances": [{
        "userId": "user-a",
        "name": "User A",
        "paidCents": \(totalCents),
        "owedCents": \(totalCents),
        "balanceCents": 0
      }]
    }
    """
  }

  func testBuiltShareExtensionActivationRulesMatchURLAndPlainTextContract() throws {
    let rules = try builtExtensionActivationRules()
    XCTAssertEqual(Set(rules.values).count, 1)

    // Safari listing page shares contain public.url.
    let urlItem = NSExtensionItem()
    urlItem.attachments = [
      NSItemProvider(item: NSURL(string: "https://www.zillow.com/homedetails/123_zpid/")!, typeIdentifier: "public.url")
    ]

    // Notes text shares contain public.plain-text whether or not they include a URL.
    let textItem = NSExtensionItem()
    textItem.attachments = [
      NSItemProvider(item: "Check this out: https://www.zillow.com/homedetails/123" as NSString, typeIdentifier: "public.plain-text")
    ]

    let urlFreeTextItem = NSExtensionItem()
    urlFreeTextItem.attachments = [
      NSItemProvider(item: "A listing to look up later" as NSString, typeIdentifier: "public.plain-text")
    ]

    // UTF-8 plain text also conforms to public.plain-text
    let utf8TextItem = NSExtensionItem()
    utf8TextItem.attachments = [
      NSItemProvider(item: "Check this out: https://www.zillow.com/homedetails/123" as NSString, typeIdentifier: "public.utf8-plain-text")
    ]

    // Photos share alone contains public.jpeg or public.image, but no URL or plain text.
    let photoItem = NSExtensionItem()
    photoItem.attachments = [
      NSItemProvider(item: NSData(), typeIdentifier: "public.jpeg")
    ]

    let genericImageItem = NSExtensionItem()
    genericImageItem.attachments = [
      NSItemProvider(item: NSData(), typeIdentifier: "public.image")
    ]

    // Other media has no URL or plain-text attachment.
    let movieItem = NSExtensionItem()
    movieItem.attachments = [
      NSItemProvider(item: NSData(), typeIdentifier: "public.movie")
    ]

    let emptyAttachmentsItem = NSExtensionItem()
    emptyAttachmentsItem.attachments = []

    for (extensionName, rule) in rules {
      XCTAssertTrue(rule.contains("SUBQUERY"), extensionName)
      XCTAssertTrue(rule.contains("public.url"), extensionName)
      XCTAssertTrue(rule.contains("public.plain-text"), extensionName)
      XCTAssertFalse(rule.contains(["TRUE", "PREDICATE"].joined()), extensionName)

      let predicate = NSPredicate(format: rule)
      XCTAssertTrue(predicate.evaluate(with: ["extensionItems": [urlItem]]), extensionName)
      XCTAssertTrue(predicate.evaluate(with: ["extensionItems": [textItem]]), extensionName)
      XCTAssertTrue(predicate.evaluate(with: ["extensionItems": [urlFreeTextItem]]), extensionName)
      XCTAssertTrue(predicate.evaluate(with: ["extensionItems": [utf8TextItem]]), extensionName)
      XCTAssertFalse(predicate.evaluate(with: ["extensionItems": [photoItem]]), extensionName)
      XCTAssertFalse(predicate.evaluate(with: ["extensionItems": [genericImageItem]]), extensionName)
      XCTAssertFalse(predicate.evaluate(with: ["extensionItems": [movieItem]]), extensionName)
      XCTAssertFalse(predicate.evaluate(with: ["extensionItems": []]), extensionName)
      XCTAssertFalse(predicate.evaluate(with: ["extensionItems": [emptyAttachmentsItem]]), extensionName)
    }
  }

  private func builtExtensionActivationRules() throws -> [String: String] {
    var candidateURL = Bundle(for: type(of: self)).bundleURL
    var hostAppURL: URL?

    while candidateURL.path != "/" {
      if candidateURL.pathExtension == "app" {
        hostAppURL = candidateURL
        break
      }
      candidateURL.deleteLastPathComponent()
    }

    let appURL = try XCTUnwrap(hostAppURL, "Could not locate the built HomeboardNative.app from the test bundle")
    let plugInsURL = appURL.appendingPathComponent("PlugIns", isDirectory: true)
    let extensionNames = ["HomeboardShareExtension", "HomeboardActionExtension"]

    return try Dictionary(uniqueKeysWithValues: extensionNames.map { extensionName in
      let bundleURL = plugInsURL.appendingPathComponent("\(extensionName).appex", isDirectory: true)
      let bundle = try XCTUnwrap(Bundle(url: bundleURL), "Missing built \(extensionName).appex")
      let extensionDictionary = try XCTUnwrap(bundle.infoDictionary?["NSExtension"] as? [String: Any])
      let attributes = try XCTUnwrap(extensionDictionary["NSExtensionAttributes"] as? [String: Any])
      let rule = try XCTUnwrap(attributes["NSExtensionActivationRule"] as? String)
      return (extensionName, rule)
    })
  }

}

private final class MockBoardURLProtocol: URLProtocol {
  struct Stub {
    var status: Int
    var body: String
    var delay: TimeInterval = 0
  }

  static var response: (URLRequest) -> Stub = { _ in
    Stub(status: 500, body: #"{"error":"Missing test stub"}"#)
  }

  static func bodyData(for request: URLRequest) -> Data {
    if let body = request.httpBody { return body }
    guard let stream = request.httpBodyStream else { return Data() }
    stream.open()
    defer { stream.close() }
    var result = Data()
    var buffer = [UInt8](repeating: 0, count: 4_096)
    while true {
      let count = stream.read(&buffer, maxLength: buffer.count)
      guard count > 0 else { break }
      result.append(buffer, count: count)
    }
    return result
  }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    let stub = Self.response(request)
    let complete = { [weak self] in
      guard let self, let url = request.url else { return }
      let response = HTTPURLResponse(
        url: url,
        statusCode: stub.status,
        httpVersion: "HTTP/1.1",
        headerFields: ["Content-Type": "application/json"]
      )!
      client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: Data(stub.body.utf8))
      client?.urlProtocolDidFinishLoading(self)
    }
    if stub.delay > 0 {
      DispatchQueue.global().asyncAfter(deadline: .now() + stub.delay, execute: complete)
    } else {
      complete()
    }
  }

  override func stopLoading() {}
}
