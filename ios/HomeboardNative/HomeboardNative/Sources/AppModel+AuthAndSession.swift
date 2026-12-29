import Foundation
import Observation
import Security
import AuthenticationServices
import UIKit

extension AppModel {
  func bootstrap() async {
    if didBootstrap {
      if !didFinishBootstrap {
        await withCheckedContinuation { continuation in
          bootstrapWaiters.append(continuation)
        }
      }
      return
    }
    didBootstrap = true
    defer {
      didFinishBootstrap = true
      bootstrapWaiters.forEach { $0.resume() }
      bootstrapWaiters.removeAll()
    }
    guard let session = authSession else { return }

    // RootView starts this refresh underneath the launch intro. When a board was
    // restored from disk, keep it available so the intro can hand off directly
    // to useful content while the network refresh finishes in the background.
    let canShowRestoredBoard = currentScreen == .board && board.id != nil
    isBootstrapping = !canShowRestoredBoard
    isRestoredBoardRefreshing = canShowRestoredBoard
    defer {
      isBootstrapping = false
      isRestoredBoardRefreshing = false
      persist()
    }

    do {
      let response = try await api.fetchBootstrapSession(accessToken: session.accessToken)
      guard applySessionResponse(response, session: session) else { return }
      if let firstBoard = response.boards.first {
        if let activeBoard = response.activeBoard,
           activeBoard.board.id == firstBoard.id {
          applyBoardLoadResponse(activeBoard, id: firstBoard.id)
        } else {
          try await loadBoard(id: firstBoard.id)
        }
      } else if response.membershipState == .authenticatedNoMembership {
        seedOnboardingMessagesIfNeeded()
        currentScreen = .onboarding
      } else {
        boardError = "The server did not confirm this account's board membership. Your saved board is still available."
      }
    } catch HomeboardAPIError.unauthorized {
      do {
        let refreshed = try await api.refreshSession(refreshToken: session.refreshToken)
        guard authSession?.userId == session.userId else { return }
        authSession = refreshed
        NativeAuthSessionStore.save(refreshed)
        let response = try await api.fetchBootstrapSession(accessToken: refreshed.accessToken)
        guard applySessionResponse(response, session: refreshed) else { return }
        if let firstBoard = response.boards.first {
          if let activeBoard = response.activeBoard,
             activeBoard.board.id == firstBoard.id {
            applyBoardLoadResponse(activeBoard, id: firstBoard.id)
          } else {
            try await loadBoard(id: firstBoard.id)
          }
        } else if response.membershipState == .authenticatedNoMembership {
          seedOnboardingMessagesIfNeeded()
          currentScreen = .onboarding
        } else {
          boardError = "The server did not confirm this account's board membership. Your saved board is still available."
        }
      } catch HomeboardAPIError.unauthorized {
        // A failed refresh is not a successful identity transition. Preserve
        // the Keychain session and every cached workspace record for retry.
        boardError = "Homeboard could not renew this session. Your saved board is still on this device."
      } catch {
        boardError = readable(error)
      }
    } catch {
      // A slow board or temporary backend failure is not an expired login.
      // Keep the restored board/session visible and let the user retry instead
      // of refreshing auth and replaying the same long request.
      boardError = readable(error)
    }
  }

  func openAuth(mode: AuthMode, inviteCode: String = "") {
    authError = nil
    authFeedback = nil
    authMode = mode
    let inviteToken = normalizedInviteToken(from: inviteCode)
    if !inviteToken.isEmpty {
      pendingInviteCode = inviteToken
    }
    currentScreen = .auth
    persist()
  }

  func openWelcomeFromGuestPreview() {
    clearGuestPreviewState()
    opensWelcomeOnAccessPage = false
    #if DEBUG
    UserDefaults.standard.set(0, forKey: "homeboard.debug.welcomePage")
    #endif
    currentScreen = .welcome
    persist()
  }

  @discardableResult
  func saveInviteForAppleSignIn(code rawCode: String) -> Bool {
    let inviteCode = normalizedInviteToken(from: rawCode)
    guard !inviteCode.isEmpty else {
      authError = "Open an invite link or paste its token first."
      return false
    }

    authError = nil
    pendingInviteCode = inviteCode
    persist()
    return true
  }

  func openBoardTab(_ tab: BoardTab) {
    // Errors belong to the action that produced them. Do not carry a stale
    // network error into Group just because the user changed tabs.
    boardError = nil
    boardTab = tab
    currentScreen = .board
    persist()
  }

  func startInviteJoin(code rawCode: String) async {
    let inviteCode = normalizedInviteToken(from: rawCode)
    guard !inviteCode.isEmpty else {
      authError = "Open an invite link or paste its token first."
      return
    }

    authError = nil
    pendingInviteCode = inviteCode

    if authSession != nil {
      incomingLinkError = nil
      do {
        try await acceptInvite(code: inviteCode)
        persist()
      } catch {
        incomingLinkError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
      }
      return
    }

    opensWelcomeOnAccessPage = true
    currentScreen = .welcome
    persist()
  }

  func completeAuth(name: String, email: String) {
    let resolvedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let resolvedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)

    account = LocalAccount(
      name: resolvedName.isEmpty ? "Homeboard user" : resolvedName,
      email: resolvedEmail
    )

    if profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      profile.name = account?.name ?? ""
    }

    onboardingMessages = [
      OnboardingChatMessage(
        role: .assistant,
        content: "Set up your rental search by adding a city, roommates, budget, move-in timing, commute, and neighborhoods."
      )
    ]
    currentScreen = .onboarding
    persist()
  }

  func submitAppleAuth(
    identityToken: String,
    nonce: String,
    displayName: String?,
    inviteCode: String = ""
  ) async {
    authError = nil
    authFeedback = nil
    isAuthLoading = true
    defer {
      isAuthLoading = false
      persist()
    }

    do {
      var session = try await api.signInWithApple(
        identityToken: identityToken,
        nonce: nonce
      )

      if let appleName = displayName?
        .trimmingCharacters(in: .whitespacesAndNewlines),
         !appleName.isEmpty {
        try? await api.updateDisplayName(
          accessToken: session.accessToken,
          displayName: appleName
        )
        session.displayName = appleName
      }

      authSession = session
      NativeAuthSessionStore.save(session)

      let normalizedInvite = inviteCode
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .uppercased()
      if !normalizedInvite.isEmpty {
        pendingInviteCode = normalizedInvite
      }

      let response = try await api.fetchSession(accessToken: session.accessToken)
      guard applySessionResponse(response, session: session) else { return }
      pendingConfirmationEmail = ""
      await preparePostAuthenticationPrompts()
    } catch {
      let message = readable(error)
      let normalized = message.lowercased()
      if normalized.contains("provider")
          && (normalized.contains("not enabled") || normalized.contains("unsupported")) {
        authError = "Apple sign-in is not enabled in Homeboard's Supabase project yet. Enable the Apple provider, then try again."
      } else {
        authError = readableAuthError(error, email: "your Apple account")
      }
    }
  }

  func continueWithAppReviewInvite(code rawCode: String) async {
    authError = nil
    authFeedback = nil
    isAuthLoading = true
    defer {
      isAuthLoading = false
      persist()
    }

    let inviteCode = normalizedInviteToken(from: rawCode)
    do {
      let session = try await api.signInForAppReview(inviteCode: inviteCode)
      authSession = session
      NativeAuthSessionStore.save(session)
      pendingInviteCode = inviteCode

      let response = try await api.fetchSession(accessToken: session.accessToken)
      guard applySessionResponse(response, session: session) else { return }
      try await acceptInvite(code: inviteCode)
    } catch {
      authError = readableAuthError(error, email: "App Review")
    }
  }

  func submitAuth(name: String, email: String, password: String, inviteCode: String = "") async {
    authError = nil
    authFeedback = nil

    let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let trimmedPassword = password.trimmingCharacters(in: .whitespacesAndNewlines)

    if authMode == .createAccount && trimmedName.isEmpty {
      authError = "Add your name before continuing."
      return
    }

    if !isValidEmail(trimmedEmail) {
      authError = "Enter a real email address."
      return
    }

    if trimmedPassword.count < 8 {
      authError = "Password must be at least 8 characters."
      return
    }

    isAuthLoading = true
    defer {
      isAuthLoading = false
      persist()
    }

    do {
      let session: NativeAuthSession
      if authMode == .createAccount {
        switch try await api.signUp(
          name: trimmedName,
          email: trimmedEmail,
          password: trimmedPassword
        ) {
        case .authenticated(let authenticatedSession):
          session = authenticatedSession
        case .confirmationRequired(let confirmationEmail):
          pendingConfirmationEmail = confirmationEmail
          authMode = .signIn
          authFeedback = "Account created. Confirm the email we sent to \(confirmationEmail), then return here and sign in."
          return
        }
      } else {
        session = try await api.signIn(
          email: trimmedEmail,
          password: trimmedPassword
        )
      }

      authSession = session
      NativeAuthSessionStore.save(session)

      let normalizedInvite = inviteCode
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .uppercased()
      if !normalizedInvite.isEmpty {
        pendingInviteCode = normalizedInvite
      }

      let response = try await api.fetchSession(accessToken: session.accessToken)
      guard applySessionResponse(response, session: session) else { return }
      pendingConfirmationEmail = ""
      await preparePostAuthenticationPrompts()
    } catch {
      authError = readableAuthError(error, email: trimmedEmail)
    }
  }

  func resendSignUpConfirmation(email: String) async {
    authError = nil
    authFeedback = nil
    let normalizedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard isValidEmail(normalizedEmail) else {
      authError = "Enter the email address you used to create the account."
      return
    }

    isAuthLoading = true
    defer {
      isAuthLoading = false
      persist()
    }
    do {
      try await api.resendSignUpConfirmation(email: normalizedEmail)
      pendingConfirmationEmail = normalizedEmail
      authFeedback = "Confirmation email resent to \(normalizedEmail)."
    } catch {
      authError = readableAuthError(error, email: normalizedEmail)
    }
  }

  func retryAuthenticatedSession() async {
    authError = nil
    authFeedback = nil
    guard let session = authSession else {
      authError = "Sign in again before reconnecting."
      return
    }

    isAuthLoading = true
    defer {
      isAuthLoading = false
      persist()
    }
    do {
      do {
        let response = try await api.fetchSession(accessToken: session.accessToken)
        guard applySessionResponse(response, session: session) else { return }
      } catch HomeboardAPIError.unauthorized {
        let refreshed = try await api.refreshSession(refreshToken: session.refreshToken)
        guard authSession?.userId == session.userId else { return }
        authSession = refreshed
        NativeAuthSessionStore.save(refreshed)
        let response = try await api.fetchSession(accessToken: refreshed.accessToken)
        guard applySessionResponse(response, session: refreshed) else { return }
      }
      pendingConfirmationEmail = ""
      await preparePostAuthenticationPrompts()
    } catch {
      authError = readableAuthError(error, email: session.email)
    }
  }

  func preparePostAuthenticationPrompts() async {
    showsPostAuthInvitePrompt = false
    showsPostAuthNotificationPrompt = await NativePushService.shouldOfferAuthorization()
    if !showsPostAuthNotificationPrompt {
      showsPostAuthInvitePrompt = true
    }
  }

  func continueAfterAuthentication(inviteCode rawCode: String?) async {
    authError = nil
    let inviteCode = (rawCode ?? "")
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .uppercased()

    if inviteCode.isEmpty {
      continueAfterAuthenticationWithoutInvite()
      return
    }

    isAuthLoading = true
    defer {
      isAuthLoading = false
      persist()
    }

    do {
      try await acceptInvite(code: inviteCode)
      pendingInviteCode = ""
      showsPostAuthInvitePrompt = false
    } catch {
      authError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
  }

  func respondToPostAuthNotificationPrompt(enableNotifications: Bool) async {
    guard showsPostAuthNotificationPrompt, !isNotificationPermissionLoading else { return }
    isNotificationPermissionLoading = true
    defer {
      isNotificationPermissionLoading = false
      showsPostAuthNotificationPrompt = false
      showsPostAuthInvitePrompt = true
      persist()
    }

    if enableNotifications {
      // A declined system prompt should never block the user from finishing sign-in.
      try? await NativePushService.requestAuthorization()
    }
  }

  func continueAfterAuthenticationWithoutInvite() {
    authError = nil
    pendingInviteCode = ""
    showsPostAuthInvitePrompt = false

    guard let firstBoard = availableBoards.first else {
      guard authenticatedMembershipState == .authenticatedNoMembership else {
        authError = "Homeboard has not confirmed that this account has no boards. Your cached data was kept; retry the connection."
        persist()
        return
      }
      profile.name = account?.name ?? profile.name
      seedOnboardingMessagesIfNeeded()
      currentScreen = .onboarding
      persist()
      return
    }

    let cachedBoard = localBoardsById[firstBoard.id]
    if let cachedBoard {
      board = boardByApplyingRemovalTombstones(cachedBoard, storageKey: firstBoard.id)
      profile = localProfilesByBoard[firstBoard.id] ?? profile
      listingInventory = cachedBoard.suggestions ?? []
      listingInventoryNextCursor = nil
      listingInventoryHasMore = false
      listingInventoryError = nil
      applyLocalBoardContributions()
      HomeboardSharedImportStore.setActiveBoard(firstBoard.id)
    }

    currentScreen = .board
    boardTab = .board
    isBoardLoading = cachedBoard == nil
    persist()

    Task {
      defer {
        isBoardLoading = false
        persist()
      }
      do {
        try await loadBoard(id: firstBoard.id)
      } catch {
        boardError = (error as? LocalizedError)?.errorDescription
          ?? error.localizedDescription
      }
    }
  }

  func requestPasswordReset(email: String) async {
    authError = nil
    authFeedback = nil
    let normalizedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard isValidEmail(normalizedEmail) else {
      authError = "Enter the email address attached to your account first."
      return
    }

    isAuthLoading = true
    defer { isAuthLoading = false }
    do {
      try await api.requestPasswordReset(email: normalizedEmail)
      authFeedback = "Password reset sent. Open the email on this device, choose a new password, then return here to sign in."
    } catch {
      authError = readable(error)
    }
  }

  func signOut() {
    let session = authSession
    let memoryUserId = session?.userId ?? account?.id
    let pushToken = UserDefaults.standard.string(forKey: pushTokenKey)
    let apiClient = api
    if let memoryUserId {
      commuteService.purgeAccount(memoryUserId)
    }
    NativeAuthSessionStore.delete()
    clearSessionState()
    persist()
    if let session, let pushToken {
      Task {
        try? await apiClient.unregisterPushDevice(
          accessToken: session.accessToken,
          token: pushToken
        )
      }
    }
  }

  @discardableResult
  func createInvite() async -> BoardInvitationSummary? {
    boardError = nil
    inviteFeedback = nil
    boardFeedback = nil

    guard let session = authSession, let boardId = board.id else {
      boardError = "Open a real board before creating invites."
      return nil
    }

    isBoardLoading = true
    defer {
      isBoardLoading = false
      persist()
    }

    do {
      let response = try await api.createInvitation(
        accessToken: session.accessToken,
        boardId: boardId
      )
      inviteFeedback = "Single-use roommate link ready. Share it with the person joining this board."
      try await loadBoard(id: boardId)
      return response.invitation
    } catch {
      boardError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
      return nil
    }
  }

  func revokeInvite(_ invitation: BoardInvitationSummary) {
    guard invitation.status == "pending", let session = authSession else { return }
    Task {
      do {
        try await api.revokeInvitation(accessToken: session.accessToken, invitationId: invitation.id)
        if let boardId = board.id { try await loadBoard(id: boardId) }
        inviteFeedback = "Shareable invite canceled."
      } catch {
        boardError = readable(error)
      }
      persist()
    }
  }

  func deleteAccount() {
    guard let session = authSession, !deletingAccount else { return }
    deletingAccount = true
    let epoch = sessionEpoch
    Task {
      defer { deletingAccount = false }
      do {
        var authorizationCode: String?
        if session.authProvider == "apple" {
          do {
            authorizationCode = try await appleAccountDeletionAuthorizer.requestAuthorizationCode()
          } catch let error as ASAuthorizationError where error.code == .canceled {
            boardError = "Account deletion was canceled because Apple confirmation was canceled."
            persist()
            return
          } catch {
            // Account deletion must remain available even when Apple cannot
            // issue a fresh authorization code. The server records the skipped
            // revocation and continues deleting Homeboard data.
            authorizationCode = nil
          }
        }
        guard sessionEpoch == epoch else { return }
        let result = try await api.deleteAccount(
          accessToken: session.accessToken,
          appleAuthorizationCode: authorizationCode
        )
        guard sessionEpoch == epoch else { return }
        commuteService.purgeAccount(session.userId)
        HomeboardShareDiagnosticStore.clear()
        HomeboardShareBootDiagnosticStore.clear()
        NativeAuthSessionStore.delete()
        clearSessionState()
        deletionNotice = result.notice(usedApple: session.authProvider == "apple")
      } catch {
        guard epoch == sessionEpoch else { return }
        deletionNotice = "We couldn't confirm deletion. Check your connection and try again or contact support@joinhomeboard.com."
        boardError = readable(error)
      }
      persist()
    }
  }

  func acceptInvite(code rawCode: String) async throws {
    let inviteCode = normalizedInviteToken(from: rawCode)
    guard let session = authSession else {
      throw HomeboardAPIError.missingSession
    }
    let requestEpoch = sessionEpoch

    let response = try await api.acceptInvitation(accessToken: session.accessToken, inviteCode: inviteCode)
    guard requestEpoch == sessionEpoch, authSession?.userId == session.userId else { return }
    board = boardByApplyingRemovalTombstones(response.board, storageKey: response.boardId)
    HomeboardSharedImportStore.setActiveBoard(response.boardId)
    consumeSharedListingImport()
    profile = RentalProfile(remote: response.profile)
    if !availableBoards.contains(where: { $0.id == response.boardId }) {
      availableBoards.insert(
        MobileBoardSummary(id: response.boardId, title: response.board.title, city: response.board.city, createdAt: "", updatedAt: ""),
        at: 0
      )
    }
    currentScreen = .board
    inviteFeedback = "You joined \(response.board.title)."
    pendingInviteCode = ""
    boardTab = .board
  }

  func joinBoardFromWorkspace(code rawCode: String) async {
    boardError = nil
    let inviteCode = normalizedInviteToken(from: rawCode)
    guard !inviteCode.isEmpty else {
      boardError = "Open an invite link or paste its token first."
      return
    }

    guard authSession != nil else {
      pendingInviteCode = inviteCode
      currentScreen = .auth
      authMode = .signIn
      persist()
      return
    }

    boardError = nil
    inviteFeedback = nil
    isBoardLoading = true
    defer {
      isBoardLoading = false
      persist()
    }

    do {
      try await acceptInvite(code: inviteCode)
    } catch {
      boardError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
  }

  func returnHome() {
    currentScreen = .welcome
    persist()
  }

  func resetToWelcome() {
    currentScreen = .welcome
    persist()
  }

  func applySessionResponse(_ response: MobileSessionResponse, session: NativeAuthSession) -> Bool {
    guard authSession?.userId == session.userId else { return false }
    let authenticatedAccountChanged: Bool
    if let cachedAppUserID = account?.id {
      authenticatedAccountChanged = cachedAppUserID != response.user.id
    } else if let restoredAuthUserID {
      authenticatedAccountChanged = restoredAuthUserID != session.userId
    } else {
      authenticatedAccountChanged = false
    }

    // This is the only automatic workspace-clear path: both the auth session
    // and application user have been confirmed by a successful API response.
    if authenticatedAccountChanged,
       let previousAccountID = restoredAuthUserID ?? account?.id {
      commuteService.purgeAccount(previousAccountID)
    }
    if authenticatedAccountChanged {
      clearWorkspaceStateForAccountTransition()
    }

    var resolvedSession = session
    if response.user.authProviders?.contains("apple") == true {
      resolvedSession.authProvider = "apple"
    } else if resolvedSession.authProvider == nil {
      resolvedSession.authProvider = response.user.authProviders?.first
    }
    authSession = resolvedSession
    NativeAuthSessionStore.save(resolvedSession)
    restoredAuthUserID = session.userId
    account = LocalAccount(id: response.user.id, name: response.user.displayName, email: response.user.email)
    authenticatedMembershipState = response.membershipState
    if !response.boards.isEmpty || response.membershipState == .authenticatedNoMembership {
      availableBoards = response.boards
    }
    if profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      profile.name = response.user.displayName
    }
    return true
  }

  func clearSessionState() {
    sessionEpoch = UUID()
    blockListRequest = UUID()
    blockedUsers.removeAll()
    blockedUsersError = nil
    isBlockedUsersLoading = false
    PendingNativeDiagnostics.resetConsent()
    activeListingInventoryRequestID = nil
    listingUploadTask?.cancel()
    listingUploadTask = nil
    onboardingPersistenceTask?.cancel()
    onboardingPersistenceTask = nil
    authSession = nil
    restoredAuthUserID = nil
    authenticatedMembershipState = nil
    account = nil
    availableBoards = []
    pendingInviteCode = ""
    pendingConfirmationEmail = ""
    onboardingCreationRequestId = nil
    board = .empty
    boardExpenseLedger = nil
    boardExpenseLedgerBoardID = nil
    replyToBoardMessageId = nil
    profile = RentalProfile()
    onboardingMessages = []
    localShortlistsByBoard = [:]
    localQuestionsByBoard = [:]
    localActivityByBoard = [:]
    localMembersByBoard = [:]
    localChatMessagesByBoard = [:]
    localBoardsById = [:]
    localProfilesByBoard = [:]
    pendingListingCreatesByBoard = [:]
    pendingLocalListingRemovalIDs = []
    pendingServerListingRemovalIDsByBoard = [:]
    serverListingIDByLocalID = [:]
    removedServerListingIDsByBoard = [:]
    removedListingIdentityKeysByBoard = [:]
    recentlyDeletedPurgeBoardIDs = []
    listingInventory = []
    listingInventoryNextCursor = nil
    listingInventoryHasMore = false
    listingInventoryError = nil
    pendingSharedListingImport = nil
    HomeboardSharedImportStore.clearAccountData()
    UserDefaults.standard.set(false, forKey: "homeboard.guide.first-listing.pending")
    authError = nil
    authFeedback = nil
    showsPostAuthInvitePrompt = false
    showsPostAuthNotificationPrompt = false
    isNotificationPermissionLoading = false
    opensWelcomeOnAccessPage = false
    onboardingError = nil
    boardFeedback = nil
    inviteFeedback = nil
    boardError = nil
    currentScreen = .welcome
  }

  /// Board snapshots and optimistic member data are device-local conveniences,
  /// not authorization. They must never survive a change in authenticated user.
  func clearWorkspaceStateForAccountTransition() {
    sessionEpoch = UUID()
    blockListRequest = UUID()
    blockedUsers.removeAll()
    blockedUsersError = nil
    isBlockedUsersLoading = false
    PendingNativeDiagnostics.resetConsent()
    activeListingInventoryRequestID = nil
    listingUploadTask?.cancel()
    listingUploadTask = nil
    onboardingPersistenceTask?.cancel()
    onboardingPersistenceTask = nil
    availableBoards = []
    authenticatedMembershipState = nil
    onboardingCreationRequestId = nil
    board = .empty
    boardExpenseLedger = nil
    boardExpenseLedgerBoardID = nil
    replyToBoardMessageId = nil
    profile = RentalProfile()
    onboardingMessages = []
    localShortlistsByBoard = [:]
    localQuestionsByBoard = [:]
    localActivityByBoard = [:]
    localMembersByBoard = [:]
    localChatMessagesByBoard = [:]
    localBoardsById = [:]
    localProfilesByBoard = [:]
    pendingListingCreatesByBoard = [:]
    pendingLocalListingRemovalIDs = []
    pendingServerListingRemovalIDsByBoard = [:]
    serverListingIDByLocalID = [:]
    removedServerListingIDsByBoard = [:]
    removedListingIdentityKeysByBoard = [:]
    recentlyDeletedPurgeBoardIDs = []
    listingInventory = []
    listingInventoryNextCursor = nil
    listingInventoryHasMore = false
    listingInventoryError = nil
    pendingSharedListingImport = nil
    HomeboardSharedImportStore.clearAccountData()
    boardTab = .board
    boardError = nil
    boardFeedback = nil
    inviteFeedback = nil
  }

  func markLegacyProjectIgnored() {
    boardFeedback = "Use HomeboardNative as the active iOS app. HomeboardIOS is legacy scratch work."
  }

  func readable(_ error: Error) -> String {
    (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
  }

  func readableAuthError(_ error: Error, email: String) -> String {
    let message = readable(error)
    let normalized = message.lowercased()
    if normalized.contains("email not confirmed") {
      pendingConfirmationEmail = email
      authMode = .signIn
      return "Confirm the email sent to \(email), then sign in. You can resend it below."
    }
    if normalized.contains("invalid login credentials") {
      return "That email and password do not match."
    }
    if normalized.contains("user already registered") {
      authMode = .signIn
      return "An account already exists for that email. Sign in instead."
    }
    if authSession != nil,
       (normalized.contains("could not reach homeboard")
        || normalized.contains("could not connect")
        || normalized.contains("timed out")) {
      return "You are signed in, but Homeboard's data service is offline. Start the backend, then tap Retry connection."
    }
    return message
  }

  func serverListingStatus(_ status: String) -> String {
    switch status.lowercased() {
    case "saved": return "maybe"
    case "touring": return "toured"
    case "passed": return "rejected"
    case "top choice": return "interested"
    default: return status.lowercased()
    }
  }

}
