import Foundation
import Observation
import Security
import AuthenticationServices
import UIKit

extension AppModel {
  func finishOnboarding() async {
    guard !isOnboardingLoading else { return }
    onboardingError = nil

    guard let session = authSession else {
      onboardingError = "Sign in again before creating the shared board."
      return
    }
    let requestEpoch = sessionEpoch

    flushOnboardingDraft()
    let creationRequestId = onboardingCreationRequestId ?? UUID().uuidString
    onboardingCreationRequestId = creationRequestId
    persist()
    isOnboardingLoading = true
    defer {
      isOnboardingLoading = false
      persist()
    }

    do {
      let response: MobileOnboardingConfirmResponse
      do {
        response = try await api.confirmOnboarding(
          accessToken: session.accessToken,
          profile: profile,
          creationRequestId: creationRequestId
        )
      } catch HomeboardAPIError.unauthorized {
        let refreshed = try await api.refreshSession(refreshToken: session.refreshToken)
        guard requestEpoch == sessionEpoch, authSession?.userId == session.userId else { return }
        authSession = refreshed
        NativeAuthSessionStore.save(refreshed)
        response = try await api.confirmOnboarding(
          accessToken: refreshed.accessToken,
          profile: profile,
          creationRequestId: creationRequestId
        )
      }
      guard requestEpoch == sessionEpoch, authSession?.userId == session.userId else { return }
      applyOnboardingConfirmation(response)
    } catch {
      guard requestEpoch == sessionEpoch, authSession?.userId == session.userId else { return }
      onboardingError = "\(readable(error)) Your answers are saved. Tap below to try again."
    }
  }

  func syncBoardFromProfile() {
    board = buildBoard(from: profile)
    applyLocalBoardContributions()
    storeCurrentBoardSnapshot()
    scheduleOnboardingPersistence()
  }

  func saveOnboardingDraft() {
    scheduleOnboardingPersistence()
  }

  func flushOnboardingDraft() {
    onboardingPersistenceTask?.cancel()
    onboardingPersistenceTask = nil
    persist()
  }

  func scheduleOnboardingPersistence() {
    onboardingPersistenceTask?.cancel()
    onboardingPersistenceTask = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 350_000_000)
      guard !Task.isCancelled, let self else { return }
      self.onboardingPersistenceTask = nil
      self.persist()
    }
  }

  func applyOnboardingConfirmation(_ response: MobileOnboardingConfirmResponse) {
    profile = RentalProfile(remote: response.profile)
    board = response.board
    applyLocalBoardContributions()
    storeCurrentBoardSnapshot()
    if let boardId = response.board.id {
      availableBoards = [MobileBoardSummary(
        id: boardId,
        title: response.board.title,
        city: response.board.city,
        createdAt: "",
        updatedAt: ""
      )]
    }
    onboardingCreationRequestId = nil
    UserDefaults.standard.set(
      true,
      forKey: "homeboard.guide.first-listing.pending"
    )
    currentScreen = .board
    boardTab = .board
  }

  func sendOnboardingMessage(_ rawMessage: String) async {
    let message = rawMessage.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !message.isEmpty else { return }

    onboardingError = nil
    onboardingMessages.append(.init(role: .user, content: message))

    guard let session = authSession else {
      processOnboardingLocally(message)
      persist()
      return
    }
    let requestEpoch = sessionEpoch

    isOnboardingLoading = true
    defer {
      isOnboardingLoading = false
      persist()
    }

    do {
      let response = try await api.sendOnboardingTurn(
        accessToken: session.accessToken,
        message: message,
        profile: profile,
        messages: onboardingMessages
      )
      guard requestEpoch == sessionEpoch, authSession?.userId == session.userId else { return }
      profile = RentalProfile(remote: response.profile)
      onboardingMessages.append(.init(remote: response.assistantMessage))
    } catch {
      guard requestEpoch == sessionEpoch, authSession?.userId == session.userId else { return }
      onboardingError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
      processOnboardingLocally(message)
    }
  }

  func processOnboardingLocally(_ message: String) {
    let previousProfile = profile
    var nextProfile = profile

    applyBudget(from: message, into: &nextProfile)
    applyGroupSize(from: message, into: &nextProfile)
    applyLocation(from: message, into: &nextProfile)
    applyMoveInDate(from: message, into: &nextProfile)
    applyCommute(from: message, into: &nextProfile)
    applyBedroomIntent(from: message, into: &nextProfile)
    applyPriorities(from: message, into: &nextProfile)
    applyMustHaves(from: message, into: &nextProfile)
    applyDealbreakers(from: message, into: &nextProfile)
    applyNeighborhoods(from: message, into: &nextProfile)

    profile = normalized(profile: nextProfile)

    let assistantReply = buildOnboardingReply(previous: previousProfile, next: profile)
    onboardingMessages.append(.init(role: .assistant, content: assistantReply))
  }

  func seedOnboardingMessagesIfNeeded() {
    if onboardingMessages.isEmpty {
      onboardingMessages = [
        OnboardingChatMessage(
          role: .assistant,
          content: "Set up your rental search by adding a city, roommates, budget, move-in timing, commute, and neighborhoods."
        )
      ]
    }
  }

  func buildBoard(from profile: RentalProfile) -> MobileBoard {
    let city = profile.city.trimmingCharacters(in: .whitespacesAndNewlines)
    let moveIn = profile.moveInDate.trimmingCharacters(in: .whitespacesAndNewlines)
    let groupSize = profile.groupSize <= 1 ? "1 renter" : "\(profile.groupSize) renters"
    let budgetLine = formattedBudgetLine(min: profile.budgetMin, max: profile.budgetMax)
    let commuteLine: String
    if profile.commuteAccess == "remote" {
      commuteLine = "Works remotely · commute not scored"
    } else if profile.commuteAccess == "skip" {
      commuteLine = "Commute not included"
    } else {
      commuteLine = profile.commuteTarget.isEmpty ? "Commute still flexible" : profile.commuteTarget
    }
    let readinessLine = profile.isBoardReady ? "Board brief ready" : "Profile still in progress"
    let progressLine = profile.isBoardReady
      ? "Core search constraints aligned"
      : "Missing: \(profile.missingFields.joined(separator: ", "))"
    let nextAction = profile.isBoardReady
      ? "Invite the rest of the group, then start comparing live listings against commute, neighborhood, and budget tradeoffs."
      : "Finish the missing profile fields so the board can move from rough preferences into real comparisons."

    let memberCard = MemberPreferenceCard(
      name: profile.name.isEmpty ? (account?.name ?? "You") : profile.name,
      budgetLine: budgetLine,
      commuteDestination: profile.commuteTarget.isEmpty ? nil : profile.commuteTarget,
      commuteAccess: profile.commuteAccess,
      preferredCommuteMinutes: Int(profile.minCommuteMinutes),
      maxCommuteMinutes: Int(profile.maxCommuteMinutes),
      commuteLine: "\(commuteLine)\(profile.minCommuteMinutes.isEmpty || profile.maxCommuteMinutes.isEmpty ? "" : ", ideal \(profile.minCommuteMinutes)–\(profile.maxCommuteMinutes) min")",
      priorities: profile.priorities.isEmpty ? ["commute", "budget"] : profile.priorities,
      dealbreakers: profile.dealbreakers.isEmpty ? ["unclear fees"] : profile.dealbreakers,
      neighborhoods: profile.neighborhoods.isEmpty ? ["Open"] : profile.neighborhoods,
      status: profile.isBoardReady ? "profile complete" : "profile building"
    )

    return MobileBoard(
      id: nil,
      title: city.isEmpty ? "New homeboard" : "\(city) homeboard",
      city: city.isEmpty ? "City still open" : city,
      moveInTimeline: moveIn.isEmpty ? "Move-in still open" : moveIn,
      groupSize: groupSize,
      budgetLine: budgetLine,
      commuteTargets: commuteTargets(from: profile),
      readiness: readinessLine,
      completionLine: progressLine,
      nextBestAction: nextAction,
      inviteCode: "",
      recentActivity: activityFeed(for: profile, member: memberCard),
      chatMessages: [],
      openQuestions: openQuestions(for: profile),
      members: [memberCard],
      shortlist: [],
      invitations: []
    )
  }

  func formattedBudgetLine(min: String, max: String) -> String {
    let trimmedMin = min.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedMax = max.trimmingCharacters(in: .whitespacesAndNewlines)

    if !trimmedMin.isEmpty && !trimmedMax.isEmpty {
      return "$\(trimmedMin)–$\(trimmedMax)"
    }

    if !trimmedMax.isEmpty {
      return "Up to $\(trimmedMax)"
    }

    if !trimmedMin.isEmpty {
      return "From $\(trimmedMin)"
    }

    return "Budget still open"
  }

  func commuteTargets(from profile: RentalProfile) -> [String] {
    let commute = profile.commuteTarget.trimmingCharacters(in: .whitespacesAndNewlines)
    let minMinutes = profile.minCommuteMinutes.trimmingCharacters(in: .whitespacesAndNewlines)
    let maxMinutes = profile.maxCommuteMinutes.trimmingCharacters(in: .whitespacesAndNewlines)

    if commute.isEmpty && minMinutes.isEmpty && maxMinutes.isEmpty {
      return []
    }

    if commute.isEmpty {
      if !minMinutes.isEmpty && !maxMinutes.isEmpty {
        return ["Ideal \(minMinutes)–\(maxMinutes) min"]
      }
      return [maxMinutes.isEmpty ? "At least \(minMinutes) min" : "Max \(maxMinutes) min"]
    }

    if minMinutes.isEmpty || maxMinutes.isEmpty {
      return [commute]
    }

    return ["\(commute) · ideal \(minMinutes)–\(maxMinutes) min"]
  }

  func activityFeed(for profile: RentalProfile, member: MemberPreferenceCard) -> [String] {
    var items: [String] = []

    if !profile.city.isEmpty {
      items.append("\(member.name) anchored the search around \(profile.city).")
    }

    if !profile.moveInDate.isEmpty {
      items.append("The board is targeting a \(profile.moveInDate) move-in.")
    }

    if !member.budgetLine.isEmpty && member.budgetLine != "Budget still open" {
      items.append("Budget was framed around \(member.budgetLine.lowercased()).")
    }

    if !profile.priorities.isEmpty {
      items.append("Top priorities now read: \(profile.priorities.joined(separator: ", ")).")
    }

    if !profile.mustHaves.isEmpty {
      items.append("Must-haves include \(profile.mustHaves.joined(separator: ", ")).")
    }

    return items.isEmpty
      ? ["The board exists, but the group brief still needs real constraints."]
      : items
  }

  func openQuestions(for profile: RentalProfile) -> [String] {
    if !profile.missingFields.isEmpty {
      return profile.missingFields.map { "Still needed: \($0)." }
    }

    var questions: [String] = []

    if profile.neighborhoods.isEmpty {
      questions.append("Which neighborhoods deserve the first serious pass?")
    } else {
      questions.append("Are \(profile.neighborhoods.joined(separator: ", ")) the final neighborhoods, or just the first pass?")
    }

    if profile.commuteTarget.isEmpty {
      questions.append("Whose commute should anchor the search first?")
    } else {
      questions.append("How much extra time is acceptable if the better neighborhood wins?")
    }

    questions.append("Which listings should survive into the first real shortlist?")
    return questions
  }

  func normalized(profile: RentalProfile) -> RentalProfile {
    var next = profile
    next.priorities = dedupe(next.priorities)
    next.mustHaves = dedupe(next.mustHaves)
    next.dealbreakers = dedupe(next.dealbreakers)
    next.neighborhoods = dedupe(next.neighborhoods)
    return next
  }

  func buildOnboardingReply(previous: RentalProfile, next: RentalProfile) -> String {
    let changes = describeChanges(previous: previous, next: next)
    let nextQuestion = nextOnboardingQuestion(for: next)

    if next.isBoardReady {
      let changeLead = changes.isEmpty ? "The board brief is in good shape now." : "\(changes) "
      return "\(changeLead)You’ve given me enough to open the shared board. From there the group can edit constraints, invite people in, and start comparing real listings."
    }

    if changes.isEmpty {
      return nextQuestion
    }

    return "\(changes) \(nextQuestion)"
  }

  func describeChanges(previous: RentalProfile, next: RentalProfile) -> String {
    var changes: [String] = []

    if previous.city != next.city, !next.city.isEmpty {
      changes.append("I’m anchoring the search around \(next.city).")
    }

    if previous.moveInDate != next.moveInDate, !next.moveInDate.isEmpty {
      changes.append("Move-in is reading as \(next.moveInDate).")
    }

    if previous.budgetMax != next.budgetMax || previous.budgetMin != next.budgetMin {
      let budgetLine = formattedBudgetLine(min: next.budgetMin, max: next.budgetMax)
      if budgetLine != "Budget still open" {
        changes.append("Budget is now framed around \(budgetLine.lowercased()).")
      }
    }

    if previous.groupSize != next.groupSize, next.groupSize > 1 {
      changes.append("This sounds like a \(next.groupSize)-person search.")
    }

    if previous.commuteTarget != next.commuteTarget
      || previous.minCommuteMinutes != next.minCommuteMinutes
      || previous.maxCommuteMinutes != next.maxCommuteMinutes {
      if next.commuteTarget.isEmpty {
        // Commute matching was intentionally removed or skipped.
      } else if next.minCommuteMinutes.isEmpty || next.maxCommuteMinutes.isEmpty {
        changes.append("I’ve got the commute anchored around \(next.commuteTarget).")
      } else {
        changes.append("I’ve got the commute anchored around \(next.commuteTarget), with \(next.minCommuteMinutes)–\(next.maxCommuteMinutes) minutes receiving the full commute score.")
      }
    }

    if previous.priorities != next.priorities, !next.priorities.isEmpty {
      changes.append("Top priorities now read \(joinedList(next.priorities)).")
    }

    if previous.mustHaves != next.mustHaves, !next.mustHaves.isEmpty {
      changes.append("Must-haves now include \(joinedList(next.mustHaves)).")
    }

    if previous.dealbreakers != next.dealbreakers, !next.dealbreakers.isEmpty {
      changes.append("Dealbreakers include \(joinedList(next.dealbreakers)).")
    }

    if previous.neighborhoods != next.neighborhoods, !next.neighborhoods.isEmpty {
      changes.append("I’m keeping \(joinedList(next.neighborhoods)) in the first neighborhood pass.")
    }

    return changes.joined(separator: " ")
  }

  func nextOnboardingQuestion(for profile: RentalProfile) -> String {
    if profile.city.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return "What city should this board focus on first?"
    }

    if profile.budgetMax.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return "What monthly budget should I stay under per person?"
    }

    if profile.moveInDate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return "When are you trying to move?"
    }

    if profile.commuteTarget.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && profile.neighborhoods.isEmpty {
      return "What should anchor the search next: a commute target or a few neighborhoods you actually want to live in?"
    }

    if profile.priorities.isEmpty {
      return "What should win tie-breakers once listings start competing: commute, neighborhood, price, space, or amenities?"
    }

    if profile.mustHaves.isEmpty {
      return "What is a real must-have for this group: laundry, natural light, doorman, elevator, parking, or something else?"
    }

    if profile.dealbreakers.isEmpty {
      return "What kills a listing immediately for this group?"
    }

    return "You can keep refining here, or open the board and let the group start working from the shared brief."
  }

  func applyLocation(from message: String, into profile: inout RentalProfile) {
    let lower = message.lowercased()
    let known = [
      "nyc": "New York City",
      "new york city": "New York City",
      "new york": "New York City",
      "brooklyn": "Brooklyn",
      "queens": "Queens",
      "jersey city": "Jersey City",
      "hoboken": "Hoboken",
      "los angeles": "Los Angeles",
      "san francisco": "San Francisco",
      "chicago": "Chicago",
      "boston": "Boston"
    ]

    for (needle, value) in known {
      if lower.contains(needle) {
        profile.city = value
        return
      }
    }
  }

  func applyMoveInDate(from message: String, into profile: inout RentalProfile) {
    let lower = message.lowercased()
    let months = [
      "january", "february", "march", "april", "may", "june",
      "july", "august", "september", "october", "november", "december"
    ]

    if let month = months.first(where: { lower.contains($0) }) {
      profile.moveInDate = month.capitalized
      return
    }

    if lower.contains("asap") {
      profile.moveInDate = "ASAP"
    }
  }

  func applyBudget(from message: String, into profile: inout RentalProfile) {
    let normalized = message.lowercased().replacingOccurrences(of: ",", with: "")

    if let range = firstMatch(in: normalized, pattern: #"\$?(\d+(?:\.\d+)?k?)\s*(?:to|-)\s*\$?(\d+(?:\.\d+)?k?)"#) {
      let min = parseAmount(range[1])
      let max = parseAmount(range[2])
      profile.budgetMin = min
      profile.budgetMax = max
      return
    }

    if let stretch = firstMatch(in: normalized, pattern: #"(?:stretch|maybe|max|max of|up to|ceiling|under|budget of|budget is|stay under)\s*\$?(\d+(?:\.\d+)?k?)"#) {
      let value = parseAmount(stretch[1])
      if normalized.contains("stretch") || normalized.contains("maybe") {
        profile.budgetMax = value
      } else {
        profile.budgetMax = value
      }
      return
    }

    if let plain = firstMatch(in: normalized, pattern: #"\$?(\d+(?:\.\d+)?k?)"#),
       normalized.contains("budget") || normalized.contains("under") || normalized.contains("max") || normalized.contains("per person") {
      profile.budgetMax = parseAmount(plain[1])
    }
  }

  func applyGroupSize(from message: String, into profile: inout RentalProfile) {
    let lower = message.lowercased()

    if lower.contains("with two roommates") {
      profile.groupSize = 3
      return
    }
    if lower.contains("with one roommate") {
      profile.groupSize = 2
      return
    }
    if lower.contains("with three roommates") {
      profile.groupSize = 4
      return
    }

    if let match = firstMatch(in: lower, pattern: #"(?:we are|we're|group of|with)\s*(\d+)"#) {
      profile.groupSize = max(1, Int(match[1]) ?? profile.groupSize)
    }
  }

  func applyCommute(from message: String, into profile: inout RentalProfile) {
    let lower = message.lowercased()

    if let match = firstMatch(in: message, pattern: #"(?i)(?:commuting to|commute to|work in|working in|job in)\s+([A-Za-z ]{2,40})"#) {
      profile.commuteTarget = match[1].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    if let match = firstMatch(in: lower, pattern: #"(\d{1,3})\s*(?:min|mins|minutes)"#) {
      profile.maxCommuteMinutes = match[1]
    }
  }

  func applyPriorities(from message: String, into profile: inout RentalProfile) {
    let lower = message.lowercased()
    let fields = ["commute", "price", "space", "neighborhood", "amenities"]
    for field in fields where lower.contains(field) {
      if lower.contains("priority") || lower.contains("matters most") || lower.contains("care about") || lower.contains("most important") {
        profile.priorities.append(field)
      }
    }
  }

  func applyMustHaves(from message: String, into profile: inout RentalProfile) {
    let lower = message.lowercased()
    let signals = [
      ("laundry", "laundry"),
      ("parking", "parking"),
      ("natural light", "natural light"),
      ("elevator", "elevator"),
      ("doorman", "doorman"),
      ("pet friendly", "pet friendly")
    ]

    for (needle, token) in signals {
      if lower.contains(needle) && (lower.contains("must") || lower.contains("need") || lower.contains("have to")) {
        profile.mustHaves.append(token)
      }
    }
  }

  func applyDealbreakers(from message: String, into profile: inout RentalProfile) {
    let lower = message.lowercased()

    if lower.contains("no broker fee") || lower.contains("broker fee is a dealbreaker") {
      profile.dealbreakers.append("broker fee")
    }
    if lower.contains("over 1600") {
      profile.dealbreakers.append("over $1,600")
    }
    if lower.contains("over 1800") {
      profile.dealbreakers.append("over $1,800")
    }
    if lower.contains("bad train access") || lower.contains("poor train access") {
      profile.dealbreakers.append("bad train access")
    }
  }

  func applyNeighborhoods(from message: String, into profile: inout RentalProfile) {
    let lower = message.lowercased()
    let known = [
      "midtown": "Midtown",
      "williamsburg": "Williamsburg",
      "greenpoint": "Greenpoint",
      "fort greene": "Fort Greene",
      "park slope": "Park Slope",
      "astoria": "Astoria",
      "sunnyside": "Sunnyside",
      "long island city": "Long Island City"
    ]

    for (needle, value) in known where lower.contains(needle) {
      profile.neighborhoods.append(value)
    }
  }

  func applyBedroomIntent(from message: String, into profile: inout RentalProfile) {
    let lower = message.lowercased()
    if lower.contains("2 bed") || lower.contains("2 bedroom") || lower.contains("two bedroom") {
      if !profile.dealbreakers.contains("not enough bedrooms") {
        profile.priorities.append("space")
      }
    }
  }

  func dedupe(_ values: [String]) -> [String] {
    var seen = Set<String>()
    var result: [String] = []
    for value in values {
      let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { continue }
      let key = trimmed.lowercased()
      if seen.insert(key).inserted {
        result.append(trimmed)
      }
    }
    return result
  }

  func joinedList(_ values: [String]) -> String {
    guard !values.isEmpty else { return "" }
    if values.count == 1 { return values[0] }
    if values.count == 2 { return "\(values[0]) and \(values[1])" }
    return "\(values.dropLast().joined(separator: ", ")), and \(values.last!)"
  }

  func openPreviewBoard() {
    let members = [
      MemberPreferenceCard(
        id: "preview-member-sam",
        userId: "preview-sam",
        roommateId: "preview-member-sam",
        role: "owner",
        name: "Sam",
        budgetLine: "$1,400–$1,700",
        commuteLine: "350 5th Ave, New York, NY 10118 · max 40 min",
        priorities: ["commute", "value"],
        dealbreakers: ["over $1,700", "poor train access"],
        neighborhoods: ["Astoria", "Hamilton Heights"],
        status: "profile complete"
      ),
      MemberPreferenceCard(
        id: "preview-member-maya",
        userId: "preview-maya",
        roommateId: "preview-member-maya",
        role: "member",
        name: "Maya",
        budgetLine: "$1,500–$1,800",
        commuteLine: "1 MetroTech Center, Brooklyn, NY 11201 · max 45 min",
        priorities: ["neighborhood", "natural light"],
        dealbreakers: ["dark bedrooms"],
        neighborhoods: ["Crown Heights", "Bed-Stuy"],
        status: "profile complete"
      ),
      MemberPreferenceCard(
        id: "preview-member-jordan",
        userId: "preview-jordan",
        roommateId: "preview-member-jordan",
        role: "member",
        name: "Jordan",
        budgetLine: "$1,250–$1,550",
        commuteLine: "28 Liberty St, New York, NY 10005 · max 45 min",
        priorities: ["budget", "train access"],
        dealbreakers: ["over $1,600 per person"],
        neighborhoods: ["Hamilton Heights", "Astoria"],
        status: "profile complete"
      )
    ]

    var astoria = ListingPreview(
      id: "preview-astoria",
      listingId: "preview-astoria",
      title: "21-18 31st Avenue",
      location: "Astoria, Queens, NY 11106",
      priceLine: "$4,650",
      commuteLine: "Compare 3 work routes on the map",
      summary: "Preview data for testing Homeboard’s shared decision tools. This is not a live rental advertisement.",
      fitLabel: "Strong shared fit",
      highlights: ["3 bedrooms and 2 full bathrooms for all roommates", "Near N/W trains with direct access to Midtown", "Balanced neighborhood vibe for the whole group"],
      openRisks: ["Pushes Jordan to the top of their $1,550 budget cap", "Compare bedroom sizes to agree on an even rent split"],
      status: "interested",
      photoURL: "https://images.unsplash.com/photo-1502672260266-1c1ef2d93688?w=800&auto=format&fit=crop&q=80",
      bedrooms: "3",
      bathrooms: "2",
      latitude: 40.7685,
      longitude: -73.9253
    )
    astoria.ratings = previewRatings(
      listingId: astoria.id,
      sam: ["value": 4, "commute": 5, "space": 4, "neighborhood": 4, "amenities": 3, "confidence": 4],
      maya: ["value": 4, "commute": 4, "space": 4, "neighborhood": 4, "amenities": 4, "confidence": 4],
      jordan: ["value": 4, "commute": 4, "space": 5, "neighborhood": 3, "amenities": 3, "confidence": 4]
    )

    var hamilton = ListingPreview(
      id: "preview-hamilton",
      listingId: "preview-hamilton",
      title: "540 West 143rd Street",
      location: "New York, NY 10031",
      priceLine: "$4,350",
      commuteLine: "Compare 3 work routes on the map",
      summary: "Preview data for testing filters, group ratings, and commute routes. This is not a live rental advertisement.",
      fitLabel: "Best value conversation · 1 mo free",
      highlights: ["1 month free lowers effective rent to $1,329/person", "Well within Jordan and Sam's budget goals", "1 train stop is a short walk away"],
      openRisks: ["Only 1 bathroom shared between 3 roommates", "Longer morning commute for Maya's downtown route"],
      status: "maybe",
      photoURL: "https://images.unsplash.com/photo-1560448204-e02f11c3d0e2?w=800&auto=format&fit=crop&q=80",
      bedrooms: "3",
      bathrooms: "1",
      latitude: 40.8253,
      longitude: -73.9493
    )
    hamilton.ratings = previewRatings(
      listingId: hamilton.id,
      sam: ["value": 5, "commute": 5, "space": 4, "neighborhood": 3, "amenities": 2, "confidence": 4],
      maya: ["value": 4, "commute": 2, "space": 4, "neighborhood": 2, "amenities": 2, "confidence": 2],
      jordan: ["value": 5, "commute": 4, "space": 5, "neighborhood": 3, "amenities": 3, "confidence": 4]
    )

    var brooklyn = ListingPreview(
      id: "preview-brooklyn",
      listingId: "preview-brooklyn",
      title: "790 Classon Avenue",
      location: "Brooklyn, NY 11238",
      priceLine: "$4,950",
      commuteLine: "Compare 3 work routes on the map",
      summary: "Preview data for testing Homeboard’s shared workspace. This is not a live rental advertisement.",
      fitLabel: "Lifestyle-led option",
      highlights: ["Large open living room for shared socializing", "2 full bathrooms make morning routines seamless", "Top neighborhood pick for weekend culture"],
      openRisks: ["$1,650/person exceeds Jordan's $1,550 budget cap", "Longer 45+ min commute to Midtown for Sam"],
      status: "new",
      photoURL: "https://images.unsplash.com/photo-1522708323590-d24dbb6b0267?w=800&auto=format&fit=crop&q=80",
      bedrooms: "3",
      bathrooms: "2",
      latitude: 40.6747,
      longitude: -73.9596
    )
    brooklyn.ratings = previewRatings(
      listingId: brooklyn.id,
      sam: ["value": 2, "commute": 2, "space": 4, "neighborhood": 4, "amenities": 4, "confidence": 3],
      maya: ["value": 4, "commute": 5, "space": 4, "neighborhood": 5, "amenities": 5, "confidence": 5],
      jordan: ["value": 1, "commute": 3, "space": 4, "neighborhood": 4, "amenities": 4, "confidence": 2]
    )

    account = nil
    authSession = nil
    opensWelcomeOnAccessPage = false
    board = MobileBoard(
      id: "preview-workspace",
      title: "NYC roommate search · Preview",
      city: "New York City",
      moveInTimeline: "August",
      groupSize: "3 renters",
      budgetLine: "$4,200–$5,100 total",
      commuteTargets: members.map(\.commuteLine),
      readiness: "Preview board ready",
      completionLine: "All core constraints aligned",
      nextBestAction: "Open a listing, compare everyone’s commute routes, and adjust your group fit read.",
      inviteCode: "PREVIEW123",
      recentActivity: [
        "Maya added the Crown Heights option.",
        "Jordan flagged the per-person budget ceiling.",
        "Sam updated the Midtown commute target."
      ],
      chatMessages: [],
      openQuestions: ["Which tradeoff matters more: the Brooklyn location or the lower Hamilton Heights rent?"],
      members: members,
      shortlist: [hamilton, astoria, brooklyn],
      invitations: []
    )
    localShortlistsByBoard["preview-workspace"] = board.shortlist
    localMembersByBoard["preview-workspace"] = members
    listingInventory = []
    listingInventoryNextCursor = nil
    listingInventoryHasMore = false
    listingInventoryError = nil
    boardTab = .board
    currentScreen = .board
    pendingInviteCode = ""
  }

  func previewRatings(
    listingId: String,
    sam: [String: Int],
    maya: [String: Int],
    jordan: [String: Int]
  ) -> [ListingDimensionRating] {
    [
      ListingDimensionRating(id: "\(listingId)-sam", memberId: "preview-member-sam", userId: "preview-sam", name: "Sam", values: sam, updatedAt: ""),
      ListingDimensionRating(id: "\(listingId)-maya", memberId: "preview-member-maya", userId: "preview-maya", name: "Maya", values: maya, updatedAt: ""),
      ListingDimensionRating(id: "\(listingId)-jordan", memberId: "preview-member-jordan", userId: "preview-jordan", name: "Jordan", values: jordan, updatedAt: "")
    ]
  }

  func clearGuestPreviewState(preservingNonPreviewBoard: Bool = false) {
    let isDisplayingPreview = board.id == "preview-workspace"
    localShortlistsByBoard.removeValue(forKey: "preview-workspace")
    localMembersByBoard.removeValue(forKey: "preview-workspace")
    localBoardsById.removeValue(forKey: "preview-workspace")
    localProfilesByBoard.removeValue(forKey: "preview-workspace")
    if preservingNonPreviewBoard, !isDisplayingPreview {
      return
    }
    account = nil
    board = .empty
    listingInventory = []
    listingInventoryNextCursor = nil
    listingInventoryHasMore = false
    listingInventoryError = nil
    boardTab = .board
  }

  func parseAmount(_ value: String) -> String {
    let lower = value.lowercased()
    if lower.hasSuffix("k"), let raw = Double(lower.dropLast()) {
      return String(Int(raw * 1000))
    }
    return String(Int(Double(lower) ?? 0))
  }

  func firstMatch(in input: String, pattern: String) -> [String]? {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
    let range = NSRange(input.startIndex..<input.endIndex, in: input)
    guard let match = regex.firstMatch(in: input, range: range) else { return nil }
    return (0..<match.numberOfRanges).compactMap { index in
      guard let range = Range(match.range(at: index), in: input) else { return nil }
      return String(input[range])
    }
  }

}
