import Foundation
import Observation
import Security
import AuthenticationServices
import UIKit

enum AppleAccountDeletionAuthorizationError: LocalizedError {
  case requestInProgress
  case missingAuthorizationCode

  var errorDescription: String? {
    switch self {
    case .requestInProgress:
      return "Apple confirmation is already in progress."
    case .missingAuthorizationCode:
      return "Apple did not return a usable confirmation code."
    }
  }
}

@MainActor
final class AppleAccountDeletionAuthorizer: NSObject,
  ASAuthorizationControllerDelegate,
  ASAuthorizationControllerPresentationContextProviding {
  var continuation: CheckedContinuation<String, Error>?
  var controller: ASAuthorizationController?

  func requestAuthorizationCode() async throws -> String {
    guard continuation == nil else {
      throw AppleAccountDeletionAuthorizationError.requestInProgress
    }
    return try await withCheckedThrowingContinuation { continuation in
      self.continuation = continuation
      let request = ASAuthorizationAppleIDProvider().createRequest()
      request.requestedScopes = []
      let controller = ASAuthorizationController(authorizationRequests: [request])
      self.controller = controller
      controller.delegate = self
      controller.presentationContextProvider = self
      controller.performRequests()
    }
  }

  func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
    UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows)
      .first { $0.isKeyWindow }
      ?? ASPresentationAnchor()
  }

  func authorizationController(
    controller: ASAuthorizationController,
    didCompleteWithAuthorization authorization: ASAuthorization
  ) {
    guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
          let codeData = credential.authorizationCode,
          let code = String(data: codeData, encoding: .utf8),
          !code.isEmpty else {
      finish(.failure(AppleAccountDeletionAuthorizationError.missingAuthorizationCode))
      return
    }
    finish(.success(code))
  }

  func authorizationController(
    controller: ASAuthorizationController,
    didCompleteWithError error: Error
  ) {
    finish(.failure(error))
  }

  private func finish(_ result: Result<String, Error>) {
    let continuation = continuation
    self.continuation = nil
    controller = nil
    continuation?.resume(with: result)
  }
}

func normalizedInviteToken(from rawValue: String) -> String {
  let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
  let candidate: String

  if trimmed.contains("/"), let lastComponent = trimmed.split(separator: "/").last {
    candidate = String(lastComponent).split(separator: "?").first.map(String.init) ?? String(lastComponent)
  } else {
    candidate = trimmed
  }

  let normalized = candidate
    .uppercased()
    .filter { $0.isLetter || $0.isNumber }
  return String(normalized.prefix(128))
}

enum ChatModerationPolicy {
  static func canModerate(_ message: BoardMessage, currentAppUserId: String?) -> Bool {
    message.role == "user"
      && message.authorUserId != nil
      && message.authorUserId != currentAppUserId
  }

  static func hidingMessage(
    id: String,
    from messages: [BoardMessage]
  ) -> [BoardMessage] {
    hiding(messageIDs: [id], from: messages)
  }

  static func hidingMessages(
    authoredBy userId: String,
    from messages: [BoardMessage]
  ) -> [BoardMessage] {
    let hiddenIDs = Set(messages.filter { $0.authorUserId == userId }.map(\.id))
    return hiding(messageIDs: hiddenIDs, from: messages)
  }

  private static func hiding(
    messageIDs: Set<String>,
    from messages: [BoardMessage]
  ) -> [BoardMessage] {
    messages
      .filter { !messageIDs.contains($0.id) }
      .map { message in
        var visible = message
        if let replyToMessageId = visible.replyToMessageId,
           messageIDs.contains(replyToMessageId) {
          visible.replyToMessageId = nil
        }
        return visible
      }
  }
}

@Observable
@MainActor
final class AppModel {
  enum Screen: String, Codable {
    case welcome
    case auth
    case onboarding
    case board
  }

  enum AuthMode: String, Codable {
    case createAccount
    case signIn
  }

  enum BoardTab: String, Codable {
    case board
    case shortlist
    case compare
    case updates
    case members
    case setup
  }

  struct VersionedPersistenceRecord<Payload: Codable>: Codable {
    var schemaVersion: Int
    var payload: Payload
  }

  struct AccountSessionPersistence: Codable {
    var currentScreen: Screen
    var authMode: AuthMode
    var boardTab: BoardTab?
    var account: LocalAccount?
    var authenticatedAuthUserID: String?
    var membershipState: MobileMembershipState?
    var availableBoards: [MobileBoardSummary]
    var pendingConfirmationEmail: String?
  }

  struct ProfilePersistence: Codable {
    var profile: RentalProfile
    var localProfilesByBoard: [String: RentalProfile]
  }

  struct BoardsListingsPersistence: Codable {
    var board: MobileBoard
    var localShortlistsByBoard: [String: [ListingPreview]]
    var localQuestionsByBoard: [String: [String]]
    var localActivityByBoard: [String: [String]]
    var localMembersByBoard: [String: [MemberPreferenceCard]]
    var localChatMessagesByBoard: [String: [BoardMessage]]?
    var localBoardsById: [String: MobileBoard]
    var listingInventory: [ListingPreview]?
    var listingInventoryNextCursor: String?
    var listingInventoryHasMore: Bool?
  }

  struct OnboardingPersistence: Codable {
    var onboardingCreationRequestId: String?
    var onboardingMessages: [OnboardingChatMessage]
  }

  struct PendingOperationsPersistence: Codable {
    var pendingListingCreatesByBoard: [String: [ListingPreview]]?
    var pendingLocalListingRemovalIDs: Set<String>?
    var pendingServerListingRemovalIDsByBoard: [String: Set<String>]?
    var serverListingIDByLocalID: [String: String]?
    var removedServerListingIDsByBoard: [String: Set<String>]?
    var removedListingIdentityKeysByBoard: [String: Set<String>]?
  }

  /// Decoder for the single pre-v1 snapshot. It is retained only to migrate
  /// existing installs into the independent records above.
  struct LegacyPersistedState: Codable {
    var currentScreen: Screen
    var authMode: AuthMode
    var boardTab: BoardTab?
    var board: MobileBoard
    var account: LocalAccount?
    var authenticatedAuthUserID: String?
    var availableBoards: [MobileBoardSummary]
    var pendingInviteCode: String
    var pendingConfirmationEmail: String?
    var onboardingCreationRequestId: String?
    var profile: RentalProfile
    var onboardingMessages: [OnboardingChatMessage]
    var localShortlistsByBoard: [String: [ListingPreview]]
    var localQuestionsByBoard: [String: [String]]
    var localActivityByBoard: [String: [String]]
    var localMembersByBoard: [String: [MemberPreferenceCard]]
    var localChatMessagesByBoard: [String: [BoardMessage]]?
    var localBoardsById: [String: MobileBoard]
    var localProfilesByBoard: [String: RentalProfile]
    var pendingListingCreatesByBoard: [String: [ListingPreview]]?
    var pendingLocalListingRemovalIDs: Set<String>?
    var pendingServerListingRemovalIDsByBoard: [String: Set<String>]?
    var serverListingIDByLocalID: [String: String]?
    var removedServerListingIDsByBoard: [String: Set<String>]?
    var removedListingIdentityKeysByBoard: [String: Set<String>]?
  }

  @ObservationIgnored let api: HomeboardAPI
  @ObservationIgnored let appleAccountDeletionAuthorizer = AppleAccountDeletionAuthorizer()
  let commuteService: HomeboardCommuteService
  @ObservationIgnored var didBootstrap = false
  @ObservationIgnored var didFinishBootstrap = false
  @ObservationIgnored var bootstrapWaiters: [CheckedContinuation<Void, Never>] = []
  @ObservationIgnored var activeListingInventoryRequestID: UUID?
  @ObservationIgnored var listingUploadTask: Task<Void, Never>?
  @ObservationIgnored var onboardingPersistenceTask: Task<Void, Never>?
  @ObservationIgnored var pendingListingCreatesByBoard: [String: [ListingPreview]] = [:]
  @ObservationIgnored var pendingLocalListingRemovalIDs = Set<String>()
  @ObservationIgnored var pendingServerListingRemovalIDsByBoard: [String: Set<String>] = [:]
  @ObservationIgnored var serverListingIDByLocalID: [String: String] = [:]
  @ObservationIgnored var removedServerListingIDsByBoard: [String: Set<String>] = [:]
  @ObservationIgnored var removedListingIdentityKeysByBoard: [String: Set<String>] = [:]
  @ObservationIgnored var recentlyDeletedPurgeBoardIDs = Set<String>()
  @ObservationIgnored var restoredAuthUserID: String?
  @ObservationIgnored var unreadablePersistenceKeys = Set<String>()
  @ObservationIgnored var sessionEpoch = UUID()
  let persistenceSchemaVersion = 1
  let legacyPersistenceKey = "homeboard.native.state"
  let accountSessionPersistenceKey = "homeboard.native.account-session"
  let profilePersistenceKey = "homeboard.native.profile"
  let boardsListingsPersistenceKey = "homeboard.native.boards-listings"
  let onboardingPersistenceKey = "homeboard.native.onboarding"
  let pendingOperationsPersistenceKey = "homeboard.native.pending-operations"
  let pushTokenKey = "homeboard.native.push-device-token"

  var persistenceKeys: [String] {
    [
      accountSessionPersistenceKey,
      profilePersistenceKey,
      boardsListingsPersistenceKey,
      onboardingPersistenceKey,
      pendingOperationsPersistenceKey,
    ]
  }

  var currentScreen: Screen = .welcome
  var authMode: AuthMode = .createAccount
  var boardTab: BoardTab = .board
  var board: MobileBoard = .empty
  var account: LocalAccount?
  var authSession: NativeAuthSession?
  var authenticatedMembershipState: MobileMembershipState?
  var availableBoards: [MobileBoardSummary] = []
  var pendingInviteCode = ""
  var pendingConfirmationEmail = ""
  var onboardingCreationRequestId: String?
  var profile: RentalProfile = RentalProfile()
  var onboardingMessages: [OnboardingChatMessage] = []
  var localShortlistsByBoard: [String: [ListingPreview]] = [:]
  var localQuestionsByBoard: [String: [String]] = [:]
  var localActivityByBoard: [String: [String]] = [:]
  var localMembersByBoard: [String: [MemberPreferenceCard]] = [:]
  var localChatMessagesByBoard: [String: [BoardMessage]] = [:]
  var localBoardsById: [String: MobileBoard] = [:]
  var localProfilesByBoard: [String: RentalProfile] = [:]
  var isBootstrapping = false
  var isAuthLoading = false
  var isOnboardingLoading = false
  var isBoardLoading = false
  var isRestoredBoardRefreshing = false
  var isPostingBoardUpdate = false
  var apiVersion: String?
  var apiCommit: String?
  var apiVersionError: String?
  var authError: String?
  var authFeedback: String?
  var showsPostAuthInvitePrompt = false
  var showsPostAuthNotificationPrompt = false
  var isNotificationPermissionLoading = false
  var opensWelcomeOnAccessPage = false
  var onboardingError: String?
  var boardError: String?
  var inviteFeedback: String?
  var incomingLinkError: String?
  var boardFeedback: String?
  var blockListRequest = UUID()
  var blockedUsers: [BlockedUser] = []
  var blockedUsersError: String?
  var isBlockedUsersLoading = false
  var boardExpenseLedger: BoardExpenseLedger?
  var boardExpenseLedgerBoardID: String?
  var boardMessageDraft = ""
  var replyToBoardMessageId: String?
  var visibleBoardMessages: [BoardMessage] {
    board.chatMessages
  }
  var currentBoardExpenseLedger: BoardExpenseLedger? {
    guard boardExpenseLedgerBoardID == board.id else { return nil }
    return boardExpenseLedger
  }
  var listingInventory: [ListingPreview] = []
  var listingInventoryNextCursor: String?
  var listingInventoryHasMore = false
  var isListingInventoryLoading = false
  var listingInventoryError: String?
  var deletionNotice: String?
  var deletingAccount = false
  var pendingSharedListingImport: HomeboardSharedImportStore.PendingImport?
  var pendingMacPairingRequest: MacDevicePairingRequest?
  var recentlyDeletedListings: [ListingPreview] {
    (board.recentlyDeleted ?? []).filter { listing in
      guard let deletedAt = listing.deletedAt,
            let date = recentlyDeletedDate(from: deletedAt)
      else { return true }
      return date > Date().addingTimeInterval(-7 * 24 * 60 * 60)
    }
  }
  var canPermanentlyClearRecentlyDeleted: Bool {
    if board.id?.hasPrefix("local-") == true || board.id?.hasPrefix("preview-") == true {
      return true
    }
    guard let userId = account?.id else { return false }
    return board.members.first(where: { $0.userId == userId })?.role == "owner"
  }
  var isGuestPreview: Bool {
    authSession == nil && board.id?.hasPrefix("preview-") == true && currentScreen == .board
  }
  var pendingSharedListingURL: String? {
    get {
      pendingSharedListingImport?.canonicalURL ?? pendingSharedListingImport?.url
    }
    set {
      guard let newValue else {
        pendingSharedListingImport = nil
        return
      }
      if pendingSharedListingImport == nil {
        pendingSharedListingImport = HomeboardSharedImportStore.PendingImport(url: newValue)
      } else {
        pendingSharedListingImport?.url = newValue
        pendingSharedListingImport?.canonicalURL = newValue
      }
    }
  }

  convenience init(api: HomeboardAPI = HomeboardAPI()) {
    self.init(api: api, commuteService: .shared)
  }

  init(
    api: HomeboardAPI,
    commuteService: HomeboardCommuteService
  ) {
    self.api = api
    self.commuteService = commuteService
    #if DEBUG
    let resetsForUITesting = ProcessInfo.processInfo.arguments.contains("-homeboard.resetForUITesting") || UITestFixtureState.enabled
    #else
    let resetsForUITesting = ProcessInfo.processInfo.arguments.contains("-homeboard.resetForUITesting")
    #endif
    if resetsForUITesting {
      for key in persistenceKeys + [legacyPersistenceKey] {
        UserDefaults.standard.removeObject(forKey: key)
      }
      UserDefaults.standard.set(0, forKey: "homeboard.debug.welcomePage")
      NativeAuthSessionStore.delete()
    }
    restore()
    removePersistedStressTestListings()
    purgeExpiredLocalRecentlyDeletedListings()
    authSession = NativeAuthSessionStore.load()
    // Cached membership is not proof of identity or authorization. Preserve it
    // until a successful session response identifies the current app user.
    if authSession == nil {
      clearGuestPreviewState(preservingNonPreviewBoard: true)
      opensWelcomeOnAccessPage = false
      currentScreen = .welcome
    }
    #if DEBUG
    if UITestFixtureState.enabled {
      URLProtocol.registerClass(HomeboardUITestStubProtocol.self)
      let fixture = UITestFixtureState.shared
      for key in ["search", "shortlist", "updates", "group-hub", "finance"] {
        UserDefaults.standard.set(true, forKey: "homeboard.guide.\(key).dismissed")
      }
      UserDefaults.standard.set(false, forKey: "homeboard.guide.first-listing.pending")
      authSession = UITestFixture.session // In memory only: never persist fake credentials.
      account = UITestFixture.account
      profile = UITestFixture.profile
      board = fixture.board
      availableBoards = [.init(id: UITestFixture.boardID, title: board.title, city: board.city, createdAt: "", updatedAt: "")]
      authenticatedMembershipState = .member
      currentScreen = fixture.onboarding ? .onboarding : .board
      boardTab = .updates
    }
    #endif
    persist()
  }

}

enum NativeAuthSessionStore {
  struct StoredSessionRecord: Codable {
    var schemaVersion: Int
    var session: NativeAuthSession
  }

  // Keep the service independent of build metadata so an app update cannot
  // strand an otherwise valid login merely because Info.plist changed.
  private static let service = "com.homeboard.native"
  private static let account = "supabase.session"
  private static let schemaVersion = 1

  static func load() -> NativeAuthSession? {
    var result: CFTypeRef?
    let status = SecItemCopyMatching(
      [
        kSecClass: kSecClassGenericPassword,
        kSecAttrService: service,
        kSecAttrAccount: account,
        kSecReturnData: true,
        kSecMatchLimit: kSecMatchLimitOne
      ] as CFDictionary,
      &result
    )

    guard status == errSecSuccess, let data = result as? Data else { return nil }
    if let record = try? JSONDecoder().decode(StoredSessionRecord.self, from: data),
       record.schemaVersion == schemaVersion {
      return record.session
    }
    if let legacySession = try? JSONDecoder().decode(NativeAuthSession.self, from: data) {
      save(legacySession)
      return legacySession
    }
    // Preserve undecodable Keychain bytes. A successful explicit sign-in can
    // replace them, while unrelated persistence must never delete them.
    return nil
  }

  static func save(_ session: NativeAuthSession) {
    #if DEBUG
    if UITestFixtureState.enabled { return }
    #endif
    let record = StoredSessionRecord(schemaVersion: schemaVersion, session: session)
    guard let data = try? JSONEncoder().encode(record) else { return }

    HomeboardSharedAuthStore.save(
      HomeboardSharedAuthContext(
        accessToken: session.accessToken,
        refreshToken: session.refreshToken,
        userId: session.userId,
        email: session.email,
        displayName: session.displayName
      )
    )

    let lookup = [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: service,
      kSecAttrAccount: account
    ] as CFDictionary
    let update = [kSecValueData: data] as CFDictionary

    if SecItemUpdate(lookup, update) == errSecItemNotFound {
      SecItemAdd(
        [
          kSecClass: kSecClassGenericPassword,
          kSecAttrService: service,
          kSecAttrAccount: account,
          kSecValueData: data,
          kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ] as CFDictionary,
        nil
      )
    }
  }

  static func delete() {
    HomeboardSharedAuthStore.delete()
    SecItemDelete(
      [
        kSecClass: kSecClassGenericPassword,
        kSecAttrService: service,
        kSecAttrAccount: account
      ] as CFDictionary
    )
  }
}
