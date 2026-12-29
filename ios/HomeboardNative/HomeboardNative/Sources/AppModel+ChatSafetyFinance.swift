import Foundation
import Observation
import Security
import AuthenticationServices
import UIKit

extension AppModel {
  func sendBoardMessage() async {
    let message = boardMessageDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !message.isEmpty else { return }
    guard let session = authSession, let boardId = board.id else {
      boardError = "Open a real board before sending messages."
      return
    }
    let replyToMessageId = replyToBoardMessageId
    let requestEpoch = sessionEpoch

    boardError = nil
    boardFeedback = nil
    boardMessageDraft = ""
    replyToBoardMessageId = nil

    let temporaryID = UUID().uuidString
    board.chatMessages.append(
      BoardMessage(
        id: temporaryID,
        role: "user",
        authorUserId: account?.id,
        authorName: account?.name ?? authSession?.displayName ?? "You",
        content: message,
        createdAt: ISO8601DateFormatter().string(from: Date()),
        replyToMessageId: replyToMessageId
      )
    )
    storeCurrentBoardSnapshot()

    isBoardLoading = true
    defer {
      isBoardLoading = false
      persist()
    }

    do {
      let response = try await api.sendBoardMessage(
        accessToken: session.accessToken,
        boardId: boardId,
        content: message,
        messageId: temporaryID,
        replyToMessageId: replyToMessageId
      )
      guard requestEpoch == sessionEpoch,
            authSession?.userId == session.userId,
            board.id == boardId else { return }
      board = response.board
      profile = RentalProfile(remote: response.profile)
    } catch {
      guard requestEpoch == sessionEpoch, authSession?.userId == session.userId else { return }
      board.chatMessages.removeAll { $0.id == temporaryID }
      storeCurrentBoardSnapshot()
      boardError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
      if boardMessageDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        boardMessageDraft = message
      }
      if replyToBoardMessageId == nil {
        replyToBoardMessageId = replyToMessageId
      }
    }
  }

  func beginChatReply(to message: BoardMessage) {
    replyToBoardMessageId = message.id
    boardError = nil
  }

  func cancelChatReply() {
    replyToBoardMessageId = nil
  }

  func canModerateMessage(_ message: BoardMessage) -> Bool {
    ChatModerationPolicy.canModerate(message, currentAppUserId: account?.id)
  }

  @discardableResult
  func reportMessage(
    _ message: BoardMessage,
    reason: ContentReportReason,
    details: String
  ) async -> Bool {
    guard canModerateMessage(message),
          let session = authSession,
          let boardId = board.id else {
      boardError = "This message cannot be reported."
      return false
    }
    let epoch = sessionEpoch
    let origin = board.id
    do {
      try await api.reportMessage(
        accessToken: session.accessToken,
        boardId: boardId,
        messageId: message.id,
        reason: reason,
        details: details.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          ? nil
          : details.trimmingCharacters(in: .whitespacesAndNewlines)
      )
      guard epoch == sessionEpoch, origin == board.id else { return false }
      board.chatMessages = ChatModerationPolicy.hidingMessage(
        id: message.id,
        from: board.chatMessages
      )
      if replyToBoardMessageId == message.id { replyToBoardMessageId = nil }
      storeCurrentBoardSnapshot()
      boardFeedback = "Thanks. We review reports within 24 hours."
      boardError = nil
      persist()
      return true
    } catch {
      guard epoch == sessionEpoch, origin == board.id else { return false }
      boardError = readable(error)
      return false
    }
  }

  func reportSharedContent(kind: String, id: String, reason: ContentReportReason, details: String) async -> Bool {
    guard let session = authSession, let boardId = board.id else { return false }
    let epoch = sessionEpoch
    do {
      try await api.reportSharedContent(accessToken: session.accessToken, boardId: boardId,
        kind: kind, itemId: id, reason: reason, details: details)
      guard epoch == sessionEpoch, board.id == boardId else { return false }
      await refreshCurrentBoardSilently()
      guard epoch == sessionEpoch, board.id == boardId else { return false }
      if kind == "expense" { _ = await loadBoardExpenses() }
      return epoch == sessionEpoch
    } catch {
      if epoch == sessionEpoch { boardError = readable(error) }
      return false
    }
  }

  @discardableResult
  func blockUser(from message: BoardMessage) async -> Bool {
    guard canModerateMessage(message), let author = message.authorUserId else { return false }
    return await blockMember(id: author, name: message.authorName ?? "Member")
  }

  func blockMember(id blockedUserId: String, name: String) async -> Bool {
    guard let session = authSession, !blockedUserId.isEmpty, blockedUserId != account?.id else {
      boardError = "This user cannot be blocked."
      return false
    }
    let epoch = sessionEpoch
    let origin = board.id
    do {
      try await api.blockUser(accessToken: session.accessToken, blockedUserId: blockedUserId)
      guard epoch == sessionEpoch, origin == board.id else { return false }
      board.chatMessages = ChatModerationPolicy.hidingMessages(
        authoredBy: blockedUserId,
        from: board.chatMessages
      )
      if let replyId = replyToBoardMessageId,
         !board.chatMessages.contains(where: { $0.id == replyId }) {
        replyToBoardMessageId = nil
      }
      blockListRequest = UUID()
      isBlockedUsersLoading = false
      if !blockedUsers.contains(where: { $0.userId == blockedUserId }) {
        blockedUsers.insert(
          BlockedUser(
            userId: blockedUserId,
            displayName: name,
            blockedAt: ISO8601DateFormatter().string(from: Date())
          ),
          at: 0
        )
      }
      storeCurrentBoardSnapshot()
      boardFeedback = "\(name) is blocked."
      boardError = nil
      persist()
      await refreshCurrentBoardSilently()
      guard epoch == sessionEpoch, origin == board.id else { return false }
      _ = await loadBoardExpenses()
      return epoch == sessionEpoch
    } catch {
      guard epoch == sessionEpoch, origin == board.id else { return false }
      boardError = readable(error)
      return false
    }
  }

  func loadBlockedUsers() async {
    guard let session = authSession else { return }
    let request = UUID()
    blockListRequest = request
    isBlockedUsersLoading = true
    blockedUsersError = nil
    defer { if blockListRequest == request { isBlockedUsersLoading = false } }
    do {
      let users = try await api.listBlocks(accessToken: session.accessToken)
      guard blockListRequest == request else { return }
      blockedUsers = users
    } catch {
      guard blockListRequest == request else { return }
      blockedUsersError = readable(error)
    }
  }

  func unblockUser(_ blockedUser: BlockedUser) async {
    guard let session = authSession else { return }
    let epoch = sessionEpoch
    do {
      try await api.unblockUser(accessToken: session.accessToken, userId: blockedUser.userId)
      guard epoch == sessionEpoch else { return }
      blockListRequest = UUID()
      isBlockedUsersLoading = false
      blockedUsers.removeAll { $0.userId == blockedUser.userId }
      if let boardId = board.id { try await loadBoard(id: boardId) }
      guard epoch == sessionEpoch else { return }
      boardFeedback = "\(blockedUser.displayName) is unblocked."
      blockedUsersError = nil
      persist()
    } catch {
      guard epoch == sessionEpoch else { return }
      blockedUsersError = readable(error)
    }
  }

  func loadBoardExpenses() async -> BoardExpenseLedger? {
    guard let session = authSession, let boardId = board.id else {
      boardError = "Open a real board before tracking group money."
      return nil
    }
    prepareBoardExpenseLedger(for: boardId)
    let requestEpoch = sessionEpoch
    do {
      let ledger = try await api.loadBoardExpenses(accessToken: session.accessToken, boardId: boardId)
      guard requestEpoch == sessionEpoch,
            authSession?.userId == session.userId,
            board.id == boardId else { return nil }
      boardExpenseLedgerBoardID = boardId
      boardExpenseLedger = ledger
      return ledger
    } catch is CancellationError {
      // SwiftUI cancels view-bound ledger refreshes when the user moves between
      // the Group hub, chat, and Finance. That is navigation lifecycle control,
      // not a user-facing failure.
      return nil
    } catch {
      guard requestEpoch == sessionEpoch,
            authSession?.userId == session.userId,
            board.id == boardId else { return nil }
      boardError = readable(error)
      return nil
    }
  }

  func addBoardExpense(
    description: String,
    category: String,
    amountCents: Int,
    boardListingId: String? = nil,
    paidByUserId: String? = nil,
    splitUserIds: [String]? = nil
  ) async -> BoardExpenseLedger? {
    boardError = nil
    guard let session = authSession, let boardId = board.id else {
      boardError = "Open a real board before tracking group money."
      return nil
    }
    prepareBoardExpenseLedger(for: boardId)
    let requestEpoch = sessionEpoch
    do {
      let ledger = try await api.addBoardExpense(
        accessToken: session.accessToken,
        boardId: boardId,
        description: description,
        category: category,
        amountCents: amountCents,
        boardListingId: boardListingId,
        paidByUserId: paidByUserId,
        splitUserIds: splitUserIds
      )
      guard requestEpoch == sessionEpoch,
            authSession?.userId == session.userId,
            board.id == boardId else { return nil }
      boardExpenseLedgerBoardID = boardId
      boardExpenseLedger = ledger
      boardFeedback = "Expense added to the group ledger."
      return ledger
    } catch is CancellationError {
      return nil
    } catch {
      guard requestEpoch == sessionEpoch,
            authSession?.userId == session.userId,
            board.id == boardId else { return nil }
      boardError = readable(error)
      return nil
    }
  }

  func prepareBoardExpenseLedger(for boardId: String) {
    guard boardExpenseLedgerBoardID != boardId else { return }
    boardExpenseLedgerBoardID = boardId
    boardExpenseLedger = nil
  }

  func addBoardUpdate(_ rawMessage: String) async -> Bool {
    let message = rawMessage.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !message.isEmpty, !isPostingBoardUpdate else { return false }

    let requestEpoch = sessionEpoch
    isPostingBoardUpdate = true
    defer {
      isPostingBoardUpdate = false
      persist()
    }

    boardError = nil
    boardFeedback = nil
    let temporaryID = UUID().uuidString
    board.chatMessages.append(
      BoardMessage(
        id: temporaryID,
        role: "user",
        authorName: account?.name ?? authSession?.displayName ?? "You",
        content: message,
        createdAt: ISO8601DateFormatter().string(from: Date())
      )
    )
    storeCurrentBoardSnapshot()
    persist()

    guard let session = authSession,
          let boardId = board.id,
          !boardId.hasPrefix("local-"),
          !boardId.hasPrefix("preview-") else {
      boardFeedback = "Message added."
      return true
    }

    do {
      let response = try await api.addBoardUpdate(
        accessToken: session.accessToken,
        boardId: boardId,
        content: message,
        messageId: temporaryID
      )
      guard requestEpoch == sessionEpoch, authSession?.userId == session.userId, board.id == boardId else { return false }
      applyRemoteMutation(response, clearing: [.activity])
      boardFeedback = "Message sent."
      return true
    } catch {
      guard requestEpoch == sessionEpoch, authSession?.userId == session.userId, board.id == boardId else { return false }
      board.chatMessages.removeAll { $0.id == temporaryID }
      storeCurrentBoardSnapshot()
      boardError = "\(readable(error)) Your message was put back in the composer."
      return false
    }
  }

  func addOpenQuestion(_ question: String) {
    _ = question
    boardError = nil
    boardFeedback = nil
    boardError = "Start a group decision from a saved place. It completes only after every member responds."
  }

  func submitBoardDecision(question: String, resolution: String? = nil) async -> Bool {
    _ = question
    _ = resolution
    boardError = nil
    boardFeedback = nil
    boardError = "Start a group decision from a saved place. It completes only after every member responds."
    return false
  }

  func removeOpenQuestion(_ question: String) {
    _ = question
    boardFeedback = nil
    boardError = "Group decisions cannot be removed by one member."
  }

  func resolveOpenQuestion(_ question: String, resolution: String) {
    _ = question
    _ = resolution
    boardFeedback = nil
    boardError = "One member cannot resolve a group decision. Everyone must respond."
  }

  func uploadListingImage(_ data: Data) async -> String? {
    guard let session = authSession, let boardId = board.id, !boardId.hasPrefix("local-") else { return nil }
    do {
      let url = try await api.uploadListingImage(accessToken: session.accessToken, boardId: boardId, data: data)
      guard authSession?.userId == session.userId, board.id == boardId else { return nil }
      return url
    } catch {
      guard authSession?.userId == session.userId else { return nil }
      boardError = readable(error)
      return nil
    }
  }

  func registerPushToken(_ token: String) {
    UserDefaults.standard.set(token, forKey: pushTokenKey)
    guard let session = authSession else { return }
    Task {
      do {
        try await api.registerPushDevice(accessToken: session.accessToken, token: token)
      } catch {
        guard authSession?.userId == session.userId else { return }
        boardError = readable(error)
      }
    }
  }

  func uploadPendingNativeDiagnostics() async {
    guard PendingNativeDiagnostics.enabled, let session = authSession else { return }
    let epoch = sessionEpoch
    let payloads = PendingNativeDiagnostics.snapshot()
    guard !payloads.isEmpty else { return }
    do {
      try await api.uploadNativeDiagnostics(
        accessToken: session.accessToken,
        payloads: payloads
      )
      guard sessionEpoch == epoch else { return }
      PendingNativeDiagnostics.removeFirst(payloads.count)
    } catch {
      // Keep diagnostics queued for the next authenticated launch.
    }
  }

  func submitBugReport(
    description: String,
    currentScreen: String,
    deviceKind: String
  ) async throws -> MobileBugReportResponse {
    guard let session = authSession else {
      throw HomeboardAPIError.missingSession
    }

    await refreshVersionInfo()

    return try await api.submitBugReport(
      accessToken: session.accessToken,
      description: description,
      currentScreen: currentScreen,
      boardId: board.id,
      deviceKind: deviceKind,
      boardLoaded: board.id != nil,
      boardCount: availableBoards.count,
      memberCount: board.members.count,
      savedListingCount: board.shortlist.count,
      shareDiagnostics: HomeboardShareReportDiagnostics.exportText(),
      apiVersion: apiVersion,
      apiCommit: apiCommit,
      apiVersionError: apiVersionError
    )
  }

  func openBoardChatNotification(boardId: String) async {
    guard authSession != nil else { return }
    await openBoard(id: boardId)
    openBoardTab(.updates)
  }

  func handleIncomingURL(_ url: URL) {
    let components = url.pathComponents.filter { $0 != "/" }
    let queryCode = URLComponents(url: url, resolvingAgainstBaseURL: false)?
      .queryItems?
      .first(where: { $0.name == "invite" || $0.name == "code" })?
      .value

    if url.scheme == "homeboard", url.host == "preview" || url.host == "debug" {
      openPreviewBoard()
      let tab = (url.host == "preview" ? components.first : components.dropFirst().first) ?? "shortlist"
      switch tab {
      case "shortlist":
        openBoardTab(.shortlist)
      case "updates":
        openBoardTab(.updates)
      default:
        openBoardTab(.board)
      }
      return
    }

    if let pairing = MacDevicePairingRequest(url: url) {
      pendingMacPairingRequest = pairing
      return
    }

    if url.scheme == "homeboard", url.host == "share" {
      let sourceURL = URLComponents(
        url: url,
        resolvingAgainstBaseURL: false
      )?
      .queryItems?
      .first(where: { $0.name == "url" })?
      .value
      if let sourceURL {
        pendingSharedListingImport = HomeboardSharedImportStore.PendingImport(url: sourceURL)
      }
      return
    }

    if url.scheme == "homeboard", url.host == "import" {
      consumeSharedListingImport()
      return
    }

    let code: String?
    if url.scheme == "homeboard", url.host == "invite" {
      code = components.first
    } else if let inviteIndex = components.firstIndex(of: "invite"), components.indices.contains(inviteIndex + 1) {
      code = components[inviteIndex + 1]
    } else {
      code = queryCode
    }
    guard let code else { return }
    let inviteCode = normalizedInviteToken(from: code)
    guard !inviteCode.isEmpty else { return }

    // Preserve the newest incoming link immediately, then serialize its board
    // acceptance after session bootstrap so a cold launch cannot load the
    // account's first board over the invited board.
    pendingInviteCode = inviteCode
    persist()
    Task {
      await bootstrap()
      guard pendingInviteCode == inviteCode else { return }
      await startInviteJoin(code: inviteCode)
    }
  }

  func approveMacPairing(_ pairing: MacDevicePairingRequest) async throws -> String {
    guard let session = authSession else {
      throw HomeboardAPIError.missingSession
    }
    let response = try await api.approveMacDevicePairing(
      accessToken: session.accessToken,
      request: pairing
    )
    pendingMacPairingRequest = nil
    return response.deviceName
  }

}
