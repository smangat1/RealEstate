import Foundation

struct LocalAccount: Hashable, Codable {
  var id: String? = nil
  var name: String
  var email: String
}

struct NativeAuthSession: Hashable, Codable {
  var accessToken: String
  var refreshToken: String
  var userId: String
  var email: String
  var displayName: String
  var authProvider: String? = nil
}

struct MacDevicePairingRequest: Identifiable, Hashable {
  var id: String
  var approvalCode: String
  var deviceName: String

  init?(url: URL) {
    guard url.scheme?.lowercased() == "homeboard",
          url.host?.lowercased() == "connect-mac",
          let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    else { return nil }
    let values = Dictionary(
      uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") }
    )
    guard let id = values["id"]?.trimmingCharacters(in: .whitespacesAndNewlines),
          !id.isEmpty,
          let code = values["code"],
          code.range(of: #"^\d{6}$"#, options: .regularExpression) != nil
    else { return nil }
    self.id = id
    self.approvalCode = code
    let name = values["device"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    self.deviceName = name.isEmpty ? "Mac" : String(name.prefix(100))
  }

  init?(payload: String) {
    guard let url = URL(string: payload.trimmingCharacters(in: .whitespacesAndNewlines)) else {
      return nil
    }
    self.init(url: url)
  }

  var formattedCode: String {
    guard approvalCode.count == 6 else { return approvalCode }
    let middle = approvalCode.index(approvalCode.startIndex, offsetBy: 3)
    return "\(approvalCode[..<middle]) \(approvalCode[middle...])"
  }
}

struct MobileBoardSummary: Identifiable, Hashable, Codable {
  var id: String
  var title: String
  var city: String
  var createdAt: String
  var updatedAt: String
}

struct BoardInvitationSummary: Identifiable, Hashable, Codable {
  var id: String
  var email: String?
  var inviteCode: String
  var status: String
  var expiresAt: String?
}

struct RentalReadiness: Hashable, Codable {
  var hasOfferLetter: Bool
  var needsGuarantor: Bool
  var hasProofOfIncome: Bool
  var notes: String = ""
  var incomeProofType: String? = nil
  var documentStatus: String? = nil
  var usesGuarantor: Bool? = nil

  init(
    hasOfferLetter: Bool,
    needsGuarantor: Bool,
    hasProofOfIncome: Bool,
    notes: String = "",
    incomeProofType: String? = nil,
    documentStatus: String? = nil,
    usesGuarantor: Bool? = nil
  ) {
    self.hasOfferLetter = hasOfferLetter
    self.needsGuarantor = needsGuarantor
    self.hasProofOfIncome = hasProofOfIncome
    self.notes = notes
    self.incomeProofType = incomeProofType
    self.documentStatus = documentStatus
    self.usesGuarantor = usesGuarantor
  }

  private enum CodingKeys: String, CodingKey {
    case hasOfferLetter
    case needsGuarantor
    case hasProofOfIncome
    case notes
    case incomeProofType
    case documentStatus
    case usesGuarantor
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    hasOfferLetter = try container.decodeIfPresent(Bool.self, forKey: .hasOfferLetter) ?? false
    needsGuarantor = try container.decodeIfPresent(Bool.self, forKey: .needsGuarantor) ?? false
    hasProofOfIncome = try container.decodeIfPresent(Bool.self, forKey: .hasProofOfIncome) ?? false
    notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
    incomeProofType = try container.decodeIfPresent(String.self, forKey: .incomeProofType)
    documentStatus = try container.decodeIfPresent(String.self, forKey: .documentStatus)
    usesGuarantor = try container.decodeIfPresent(Bool.self, forKey: .usesGuarantor)
  }
}

struct OnboardingChatMessage: Identifiable, Hashable, Codable {
  var id = UUID()
  var role: Role
  var content: String

  enum Role: String, Hashable, Codable {
    case user
    case assistant
  }
}

struct RentalProfile: Hashable, Codable {
  var name: String = ""
  var city: String = ""
  var moveInDate: String = ""
  var groupSize: Int = 1
  var budgetMin: String = ""
  var budgetMax: String = ""
  var commuteTarget: String = ""
  var commuteAccess: String? = nil
  var minCommuteMinutes: String = ""
  var maxCommuteMinutes: String = ""
  var neighborhoods: [String] = []
  var mustHaves: [String] = []
  var dealbreakers: [String] = []
  var priorities: [String] = []
  var readiness: RentalReadiness = .init(
    hasOfferLetter: false,
    needsGuarantor: false,
    hasProofOfIncome: false
  )
  var advisorFinancialMode: String? = nil
  var advisorIncomeMultiple: String? = nil
  var advisorCreditScore: String? = nil
  var advisorSetupCompletedAt: String? = nil
  var advisorSetupVersion: Int? = nil

  var completionRatio: Double {
    Double(completedFieldCount) / Double(requiredFieldCount)
  }

  var percentComplete: Int {
    Int((completionRatio * 100).rounded())
  }

  var missingFields: [String] {
    var missing: [String] = []
    if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { missing.append("Name") }
    if city.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { missing.append("City") }
    if moveInDate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { missing.append("Move-in") }
    if budgetMax.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { missing.append("Budget") }
    let skipsCommute = commuteAccess == "remote" || commuteAccess == "skip"
    if !skipsCommute {
      let hasTarget = !commuteTarget.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      let minimum = Int(minCommuteMinutes)
      let maximum = Int(maxCommuteMinutes)
      if !hasTarget || minimum == nil || maximum == nil || minimum! >= maximum! {
        missing.append("Commute")
      }
    }
    if mustHaves.isEmpty { missing.append("Must-haves") }
    if dealbreakers.isEmpty { missing.append("Dealbreakers") }
    if priorities.isEmpty { missing.append("Priorities") }
    return missing
  }

  var isBoardReady: Bool {
    missingFields.isEmpty
  }

  private var completedFieldCount: Int {
    requiredFieldCount - missingFields.count
  }

  private var requiredFieldCount: Int {
    8
  }
}

struct MemberPreferenceCard: Identifiable, Hashable, Codable {
  var id: String = UUID().uuidString
  var userId: String = ""
  var roommateId: String? = nil
  var role: String = "member"
  var name: String
  var budgetMin: Double? = nil
  var idealBudget: Double? = nil
  var budgetMax: Double? = nil
  var stretchBudget: Double? = nil
  var budgetLine: String
  var commuteDestination: String? = nil
  var commuteAccess: String? = nil
  var preferredCommuteMinutes: Int? = nil
  var maxCommuteMinutes: Int? = nil
  var commuteLine: String
  var priorities: [String]
  var mustHaves: [String]? = nil
  var dealbreakers: [String]
  var petsRequired: Bool? = nil
  var accessibilityNeeds: [String]? = nil
  var neighborhoods: [String]
  var status: String
}

struct ListingSourceLink: Identifiable, Hashable, Codable {
  var id: String
  var catalogSourceId: String?
  var label: String
  var url: String
  var kind: String
  var confirmedAt: String?
  var confirmedBy: String?
  var trustStatus: String?
  var warning: String?
  var confirmationCount: Int?
  var boardCount: Int?
  var reportCount: Int?
  var globallyDiscoverable: Bool?
}

struct GeneratedListingSearchLink: Identifiable, Hashable, Codable {
  var id: String { "\(provider)-\(url)" }
  var label: String
  var url: String
  var provider: String
}

struct ListingVerificationSummary: Hashable, Codable {
  var status: String
  var confirmedBy: String?
  var confirmedAt: String?
  var note: String?

  static let unverified = ListingVerificationSummary(
    status: "unverified",
    confirmedBy: nil,
    confirmedAt: nil,
    note: nil
  )
}

struct ListingFreshnessSummary: Hashable, Codable {
  var providerLastSeenAt: String?
  var providerFetchedAt: String?
  var exactSourceConfirmedAt: String?
}

struct ListingQuickReview: Identifiable, Hashable, Codable {
  var id: String
  var memberId: String
  var userId: String
  var name: String
  var tourIntent: String
  var interiorAppeal: Int?
  var naturalLight: String
  var mainConcern: String?
  var updatedAt: String
}

struct ListingDecisionVote: Hashable, Codable {
  var name: String
  var choice: String
  var userId: String? = nil
}

enum ListingPollType: String, CaseIterable, Identifiable {
  case shortlist
  case requestViewing = "request_viewing"
  case apply

  var id: String { rawValue }
  var title: String {
    switch self {
    case .shortlist: return "Shortlist"
    case .requestViewing: return "Tour"
    case .apply: return "Apply"
    }
  }
  var question: String {
    switch self {
    case .shortlist: return "Keep this place on the shortlist?"
    case .requestViewing: return "Should we tour this place?"
    case .apply: return "Should we apply for this place?"
    }
  }
}

struct ListingDecisionSummary: Identifiable, Hashable, Codable {
  var id: String
  var type: String
  var closedAt: String?
  var votes: [ListingDecisionVote]
  var resolvedCount: Int? = nil
  var requiredCount: Int? = nil
  var remainingMemberNames: [String]? = nil

  var groupResolvedCount: Int { resolvedCount ?? votes.count }
  var groupRequiredCount: Int { max(2, requiredCount ?? 2) }
  var isGroupResolved: Bool { groupResolvedCount >= groupRequiredCount }

  func choice(for userID: String?) -> String? {
    guard let userID, !userID.isEmpty else { return nil }
    return votes.first { $0.userId == userID }?.choice
  }
}

extension ListingPreview {
  func openDecision(for type: ListingPollType) -> ListingDecisionSummary? {
    decisions.first { $0.type == type.rawValue && $0.closedAt == nil }
  }
}

struct ListingDimensionAnalysis: Hashable, Codable {
  var score: Double?
  var explanation: String
  var known: Bool
}

struct RoommateListingAnalysis: Identifiable, Hashable, Codable {
  var id: String { roommateId }
  var roommateId: String
  var name: String
  var overallScore: Double?
  var dimensions: [String: ListingDimensionAnalysis]
  var hardFailures: [String]
  var unknownConstraints: [String]
  var explanation: String
}

struct GroupListingAnalysis: Hashable, Codable {
  var overallScore: Double?
  var lowestRoommateScore: Double?
  var disagreement: Double?
  var fairnessScore: Double?
  var hardFailureCount: Int
  var rankingLabel: String
  var verdict: String
  var confidence: String
  var confidenceReason: String
  var nextActions: [String]
  var members: [RoommateListingAnalysis]
}

struct ListingContactInfo: Hashable, Codable {
  var agentName: String?
  var agentPhone: String?
  var agentEmail: String?
  var brokerage: String?
}

struct ListingPreview: Identifiable, Hashable, Codable {
  var id: String
  var listingId: String
  var title: String
  var address: String = ""
  var location: String
  var priceLine: String
  var commuteLine: String
  var summary: String
  var fitLabel: String
  var highlights: [String]
  var amenities: [String] = []
  var modelInsights: [HomeboardListingInsight] = []
  var openRisks: [String]
  var status: String = "saved"
  var workflowStatus: String = "suggested"
  var sourceURL: String = ""
  var exactSources: [ListingSourceLink] = []
  var generatedSearches: [GeneratedListingSearchLink] = []
  var verification: ListingVerificationSummary = .unverified
  var freshness: ListingFreshnessSummary = ListingFreshnessSummary()
  var contentAuthorId: String? = nil
  var groupNote: String = ""
  var photoURL: String = ""
  var unit: String = ""
  var bedrooms: String = ""
  var bathrooms: String = ""
  var squareFeet: Int? = nil
  var availableDate: String? = nil
  var latitude: Double? = nil
  var longitude: Double? = nil
  var reactions: [ListingReaction] = []
  var comments: [ListingComment] = []
  var ratings: [ListingDimensionRating] = []
  var reviews: [ListingQuickReview] = []
  var decisions: [ListingDecisionSummary] = []
  var analysis: GroupListingAnalysis? = nil
  var rentSplit: RentSplitPreview? = nil
  var contact: ListingContactInfo? = nil
  var trueMonthlyCost: ListingMonthlyCost? = nil
  var scamWarning: ListingScamWarning? = nil
  var deletedAt: String? = nil

  init(
    id: String = UUID().uuidString,
    listingId: String = "",
    title: String,
    address: String = "",
    location: String,
    priceLine: String,
    commuteLine: String,
    summary: String,
    fitLabel: String,
    highlights: [String],
    amenities: [String] = [],
    modelInsights: [HomeboardListingInsight] = [],
    openRisks: [String],
    status: String = "saved",
    sourceURL: String = "",
    groupNote: String = "",
    photoURL: String = "",
    unit: String = "",
    bedrooms: String = "",
    bathrooms: String = "",
    squareFeet: Int? = nil,
    availableDate: String? = nil,
    latitude: Double? = nil,
    longitude: Double? = nil,
    contact: ListingContactInfo? = nil,
    deletedAt: String? = nil
  ) {
    self.id = id
    self.listingId = listingId
    self.title = title
    self.address = address
    self.location = location
    self.priceLine = priceLine
    self.commuteLine = commuteLine
    self.summary = summary
    self.fitLabel = fitLabel
    self.highlights = highlights
    self.amenities = amenities
    self.modelInsights = modelInsights
    self.openRisks = openRisks
    self.status = status
    self.sourceURL = sourceURL
    self.groupNote = groupNote
    self.photoURL = photoURL
    self.unit = unit
    self.bedrooms = bedrooms
    self.bathrooms = bathrooms
    self.squareFeet = squareFeet
    self.availableDate = availableDate
    self.latitude = latitude
    self.longitude = longitude
    self.contact = contact
    self.deletedAt = deletedAt
  }

  var activeOffer: SharedListingActiveOffer? {
    SharedListingActiveOffer.detect(
      highlights: highlights,
      summary: summary,
      fitLabel: fitLabel,
      priceLine: priceLine,
      amenities: amenities,
      title: title,
      modelInsights: modelInsights
    )
  }

  private enum CodingKeys: String, CodingKey {
    case id
    case listingId
    case title
    case address
    case location
    case priceLine
    case commuteLine
    case summary
    case fitLabel
    case highlights
    case amenities
    case modelInsights
    case openRisks
    case status
    case workflowStatus
    case sourceURL = "sourceUrl"
    case exactSources
    case generatedSearches
    case verification
    case freshness
    case contentAuthorId
    case groupNote
    case photoURL = "photoUrl"
    case unit
    case bedrooms
    case bathrooms
    case squareFeet
    case availableDate
    case latitude
    case longitude
    case reactions
    case comments
    case ratings
    case reviews
    case decisions
    case analysis
    case rentSplit
    case contact
    case trueMonthlyCost
    case scamWarning
    case deletedAt
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
    listingId = try container.decodeIfPresent(String.self, forKey: .listingId) ?? ""
    title = try container.decodeIfPresent(String.self, forKey: .title) ?? "Untitled listing"
    address = try container.decodeIfPresent(String.self, forKey: .address) ?? ""
    location = try container.decodeIfPresent(String.self, forKey: .location) ?? "Location still being verified"
    priceLine = try container.decodeIfPresent(String.self, forKey: .priceLine) ?? "Price still being verified"
    commuteLine = try container.decodeIfPresent(String.self, forKey: .commuteLine) ?? "Commute still being verified"
    summary = try container.decodeIfPresent(String.self, forKey: .summary) ?? "The group still needs to review this listing."
    fitLabel = try container.decodeIfPresent(String.self, forKey: .fitLabel) ?? "Board pick"
    highlights = try container.decodeIfPresent([String].self, forKey: .highlights) ?? []
    amenities = try container.decodeIfPresent([String].self, forKey: .amenities) ?? []
    modelInsights = try container.decodeIfPresent([HomeboardListingInsight].self, forKey: .modelInsights) ?? []
    openRisks = try container.decodeIfPresent([String].self, forKey: .openRisks) ?? []
    status = try container.decodeIfPresent(String.self, forKey: .status) ?? "saved"
    workflowStatus = try container.decodeIfPresent(String.self, forKey: .workflowStatus) ?? "suggested"
    sourceURL = try container.decodeIfPresent(String.self, forKey: .sourceURL) ?? ""
    exactSources = try container.decodeIfPresent([ListingSourceLink].self, forKey: .exactSources) ?? []
    generatedSearches = try container.decodeIfPresent([GeneratedListingSearchLink].self, forKey: .generatedSearches) ?? []
    verification = try container.decodeIfPresent(ListingVerificationSummary.self, forKey: .verification) ?? .unverified
    freshness = try container.decodeIfPresent(ListingFreshnessSummary.self, forKey: .freshness) ?? ListingFreshnessSummary()
    contentAuthorId = try container.decodeIfPresent(String.self, forKey: .contentAuthorId)
    groupNote = try container.decodeIfPresent(String.self, forKey: .groupNote) ?? ""
    photoURL = try container.decodeIfPresent(String.self, forKey: .photoURL) ?? ""
    unit = try container.decodeIfPresent(String.self, forKey: .unit) ?? ""
    bedrooms = try container.decodeIfPresent(String.self, forKey: .bedrooms) ?? ""
    bathrooms = try container.decodeIfPresent(String.self, forKey: .bathrooms) ?? ""
    squareFeet = try container.decodeIfPresent(Int.self, forKey: .squareFeet)
    availableDate = try container.decodeIfPresent(String.self, forKey: .availableDate)
    latitude = try container.decodeIfPresent(Double.self, forKey: .latitude)
    longitude = try container.decodeIfPresent(Double.self, forKey: .longitude)
    reactions = try container.decodeIfPresent([ListingReaction].self, forKey: .reactions) ?? []
    comments = try container.decodeIfPresent([ListingComment].self, forKey: .comments) ?? []
    ratings = try container.decodeIfPresent([ListingDimensionRating].self, forKey: .ratings) ?? []
    reviews = try container.decodeIfPresent([ListingQuickReview].self, forKey: .reviews) ?? []
    decisions = try container.decodeIfPresent([ListingDecisionSummary].self, forKey: .decisions) ?? []
    analysis = try container.decodeIfPresent(GroupListingAnalysis.self, forKey: .analysis)
    rentSplit = try container.decodeIfPresent(RentSplitPreview.self, forKey: .rentSplit)
    contact = try container.decodeIfPresent(ListingContactInfo.self, forKey: .contact)
    trueMonthlyCost = try container.decodeIfPresent(ListingMonthlyCost.self, forKey: .trueMonthlyCost)
    scamWarning = try container.decodeIfPresent(ListingScamWarning.self, forKey: .scamWarning)
    deletedAt = try container.decodeIfPresent(String.self, forKey: .deletedAt)
  }
}

struct ListingMonthlyCostLine: Hashable, Codable, Identifiable {
  var label: String
  var monthlyAmount: Int
  var id: String { "\(label)-\(monthlyAmount)" }
}

struct ListingMonthlyCost: Hashable, Codable {
  var listedRent: Int?
  var knownMonthlyTotal: Int?
  var recurringFeesMonthly: Int
  var utilitiesMonthly: Int?
  var upfrontFeesTotal: Int
  var upfrontFeesMonthly: Int
  var concessionCreditMonthly: Int
  var complete: Bool
  var missing: [String]
  var lines: [ListingMonthlyCostLine]
  var note: String
}

struct ListingScamWarning: Hashable, Codable {
  var boardListingId: String
  var comparableCount: Int
  var averagePrice: Int
  var difference: Int
  var percentBelow: Int
  var comparableIds: [String]
  var message: String
}

struct MobileListingRanking: Identifiable, Hashable, Codable {
  var id: String { boardListingId }
  var boardListingId: String
  var listingId: String
  var position: Int
  var label: String
  var verdict: String
  var overallScore: Double?
  var lowestRoommateScore: Double?
  var fairnessScore: Double?
  var confidence: String
}

struct RentSharePreview: Identifiable, Hashable, Codable {
  var id: String { memberId }
  var memberId: String
  var name: String
  var amount: Int
  var percentOfRent: Int
  var percentOfComfortableBudget: Int
  var comfortableBudget: Int
}

struct RentSplitPreview: Hashable, Codable {
  var status: String
  var summary: String
  var totalComfortableBudget: Int?
  var totalStretchBudget: Int?
  var missingMemberNames: [String]
  var shares: [RentSharePreview]
}

struct ListingReaction: Identifiable, Hashable, Codable {
  var id: String { "\(name)-\(vote)" }
  var name: String
  var vote: String
  var note: String?
}

struct ListingComment: Identifiable, Hashable, Codable {
  var authorUserId: String? = nil
  var id: String
  var name: String
  var content: String
  var createdAt: String
}

struct ListingDimensionRating: Identifiable, Hashable, Codable {
  var id: String
  var memberId: String
  var userId: String
  var name: String
  var values: [String: Int]
  var updatedAt: String
}

struct BoardMessage: Identifiable, Hashable, Codable {
  var id: String
  var role: String
  var authorUserId: String? = nil
  var authorName: String?
  var content: String
  var createdAt: String
  var replyToMessageId: String? = nil
  var advisorPayload: AdvisorMessagePayload? = nil
}

enum ContentReportReason: String, CaseIterable, Identifiable, Codable {
  case spam
  case harassment
  case inappropriate
  case threat
  case other

  var id: String { rawValue }

  var title: String {
    switch self {
    case .spam: return "Spam"
    case .harassment: return "Harassment"
    case .inappropriate: return "Inappropriate content"
    case .threat: return "Threat"
    case .other: return "Other"
    }
  }
}

struct BlockedUser: Identifiable, Hashable, Codable {
  var userId: String
  var displayName: String
  var blockedAt: String

  var id: String { userId }
}

struct AdvisorMessagePayload: Hashable, Codable {
  var messageId: String? = nil
  var schemaVersion: Int? = nil
  var type: String? = nil
  var available: Bool? = nil
  var state: String? = nil
  var title: String? = nil
  var summary: String? = nil
  var originalCommand: String? = nil
  var draftText: String = ""
  var tone: String = "Professional"
  var toggleOptions: [AdvisorToggleOption] = []
  var executionStatus: String? = nil
  var missingInputs: [String]? = nil
  var promptVersion: String? = nil
  var generationSource: String? = nil
  var financialDisclosure: String? = nil
  var acceptedAt: String? = nil
  var clientGeneratedAt: String? = nil
  var contact: ListingContactInfo? = nil
  var context: AdvisorContext? = nil
  /// The boardListingId of the listing this draft specifically targets.
  var targetListingBoardId: String? = nil
  /// Existing Advisor-card message used as local-only draft context for a chat reply.
  var replyToMessageId: String? = nil
  var templateId: String? = nil
  var toneWasExplicit: Bool? = nil
}

extension AdvisorMessagePayload {
  private enum CodingKeys: String, CodingKey {
    case messageId
    case schemaVersion
    case type
    case available
    case state
    case title
    case summary
    case originalCommand
    case draftText
    case tone
    case toggleOptions
    case executionStatus
    case missingInputs
    case promptVersion
    case generationSource
    case financialDisclosure
    case acceptedAt
    case clientGeneratedAt
    case contact
    case context
    case targetListingBoardId
    case replyToMessageId
    case templateId
    case toneWasExplicit
  }

  init(from decoder: Decoder) throws {
    self.init()
    guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }

    messageId = try? container.decodeIfPresent(String.self, forKey: .messageId)
    schemaVersion = try? container.decodeIfPresent(Int.self, forKey: .schemaVersion)
    type = try? container.decodeIfPresent(String.self, forKey: .type)
    available = try? container.decodeIfPresent(Bool.self, forKey: .available)
    state = try? container.decodeIfPresent(String.self, forKey: .state)
    title = try? container.decodeIfPresent(String.self, forKey: .title)
    summary = try? container.decodeIfPresent(String.self, forKey: .summary)
    originalCommand = try? container.decodeIfPresent(String.self, forKey: .originalCommand)
    draftText = (try? container.decodeIfPresent(String.self, forKey: .draftText)) ?? ""
    tone = (try? container.decodeIfPresent(String.self, forKey: .tone)) ?? "Professional"
    toggleOptions = (try? container.decodeIfPresent([AdvisorToggleOption].self, forKey: .toggleOptions)) ?? []
    executionStatus = try? container.decodeIfPresent(String.self, forKey: .executionStatus)
    missingInputs = try? container.decodeIfPresent([String].self, forKey: .missingInputs)
    promptVersion = try? container.decodeIfPresent(String.self, forKey: .promptVersion)
    generationSource = try? container.decodeIfPresent(String.self, forKey: .generationSource)
    financialDisclosure = try? container.decodeIfPresent(String.self, forKey: .financialDisclosure)
    acceptedAt = try? container.decodeIfPresent(String.self, forKey: .acceptedAt)
    clientGeneratedAt = try? container.decodeIfPresent(String.self, forKey: .clientGeneratedAt)
    contact = try? container.decodeIfPresent(ListingContactInfo.self, forKey: .contact)
    context = try? container.decodeIfPresent(AdvisorContext.self, forKey: .context)
    targetListingBoardId = try? container.decodeIfPresent(String.self, forKey: .targetListingBoardId)
    replyToMessageId = try? container.decodeIfPresent(String.self, forKey: .replyToMessageId)
    templateId = try? container.decodeIfPresent(String.self, forKey: .templateId)
    toneWasExplicit = try? container.decodeIfPresent(Bool.self, forKey: .toneWasExplicit)
  }
}

struct AdvisorToggleOption: Identifiable, Hashable, Codable {
  var id: String
  var label: String
  var enabled: Bool
  var required: Bool
}

struct AdvisorContext: Hashable, Codable {
  var leverage: AdvisorLeverage?
  var requirements: AdvisorRequirements?
  var picker: AdvisorPickerContext? = nil
}

struct AdvisorPickerContext: Hashable, Codable {
  var conversationStage: String
  var listingHistory: [AdvisorListingHistory]
  var boardFeedback: AdvisorFeedbackMemorySummary
}

struct AdvisorListingHistory: Hashable, Codable {
  var boardListingId: String
  var status: String
  var templateId: String
  var contactedAt: String?
  var answered: Bool
  var daysSinceContact: Int?
}

struct AdvisorFeedbackMemorySummary: Hashable, Codable {
  var sampleSize: Int
  var signals: [AdvisorFeedbackMemorySignal]
}

struct AdvisorFeedbackMemorySignal: Hashable, Codable {
  var tone: String?
  var templateId: String?
  var signal: String
  var reasonCode: String?
  var count: Int
}

struct AdvisorLeverage: Hashable, Codable {
  var memberCount: Int?
  var applicationReadiness: AdvisorApplicationReadiness?
  var activeOffers: [AdvisorActiveOffer]?
  var strongestListings: [AdvisorStrongListing]?
}

struct AdvisorApplicationReadiness: Hashable, Codable {
  var hasOfferLetter: Bool?
  var hasProofOfIncome: Bool?
  var needsGuarantor: Bool?
}

struct AdvisorActiveOffer: Hashable, Codable {
  var label: String
}

struct AdvisorStrongListing: Hashable, Codable {
  var boardListingId: String
  var listing: String
  var contact: ListingContactInfo? = nil
  var rankingLabel: String? = nil
  var fairnessScore: Double? = nil
  var confidence: String? = nil
}

struct AdvisorRequirements: Hashable, Codable {
  var budget: AdvisorBudgetRequirement?
  var moveIn: String?
  var locations: [String]?
  var bedrooms: Double?
  var mustHaves: [String]?
  var dealbreakers: [String]?
  var priorities: [String]?
  var commuteDestinations: [String]?
  var tensionFlags: [String]?
}

struct AdvisorBudgetRequirement: Hashable, Codable {
  var minimum: Double?
  var maximum: Double?
  var stretchMaximum: Double?
  var summary: String?
}

struct AdvisorFinancialStatus: Hashable, Codable {
  var mine: AdvisorMemberFinancialStatus
  var group: AdvisorGroupFinancialStatus
}

struct AdvisorMemberFinancialStatus: Hashable, Codable {
  var annualIncomeMin: Int?
  var annualIncomeMax: Int?
  var creditScoreMin: Int?
  var creditScoreMax: Int?
  var disclosureMode: String
  var promptCompletedAt: String?
}

struct AdvisorGroupFinancialStatus: Hashable, Codable {
  var combinedAnnualIncomeMin: Int?
  var combinedAnnualIncomeMax: Int?
  var creditScoreMin: Int?
  var creditScoreMax: Int?
  var contributorCount: Int
  var memberCount: Int

  var hasCombinedRange: Bool {
    combinedAnnualIncomeMin != nil
      && combinedAnnualIncomeMax != nil
      && creditScoreMin != nil
      && creditScoreMax != nil
      && contributorCount > 1
  }
}

struct AdvisorWalletStatus: Hashable, Codable {
  var rolling7DayTotalCents: Int
  var thresholdCents: Int
  var remainingCents: Int
  var windowStartedAt: String
  var subscription: AdvisorSubscriptionStatus
  var testMode: Bool? = nil

  var isTestMode: Bool {
    testMode == true
  }

  var progressFraction: Double {
    if isUnlocked { return 1.0 }
    guard thresholdCents > 0 else { return 0 }
    return min(1, max(0, Double(rolling7DayTotalCents) / Double(thresholdCents)))
  }

  var isUnlocked: Bool {
    subscription.active
  }
}

enum AdvisorWalletLoadState: Hashable {
  case idle
  case loading
  case failed
  case inactive
  case active
}

struct AdvisorSubscriptionStatus: Hashable, Codable {
  var active: Bool
  var validUntil: String?
}

struct AdvisorApplicationDocumentStatus: Identifiable, Hashable, Codable {
  var id: String
  var label: String
  var ready: Bool
  var privacy: String
}

struct AdvisorApplicationPacket: Identifiable, Hashable, Codable {
  var id: String { listingId }
  var listingId: String
  var listingName: String
  var generatedAt: String
  var finances: AdvisorGroupFinancialStatus
  var financialStatement: String?
  var documents: [AdvisorApplicationDocumentStatus]
  var readyCount: Int
  var totalCount: Int
  var shareText: String
}

struct AdvisorPreferenceProposalChange: Identifiable, Hashable, Codable {
  var id: String { field }
  var field: String
  var label: String
  var before: String
  var after: String
}

struct AdvisorPreferenceProposal: Identifiable, Hashable, Codable {
  var id: String
  var status: String
  var changes: [AdvisorPreferenceProposalChange]
  var createdAt: String
}

struct AdvisorReplyFacts: Hashable, Codable {
  var available: Bool?
  var mentionsApplication: Bool
  var mentionsTour: Bool
  var quotedPrice: Int?
}

struct AdvisorReplyAnalysis: Hashable, Codable {
  var summary: String
  var nextMove: String
  var facts: AdvisorReplyFacts
}

struct AdvisorReplyThreadOption: Identifiable, Hashable, Codable {
  var id: String
  var outreachId: String
  var advisorMessageId: String? = nil
  var listingId: String
  var listingName: String
  var recipientName: String?
  var method: String
  var status: String
  var contactedAt: String

  var displayLabel: String {
    guard let recipientName, !recipientName.isEmpty else { return listingName }
    return "\(listingName) · \(recipientName)"
  }
}

struct AdvisorReplyThreadsResponse: Decodable {
  var threads: [AdvisorReplyThreadOption]
}

struct AdvisorReplyLog: Hashable, Codable {
  var confirmationId: String?
  var outreachId: String
  var advisorMessageId: String? = nil
  var listingId: String
  var answeredAt: String
  var duplicate: Bool
  var followUpCancelled: Bool
}

struct AdvisorReplySubmissionResult: Hashable {
  var analysis: AdvisorReplyAnalysis
  var log: AdvisorReplyLog
}

struct AdvisorConfirmation: Identifiable, Equatable {
  var id = UUID()
  var message: String
}

enum AdvisorFeedbackReason: String, CaseIterable, Identifiable {
  case wrongListing = "wrong_listing"
  case wrongFact = "wrong_fact"
  case notRelevant = "not_relevant"
  case badTone = "bad_tone"
  case other

  var id: String { rawValue }
  var label: String {
    switch self {
    case .wrongListing: "Wrong listing"
    case .wrongFact: "Wrong fact"
    case .notRelevant: "Not relevant"
    case .badTone: "Bad tone"
    case .other: "Other"
    }
  }
}

struct AdvisorListingRankChange: Identifiable, Equatable {
  var id: String { listingId }
  var listingId: String
  var title: String
  var oldRank: Int
  var newRank: Int
  var oldScore: Int
  var newScore: Int
  var hasHardFailure: Bool
}

struct AdvisorListingRankingUpdate: Equatable {
  var changes: [AdvisorListingRankChange]
  var topListingTitle: String?

  var message: String {
    guard !changes.isEmpty else { return "Scores updated: no ranking change." }
    let suffix = topListingTitle.map { " \($0) is now #1." } ?? ""
    return "Scores updated: \(changes.count) listing\(changes.count == 1 ? "" : "s") moved.\(suffix)"
  }
}

enum AdvisorListingRanker {
  private struct RankedListing {
    var listing: ListingPreview
    var score: Int
    var rank: Int
  }

  static func score(
    _ listing: ListingPreview,
    profile: RentalProfile,
    commuteScore: Double? = nil
  ) -> Int {
    var score = 0
    if let listingValue = firstCurrencyValue(in: listing.priceLine),
       let boardMax = Int(profile.budgetMax.trimmingCharacters(in: .whitespacesAndNewlines)),
       listingValue <= boardMax {
      score += 2
    }

    if let minMinutes = Int(profile.minCommuteMinutes.trimmingCharacters(in: .whitespacesAndNewlines)),
       let maxMinutes = Int(profile.maxCommuteMinutes.trimmingCharacters(in: .whitespacesAndNewlines)) {
      if let commuteScore {
        // A full-score group result means every included member landed inside
        // the existing equal-score preferred band after access-aware routing.
        if commuteScore >= 99.5 { score += 1 }
      } else if let manualMinutes = HomeboardManualCommuteParser.minutes(from: listing.commuteLine),
                (minMinutes...maxMinutes).contains(manualMinutes) {
        // Manual input remains a listing-level fallback. It does not claim
        // that every roommate or travel mode was verified.
        score += 1
      }
    }

    let neighborhoodText = "\(listing.location) \(listing.summary) \(listing.groupNote)".lowercased()
    if profile.neighborhoods.map({ $0.lowercased() }).contains(where: neighborhoodText.contains) { score += 1 }

    let mustHaveText = "\(listing.summary) \(listing.groupNote) \(listing.highlights.joined(separator: " "))".lowercased()
    if profile.mustHaves.map({ $0.lowercased() }).contains(where: mustHaveText.contains) { score += 1 }
    return score
  }

  static func diff(
    listings: [ListingPreview],
    oldProfile: RentalProfile,
    newProfile: RentalProfile
  ) -> AdvisorListingRankingUpdate {
    let oldRanked = ranked(listings, profile: oldProfile)
    let newRanked = ranked(listings, profile: newProfile)
    let oldByID = Dictionary(uniqueKeysWithValues: oldRanked.map { ($0.listing.id, $0) })
    let changes = newRanked.compactMap { current -> AdvisorListingRankChange? in
      guard let previous = oldByID[current.listing.id], previous.rank != current.rank else { return nil }
      return AdvisorListingRankChange(
        listingId: current.listing.id,
        title: current.listing.title,
        oldRank: previous.rank,
        newRank: current.rank,
        oldScore: previous.score,
        newScore: current.score,
        hasHardFailure: (current.listing.analysis?.hardFailureCount ?? 0) > 0
      )
    }
    return AdvisorListingRankingUpdate(changes: changes, topListingTitle: newRanked.first?.listing.title)
  }

  static func scoreRelevantPreferencesChanged(from old: RentalProfile, to new: RentalProfile) -> Bool {
    old.budgetMax != new.budgetMax
      || old.minCommuteMinutes != new.minCommuteMinutes
      || old.maxCommuteMinutes != new.maxCommuteMinutes
      || old.neighborhoods != new.neighborhoods
      || old.mustHaves != new.mustHaves
  }

  private static func ranked(_ listings: [ListingPreview], profile: RentalProfile) -> [RankedListing] {
    let scored: [(listing: ListingPreview, score: Int)] = listings.map { listing in
      (listing: listing, score: score(listing, profile: profile))
    }
    let sorted = scored.sorted { lhs, rhs in
      if lhs.score == rhs.score { return lhs.listing.title < rhs.listing.title }
      return lhs.score > rhs.score
    }
    var result: [RankedListing] = []
    result.reserveCapacity(sorted.count)
    for (offset, item) in sorted.enumerated() {
      result.append(RankedListing(listing: item.listing, score: item.score, rank: offset + 1))
    }
    return result
  }

  private static func firstCurrencyValue(in line: String) -> Int? {
    let digits = line.filter(\.isNumber)
    return digits.isEmpty ? nil : Int(digits)
  }

}

struct BoardExpense: Identifiable, Hashable, Codable {
  var contentAuthorId: String? = nil
  var id: String
  var description: String
  var category: String
  var amountCents: Int
  var paidAt: String
  var paidByUserId: String
  var paidByName: String
  var boardListingId: String? = nil
  var listingName: String? = nil
  var splitUserIds: [String]? = nil
  var splitNames: [String]? = nil
  var shares: [BoardExpenseShare]? = nil
}

struct BoardExpenseShare: Identifiable, Hashable, Codable {
  var id: String { userId }
  var userId: String
  var name: String
  var owedCents: Int
}

struct BoardExpenseBalance: Identifiable, Hashable, Codable {
  var id: String { userId }
  var userId: String
  var name: String
  var paidCents: Int
  var owedCents: Int
  var balanceCents: Int
}

struct BoardExpenseLedger: Hashable, Codable {
  var totalCents: Int
  var splitMode: String
  var expenses: [BoardExpense]
  var balances: [BoardExpenseBalance]
}

struct AdvisorRoomInput: Identifiable, Hashable, Codable {
  var id: String
  var name: String
  var adjustment: Int
}

struct AdvisorRoomAssignment: Identifiable, Hashable, Codable {
  var id: String { roomId }
  var memberId: String
  var memberName: String
  var roomId: String
  var roomName: String
  var monthlyRent: Int
  var withinComfortRange: Bool
}

struct AdvisorRoomAssignmentResult: Hashable, Codable {
  var assignments: [AdvisorRoomAssignment]
  var totalRent: Int
  var warnings: [String]
  var method: String
}

struct TourAvailabilityWindow: Identifiable, Hashable, Codable {
  var id: String { "\(start)|\(end)" }
  var start: String
  var end: String
}

struct TourAvailabilityMember: Identifiable, Hashable, Codable {
  var id: String { memberId }
  var memberId: String
  var name: String
  var isCurrentUser: Bool
  var windows: [TourAvailabilityWindow]
}

struct TourAvailabilityPayload: Hashable, Codable {
  var members: [TourAvailabilityMember]
  var sharedWindows: [TourAvailabilityWindow]
}

// ──────────────────────────────────────────────────
// MARK: - MobileBoard
// ──────────────────────────────────────────────────

struct MobileBoard: Hashable, Codable {
  var id: String? = nil
  var revision: String? = nil
  var title: String
  var city: String
  var moveInTimeline: String
  var groupSize: String
  var budgetLine: String
  var commuteTargets: [String]
  var readiness: String
  var completionLine: String
  var nextBestAction: String
  var inviteCode: String
  var recentActivity: [String]
  var chatMessages: [BoardMessage]
  var openQuestions: [String]
  var members: [MemberPreferenceCard]
  var suggestions: [ListingPreview]? = nil
  var shortlist: [ListingPreview]
  var recentlyDeleted: [ListingPreview]? = nil
  var invitations: [BoardInvitationSummary]
  var ranking: [MobileListingRanking]? = nil
}

extension MobileBoard {
  static let empty = MobileBoard(
    id: nil,
    title: "New homeboard",
    city: "",
    moveInTimeline: "",
    groupSize: "",
    budgetLine: "Budget still open",
    commuteTargets: [],
    readiness: "Profile still in progress",
    completionLine: "Start by creating an account and defining the shared rental brief.",
    nextBestAction: "Create an account, finish the onboarding brief, and start turning the search into a real shared board.",
    inviteCode: "",
    recentActivity: [],
    chatMessages: [],
    openQuestions: [],
    members: [],
    suggestions: [],
    shortlist: [],
    invitations: []
  )
}
