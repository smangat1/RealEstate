import Foundation
import Observation
import Security
import AuthenticationServices
import UIKit

extension AppModel {
  func openBoard() {
    currentScreen = .board
    boardTab = .board
    persist()
  }

  func refreshVersionInfo() async {
    apiVersionError = nil
    do {
      let health = try await api.fetchHealth()
      apiVersion = health.apiVersion
      apiCommit = health.serverCommit
    } catch {
      apiVersion = nil
      apiCommit = nil
      apiVersionError = readable(error)
    }
  }

  func openBoard(id: String) async {
    boardError = nil
    boardFeedback = nil

    if id.hasPrefix("local-"), let localBoard = localBoardsById[id] {
      board = localBoard
      listingInventory = localBoard.suggestions ?? []
      listingInventoryNextCursor = nil
      listingInventoryHasMore = false
      profile = localProfilesByBoard[id] ?? profile
      applyLocalBoardContributions()
      currentScreen = .board
      boardTab = .board
      persist()
      return
    }

    guard authSession != nil else {
      currentScreen = .board
      boardTab = .board
      persist()
      return
    }

    isBoardLoading = true
    defer {
      isBoardLoading = false
      persist()
    }

    do {
      try await loadBoard(id: id)
      boardTab = .board
    } catch {
      boardError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
  }

  func refreshCurrentBoard() async {
    boardError = nil
    boardFeedback = nil
    guard let boardId = board.id else { return }
    isBoardLoading = true
    defer {
      isBoardLoading = false
      persist()
    }
    do {
      try await loadBoard(id: boardId)
    } catch {
      boardError = (error as? LocalizedError)?.errorDescription
        ?? error.localizedDescription
    }
  }

  func refreshCurrentBoardSilently() async {
    guard let boardId = board.id, let session = authSession else { return }
    do {
      try await loadBoard(id: boardId)
    } catch HomeboardAPIError.unauthorized {
      do {
        let refreshed = try await api.refreshSession(refreshToken: session.refreshToken)
        guard authSession?.userId == session.userId, board.id == boardId else { return }
        authSession = refreshed
        NativeAuthSessionStore.save(refreshed)
        try await loadBoard(id: boardId)
      } catch {
        // A later foreground action can surface the auth failure without
        // interrupting someone who is currently reading the board.
      }
    } catch {
      // Keep silent refresh silent so the UI does not feel noisy.
    }
  }

  func loadListingInventory(
    view: String,
    minimumLatitude: Double? = nil,
    maximumLatitude: Double? = nil,
    minimumLongitude: Double? = nil,
    maximumLongitude: Double? = nil,
    maximumPrice: Double? = nil,
    minimumBedrooms: Double? = nil,
    query: String? = nil,
    append: Bool = false
  ) async {
    guard let boardId = board.id, !boardId.hasPrefix("local-") else {
      listingInventory = board.suggestions ?? []
      listingInventoryNextCursor = nil
      listingInventoryHasMore = false
      return
    }
    guard let session = authSession else { return }
    guard !append || listingInventoryHasMore else { return }
    guard !append || !isListingInventoryLoading else { return }

    let requestID = UUID()
    activeListingInventoryRequestID = requestID
    isListingInventoryLoading = true
    listingInventoryError = nil

    do {
      let response = try await api.fetchListingInventory(
        accessToken: session.accessToken,
        boardId: boardId,
        view: view,
        minimumLatitude: minimumLatitude,
        maximumLatitude: maximumLatitude,
        minimumLongitude: minimumLongitude,
        maximumLongitude: maximumLongitude,
        maximumPrice: maximumPrice,
        minimumBedrooms: minimumBedrooms,
        query: query,
        cursor: append ? listingInventoryNextCursor : nil,
        limit: view == "cards" ? 30 : 500
      )
      guard activeListingInventoryRequestID == requestID else { return }

      if append {
        var known = Set(listingInventory.map(\.listingId))
        listingInventory.append(
          contentsOf: response.listings.filter {
            known.insert($0.listingId).inserted
          }
        )
      } else {
        listingInventory = Array(response.listings.prefix(500))
      }
      listingInventoryNextCursor = response.nextCursor
      listingInventoryHasMore = response.hasMore
      isListingInventoryLoading = false
    } catch {
      guard activeListingInventoryRequestID == requestID else { return }
      listingInventoryError = readable(error)
      isListingInventoryLoading = false
    }
  }

  func createLocalBoard(title rawTitle: String) {
    let resolvedTitle = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    var nextBoard = buildBoard(from: profile)
    nextBoard.id = "local-\(UUID().uuidString)"
    if !resolvedTitle.isEmpty {
      nextBoard.title = resolvedTitle
    }

    board = nextBoard
    currentScreen = .board
    boardTab = .board

    if let boardId = nextBoard.id {
      availableBoards.insert(
        MobileBoardSummary(
          id: boardId,
          title: nextBoard.title,
          city: nextBoard.city,
          createdAt: "",
          updatedAt: ""
        ),
        at: 0
      )
      localProfilesByBoard[boardId] = profile
    }

    applyLocalBoardContributions()
    storeCurrentBoardSnapshot()
    boardFeedback = "\(nextBoard.title) is ready as a manual board."
    persist()
  }

  func renameCurrentBoard(_ rawTitle: String) {
    let resolvedTitle = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !resolvedTitle.isEmpty else {
      boardError = "Add a board title before saving it."
      return
    }

    boardError = nil
    boardFeedback = nil
    board.title = resolvedTitle

    if let boardId = board.id {
      if let index = availableBoards.firstIndex(where: { $0.id == boardId }) {
        availableBoards[index].title = resolvedTitle
      }
      localBoardsById[boardId] = board
      localProfilesByBoard[boardId] = profile
    }

    boardFeedback = "Board title updated."
    persist()

    if let session = authSession, let boardId = board.id, !boardId.hasPrefix("local-") {
      Task {
        do {
          let response = try await api.renameBoard(accessToken: session.accessToken, boardId: boardId, title: resolvedTitle)
          applyRemoteMutation(response, clearing: [.activity])
        } catch {
          boardError = readable(error)
        }
      }
    }
  }

  func saveBoardBrief() async {
    boardError = nil
    boardFeedback = nil

    let previousProfile = localProfilesByBoard[boardStorageKey()]
    guard let session = authSession, let boardId = board.id else {
      syncBoardFromProfile()
      boardFeedback = "Board brief updated locally."
      if let previousProfile,
         ListingRanker.scoreRelevantPreferencesChanged(from: previousProfile, to: profile) {
        boardFeedback = ListingRanker.diff(
          listings: board.shortlist,
          oldProfile: previousProfile,
          newProfile: profile
        ).message
      }
      return
    }
    let requestEpoch = sessionEpoch

    isBoardLoading = true
    defer {
      isBoardLoading = false
      persist()
    }

    do {
      let response = try await api.saveBoardProfile(accessToken: session.accessToken, boardId: boardId, profile: profile)
      guard requestEpoch == sessionEpoch,
            authSession?.userId == session.userId,
            board.id == boardId else { return }
      board = response.board
      profile = RentalProfile(remote: response.profile)
      storeCurrentBoardSnapshot()
      boardFeedback = "Board brief saved."
      if let previousProfile,
         ListingRanker.scoreRelevantPreferencesChanged(from: previousProfile, to: profile) {
        boardFeedback = ListingRanker.diff(
          listings: board.shortlist,
          oldProfile: previousProfile,
          newProfile: profile
        ).message
      }
    } catch {
      guard requestEpoch == sessionEpoch, authSession?.userId == session.userId else { return }
      boardError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
  }

  func prepareSearchBriefEditing() {
    onboardingError = nil
    guard let member = currentAccountMemberForSearchBrief else { return }

    if !member.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      profile.name = member.name
    }
    profile.budgetMin = member.budgetMin.map { String(Int($0.rounded())) } ?? ""
    profile.budgetMax = (member.budgetMax ?? member.idealBudget)
      .map { String(Int($0.rounded())) } ?? ""
    profile.commuteTarget = member.commuteDestination ?? ""
    profile.commuteAccess = member.commuteAccess
    profile.minCommuteMinutes = member.preferredCommuteMinutes.map(String.init) ?? ""
    profile.maxCommuteMinutes = member.maxCommuteMinutes.map(String.init) ?? ""
    profile.neighborhoods = member.neighborhoods
    profile.mustHaves = member.mustHaves ?? []
    profile.dealbreakers = member.dealbreakers
    profile.priorities = member.priorities
    flushOnboardingDraft()
  }

  func saveSearchBriefEdits() async -> Bool {
    onboardingError = nil
    await saveBoardBrief()

    if let boardError {
      onboardingError = boardError
      return false
    }

    if var member = currentAccountMemberForSearchBrief {
      let minimum = Double(profile.budgetMin)
      let maximum = Double(profile.budgetMax)
      let previousIdeal = member.idealBudget
      member.budgetMin = minimum
      member.idealBudget = previousIdeal.flatMap { ideal in
        let clearsMinimum = minimum.map { ideal >= $0 } ?? true
        let clearsMaximum = maximum.map { ideal <= $0 } ?? true
        return clearsMinimum && clearsMaximum ? ideal : maximum
      } ?? maximum
      member.budgetMax = maximum
      member.budgetLine = searchBriefBudgetSummary(minimum: minimum, maximum: maximum)
      member.commuteDestination = profile.commuteTarget.isEmpty ? nil : profile.commuteTarget
      member.commuteAccess = profile.commuteAccess
      member.preferredCommuteMinutes = Int(profile.minCommuteMinutes)
      member.maxCommuteMinutes = Int(profile.maxCommuteMinutes)
      member.commuteLine = searchBriefCommuteSummary()
      member.priorities = profile.priorities.map { $0.lowercased() }
      member.neighborhoods = profile.neighborhoods
      member.mustHaves = profile.mustHaves
      member.dealbreakers = profile.dealbreakers
      member.status = "profile complete"
      updateManualMember(member)
    }

    boardFeedback = "Search brief updated."
    return true
  }

  private var currentAccountMemberForSearchBrief: MemberPreferenceCard? {
    if let userId = account?.id,
       let linkedMember = board.members.first(where: { $0.userId == userId }) {
      return linkedMember
    }
    return board.members.first(where: { $0.userId.isEmpty && $0.role == "owner" })
  }

  func searchBriefBudgetSummary(minimum: Double?, maximum: Double?) -> String {
    guard let maximum else { return "Budget still open" }
    if let minimum, minimum > 0 {
      return "$\(Int(minimum).formatted())–$\(Int(maximum).formatted()) / month"
    }
    return "Up to $\(Int(maximum).formatted()) / month"
  }

  func searchBriefCommuteSummary() -> String {
    if profile.commuteAccess == "remote" { return "Works remotely · not scored" }
    if profile.commuteAccess == "skip" { return "Commute not included" }
    guard !profile.commuteTarget.isEmpty else { return "Commute not included" }
    if let minimum = Int(profile.minCommuteMinutes),
       let maximum = Int(profile.maxCommuteMinutes) {
      return "\(profile.commuteTarget) · ideal \(minimum)–\(maximum) min"
    }
    return profile.commuteTarget
  }

  func loadBoard(id: String) async throws {
    guard let session = authSession else {
      throw HomeboardAPIError.missingSession
    }
    let requestEpoch = sessionEpoch

    let response = try await api.fetchBoard(accessToken: session.accessToken, boardId: id)
    guard requestEpoch == sessionEpoch, authSession?.userId == session.userId else { return }
    applyBoardLoadResponse(response, id: id)
  }

  func applyBoardLoadResponse(_ response: MobileBoardLoadResponse, id: String) {
    let previousBoardID = board.id
    if previousBoardID != id {
      replyToBoardMessageId = nil
    }
    board = boardByApplyingRemovalTombstones(response.board, storageKey: id)
    HomeboardSharedImportStore.setActiveBoard(response.board.id ?? id)
    if previousBoardID != id {
      listingInventory = response.board.suggestions ?? []
      listingInventoryNextCursor = nil
      listingInventoryHasMore = false
      listingInventoryError = nil
    }
    profile = RentalProfile(remote: response.profile)
    applyLocalBoardContributions()
    storeCurrentBoardSnapshot()
    currentScreen = .board
    resumePendingListingMutations(boardId: id)
    scheduleRecentlyDeletedPurge(boardId: id)
  }

  @discardableResult

  func addManualListing(
    title: String,
    location: String,
    priceLine: String,
    commuteLine: String,
    summary: String,
    fitLabel: String,
    sourceURL: String = "",
    groupNote: String = "",
    photoURL: String = "",
    unit: String = "",
    bedrooms: String = "",
    bathrooms: String = "",
    squareFeet: Int? = nil,
    availableDate: String? = nil,
    amenities: [String] = [],
    modelInsights: [HomeboardListingInsight] = [],
    address: String = "",
    latitude: Double? = nil,
    longitude: Double? = nil,
    contact: ListingContactInfo? = nil
  ) {
    let cleanedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanedLocation = location.trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanedPrice = priceLine.trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanedCommute = commuteLine.trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanedSummary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanedFit = fitLabel.trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanedURL = sourceURL.trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanedNote = groupNote.trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanedPhotoURL = photoURL.trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanedUnit = unit.trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanedBedrooms = bedrooms.trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanedBathrooms = bathrooms.trimmingCharacters(in: .whitespacesAndNewlines)
    var seenAmenities = Set<String>()
    let cleanedAmenities = amenities.compactMap { value -> String? in
      let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      guard !cleaned.isEmpty, seenAmenities.insert(cleaned).inserted else { return nil }
      return cleaned
    }

    guard !cleanedTitle.isEmpty else {
      boardError = "Add a listing title before saving it to the board."
      return
    }

    boardError = nil
    boardFeedback = nil

    let listing = ListingPreview(
      title: cleanedTitle,
      address: cleanedAddress,
      location: cleanedLocation.isEmpty ? "Location still being verified" : cleanedLocation,
      priceLine: cleanedPrice.isEmpty ? "Price still being verified" : cleanedPrice,
      commuteLine: cleanedCommute.isEmpty ? "Commute still being verified" : cleanedCommute,
      summary: cleanedSummary.isEmpty ? "The group saved this as a live contender and still needs to inspect the details." : cleanedSummary,
      fitLabel: cleanedFit.isEmpty ? "Board pick" : cleanedFit,
      highlights: {
        var groupHighlights: [String] = []
        if let offer = SharedListingActiveOffer.detect(
          highlights: cleanedAmenities,
          summary: cleanedSummary,
          fitLabel: cleanedFit,
          priceLine: cleanedPrice,
          amenities: cleanedAmenities,
          title: cleanedTitle,
          modelInsights: modelInsights
        ) {
          groupHighlights.append("\(offer.title) reduces monthly rent across the group")
        }
        if !cleanedBedrooms.isEmpty, cleanedBedrooms != "0" {
          groupHighlights.append("\(cleanedBedrooms) separate bedrooms for roommate privacy")
        }
        if !cleanedBathrooms.isEmpty, (Double(cleanedBathrooms) ?? 0) >= 2.0 {
          groupHighlights.append("\(cleanedBathrooms) bathrooms make shared morning routines easier")
        }
        for amenity in cleanedAmenities {
          let lower = amenity.lowercased()
          if lower.contains("laundry") || lower.contains("washer") || lower.contains("dryer") {
            if !groupHighlights.contains(where: { $0.contains("laundry") }) {
              groupHighlights.append("In-unit laundry for easy shared living")
            }
          } else if lower.contains("dish") {
            if !groupHighlights.contains(where: { $0.contains("Dishwasher") }) {
              groupHighlights.append("Dishwasher included in common kitchen")
            }
          } else if lower.contains("balcony") || lower.contains("terrace") || lower.contains("patio") || lower.contains("outdoor") {
            if !groupHighlights.contains(where: { $0.contains("outdoor") }) {
              groupHighlights.append("Private outdoor space for roommates to share")
            }
          } else if groupHighlights.count < 4 {
            groupHighlights.append(amenity)
          }
        }
        if !cleanedPrice.isEmpty, groupHighlights.count < 3 {
          groupHighlights.append("Target rent fits group budget (\(cleanedPrice))")
        }
        if groupHighlights.isEmpty {
          groupHighlights.append("Saved as an active contender for the group")
        }
        return Array(groupHighlights.prefix(4))
      }(),
      amenities: cleanedAmenities,
      modelInsights: modelInsights,
      openRisks: {
        var groupChecks: [String] = []
        if cleanedBathrooms == "1" || (Double(cleanedBathrooms) ?? 0) == 1.0 {
          groupChecks.append("Single bathroom shared across roommates: align on morning routines")
        }
        groupChecks.append("Compare bedroom sizes to agree on an equitable rent split")
        groupChecks.append("Confirm total monthly share (including utilities) fits everyone's budget")
        if let availableDate, !availableDate.isEmpty {
          groupChecks.append("Check that \(availableDate) move-in fits everyone's current lease end dates")
        } else {
          groupChecks.append("Confirm target move-in date aligns with each roommate's schedule")
        }
        return Array(groupChecks.prefix(3))
      }(),
      status: "saved",
      sourceURL: cleanedURL,
      groupNote: cleanedNote,
      photoURL: cleanedPhotoURL,
      unit: cleanedUnit,
      bedrooms: cleanedBedrooms,
      bathrooms: cleanedBathrooms,
      squareFeet: squareFeet,
      availableDate: availableDate,
      latitude: latitude,
      longitude: longitude,
      contact: contact
    )

    let key = boardStorageKey()
    let identityKey = listingIdentityKey(listing)
    if board.shortlist.contains(where: { listingIdentityKey($0) == identityKey })
      || (localShortlistsByBoard[key] ?? []).contains(where: { listingIdentityKey($0) == identityKey })
    {
      boardFeedback = "That exact listing is already on this board."
      return
    }
    removedListingIdentityKeysByBoard[key]?.remove(identityKey)
    var items = localShortlistsByBoard[key] ?? []
    items.insert(listing, at: 0)
    localShortlistsByBoard[key] = items

    if authSession != nil,
       let boardId = board.id,
       !boardId.hasPrefix("local-"),
       !boardId.hasPrefix("preview-")
    {
      pendingListingCreatesByBoard[key, default: []].removeAll {
        listingIdentityKey($0) == identityKey
      }
      pendingListingCreatesByBoard[key, default: []].insert(listing, at: 0)
    }

    appendLocalActivity("\(account?.name ?? "A member") saved \(cleanedTitle) to the shortlist.")
    applyLocalBoardContributions()
    storeCurrentBoardSnapshot()
    boardFeedback = "\(cleanedTitle) was added to the shortlist."
    persist()

    if let boardId = board.id,
       pendingListingCreatesByBoard[key]?.contains(where: { $0.id == listing.id }) == true
    {
      enqueueListingUpload(localListingID: listing.id, boardId: boardId, storageKey: key)
    }
  }

  func updateManualListingStatus(id: ListingPreview.ID, status: String) {
    let cleanedStatus = status.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleanedStatus.isEmpty else { return }

    let key = boardStorageKey()
    var updatedTitle: String?
    if let index = localShortlistsByBoard[key]?.firstIndex(where: { $0.id == id }) {
      localShortlistsByBoard[key]?[index].status = cleanedStatus
      updatedTitle = localShortlistsByBoard[key]?[index].title
    }
    if let index = board.shortlist.firstIndex(where: { $0.id == id }) {
      board.shortlist[index].status = cleanedStatus
      updatedTitle = board.shortlist[index].title
    }
    guard let updatedTitle else { return }
    if let pendingIndex = pendingListingCreatesByBoard[key]?.firstIndex(where: { $0.id == id }) {
      pendingListingCreatesByBoard[key]?[pendingIndex].status = cleanedStatus
    }
    appendLocalActivity("\(account?.name ?? "A member") marked \(updatedTitle) as \(cleanedStatus.lowercased()).")
    applyLocalBoardContributions()
    storeCurrentBoardSnapshot()
    boardFeedback = "Listing status updated."
    persist()

    let resolvedID = serverListingIDByLocalID[id] ?? id
    let isPendingCreate = pendingListingCreatesByBoard[key]?.contains(where: { $0.id == id }) == true
    if let session = authSession,
       let boardId = board.id,
       !boardId.hasPrefix("local-"),
       !isPendingCreate
    {
      Task {
        do {
          let response = try await api.updateListing(
            accessToken: session.accessToken,
            boardId: boardId,
            listingId: resolvedID,
            status: serverListingStatus(cleanedStatus)
          )
          applyRemoteMutation(response, clearing: [.shortlist])
        } catch {
          boardError = readable(error)
        }
      }
    }
  }

  func updateManualListingNote(id: ListingPreview.ID, note: String) {
    let cleanedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
    let key = boardStorageKey()
    var updatedTitle: String?
    if let index = localShortlistsByBoard[key]?.firstIndex(where: { $0.id == id }) {
      localShortlistsByBoard[key]?[index].groupNote = cleanedNote
      updatedTitle = localShortlistsByBoard[key]?[index].title
    }
    if let index = board.shortlist.firstIndex(where: { $0.id == id }) {
      board.shortlist[index].groupNote = cleanedNote
      updatedTitle = board.shortlist[index].title
    }
    guard let updatedTitle else { return }
    if let pendingIndex = pendingListingCreatesByBoard[key]?.firstIndex(where: { $0.id == id }) {
      pendingListingCreatesByBoard[key]?[pendingIndex].groupNote = cleanedNote
    }
    appendLocalActivity("\(account?.name ?? "A member") updated the board note for \(updatedTitle).")
    applyLocalBoardContributions()
    storeCurrentBoardSnapshot()
    boardFeedback = "Listing note updated."
    persist()

    let resolvedID = serverListingIDByLocalID[id] ?? id
    let isPendingCreate = pendingListingCreatesByBoard[key]?.contains(where: { $0.id == id }) == true
    if let session = authSession,
       let boardId = board.id,
       !boardId.hasPrefix("local-"),
       !isPendingCreate
    {
      Task {
        do {
          let response = try await api.updateListing(accessToken: session.accessToken, boardId: boardId, listingId: resolvedID, note: cleanedNote)
          applyRemoteMutation(response, clearing: [.shortlist])
        } catch {
          boardError = readable(error)
        }
      }
    }
  }

  @discardableResult

  func removeManualListing(id: ListingPreview.ID) {
    let key = boardStorageKey()
    let resolvedID = serverListingIDByLocalID[id] ?? id
    guard let listing =
      board.shortlist.first(where: { $0.id == resolvedID || $0.id == id })
      ?? localShortlistsByBoard[key]?.first(where: { $0.id == resolvedID || $0.id == id })
    else {
      boardError = "Homeboard could not find that listing on the current board."
      return
    }

    let identityKey = listingIdentityKey(listing)
    let remoteBoardID = board.id.flatMap { boardId -> String? in
      guard !boardId.hasPrefix("local-"), !boardId.hasPrefix("preview-") else { return nil }
      return boardId
    }
    if let remoteBoardID {
      removedListingIdentityKeysByBoard[remoteBoardID, default: []].insert(identityKey)
      if listing.listingId.isEmpty, serverListingIDByLocalID[id] == nil {
        pendingLocalListingRemovalIDs.insert(id)
      } else {
        removedServerListingIDsByBoard[remoteBoardID, default: []].insert(resolvedID)
        pendingServerListingRemovalIDsByBoard[remoteBoardID, default: []].insert(resolvedID)
      }
    }

    var recentlyDeletedListing = listing
    recentlyDeletedListing.deletedAt = ISO8601DateFormatter().string(from: Date())
    var recentlyDeleted = board.recentlyDeleted ?? []
    recentlyDeleted.removeAll { $0.id == resolvedID || $0.id == id }
    recentlyDeleted.insert(recentlyDeletedListing, at: 0)
    board.recentlyDeleted = recentlyDeleted

    board.shortlist.removeAll { $0.id == resolvedID || $0.id == id }
    localShortlistsByBoard[key]?.removeAll { $0.id == resolvedID || $0.id == id }
    applyLocalBoardContributions()
    storeCurrentBoardSnapshot()
    boardFeedback = "Listing moved to Recently Deleted."
    persist()

    guard authSession != nil, let boardId = remoteBoardID else { return }

    if listing.listingId.isEmpty, serverListingIDByLocalID[id] == nil {
      persist()
      return
    }

    enqueueServerListingRemoval(listingID: resolvedID, boardId: boardId)
  }

  func moveListingsToRecentlyDeleted(ids: Set<ListingPreview.ID>) {
    let existingIDs = Set(board.shortlist.map(\.id))
    let targets = ids.intersection(existingIDs)
    guard !targets.isEmpty else { return }
    for id in targets {
      removeManualListing(id: id)
    }
    boardFeedback = "Moved \(targets.count) listing\(targets.count == 1 ? "" : "s") to Recently Deleted."
    persist()
  }

  @discardableResult
  func restoreRecentlyDeletedListing(id: ListingPreview.ID) async -> Bool {
    guard let listing = (board.recentlyDeleted ?? []).first(where: { $0.id == id }) else {
      boardError = "Homeboard could not find that recently deleted listing."
      return false
    }
    let key = boardStorageKey()
    var resolvedID = serverListingIDByLocalID[id] ?? id
    let remoteBoardID = board.id.flatMap { boardId -> String? in
      guard !boardId.hasPrefix("local-"), !boardId.hasPrefix("preview-") else { return nil }
      return boardId
    }

    pendingLocalListingRemovalIDs.remove(id)
    pendingServerListingRemovalIDsByBoard[remoteBoardID ?? key]?.remove(resolvedID)
    removedServerListingIDsByBoard[remoteBoardID ?? key]?.remove(resolvedID)
    removedListingIdentityKeysByBoard[remoteBoardID ?? key]?.remove(listingIdentityKey(listing))

    guard let session = authSession, let boardId = remoteBoardID else {
      var restored = listing
      restored.deletedAt = nil
      board.recentlyDeleted?.removeAll { $0.id == id }
      if !board.shortlist.contains(where: { $0.id == id }) {
        board.shortlist.insert(restored, at: 0)
      }
      var local = localShortlistsByBoard[key] ?? []
      if !local.contains(where: { $0.id == id }) { local.insert(restored, at: 0) }
      localShortlistsByBoard[key] = local
      applyLocalBoardContributions()
      storeCurrentBoardSnapshot()
      boardFeedback = "Listing restored to the board."
      boardError = nil
      persist()
      return true
    }

    await listingUploadTask?.value
    resolvedID = serverListingIDByLocalID[id] ?? resolvedID
    do {
      let response = try await api.restoreListing(
        accessToken: session.accessToken,
        boardId: boardId,
        listingId: resolvedID
      )
      guard authSession?.userId == session.userId, board.id == boardId else { return false }
      applyRemoteMutation(response, clearing: [.shortlist])
      boardFeedback = "Listing restored to the board."
      boardError = nil
      return true
    } catch {
      boardError = readable(error)
      persist()
      return false
    }
  }

  @discardableResult
  func clearRecentlyDeletedListings() async -> Bool {
    guard !(board.recentlyDeleted ?? []).isEmpty else { return true }
    let key = boardStorageKey()
    guard let session = authSession,
          let boardId = board.id,
          !boardId.hasPrefix("local-"),
          !boardId.hasPrefix("preview-")
    else {
      board.recentlyDeleted = []
      localBoardsById[key]?.recentlyDeleted = []
      boardFeedback = "Recently Deleted cleared."
      boardError = nil
      storeCurrentBoardSnapshot()
      persist()
      return true
    }

    await listingUploadTask?.value
    do {
      let response = try await api.clearRecentlyDeleted(
        accessToken: session.accessToken,
        boardId: boardId
      )
      guard authSession?.userId == session.userId, board.id == boardId else { return false }
      let clearedLocalIDs = Set((board.recentlyDeleted ?? []).map(\.id))
      for listingID in clearedLocalIDs {
        if let pending = pendingListingCreatesByBoard[key]?.first(where: { $0.id == listingID }),
           let previewID = HomeboardSharedImportStore.previewImageID(from: pending.photoURL)
        {
          HomeboardSharedImportStore.discardPreviewImage(for: previewID)
        }
        pendingLocalListingRemovalIDs.remove(listingID)
        serverListingIDByLocalID.removeValue(forKey: listingID)
      }
      pendingListingCreatesByBoard[key]?.removeAll { clearedLocalIDs.contains($0.id) }
      localShortlistsByBoard[key]?.removeAll { clearedLocalIDs.contains($0.id) }
      removedServerListingIDsByBoard[boardId] = []
      removedListingIdentityKeysByBoard[boardId] = []
      applyRemoteMutation(response, clearing: [])
      boardFeedback = "Recently Deleted cleared."
      boardError = nil
      return true
    } catch {
      boardError = readable(error)
      persist()
      return false
    }
  }

  func purgeExpiredRecentlyDeletedListings() async {
    purgeExpiredLocalRecentlyDeletedListings()
    guard let session = authSession,
          let boardId = board.id,
          !boardId.hasPrefix("local-"),
          !boardId.hasPrefix("preview-")
    else {
      persist()
      return
    }
    try? await api.purgeExpiredRecentlyDeleted(
      accessToken: session.accessToken,
      boardId: boardId
    )
  }

  func scheduleRecentlyDeletedPurge(boardId: String) {
    guard let session = authSession,
          !boardId.hasPrefix("local-"),
          !boardId.hasPrefix("preview-"),
          recentlyDeletedPurgeBoardIDs.insert(boardId).inserted
    else { return }

    Task { [weak self] in
      do {
        try await self?.api.purgeExpiredRecentlyDeleted(
          accessToken: session.accessToken,
          boardId: boardId
        )
      } catch {
        self?.recentlyDeletedPurgeBoardIDs.remove(boardId)
      }
    }
  }

  func addManualMember(
    name: String,
    budgetLine: String,
    commuteLine: String,
    priorities: [String],
    dealbreakers: [String],
    neighborhoods: [String],
    status: String
  ) {
    let cleanedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleanedName.isEmpty else {
      boardError = "Add a member name before saving the profile."
      return
    }

    boardError = nil
    boardFeedback = nil

    let member = MemberPreferenceCard(
      name: cleanedName,
      budgetMax: number(from: budgetLine),
      budgetLine: budgetLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Budget still open" : budgetLine.trimmingCharacters(in: .whitespacesAndNewlines),
      commuteDestination: commuteLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        ? nil
        : commuteLine.trimmingCharacters(in: .whitespacesAndNewlines),
      commuteLine: commuteLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Commute still open" : commuteLine.trimmingCharacters(in: .whitespacesAndNewlines),
      priorities: priorities.isEmpty ? ["still open"] : priorities,
      dealbreakers: dealbreakers,
      neighborhoods: neighborhoods,
      status: status.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "profile building" : status.trimmingCharacters(in: .whitespacesAndNewlines)
    )

    let key = boardStorageKey()
    var members = localMembersByBoard[key] ?? board.members
    members.append(member)
    localMembersByBoard[key] = members

    appendLocalActivity("\(cleanedName) was added to the board with their own preferences.")
    applyLocalBoardContributions()
    storeCurrentBoardSnapshot()
    boardFeedback = "\(cleanedName) was added to the board."
    persist()

    if let session = authSession, let boardId = board.id, !boardId.hasPrefix("local-") {
      Task {
        do {
          let response = try await api.addMember(
            accessToken: session.accessToken,
            boardId: boardId,
            name: cleanedName,
            budgetMin: nil,
            budgetMax: number(from: budgetLine),
            stretchBudget: nil,
            commuteDestination: commuteLine.trimmingCharacters(in: .whitespacesAndNewlines),
            maxCommuteMinutes: nil
          )
          applyRemoteMutation(response, clearing: [.members, .activity])
        } catch {
          boardError = readable(error)
        }
      }
    }
  }

  func addCommutePoint(
    label: String,
    destination: String,
    access: String,
    preferredMinutes: Int,
    maximumMinutes: Int
  ) {
    let cleanedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanedDestination = destination.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleanedLabel.isEmpty else {
      boardError = "Give this commute point a short label."
      return
    }
    guard !cleanedDestination.isEmpty else {
      boardError = "Add a neighborhood or address for this commute point."
      return
    }

    let supportedAccess = ["car", "transit", "flexible"].contains(access)
      ? access
      : "flexible"
    let minimum = max(preferredMinutes, 0)
    let maximum = max(maximumMinutes, minimum + 5)
    let point = MemberPreferenceCard(
      name: cleanedLabel,
      budgetLine: "Additional commute point",
      commuteDestination: cleanedDestination,
      commuteAccess: supportedAccess,
      preferredCommuteMinutes: minimum,
      maxCommuteMinutes: maximum,
      commuteLine: "\(cleanedDestination) · ideal \(minimum)–\(maximum) min",
      priorities: ["commute"],
      dealbreakers: [],
      neighborhoods: [],
      status: "commute point"
    )

    boardError = nil
    boardFeedback = nil
    let key = boardStorageKey()
    var members = localMembersByBoard[key] ?? board.members
    members.append(point)
    localMembersByBoard[key] = members
    appendLocalActivity("\(cleanedLabel) was added as another commute point.")
    applyLocalBoardContributions()
    storeCurrentBoardSnapshot()
    boardFeedback = "\(cleanedLabel) was added to every listing comparison."
    persist()

    if let session = authSession, let boardId = board.id, !boardId.hasPrefix("local-") {
      Task {
        do {
          let response = try await api.addMember(
            accessToken: session.accessToken,
            boardId: boardId,
            name: cleanedLabel,
            budgetMin: nil,
            budgetMax: nil,
            stretchBudget: nil,
            commuteDestination: cleanedDestination,
            maxCommuteMinutes: maximum,
            roleLabel: "commute point",
            commuteAccess: supportedAccess,
            preferredCommuteMinutes: minimum
          )
          applyRemoteMutation(response, clearing: [.members, .activity])
        } catch {
          boardError = readable(error)
        }
      }
    }
  }

  func removeManualMember(id: MemberPreferenceCard.ID) {
    let key = boardStorageKey()
    var members = localMembersByBoard[key] ?? board.members
    let removedMember = members.first { $0.id == id }
    members.removeAll { $0.id == id }
    localMembersByBoard[key] = members
    applyLocalBoardContributions()
    storeCurrentBoardSnapshot()
    boardFeedback = removedMember?.status == "commute point"
      ? "Commute point removed from the board."
      : "Member removed from the board."
    persist()

    if let session = authSession, let boardId = board.id, !boardId.hasPrefix("local-") {
      Task {
        do {
          let response = try await api.removeMember(
            accessToken: session.accessToken,
            boardId: boardId,
            memberId: removedMember?.roommateId ?? id
          )
          applyRemoteMutation(response, clearing: [.members, .activity])
        } catch {
          boardError = readable(error)
        }
      }
    }
  }

  func updateManualMember(_ updatedMember: MemberPreferenceCard) {
    let key = boardStorageKey()
    var members = localMembersByBoard[key] ?? board.members
    guard let index = members.firstIndex(where: { $0.id == updatedMember.id }) else { return }
    members[index] = updatedMember
    localMembersByBoard[key] = members
    appendLocalActivity(
      updatedMember.status == "commute point"
        ? "\(updatedMember.name) commute point was updated."
        : "\(updatedMember.name) updated their board preferences."
    )
    applyLocalBoardContributions()
    storeCurrentBoardSnapshot()
    boardFeedback = updatedMember.status == "commute point"
      ? "\(updatedMember.name) now updates every listing comparison."
      : "\(updatedMember.name)’s preferences were updated."
    persist()

    if let session = authSession, let boardId = board.id, !boardId.hasPrefix("local-"), let roommateId = updatedMember.roommateId {
      Task {
        do {
          let response = try await api.updateMember(
            accessToken: session.accessToken,
            boardId: boardId,
            memberId: roommateId,
            member: updatedMember
          )
          applyRemoteMutation(response, clearing: [.members, .activity])
        } catch {
          boardError = readable(error)
        }
      }
    }
  }

  func reactToListing(id: ListingPreview.ID, vote: String, note: String = "") {
    #if DEBUG
    if board.id?.hasPrefix("preview-") == true {
      guard let index = board.shortlist.firstIndex(where: { $0.id == id }) else { return }
      let name = account?.name ?? "You"
      board.shortlist[index].reactions.removeAll { $0.name == name }
      board.shortlist[index].reactions.append(
        ListingReaction(name: name, vote: vote, note: note.isEmpty ? nil : note)
      )
      localShortlistsByBoard[boardStorageKey()] = board.shortlist
      boardFeedback = "Preview reaction shared locally."
      return
    }
    #endif
    guard let session = authSession, let boardId = board.id, !boardId.hasPrefix("local-") else {
      boardError = "Sign in to share reactions with the group."
      return
    }
    Task {
      do {
        let response = try await api.reactToListing(
          accessToken: session.accessToken,
          boardId: boardId,
          listingId: id,
          vote: vote,
          note: note.isEmpty ? nil : note
        )
        applyRemoteMutation(response, clearing: [.shortlist, .activity])
        boardFeedback = "Reaction shared."
      } catch {
        boardError = readable(error)
      }
    }
  }

  func commentOnListing(id: ListingPreview.ID, content rawContent: String) {
    let content = rawContent.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !content.isEmpty else { return }
    #if DEBUG
    if board.id?.hasPrefix("preview-") == true {
      guard let index = board.shortlist.firstIndex(where: { $0.id == id }) else { return }
      board.shortlist[index].comments.append(
        ListingComment(
          id: UUID().uuidString,
          name: account?.name ?? "You",
          content: content,
          createdAt: ISO8601DateFormatter().string(from: Date())
        )
      )
      localShortlistsByBoard[boardStorageKey()] = board.shortlist
      boardFeedback = "Preview comment shared locally."
      return
    }
    #endif
    guard let session = authSession, let boardId = board.id, !boardId.hasPrefix("local-") else {
      boardError = "Sign in to share comments with the group."
      return
    }
    Task {
      do {
        let response = try await api.commentOnListing(
          accessToken: session.accessToken,
          boardId: boardId,
          listingId: id,
          content: content
        )
        applyRemoteMutation(response, clearing: [.shortlist, .activity])
        boardFeedback = "Comment shared."
      } catch {
        boardError = readable(error)
      }
    }
  }

  func rateListing(id: ListingPreview.ID, ratings: [String: Int]) {
    #if DEBUG
    if board.id?.hasPrefix("preview-") == true {
      guard let index = board.shortlist.firstIndex(where: { $0.id == id }) else { return }
      let userId = account?.id ?? "preview-sam"
      board.shortlist[index].ratings.removeAll { $0.userId == userId }
      board.shortlist[index].ratings.append(
        ListingDimensionRating(
          id: "preview-rating-\(userId)-\(id)",
          memberId: userId,
          userId: userId,
          name: account?.name ?? "You",
          values: ratings,
          updatedAt: ISO8601DateFormatter().string(from: Date())
        )
      )
      localShortlistsByBoard[boardStorageKey()] = board.shortlist
      boardFeedback = "Preview group fit updated locally."
      return
    }
    #endif
    guard let session = authSession, let boardId = board.id, !boardId.hasPrefix("local-") else {
      boardError = "Sign in to share ratings with the group."
      return
    }
    Task {
      do {
        let response = try await api.rateListing(
          accessToken: session.accessToken,
          boardId: boardId,
          listingId: id,
          ratings: ratings
        )
        applyRemoteMutation(response, clearing: [.shortlist, .activity])
        boardFeedback = "Your group fit read was shared."
      } catch {
        boardError = readable(error)
      }
    }
  }

  func previewExternalListing(
    url: String,
    address: String?,
    unit: String?,
    price: Double?,
    bedrooms: Double?,
    bathrooms: Double?
  ) async throws -> ListingImportPreviewResponse {
    guard let session = authSession else {
      throw HomeboardAPIError.missingSession
    }
    return try await api.previewListingImport(
      accessToken: session.accessToken,
      url: url,
      address: address,
      unit: unit,
      price: price,
      bedrooms: bedrooms,
      bathrooms: bathrooms
    )
  }

  func confirmListingSource(id: ListingPreview.ID, url: String, label: String? = nil) {
    guard let session = authSession, let boardId = board.id, !boardId.hasPrefix("local-") else {
      boardError = "Sign in to confirm an exact listing source."
      return
    }
    Task {
      do {
        let response = try await api.attachListingSource(
          accessToken: session.accessToken,
          boardId: boardId,
          listingId: id,
          url: url,
          label: label
        )
        applyRemoteMutation(response, clearing: [.shortlist, .activity])
        boardFeedback = "Exact listing source confirmed."
      } catch {
        boardError = readable(error)
      }
    }
  }

  func openListingSource(_ source: ListingSourceLink) {
    guard
      let sourceId = source.catalogSourceId,
      let session = authSession,
      let boardId = board.id,
      !boardId.hasPrefix("local-")
    else { return }

    Task {
      do {
        let response = try await api.markListingSourceOpened(
          accessToken: session.accessToken,
          boardId: boardId,
          sourceId: sourceId
        )
        applyRemoteMutation(response, clearing: [])
      } catch {
        boardError = readable(error)
      }
    }
  }

  func attestListingSource(_ source: ListingSourceLink) {
    guard
      let sourceId = source.catalogSourceId,
      let session = authSession,
      let boardId = board.id,
      !boardId.hasPrefix("local-")
    else {
      boardError = "Sign in to confirm a listing source."
      return
    }

    Task {
      do {
        let response = try await api.attestListingSource(
          accessToken: session.accessToken,
          boardId: boardId,
          sourceId: sourceId
        )
        applyRemoteMutation(response, clearing: [.activity])
        boardFeedback = "Your exact-listing confirmation was counted."
      } catch {
        boardError = readable(error)
      }
    }
  }

  func reportListingSource(
    _ source: ListingSourceLink,
    reason: String,
    details: String = ""
  ) {
    guard
      let sourceId = source.catalogSourceId,
      let session = authSession,
      let boardId = board.id,
      !boardId.hasPrefix("local-")
    else {
      boardError = "Sign in to report a listing source."
      return
    }

    Task {
      do {
        let response = try await api.reportListingSource(
          accessToken: session.accessToken,
          boardId: boardId,
          sourceId: sourceId,
          reason: reason,
          details: details.isEmpty ? nil : details
        )
        applyRemoteMutation(response, clearing: [.activity])
        boardFeedback = "The source was removed from discovery and sent to review."
      } catch {
        boardError = readable(error)
      }
    }
  }

  func verifyListing(id: ListingPreview.ID, status: String, note: String = "") {
    guard let session = authSession, let boardId = board.id, !boardId.hasPrefix("local-") else {
      boardError = "Sign in to update listing availability."
      return
    }
    Task {
      do {
        let response = try await api.verifyListing(
          accessToken: session.accessToken,
          boardId: boardId,
          listingId: id,
          status: status,
          note: note.isEmpty ? nil : note
        )
        applyRemoteMutation(response, clearing: [.shortlist, .activity])
        boardFeedback = "Listing verification updated."
      } catch {
        boardError = readable(error)
      }
    }
  }

  func reviewListing(
    id: ListingPreview.ID,
    tourIntent: String,
    interiorAppeal: Int?,
    naturalLight: String,
    mainConcern: String,
    sourceViewed: Bool
  ) {
    guard let session = authSession, let boardId = board.id, !boardId.hasPrefix("local-") else {
      boardError = "Sign in to share a listing review."
      return
    }
    Task {
      do {
        let response = try await api.reviewListing(
          accessToken: session.accessToken,
          boardId: boardId,
          listingId: id,
          tourIntent: tourIntent,
          interiorAppeal: interiorAppeal,
          naturalLight: naturalLight,
          mainConcern: mainConcern.isEmpty ? nil : mainConcern,
          sourceViewed: sourceViewed
        )
        applyRemoteMutation(response, clearing: [.shortlist, .activity])
        boardFeedback = "Your quick review was shared."
      } catch {
        boardError = readable(error)
      }
    }
  }

  func voteOnListingDecision(id: ListingPreview.ID, type: String, choice: String) async -> Bool {
    boardError = nil
    boardFeedback = nil
    guard let listing = board.shortlist.first(where: { $0.id == id }) else {
      boardError = "Save this place to the shortlist before starting a poll."
      return false
    }
    guard !listing.listingId.isEmpty else {
      boardError = "This place is still syncing. Try your vote again in a moment."
      return false
    }
    guard let session = authSession, let boardId = board.id, !boardId.hasPrefix("local-") else {
      boardError = "Sign in to vote on this decision."
      return false
    }
    do {
      let response = try await api.voteOnListingDecision(
        accessToken: session.accessToken,
        boardId: boardId,
        listingId: id,
        type: type,
        choice: choice
      )
      guard board.id == boardId else { return false }
      applyRemoteMutation(response, clearing: [.shortlist, .activity])
      boardFeedback = "Your vote was shared."
      return true
    } catch {
      guard board.id == boardId else { return false }
      boardError = readable(error)
      return false
    }
  }

  func moveListing(id: ListingPreview.ID, to workflowStatus: String) {
    guard let session = authSession, let boardId = board.id, !boardId.hasPrefix("local-") else {
      boardError = "Sign in to update the listing workflow."
      return
    }
    Task {
      do {
        let response = try await api.updateListing(
          accessToken: session.accessToken,
          boardId: boardId,
          listingId: id,
          workflowStatus: workflowStatus
        )
        applyRemoteMutation(response, clearing: [.shortlist, .activity])
        boardFeedback = "Listing moved to \(workflowStatus.replacingOccurrences(of: "_", with: " "))."
      } catch {
        boardError = readable(error)
      }
    }
  }

  func trackComparisonOpened(listingIds: [String]) {
    guard listingIds.count >= 2,
          let session = authSession,
          let boardId = board.id,
          !boardId.hasPrefix("local-") else { return }
    Task {
      try? await api.trackListingComparison(
        accessToken: session.accessToken,
        boardId: boardId,
        listingIds: Array(listingIds.prefix(3))
      )
    }
  }

  func leaveCurrentBoard() {
    guard let session = authSession, let boardId = board.id, !boardId.hasPrefix("local-") else { return }
    Task {
      do {
        try await api.leaveBoard(accessToken: session.accessToken, boardId: boardId)
        guard authSession?.userId == session.userId, board.id == boardId else { return }
        availableBoards.removeAll { $0.id == boardId }
        board = .empty
        if let next = availableBoards.first { await openBoard(id: next.id) }
        else {
          authenticatedMembershipState = .authenticatedNoMembership
          currentScreen = .onboarding
        }
        persist()
      } catch {
        guard authSession?.userId == session.userId else { return }
        boardError = readable(error)
      }
    }
  }

  func deleteCurrentBoard() {
    guard let session = authSession, let boardId = board.id, !boardId.hasPrefix("local-") else { return }
    Task {
      do {
        try await api.deleteBoard(accessToken: session.accessToken, boardId: boardId)
        guard authSession?.userId == session.userId, board.id == boardId else { return }
        availableBoards.removeAll { $0.id == boardId }
        board = .empty
        if let next = availableBoards.first { await openBoard(id: next.id) }
        else {
          authenticatedMembershipState = .authenticatedNoMembership
          currentScreen = .onboarding
        }
        persist()
      } catch {
        guard authSession?.userId == session.userId else { return }
        boardError = readable(error)
      }
    }
  }

  func number(from text: String) -> Double? {
    Double(text.filter { $0.isNumber || $0 == "." })
  }

  func isValidEmail(_ email: String) -> Bool {
    let pattern = #"^[A-Z0-9a-z._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$"#
    return email.range(of: pattern, options: .regularExpression) != nil
  }

}
