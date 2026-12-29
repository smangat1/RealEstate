import Foundation
import Observation
import Security
import AuthenticationServices
import UIKit

extension AppModel {
  func consumeSharedListingImport() {
    #if DEBUG
    if UITestFixtureState.enabled { return }
    #endif
    let imports = HomeboardSharedImportStore.all()
    guard !imports.isEmpty else { return }

    guard let currentBoardId = board.id else {
      pendingSharedListingImport = imports.first
      return
    }

    var needsReview = pendingSharedListingImport
    var deferred: [HomeboardSharedImportStore.PendingImport] = []
    for shared in imports {
      guard shared.boardId == nil || shared.boardId == currentBoardId else {
        deferred.append(shared)
        continue
      }

      currentScreen = .board
      boardTab = .board
      if commitSharedListingImportIfComplete(shared) {
        let keepsCapturedPreview = HomeboardSharedImportStore.hasPreviewImage(for: shared.id)
        HomeboardSharedImportStore.remove(
          id: shared.id,
          preservingPreviewImage: keepsCapturedPreview
        )
      } else {
        if needsReview == nil {
          needsReview = shared
        } else {
          deferred.append(shared)
        }
      }
    }
    pendingSharedListingImport = needsReview

    if !deferred.isEmpty {
      if needsReview == nil,
         let destinationBoardId = deferred.first?.boardId,
         destinationBoardId != currentBoardId,
         availableBoards.contains(where: { $0.id == destinationBoardId })
      {
        Task {
          await openBoard(id: destinationBoardId)
          guard board.id == destinationBoardId else { return }
          boardTab = .board
          consumeSharedListingImport()
        }
      }
    }
  }

  func resolvePendingSharedListingImport() {
    if let pendingSharedListingImport {
      HomeboardSharedImportStore.remove(id: pendingSharedListingImport.id)
    }
    pendingSharedListingImport = nil
  }

  func applyListingCreateResponse(
    _ response: MobileBoardLoadResponse,
    localListingID: ListingPreview.ID,
    boardId: String,
    storageKey: String
  ) {
    localShortlistsByBoard[storageKey]?.removeAll { $0.id == localListingID }
    if let serverListingID = matchingServerListingID(
      forLocalID: localListingID,
      in: response.board
    ) {
      serverListingIDByLocalID[localListingID] = serverListingID
    }
    guard board.id == boardId else {
      persist()
      return
    }
    board = boardByApplyingRemovalTombstones(response.board, storageKey: storageKey)
    profile = RentalProfile(remote: response.profile)
    applyLocalBoardContributions()
    storeCurrentBoardSnapshot()
    persist()
  }

  func resumePendingListingMutations(boardId: String) {
    guard authSession != nil else { return }
    let storageKey = boardId
    for listing in pendingListingCreatesByBoard[storageKey] ?? [] {
      enqueueListingUpload(
        localListingID: listing.id,
        boardId: boardId,
        storageKey: storageKey
      )
    }
    for listingID in pendingServerListingRemovalIDsByBoard[boardId] ?? [] {
      enqueueServerListingRemoval(listingID: listingID, boardId: boardId)
    }
  }

  func enqueueListingUpload(
    localListingID: String,
    boardId: String,
    storageKey: String
  ) {
    let previousUpload = listingUploadTask
    listingUploadTask = Task { [weak self] in
      await previousUpload?.value
      guard let self else { return }
      await self.uploadPendingListing(
        localListingID: localListingID,
        boardId: boardId,
        storageKey: storageKey
      )
    }
  }

  func uploadPendingListing(
    localListingID: String,
    boardId: String,
    storageKey: String
  ) async {
    guard
      let session = authSession,
      let listing = pendingListingCreatesByBoard[storageKey]?.first(where: {
        $0.id == localListingID
      })
    else { return }

    do {
      var listingForUpload = listing
      if let previewID = HomeboardSharedImportStore.previewImageID(from: listing.photoURL) {
        if let previewData = HomeboardSharedImportStore.previewImageData(for: previewID) {
          let uploadedURL = try await api.uploadListingImage(
            accessToken: session.accessToken,
            boardId: boardId,
            data: previewData
          )
          listingForUpload.photoURL = uploadedURL
          replacePendingListingPhoto(
            localListingID: localListingID,
            storageKey: storageKey,
            photoURL: uploadedURL
          )
          HomeboardSharedImportStore.discardPreviewImage(for: previewID)
        } else {
          listingForUpload.photoURL = ""
          replacePendingListingPhoto(
            localListingID: localListingID,
            storageKey: storageKey,
            photoURL: ""
          )
        }
      }
      let response = try await api.addListing(
        accessToken: session.accessToken,
        boardId: boardId,
        listing: listingForUpload
      )
      guard !Task.isCancelled, authSession?.userId == session.userId, board.id == boardId else {
        return
      }
      guard let serverListingID = matchingServerListingID(for: listingForUpload, in: response.board) else {
        boardError = "The listing reached the board, but Homeboard could not reconcile its saved copy. It will retry safely."
        persist()
        return
      }

      let latestLocalListing = pendingListingCreatesByBoard[storageKey]?.first(where: {
        $0.id == localListingID
      }) ?? listing
      serverListingIDByLocalID[localListingID] = serverListingID

      if pendingLocalListingRemovalIDs.remove(localListingID) != nil {
        pendingListingCreatesByBoard[storageKey]?.removeAll { $0.id == localListingID }
        localShortlistsByBoard[storageKey]?.removeAll { $0.id == localListingID }
        removedServerListingIDsByBoard[boardId, default: []].insert(serverListingID)
        pendingServerListingRemovalIDsByBoard[boardId, default: []].insert(serverListingID)
        persist()

        do {
          let removalResponse = try await api.archiveListing(
            accessToken: session.accessToken,
            boardId: boardId,
            listingId: serverListingID
          )
          pendingServerListingRemovalIDsByBoard[boardId]?.remove(serverListingID)
          if board.id == boardId {
            applyRemoteMutation(removalResponse, clearing: [.shortlist])
            boardFeedback = "Listing moved to Recently Deleted."
          } else {
            persist()
          }
        } catch {
          boardError = "\(readable(error)) Homeboard kept it hidden and will retry the removal."
          persist()
        }
        return
      }

      var reconciledResponse = response
      let statusChangedWhileSaving = latestLocalListing.status.lowercased() != "saved"
      let noteChangedWhileSaving = latestLocalListing.groupNote != listing.groupNote
        || !latestLocalListing.groupNote.isEmpty
      if statusChangedWhileSaving || noteChangedWhileSaving {
        reconciledResponse = try await api.updateListing(
          accessToken: session.accessToken,
          boardId: boardId,
          listingId: serverListingID,
          status: statusChangedWhileSaving
            ? serverListingStatus(latestLocalListing.status)
            : nil,
          note: noteChangedWhileSaving ? latestLocalListing.groupNote : nil
        )
      }

      pendingListingCreatesByBoard[storageKey]?.removeAll { $0.id == localListingID }
      removedServerListingIDsByBoard[boardId]?.remove(serverListingID)
      removedListingIdentityKeysByBoard[boardId]?.remove(
        listingIdentityKey(listingForUpload)
      )
      applyListingCreateResponse(
        reconciledResponse,
        localListingID: localListingID,
        boardId: boardId,
        storageKey: storageKey
      )
      boardFeedback = "\(listing.title) is shared with the board."
    } catch {
      guard !Task.isCancelled, authSession?.userId == session.userId else { return }
      boardError = "\(readable(error)) The listing is still saved on this device and will retry."
      persist()
    }
  }

  func replacePendingListingPhoto(
    localListingID: ListingPreview.ID,
    storageKey: String,
    photoURL: String
  ) {
    if let index = pendingListingCreatesByBoard[storageKey]?.firstIndex(where: {
      $0.id == localListingID
    }) {
      pendingListingCreatesByBoard[storageKey]?[index].photoURL = photoURL
    }
    if let index = localShortlistsByBoard[storageKey]?.firstIndex(where: {
      $0.id == localListingID
    }) {
      localShortlistsByBoard[storageKey]?[index].photoURL = photoURL
    }
    if let index = board.shortlist.firstIndex(where: { $0.id == localListingID }) {
      board.shortlist[index].photoURL = photoURL
    }
    storeCurrentBoardSnapshot()
    persist()
  }

  func enqueueServerListingRemoval(listingID: String, boardId: String) {
    let previousUpload = listingUploadTask
    listingUploadTask = Task { [weak self] in
      await previousUpload?.value
      guard let self, let session = self.authSession else { return }
      guard self.pendingServerListingRemovalIDsByBoard[boardId]?.contains(listingID) == true else {
        return
      }
      do {
        let response = try await self.api.archiveListing(
          accessToken: session.accessToken,
          boardId: boardId,
          listingId: listingID
        )
        guard !Task.isCancelled,
              self.authSession?.userId == session.userId,
              self.board.id == boardId else { return }
        self.pendingServerListingRemovalIDsByBoard[boardId]?.remove(listingID)
        if self.board.id == boardId {
          self.applyRemoteMutation(response, clearing: [.shortlist])
        } else {
          self.persist()
        }
      } catch {
        guard !Task.isCancelled, self.authSession?.userId == session.userId else { return }
        self.boardError = "\(self.readable(error)) Homeboard kept it hidden and will retry the removal."
        self.persist()
      }
    }
  }

  @discardableResult
  func commitSharedListingImportIfComplete(
    _ shared: HomeboardSharedImportStore.PendingImport
  ) -> Bool {
    guard !shared.requiresReview else { return false }
    guard
      let address = shared.address?.trimmingCharacters(in: .whitespacesAndNewlines),
      !address.isEmpty,
      let price = shared.price,
      let bedrooms = shared.bedrooms,
      let bathrooms = shared.bathrooms
    else {
      return false
    }

    let sourceURL = shared.canonicalURL ?? shared.url
    let normalizedUnit = shared.unit?
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .uppercased() ?? ""
    let alreadySaved = board.shortlist.contains {
      let existing = $0.sourceURL.trimmingCharacters(in: .whitespacesAndNewlines)
      let existingUnit = $0.unit
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .uppercased()
      return !existing.isEmpty
        && existing == sourceURL
        && existingUnit == normalizedUnit
    }
    if alreadySaved {
      HomeboardSharedImportStore.discardPreviewImage(for: shared.id)
      boardFeedback = "That exact source is already on this board."
      pendingSharedListingImport = nil
      return true
    }

    let formatted: (Double) -> String = { value in
      value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }
    let addressLocation = address
      .split(separator: ",", maxSplits: 1)
      .dropFirst()
      .first?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let location = shared.neighborhood
      ?? shared.city
      ?? addressLocation
      ?? "Location still being verified"
    let capturedPageTitle = shared.pageTitle?
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let displayTitle = capturedPageTitle.isEmpty ? address : capturedPageTitle
    let unit = shared.unit?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let photoURL = HomeboardSharedImportStore.hasPreviewImage(for: shared.id)
      ? HomeboardSharedImportStore.previewImageReference(for: shared.id)
      : ""
    let contactInfo: ListingContactInfo? = nil

    addManualListing(
      title: displayTitle,
      location: location,
      priceLine: "$\(Int(price.rounded()).formatted()) / month",
      commuteLine: "Compare group commutes",
      summary: shared.summary ?? "Collected from \(shared.sourceName ?? "the original listing source").",
      fitLabel: "New from \(shared.sourceName ?? "shared link")",
      sourceURL: sourceURL,
      photoURL: photoURL,
      unit: unit,
      bedrooms: formatted(bedrooms),
      bathrooms: formatted(bathrooms),
      squareFeet: shared.squareFeet,
      availableDate: shared.availableDate,
      amenities: shared.amenities,
      modelInsights: shared.modelInsights,
      address: address,
      latitude: shared.latitude,
      longitude: shared.longitude,
      contact: contactInfo
    )
    pendingSharedListingImport = nil
    pendingMacPairingRequest = nil
    return boardError == nil
  }

  #if DEBUG
  func handleDebugURL(_ components: [String]) {
    guard let first = components.first else { return }
    switch first {
    case "welcome":
      let page = Int(components.dropFirst().first ?? "0") ?? 0
      UserDefaults.standard.set(min(max(page, 0), 1), forKey: "homeboard.debug.welcomePage")
      if isGuestPreview {
        clearGuestPreviewState()
      }
      currentScreen = .welcome
      persist()
    case "preview":
      openPreviewBoard()
      if let tabName = components.dropFirst().first {
        switch tabName {
        case "search", "map", "board":
          openBoardTab(.board)
        case "shortlist":
          openBoardTab(.shortlist)
        case "updates":
          openBoardTab(.updates)
        default:
          break
        }
      }
    default:
      break
    }
  }
  #endif

  enum LocalContributionKind: Hashable {
    case shortlist
    case questions
    case activity
    case members
  }

  func applyRemoteMutation(_ response: MobileBoardLoadResponse, clearing kinds: Set<LocalContributionKind>) {
    guard authSession != nil, response.board.id == board.id else { return }
    let key = boardStorageKey()
    board = boardByApplyingRemovalTombstones(response.board, storageKey: key)
    profile = RentalProfile(remote: response.profile)
    if kinds.contains(.shortlist) {
      localShortlistsByBoard[key] = pendingListingCreatesByBoard[key] ?? []
    }
    if kinds.contains(.questions) { localQuestionsByBoard[key] = [] }
    if kinds.contains(.activity) { localActivityByBoard[key] = [] }
    if kinds.contains(.members) { localMembersByBoard[key] = [] }
    storeCurrentBoardSnapshot()
    persist()
  }

  func boardByApplyingRemovalTombstones(
    _ remoteBoard: MobileBoard,
    storageKey: String
  ) -> MobileBoard {
    let removedIDs = removedServerListingIDsByBoard[storageKey] ?? []
    let removedIdentityKeys = removedListingIdentityKeysByBoard[storageKey] ?? []
    var filtered = remoteBoard
    guard !removedIDs.isEmpty || !removedIdentityKeys.isEmpty else { return filtered }
    filtered.shortlist.removeAll {
      removedIDs.contains($0.id)
        || removedIdentityKeys.contains(listingIdentityKey($0))
    }
    return filtered
  }

  func listingIdentityKey(_ listing: ListingPreview) -> String {
    let source = listing.sourceURL
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased()
      .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    let unit = listing.unit
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased()
    if !source.isEmpty {
      return "source:\(source)|unit:\(unit)"
    }
    let title = listing.title
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased()
      .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    let location = listing.location
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased()
      .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    return "address:\(title)|unit:\(unit)|location:\(location)"
  }

  func matchingServerListingID(
    for localListing: ListingPreview,
    in remoteBoard: MobileBoard
  ) -> String? {
    let source = localListing.sourceURL.trimmingCharacters(in: .whitespacesAndNewlines)
    let unit = localListing.unit.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    if !source.isEmpty,
       let match = remoteBoard.shortlist.first(where: {
         $0.sourceURL.trimmingCharacters(in: .whitespacesAndNewlines) == source
           && $0.unit.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == unit
       })
    {
      return match.id
    }
    return remoteBoard.shortlist.first(where: {
      $0.title.caseInsensitiveCompare(localListing.title) == .orderedSame
        && $0.unit.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == unit
    })?.id
  }

  func matchingServerListingID(
    forLocalID localListingID: String,
    in remoteBoard: MobileBoard
  ) -> String? {
    serverListingIDByLocalID[localListingID]
      ?? remoteBoard.shortlist.first(where: { $0.id == localListingID })?.id
  }

  func persist() {
    #if DEBUG
    // Fixture state and credentials must never survive into an ordinary launch.
    if UITestFixtureState.enabled { return }
    #endif
    let accountSession = AccountSessionPersistence(
      currentScreen: currentScreen,
      authMode: authMode,
      boardTab: boardTab,
      account: account,
      authenticatedAuthUserID: authSession?.userId ?? restoredAuthUserID,
      membershipState: authenticatedMembershipState,
      availableBoards: availableBoards,
      pendingConfirmationEmail: pendingConfirmationEmail
    )
    let profileRecord = ProfilePersistence(
      profile: profile,
      localProfilesByBoard: localProfilesByBoard
    )
    let boardsListings = BoardsListingsPersistence(
      board: board,
      localShortlistsByBoard: localShortlistsByBoard,
      localQuestionsByBoard: localQuestionsByBoard,
      localActivityByBoard: localActivityByBoard,
      localMembersByBoard: localMembersByBoard,
      localChatMessagesByBoard: localChatMessagesByBoard,
      localBoardsById: localBoardsById,
      listingInventory: listingInventory,
      listingInventoryNextCursor: listingInventoryNextCursor,
      listingInventoryHasMore: listingInventoryHasMore
    )
    let onboarding = OnboardingPersistence(
      onboardingCreationRequestId: onboardingCreationRequestId,
      onboardingMessages: onboardingMessages
    )
    let pendingOperations = PendingOperationsPersistence(
      pendingListingCreatesByBoard: pendingListingCreatesByBoard,
      pendingLocalListingRemovalIDs: pendingLocalListingRemovalIDs,
      pendingServerListingRemovalIDsByBoard: pendingServerListingRemovalIDsByBoard,
      serverListingIDByLocalID: serverListingIDByLocalID,
      removedServerListingIDsByBoard: removedServerListingIDsByBoard,
      removedListingIdentityKeysByBoard: removedListingIdentityKeysByBoard
    )

    writePersistenceRecord(accountSession, key: accountSessionPersistenceKey)
    writePersistenceRecord(profileRecord, key: profilePersistenceKey)
    writePersistenceRecord(boardsListings, key: boardsListingsPersistenceKey)
    writePersistenceRecord(onboarding, key: onboardingPersistenceKey)
    writePersistenceRecord(pendingOperations, key: pendingOperationsPersistenceKey)

    // A failed or undecodable Keychain read must not be converted into a
    // deletion just because unrelated app state was persisted.
    if let authSession {
      NativeAuthSessionStore.save(authSession)
    }
  }

  func restore() {
    let defaults = UserDefaults.standard
    let legacyData = defaults.data(forKey: legacyPersistenceKey)
    let legacySnapshot = legacyData.flatMap {
      try? JSONDecoder().decode(LegacyPersistedState.self, from: $0)
    }
    if legacyData != nil, legacySnapshot == nil {
      // Keep every missing destination untouched. The legacy bytes remain in
      // place for a future decoder or support build to recover.
      unreadablePersistenceKeys.formUnion(
        persistenceKeys.filter { defaults.data(forKey: $0) == nil }
      )
    }

    var restoredBoardData = false

    if let record: AccountSessionPersistence = readPersistenceRecord(
      AccountSessionPersistence.self,
      key: accountSessionPersistenceKey
    ) {
      currentScreen = record.currentScreen
      authMode = record.authMode
      boardTab = record.boardTab ?? .board
      account = record.account
      restoredAuthUserID = record.authenticatedAuthUserID
      authenticatedMembershipState = record.membershipState
      availableBoards = record.availableBoards
      pendingConfirmationEmail = record.pendingConfirmationEmail ?? ""
    } else if defaults.data(forKey: accountSessionPersistenceKey) == nil,
              let snapshot = legacySnapshot {
      currentScreen = snapshot.currentScreen
      authMode = snapshot.authMode
      boardTab = snapshot.boardTab ?? .board
      account = snapshot.account
      restoredAuthUserID = snapshot.authenticatedAuthUserID
      availableBoards = snapshot.availableBoards
      pendingConfirmationEmail = snapshot.pendingConfirmationEmail ?? ""
    }

    if let record: ProfilePersistence = readPersistenceRecord(
      ProfilePersistence.self,
      key: profilePersistenceKey
    ) {
      profile = record.profile
      localProfilesByBoard = record.localProfilesByBoard
    } else if defaults.data(forKey: profilePersistenceKey) == nil,
              let snapshot = legacySnapshot {
      profile = snapshot.profile
      localProfilesByBoard = snapshot.localProfilesByBoard
    }

    if let record: BoardsListingsPersistence = readPersistenceRecord(
      BoardsListingsPersistence.self,
      key: boardsListingsPersistenceKey
    ) {
      board = record.board
      localShortlistsByBoard = record.localShortlistsByBoard
      localQuestionsByBoard = record.localQuestionsByBoard
      localActivityByBoard = record.localActivityByBoard
      localMembersByBoard = record.localMembersByBoard
      localChatMessagesByBoard = record.localChatMessagesByBoard ?? [:]
      localBoardsById = record.localBoardsById
      listingInventory = record.listingInventory ?? record.board.suggestions ?? []
      listingInventoryNextCursor = record.listingInventoryNextCursor
      listingInventoryHasMore = record.listingInventoryHasMore ?? false
      restoredBoardData = true
    } else if defaults.data(forKey: boardsListingsPersistenceKey) == nil,
              let snapshot = legacySnapshot {
      board = snapshot.board
      localShortlistsByBoard = snapshot.localShortlistsByBoard
      localQuestionsByBoard = snapshot.localQuestionsByBoard
      localActivityByBoard = snapshot.localActivityByBoard
      localMembersByBoard = snapshot.localMembersByBoard
      localChatMessagesByBoard = snapshot.localChatMessagesByBoard ?? [:]
      localBoardsById = snapshot.localBoardsById
      listingInventory = snapshot.board.suggestions ?? []
      restoredBoardData = true
    }

    if let record: OnboardingPersistence = readPersistenceRecord(
      OnboardingPersistence.self,
      key: onboardingPersistenceKey
    ) {
      onboardingCreationRequestId = record.onboardingCreationRequestId
      onboardingMessages = record.onboardingMessages
    } else if defaults.data(forKey: onboardingPersistenceKey) == nil,
              let snapshot = legacySnapshot {
      onboardingCreationRequestId = snapshot.onboardingCreationRequestId
      onboardingMessages = snapshot.onboardingMessages
    }

    if let record: PendingOperationsPersistence = readPersistenceRecord(
      PendingOperationsPersistence.self,
      key: pendingOperationsPersistenceKey
    ) {
      pendingListingCreatesByBoard = record.pendingListingCreatesByBoard ?? [:]
      pendingLocalListingRemovalIDs = record.pendingLocalListingRemovalIDs ?? []
      pendingServerListingRemovalIDsByBoard = record.pendingServerListingRemovalIDsByBoard ?? [:]
      serverListingIDByLocalID = record.serverListingIDByLocalID ?? [:]
      removedServerListingIDsByBoard = record.removedServerListingIDsByBoard ?? [:]
      removedListingIdentityKeysByBoard = record.removedListingIdentityKeysByBoard ?? [:]
    } else if defaults.data(forKey: pendingOperationsPersistenceKey) == nil,
              let snapshot = legacySnapshot {
      pendingListingCreatesByBoard = snapshot.pendingListingCreatesByBoard ?? [:]
      pendingLocalListingRemovalIDs = snapshot.pendingLocalListingRemovalIDs ?? []
      pendingServerListingRemovalIDsByBoard = snapshot.pendingServerListingRemovalIDsByBoard ?? [:]
      serverListingIDByLocalID = snapshot.serverListingIDByLocalID ?? [:]
      removedServerListingIDsByBoard = snapshot.removedServerListingIDsByBoard ?? [:]
      removedListingIdentityKeysByBoard = snapshot.removedListingIdentityKeysByBoard ?? [:]
    }

    // Invite links are bearer credentials and intentionally never migrate out
    // of the old blob into UserDefaults.
    pendingInviteCode = ""
    if restoredBoardData {
      applyLocalBoardContributions()
    }

    if legacySnapshot != nil {
      persist()
      let migrationCompleted = persistenceKeys.allSatisfy {
        defaults.data(forKey: $0) != nil && !unreadablePersistenceKeys.contains($0)
      }
      if migrationCompleted {
        defaults.removeObject(forKey: legacyPersistenceKey)
      }
    }
  }

  func readPersistenceRecord<Payload: Codable>(
    _ type: Payload.Type,
    key: String
  ) -> Payload? {
    guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
    do {
      let record = try JSONDecoder().decode(
        VersionedPersistenceRecord<Payload>.self,
        from: data
      )
      guard record.schemaVersion == persistenceSchemaVersion else {
        unreadablePersistenceKeys.insert(key)
        return nil
      }
      return record.payload
    } catch {
      unreadablePersistenceKeys.insert(key)
      return nil
    }
  }

  func writePersistenceRecord<Payload: Codable>(_ payload: Payload, key: String) {
    guard !unreadablePersistenceKeys.contains(key) else { return }
    let record = VersionedPersistenceRecord(
      schemaVersion: persistenceSchemaVersion,
      payload: payload
    )
    guard let data = try? JSONEncoder().encode(record) else { return }
    UserDefaults.standard.set(data, forKey: key)
  }

  func boardStorageKey(for board: MobileBoard? = nil) -> String {
    let resolvedBoard = board ?? self.board
    if let id = resolvedBoard.id, !id.isEmpty {
      return id
    }
    if !resolvedBoard.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return "draft-\(resolvedBoard.title.lowercased())"
    }
    return "draft"
  }

  func appendLocalActivity(_ message: String) {
    let key = boardStorageKey()
    var items = localActivityByBoard[key] ?? []
    items.insert(message, at: 0)
    localActivityByBoard[key] = Array(items.prefix(12))
  }

  func applyLocalBoardContributions() {
    let key = boardStorageKey()
    let isDeviceLocalBoard = board.id.map {
      $0.hasPrefix("local-") || $0.hasPrefix("preview-")
    } ?? true

    if !isDeviceLocalBoard {
      board.members.removeAll {
        $0.userId.isEmpty
          && $0.roommateId == nil
          && $0.status != "commute point"
      }
    }

    let localShortlist = localShortlistsByBoard[key] ?? []
    if !localShortlist.isEmpty {
      var merged = localShortlist
      for item in board.shortlist where !merged.contains(where: {
        $0.id == item.id || listingIdentityKey($0) == listingIdentityKey(item)
      }) {
        merged.append(item)
      }
      board.shortlist = merged
    }

    let localQuestions = localQuestionsByBoard[key] ?? []
    if !localQuestions.isEmpty {
      var merged = localQuestions
      for item in board.openQuestions where !merged.contains(where: { $0.caseInsensitiveCompare(item) == .orderedSame }) {
        merged.append(item)
      }
      board.openQuestions = merged
    }

    let localActivity = localActivityByBoard[key] ?? []
    if !localActivity.isEmpty {
      var merged = localActivity
      for item in board.recentActivity where !merged.contains(where: { $0.caseInsensitiveCompare(item) == .orderedSame }) {
        merged.append(item)
      }
      board.recentActivity = merged
    }

    let localMembers = (localMembersByBoard[key] ?? []).filter {
      isDeviceLocalBoard || $0.status == "commute point"
    }
    if !localMembers.isEmpty {
      var merged = board.members
      for item in localMembers where !merged.contains(where: {
        $0.id == item.id
          || (!item.userId.isEmpty && $0.userId == item.userId)
          || ($0.name.caseInsensitiveCompare(item.name) == .orderedSame
              && $0.status == item.status)
      }) {
        merged.append(item)
      }
      board.members = merged
    }

    ensureCurrentAccountMemberPresence()
  }

  func recentlyDeletedDate(from value: String) -> Date? {
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = fractional.date(from: value) { return date }
    return ISO8601DateFormatter().date(from: value)
  }

  func purgeExpiredLocalRecentlyDeletedListings() {
    let cutoff = Date().addingTimeInterval(-7 * 24 * 60 * 60)
    let retained: ([ListingPreview]?) -> [ListingPreview] = { listings in
      (listings ?? []).filter { listing in
        guard let deletedAt = listing.deletedAt,
              let date = self.recentlyDeletedDate(from: deletedAt)
        else { return true }
        return date > cutoff
      }
    }
    let currentBoardRecentlyDeleted = board.recentlyDeleted
    board.recentlyDeleted = retained(currentBoardRecentlyDeleted)

    var updatedBoards = localBoardsById
    for (key, var targetBoard) in updatedBoards {
      targetBoard.recentlyDeleted = retained(targetBoard.recentlyDeleted)
      updatedBoards[key] = targetBoard
    }
    localBoardsById = updatedBoards
  }

  func removePersistedStressTestListings() {
    let prefix = "debug-stress-listing-"
    board.shortlist.removeAll { $0.id.hasPrefix(prefix) }

    var updatedShortlists = localShortlistsByBoard
    for (key, var list) in updatedShortlists {
      list.removeAll { $0.id.hasPrefix(prefix) }
      updatedShortlists[key] = list
    }
    localShortlistsByBoard = updatedShortlists

    var updatedBoards = localBoardsById
    for (key, var targetBoard) in updatedBoards {
      targetBoard.shortlist.removeAll { $0.id.hasPrefix(prefix) }
      updatedBoards[key] = targetBoard
    }
    localBoardsById = updatedBoards

    var updatedCreates = pendingListingCreatesByBoard
    for (key, var list) in updatedCreates {
      list.removeAll { $0.id.hasPrefix(prefix) }
      updatedCreates[key] = list
    }
    pendingListingCreatesByBoard = updatedCreates
  }

  func storeCurrentBoardSnapshot() {
    guard let boardId = board.id else { return }
    localBoardsById[boardId] = board
    localProfilesByBoard[boardId] = profile
  }

  func ensureCurrentAccountMemberPresence() {
    let canSynthesizeLocalMember = board.id.map {
      $0.hasPrefix("local-") || $0.hasPrefix("preview-")
    } ?? true
    guard canSynthesizeLocalMember else { return }

    let resolvedName = profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      ? account?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      : profile.name.trimmingCharacters(in: .whitespacesAndNewlines)

    guard !resolvedName.isEmpty else { return }

    let normalizedName = resolvedName.lowercased()
    if board.members.contains(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == normalizedName }) {
      return
    }

    let budgetLine = formattedBudgetLine(min: profile.budgetMin, max: profile.budgetMax)
    let commuteLine = commuteTargets(from: profile).first ?? "Commute still open"
    let member = MemberPreferenceCard(
      name: resolvedName,
      budgetLine: budgetLine,
      commuteDestination: profile.commuteTarget.isEmpty ? nil : profile.commuteTarget,
      commuteAccess: profile.commuteAccess,
      commuteLine: commuteLine,
      priorities: profile.priorities.isEmpty ? ["still open"] : profile.priorities,
      dealbreakers: profile.dealbreakers,
      neighborhoods: profile.neighborhoods,
      status: profile.isBoardReady ? "profile complete" : "profile building"
    )

    board.members.insert(member, at: 0)

    let key = boardStorageKey()
    var members = localMembersByBoard[key] ?? []
    if !members.contains(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == normalizedName }) {
      members.insert(member, at: 0)
      localMembersByBoard[key] = members
    }
  }

}
