import Foundation
import MapKit
import PhotosUI
import SafariServices
import SwiftUI
import UIKit


@MainActor
func sharedCommuteScope(_ appModel: AppModel) -> HomeboardCommuteService.Scope {
  HomeboardCommuteService.Scope(
    accountID: appModel.authSession?.userId ?? appModel.account?.id ?? "guest",
    boardID: appModel.board.id ?? "local"
  )
}

@MainActor
func sharedCommuteMembers(_ appModel: AppModel) -> [HomeboardCommuteService.MemberInput] {
  appModel.board.members.map { member in
    HomeboardCommuteService.MemberInput(
      id: member.id,
      name: member.name,
      destination: (member.commuteDestination ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
      commuteAccess: member.commuteAccess,
      preferredMinutes: member.preferredCommuteMinutes,
      maximumMinutes: member.maxCommuteMinutes
    )
  }
}

@MainActor
func sharedCommuteListings(_ appModel: AppModel) -> [HomeboardCommuteService.ListingInput] {
  appModel.board.shortlist.map { listing in
    HomeboardCommuteService.ListingInput(
      id: listing.id,
      latitude: listing.latitude,
      longitude: listing.longitude,
      locationQuery: [listing.address, listing.location]
        .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        ?? listing.location,
      manualLine: listing.commuteLine
    )
  }
}

@MainActor
func sharedCommuteRefreshSignature(_ appModel: AppModel) -> String {
  let listings = appModel.board.shortlist.map {
    "\($0.id):\($0.latitude ?? 0):\($0.longitude ?? 0):\($0.address):\($0.location):\($0.commuteLine)"
  }.joined(separator: "|")
  let members = appModel.board.members.map {
    "\($0.id):\($0.commuteDestination ?? ""):\($0.commuteAccess ?? ""):\($0.preferredCommuteMinutes ?? 0):\($0.maxCommuteMinutes ?? 0)"
  }.joined(separator: "|")
  return "\(sharedCommuteScope(appModel).key)|\(listings)|\(members)"
}

@MainActor
func refreshSharedCommutes(_ appModel: AppModel, forceRefresh: Bool = false) async {
  await appModel.commuteService.evaluateListings(
    scope: sharedCommuteScope(appModel),
    city: appModel.board.city,
    listings: sharedCommuteListings(appModel),
    members: sharedCommuteMembers(appModel),
    forceRefresh: forceRefresh
  )
}

@MainActor
func sharedCommuteSummary(_ listing: ListingPreview, appModel: AppModel) -> String {
  if let evidence = appModel.commuteService.evaluation(
    for: listing.id,
    scope: sharedCommuteScope(appModel)
  ) {
    return evidence.displaySummary
  }
  if let minutes = HomeboardManualCommuteParser.minutes(from: listing.commuteLine) {
    return "Manual fallback · \(minutes) min · not per-member verified"
  }
  return "Commute not evaluated"
}

enum SharedSearchPresentation: String, CaseIterable {
  case map
  case list
}

enum SharedComparisonCriterion: String, CaseIterable, Identifiable {
  case price
  case commute
  case space
  case neighborhood
  case features

  var id: String { rawValue }

  var label: String {
    switch self {
    case .price: "Price"
    case .commute: "Commute"
    case .space: "Space"
    case .neighborhood: "Neighborhood vibe"
    case .features: "Home features"
    }
  }

  var shortLabel: String {
    self == .neighborhood ? "Vibe" : label
  }

  var icon: String {
    switch self {
    case .price: "dollarsign.circle.fill"
    case .commute: "tram.fill"
    case .space: "arrow.up.left.and.arrow.down.right"
    case .neighborhood: "sparkles"
    case .features: "wand.and.stars"
    }
  }

  var explanation: String {
    switch self {
    case .price: "Lower rent and roommate affordability"
    case .commute: "Access-aware time with driving, transit complexity, and walking effort"
    case .space: "Square footage, rooms, and group impressions"
    case .neighborhood: "Preferred areas and roommate ratings"
    case .features: "Grounded finishes, amenities, light, layout, and risks"
    }
  }
}

enum SharedComparisonMath {
  static func priorityWeight(for rank: Int) -> Double {
    switch min(max(rank, 1), 4) {
    case 1: 8
    case 2: 4
    case 3: 2
    default: 1
    }
  }

  static func commuteScore(
    minutes: Int,
    preferredMinutes: Int?,
    maximumMinutes: Int?
  ) -> Double {
    let minimum = max(preferredMinutes ?? 0, 0)
    let maximum = max(maximumMinutes ?? 45, minimum + 5)
    if (minimum...maximum).contains(minutes) {
      return 100
    }
    if minutes < minimum {
      return max(0, 100 - Double(minimum - minutes) * 6)
    }
    return max(0, 100 - Double(minutes - maximum) * 4)
  }

  static func offerBonusPoints(for offer: SharedListingActiveOffer) -> Int {
    offer.bonusPoints
  }

  static func adjustedPriceScore(baseScore: Double, bonusPoints: Int) -> Double {
    min(100, baseScore + Double(bonusPoints))
  }
}

enum SharedComparisonRegionTier: CaseIterable, Identifiable {
  case best
  case strong
  case tradeoffs
  case weak

  var id: Self { self }

  var label: String {
    switch self {
    case .best: "Best"
    case .strong: "Strong"
    case .tradeoffs: "Tradeoffs"
    case .weak: "Weak"
    }
  }

  var color: Color {
    switch self {
    case .best: HomeboardPalette.success
    case .strong: HomeboardPalette.accent
    case .tradeoffs: Color(red: 0.98, green: 0.70, blue: 0.34)
    case .weak: HomeboardPalette.danger
    }
  }

}

enum SharedCommuteCorridorTier {
  case tooClose
  case ideal
  case tooFar

  var color: Color {
    switch self {
    case .tooClose: Color(red: 0.98, green: 0.70, blue: 0.34)
    case .ideal: HomeboardPalette.success
    case .tooFar: HomeboardPalette.danger
    }
  }

  var accessibilityLabel: String {
    switch self {
    case .tooClose: "closer to work than desired"
    case .ideal: "inside the full-score commute range"
    case .tooFar: "farther from work than desired"
    }
  }
}

struct SharedComparisonCommuteCorridor: Identifiable {
  let id: String
  let listingID: String
  let targetID: String
  let memberNames: [String]
  let destination: String
  let commuteAccesses: [String]
  let mode: SharedCommuteMode
  let transitKind: SharedTransitKind?
  let minutes: Int
  let distanceMeters: Double?
  let easeMinutes: Int
  let preferredMinutes: Int
  let maximumMinutes: Int
  let polyline: MKPolyline
  let legs: [SharedComparisonRouteLeg]

  var transportLabel: String {
    switch mode {
    case .automobile: "Car"
    case .walking: "Walk"
    case .transit: transitKind?.label ?? "Transit"
    }
  }

  var transportIcon: String {
    switch mode {
    case .automobile: "car.fill"
    case .walking: "figure.walk"
    case .transit: transitKind?.icon ?? "tram.fill"
    }
  }

  var distanceLabel: String {
    guard let distanceMeters else { return "distance unavailable" }
    let miles = distanceMeters / 1609.344
    return miles < 10 ? String(format: "%.1f mi", miles) : String(format: "%.0f mi", miles)
  }

  var tier: SharedCommuteCorridorTier {
    if easeMinutes < preferredMinutes { return .tooClose }
    if easeMinutes <= maximumMinutes {
      return .ideal
    }
    return .tooFar
  }
}

struct SharedComparisonRouteLeg: Identifiable {
  let id: String
  let mode: SharedCommuteMode
  let transitKind: SharedTransitKind?
  let minutes: Int
  let calloutCoordinate: CLLocationCoordinate2D

  var transportLabel: String {
    switch mode {
    case .automobile: "Car"
    case .walking: "Walk"
    case .transit: transitKind?.label ?? "Transit"
    }
  }

  var transportIcon: String {
    switch mode {
    case .automobile: "car.fill"
    case .walking: "figure.walk"
    case .transit: transitKind?.icon ?? "tram.fill"
    }
  }
}

struct SharedWorkNode: Identifiable {
  let id: String
  let destination: String
  let memberNames: [String]
  let isAdditionalPoint: Bool
  let commuteAccesses: [String]
  let coordinate: CLLocationCoordinate2D
  let preferredMinutes: Int
  let maximumMinutes: Int
}

struct SharedListingComparisonScore {
  let total: Int
  let values: [SharedComparisonCriterion: Int]
  let weights: [SharedComparisonCriterion: Double]
  let knownCriteria: Set<SharedComparisonCriterion>
  let details: [SharedComparisonCriterion: String]
  let modelEvidence: [String]

  var color: Color {
    Self.color(for: total)
  }

  static func color(for total: Int) -> Color {
    let value = min(max(Double(total), 0), 100)
    let stops: [(Double, (Double, Double, Double))] = [
      (0, (0.94, 0.28, 0.35)),
      (50, (0.98, 0.72, 0.42)),
      (72, (0.31, 0.74, 0.96)),
      (100, (0.40, 0.90, 0.60))
    ]
    for index in 1..<stops.count where value <= stops[index].0 {
      let lower = stops[index - 1]
      let upper = stops[index]
      let fraction = (value - lower.0) / (upper.0 - lower.0)
      return Color(
        red: lower.1.0 + (upper.1.0 - lower.1.0) * fraction,
        green: lower.1.1 + (upper.1.1 - lower.1.1) * fraction,
        blue: lower.1.2 + (upper.1.2 - lower.1.2) * fraction
      )
    }
    return Color(red: 0.40, green: 0.90, blue: 0.60)
  }

  var label: String {
    switch total {
    case 80...100: "Strong fit"
    case 65..<80: "Promising"
    case 50..<65: "Tradeoffs"
    default: "Weak fit"
    }
  }
}

struct SharedSearchFilters: Equatable {
  var maxPrice = ""
  var minimumBedrooms = ""
  var locationQuery = ""

  var activeCount: Int {
    [maxPrice, minimumBedrooms, locationQuery]
      .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
      .count
  }

  var maximumPrice: Double? {
    numericValue(maxPrice)
  }

  var minimumBedroomCount: Double? {
    Double(minimumBedrooms)
  }

  var normalizedLocationQuery: String? {
    let value = locationQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    return value.isEmpty ? nil : value
  }

  func includes(_ listing: ListingPreview) -> Bool {
    if let maximum = numericValue(maxPrice), let price = numericValue(listing.priceLine), price > maximum {
      return false
    }
    if let minimum = Double(minimumBedrooms), let bedrooms = Double(listing.bedrooms), bedrooms < minimum {
      return false
    }
    let query = locationQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if !query.isEmpty && !"\(listing.title) \(listing.location)".lowercased().contains(query) {
      return false
    }
    return true
  }

  private func numericValue(_ input: String) -> Double? {
    let digits = input.filter { $0.isNumber || $0 == "." }
    return Double(digits)
  }
}

struct SharedCoordinateBounds: Equatable {
  let coordinates: [CLLocationCoordinate2D]

  init?(_ coordinates: [CLLocationCoordinate2D]) {
    guard coordinates.count >= 3 else { return nil }
    self.coordinates = coordinates
  }

  static func == (lhs: SharedCoordinateBounds, rhs: SharedCoordinateBounds) -> Bool {
    guard lhs.coordinates.count == rhs.coordinates.count else { return false }
    return zip(lhs.coordinates, rhs.coordinates).allSatisfy { left, right in
      left.latitude == right.latitude && left.longitude == right.longitude
    }
  }

  func contains(_ coordinate: CLLocationCoordinate2D) -> Bool {
    guard coordinates.count >= 3 else { return false }
    let x = coordinate.longitude
    let y = coordinate.latitude
    var isInside = false
    var previousIndex = coordinates.count - 1

    for index in coordinates.indices {
      let current = coordinates[index]
      let previous = coordinates[previousIndex]
      let crossesLatitude = (current.latitude > y) != (previous.latitude > y)

      if crossesLatitude {
        let crossingLongitude =
          (previous.longitude - current.longitude)
          * (y - current.latitude)
          / (previous.latitude - current.latitude)
          + current.longitude
        if x < crossingLongitude {
          isInside.toggle()
        }
      }
      previousIndex = index
    }

    return isInside
  }
}

struct SharedCommuteRoute: Identifiable {
  let id: String
  let memberName: String
  let destination: String
  let polyline: MKPolyline
  let color: Color
  let mode: SharedCommuteMode
  let minutes: Int
  let distanceMeters: Double?
  let source: HomeboardCommuteEvidenceSource

  var duration: String {
    "\(minutes) min"
  }

  var distance: String {
    guard let distanceMeters else { return "distance unavailable" }
    let miles = distanceMeters / 1609.344
    return miles < 10 ? String(format: "%.1f mi", miles) : String(format: "%.0f mi", miles)
  }
}

struct SharedSearchMapView: View {
  @Environment(AppModel.self) private var appModel
  @State private var cameraPosition: MapCameraPosition = .automatic
  @State private var presentation = SharedSearchPresentation.map
  @State private var filters = SharedSearchFilters()
  @State private var showsFilters = false
  @State private var isDrawingArea = false
  @State private var selectedBounds: SharedCoordinateBounds?
  @State private var selectedScreenRectangle: CGRect?
  @State private var dragStart: CGPoint?
  @State private var dragEnd: CGPoint?
  @State private var selectedListing: ListingPreview?
  @State private var detailListing: ListingPreview?
  @State private var showsAddListing = false
  @State private var showsListingDiscovery = false
  @State private var showsSettings = false
  @State private var isCleaningListings = false
  @State private var cleanListingSelection = Set<ListingPreview.ID>()
  @State private var confirmsCleaningListings = false
  @State private var resolvedCoordinates: [String: CLLocationCoordinate2D] = [:]
  @State private var preparedMapItems: [SharedListingMapItem] = []
  @State private var filteredMapItems: [SharedListingMapItem] = []
  @State private var renderedClusters: [SharedListingMapCluster] = []
  @State private var visibleRegion: MKCoordinateRegion?
  @State private var cardClusterListingIDs: Set<String> = []
  @State private var commuteRoutes: [SharedCommuteRoute] = []
  @State private var isLoadingRoutes = false
  @State private var isComparisonActive = false
  @State private var showsComparisonSettings = false
  @State private var comparisonRanks = Dictionary(
    uniqueKeysWithValues: SharedComparisonCriterion.allCases.enumerated().map {
      ($0.element, min($0.offset + 1, 4))
    }
  )
  @State private var comparisonScores: [String: SharedListingComparisonScore] = [:]
  @State private var comparisonCityQuery = ""
  @State private var comparisonCityCenter: CLLocationCoordinate2D?
  @State private var commuteDestinationCoordinates: [String: CLLocationCoordinate2D] = [:]
  @State private var comparisonCommuteEvidence: [String: SharedComparisonCommuteEvidence] = [:]
  @State private var comparisonCommuteCorridors: [SharedComparisonCommuteCorridor] = []
  @State private var selectedComparisonRouteListingID: String?
  @State private var expandedComparisonListing: ListingPreview?
  @State private var loadingComparisonRouteListingID: String?
  @State private var isLoadingComparisonTransit = false
  @State private var comparisonRoutingCompletedCount = 0
  @State private var comparisonRoutingTotalCount = 0
  @State private var comparisonRoutingFailedCount = 0
  @AppStorage("homeboard.map-comparison-priorities") private var storedComparisonPriorities = ""
  @AppStorage("homeboard.map-comparison-city") private var storedComparisonCity = ""
  @AppStorage("homeboard.guide.search.dismissed") private var searchGuideDismissed = false
  @AppStorage("homeboard.guide.first-listing.pending") private var firstListingGuidePending = false
  @AppStorage("homeboard.guide.safari-extension-v1.dismissed") private var safariExtensionGuideDismissed = false

  private var searchListings: [ListingPreview] {
    var seen = Set<String>()
    var listings =
      appModel.board.shortlist
      + appModel.listingInventory
      + (appModel.board.suggestions ?? [])
    if let selectedListing {
      listings.append(selectedListing)
    }
    return listings.filter { listing in
      let key = listing.listingId.isEmpty ? listing.id : listing.listingId
      return seen.insert(key).inserted
    }
  }

  private var savedListingKeys: Set<String> {
    Set(appModel.board.shortlist.map {
      $0.listingId.isEmpty ? $0.id : $0.listingId
    })
  }

  private var cleanableListingIDs: Set<ListingPreview.ID> {
    Set(appModel.board.shortlist.map(\.id))
  }

  private var mapItems: [SharedListingMapItem] {
    preparedMapItems
  }

  private var visibleMapItems: [SharedListingMapItem] {
    filteredMapItems
  }

  private var visibleCardItems: [SharedListingMapItem] {
    let clusterFiltered = cardClusterListingIDs.isEmpty
      ? filteredMapItems
      : filteredMapItems.filter { cardClusterListingIDs.contains($0.listing.id) }
    guard isComparisonActive else { return clusterFiltered }
    return clusterFiltered.sorted { left, right in
      let leftScore = comparisonScores[left.listing.id]?.total ?? Int.min
      let rightScore = comparisonScores[right.listing.id]?.total ?? Int.min
      if leftScore != rightScore { return leftScore > rightScore }
      return left.listing.id < right.listing.id
    }
  }

  private var displayedResultCount: Int {
    visibleCardItems.count
  }

  private var activeFilterCount: Int {
    filters.activeCount + (cardClusterListingIDs.isEmpty ? 0 : 1)
  }

  private var routableWorkMemberCount: Int {
    appModel.board.members.filter {
      $0.commuteAccess != "remote"
        && $0.commuteAccess != "skip"
        && !($0.commuteDestination ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }.count
  }

  private var commuteScope: HomeboardCommuteService.Scope {
    HomeboardCommuteService.Scope(
      accountID: appModel.authSession?.userId ?? appModel.account?.id ?? "guest",
      boardID: appModel.board.id ?? "local"
    )
  }

  private var commuteMemberInputs: [HomeboardCommuteService.MemberInput] {
    appModel.board.members.map { member in
      HomeboardCommuteService.MemberInput(
        id: member.id,
        name: member.name,
        destination: (member.commuteDestination ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
        commuteAccess: member.commuteAccess,
        preferredMinutes: member.preferredCommuteMinutes,
        maximumMinutes: member.maxCommuteMinutes
      )
    }
  }

  private var commuteEvidenceSignature: String {
    appModel.board.members.map {
      "\($0.id):\($0.commuteDestination ?? ""):\($0.commuteAccess ?? ""):\($0.preferredCommuteMinutes ?? 0):\($0.maxCommuteMinutes ?? 0)"
    }.joined(separator: "|")
  }

  private var currentListing: ListingPreview? {
    if let selectedListing, visibleMapItems.contains(where: { $0.listing.id == selectedListing.id }) {
      return selectedListing
    }
    if let offerItem = visibleMapItems.first(where: { $0.listing.activeOffer != nil }) {
      return offerItem.listing
    }
    return renderedClusters.first?.items.first?.listing ?? visibleMapItems.first?.listing
  }

  private var comparisonWorkNodes: [SharedWorkNode] {
    var groups: [String: (
      destination: String,
      names: Set<String>,
      additionalPointNames: Set<String>,
      commuteAccesses: Set<String>,
      coordinate: CLLocationCoordinate2D,
      preferredMinutes: Int,
      maximumMinutes: Int
    )] = [:]
    for member in appModel.board.members {
      guard member.commuteAccess != "remote", member.commuteAccess != "skip" else {
        continue
      }
      let destination = (member.commuteDestination ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      guard !destination.isEmpty,
            let coordinate = commuteDestinationCoordinates[destination]
      else { continue }
      let preferred = max(member.preferredCommuteMinutes ?? 0, 0)
      let maximum = max(
        member.maxCommuteMinutes ?? 45,
        preferred + 5
      )
      let key = destination.lowercased()
      if var existing = groups[key] {
        existing.names.insert(member.name)
        if member.status == "commute point" {
          existing.additionalPointNames.insert(member.name)
        }
        if let commuteAccess = member.commuteAccess {
          existing.commuteAccesses.insert(commuteAccess)
        }
        existing.preferredMinutes = min(existing.preferredMinutes, preferred)
        existing.maximumMinutes = min(existing.maximumMinutes, maximum)
        groups[key] = existing
      } else {
        groups[key] = (
          destination: destination,
          names: [member.name],
          additionalPointNames: member.status == "commute point" ? [member.name] : [],
          commuteAccesses: Set([member.commuteAccess].compactMap { $0 }),
          coordinate: coordinate,
          preferredMinutes: preferred,
          maximumMinutes: maximum
        )
      }
    }
    return groups.keys.sorted().compactMap { key in
      guard let group = groups[key] else { return nil }
      return SharedWorkNode(
        id: key,
        destination: group.destination,
        memberNames: group.names.sorted(),
        isAdditionalPoint: group.additionalPointNames.count == group.names.count,
        commuteAccesses: group.commuteAccesses.sorted(),
        coordinate: group.coordinate,
        preferredMinutes: group.preferredMinutes,
        maximumMinutes: group.maximumMinutes
      )
    }
  }

  private var selectedComparisonRouteListing: ListingPreview? {
    guard let selectedComparisonRouteListingID else { return nil }
    return searchListings.first { $0.id == selectedComparisonRouteListingID }
  }

  private var selectedComparisonRouteOptions: [SharedComparisonCommuteCorridor] {
    guard let selectedComparisonRouteListingID else { return [] }
    return comparisonCommuteCorridors
      .filter { $0.listingID == selectedComparisonRouteListingID }
      .sorted {
        if $0.targetID == $1.targetID {
          return $0.mode.cardOrder < $1.mode.cardOrder
        }
        return $0.targetID < $1.targetID
      }
  }

  private var primaryComparisonRouteCorridors: [SharedComparisonCommuteCorridor] {
    comparisonCommuteCorridors.filter { corridor in
      comparisonScores[corridor.listingID] != nil
        && comparisonCommuteEvidence[corridor.listingID]?.displayedRouteIDs.contains(
          "\(corridor.targetID)|\(corridor.mode.rawValue)"
        ) == true
    }
  }

  private var displayedComparisonRouteCorridors: [SharedComparisonCommuteCorridor] {
    primaryComparisonRouteCorridors.sorted { left, right in
      let leftIsSelected = left.listingID == selectedComparisonRouteListingID
      let rightIsSelected = right.listingID == selectedComparisonRouteListingID
      if leftIsSelected != rightIsSelected {
        return !leftIsSelected && rightIsSelected
      }
      return left.id < right.id
    }
  }

  private var selectedComparisonRouteCorridors: [SharedComparisonCommuteCorridor] {
    guard let selectedComparisonRouteListingID else { return [] }
    return primaryComparisonRouteCorridors.filter {
      $0.listingID == selectedComparisonRouteListingID
    }
  }

  private var selectedComparisonRouteLegs: [SharedComparisonRouteLeg] {
    selectedComparisonRouteCorridors.flatMap(\.legs)
  }

  private var topComparisonListingIDs: Set<String> {
    guard isComparisonActive else { return [] }
    return Set(
      comparisonScores
        .sorted {
          if $0.value.total != $1.value.total {
            return $0.value.total > $1.value.total
          }
          return $0.key < $1.key
        }
        .prefix(5)
        .map(\.key)
    )
  }

  private var routedComparisonListingCount: Int {
    let routedIDs = Set(primaryComparisonRouteCorridors.map(\.listingID))
    guard !cardClusterListingIDs.isEmpty else { return routedIDs.count }
    return routedIDs.intersection(cardClusterListingIDs).count
  }

  private var displayedComparisonScoreCount: Int {
    guard !cardClusterListingIDs.isEmpty else { return comparisonScores.count }
    return Set(comparisonScores.keys).intersection(cardClusterListingIDs).count
  }

  private var displayedComparisonRoutingTotalCount: Int {
    cardClusterListingIDs.isEmpty
      ? comparisonRoutingTotalCount
      : visibleCardItems.count
  }

  private var displayedComparisonRoutingCompletedCount: Int {
    guard !cardClusterListingIDs.isEmpty else {
      return comparisonRoutingCompletedCount
    }
    return cardClusterListingIDs.reduce(into: 0) { count, listingID in
      if comparisonCommuteEvidence[listingID]?.state != .loading {
        count += 1
      }
    }
  }

  private var comparisonRouteStrokeStyle: StrokeStyle {
    StrokeStyle(
      lineWidth: 2.5,
      lineCap: .round,
      lineJoin: .round
    )
  }

  private func comparisonRouteLegColor(
    for leg: SharedComparisonRouteLeg
  ) -> Color {
    switch leg.mode {
    case .automobile:
      return Color(red: 0.98, green: 0.62, blue: 0.30)
    case .walking:
      return HomeboardPalette.success
    case .transit:
      switch leg.transitKind {
      case .bus:
        return Color(red: 0.32, green: 0.70, blue: 0.96)
      case .train:
        return Color(red: 0.70, green: 0.56, blue: 0.98)
      case .ferry:
        return Color(red: 0.28, green: 0.82, blue: 0.86)
      case .transit, nil:
        return HomeboardPalette.accent
      }
    }
  }

  private func comparisonRouteColor(
    for corridor: SharedComparisonCommuteCorridor
  ) -> Color {
    switch corridor.mode {
    case .automobile:
      return Color(red: 0.98, green: 0.62, blue: 0.30)
    case .walking:
      return HomeboardPalette.success
    case .transit:
      return Color(red: 0.45, green: 0.70, blue: 0.96)
    }
  }

  private var comparisonIsReady: Bool {
    comparisonScores.count >= 2
  }

  private func openComparisonSettings() {
    presentation = .map
    if comparisonCityQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      comparisonCityQuery = appModel.board.city
    }
    showsComparisonSettings = true
  }

  private var hasCommuteDestinations: Bool {
    appModel.board.members.contains {
      $0.commuteAccess != "remote"
        && $0.commuteAccess != "skip"
        && !($0.commuteDestination ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
  }

  private var comparisonRoutingSignature: String {
    let center = comparisonCityCenter
      .map { String(format: "%.4f,%.4f", $0.latitude, $0.longitude) }
      ?? "unresolved"
    let listings = preparedMapItems
      .filter(\.hasReliableCoordinate)
      .map {
        "\($0.listing.id):\(String(format: "%.4f", $0.coordinate.latitude)),\(String(format: "%.4f", $0.coordinate.longitude))"
      }
      .sorted()
      .joined(separator: "|")
    return "\(center)|\(listings)"
  }

  var body: some View {
    ZStack {
      if presentation == .map {
        MapReader { mapProxy in
          ZStack {
            Map(
              position: $cameraPosition,
              interactionModes: selectedScreenRectangle == nil ? [.pan, .zoom] : []
            ) {
              if isComparisonActive {
                ForEach(renderedClusters) { cluster in
                  if let score = comparisonScore(for: cluster) {
                    MapCircle(
                      center: cluster.coordinate,
                      radius: comparisonZoneRadius(for: cluster) * 1.24
                    )
                    .foregroundStyle(
                      comparisonRegionTier(for: score.total).color.opacity(0.07)
                    )

                    MapCircle(
                      center: cluster.coordinate,
                      radius: comparisonZoneRadius(for: cluster)
                    )
                    .foregroundStyle(
                      comparisonRegionTier(for: score.total).color.opacity(0.18)
                    )
                  }
                }

                ForEach(displayedComparisonRouteCorridors.filter {
                  $0.listingID != selectedComparisonRouteListingID
                }) { corridor in
                  MapPolyline(corridor.polyline)
                    .stroke(
                      comparisonRouteColor(for: corridor).opacity(
                        selectedComparisonRouteListingID == nil ? 0.76 : 0.46
                      ),
                      style: comparisonRouteStrokeStyle
                    )
                }

                ForEach(selectedComparisonRouteCorridors) { corridor in
                  MapPolyline(corridor.polyline)
                    .stroke(
                      comparisonRouteColor(for: corridor),
                      style: comparisonRouteStrokeStyle
                    )
                }

                ForEach(selectedComparisonRouteLegs) { leg in
                  Annotation(
                    "\(leg.transportLabel), about \(leg.minutes) minutes",
                    coordinate: leg.calloutCoordinate,
                    anchor: .center
                  ) {
                    SharedRouteLegCallout(
                      leg: leg,
                      color: comparisonRouteLegColor(for: leg)
                    )
                  }
                }

                ForEach(comparisonWorkNodes) { workNode in
                  Annotation(
                    "Work",
                    coordinate: workNode.coordinate,
                    anchor: .bottom
                  ) {
                    SharedWorkNodeMarker(workNode: workNode)
                  }
                }
              }

              if !isComparisonActive {
                ForEach(commuteRoutes) { commute in
                  MapPolyline(commute.polyline)
                    .stroke(
                      commute.color.opacity(0.82),
                      style: comparisonRouteStrokeStyle
                    )
                }
              }

              ForEach(renderedClusters) { cluster in
                Annotation(cluster.accessibilityLabel, coordinate: cluster.coordinate, anchor: .bottom) {
                  if let item = cluster.singleItem {
                    Button {
                      withAnimation(.snappy(duration: 0.24)) {
                        selectedListing = item.listing
                        if isComparisonActive {
                          selectedComparisonRouteListingID = item.listing.id
                        }
                      }
                      if isComparisonActive {
                        Task {
                          await loadComparisonRouteOptions(for: item)
                        }
                      }
                    } label: {
                      VStack(spacing: 4) {
                        if isComparisonActive,
                           selectedComparisonRouteListingID == item.listing.id {
                          SharedSelectedTransportPopup(
                            routes: comparisonCommuteCorridors.filter {
                              $0.listingID == item.listing.id
                            },
                            isLoading: loadingComparisonRouteListingID == item.listing.id
                          )
                        }

                        SharedPriceMarker(
                          text: isComparisonActive
                            ? comparisonScores[item.listing.id].map { "\($0.total)" } ?? "Not scored"
                            : SharedListingText.compactPrice(item.listing.priceLine),
                          isSelected: selectedListing?.id == item.listing.id,
                          comparisonScore: isComparisonActive ? comparisonScores[item.listing.id] : nil,
                          comparisonColor: isComparisonActive
                            ? comparisonScores[item.listing.id].map {
                                comparisonRegionTier(for: $0.total).color
                              }
                            : nil,
                          isHighlighted: topComparisonListingIDs.contains(item.listing.id)
                        )
                      }
                    }
                    .buttonStyle(HomeboardAreaButtonStyle())
                  } else {
                    Button {
                      filterCardsToCluster(cluster)
                    } label: {
                      SharedListingClusterMarker(
                        count: cluster.items.count,
                        isSelected: Set(cluster.items.map { $0.listing.id }) == cardClusterListingIDs,
                        comparisonScore: isComparisonActive ? comparisonScore(for: cluster) : nil,
                        comparisonColor: isComparisonActive
                          ? comparisonScore(for: cluster).map {
                              comparisonRegionTier(for: $0.total).color
                            }
                          : nil
                      )
                    }
                    .buttonStyle(HomeboardAreaButtonStyle())
                  }
                }
              }
            }
            .mapStyle(
              .standard(
                elevation: .flat,
                pointsOfInterest: .excludingAll,
                showsTraffic: false
              )
            )
            .mapControlVisibility(.hidden)
            .ignoresSafeArea(edges: .top)
            .onMapCameraChange(frequency: .onEnd) { context in
              visibleRegion = context.region
              rebuildMapPresentation()
              if !isComparisonActive {
                Task {
                  await loadMapInventory(in: context.region)
                }
              }
            }

            if let selectedScreenRectangle {
              Rectangle()
                .fill(HomeboardPalette.accent.opacity(0.14))
                .stroke(HomeboardPalette.accent, lineWidth: 2)
                .frame(
                  width: selectedScreenRectangle.width,
                  height: selectedScreenRectangle.height
                )
                .position(
                  x: selectedScreenRectangle.midX,
                  y: selectedScreenRectangle.midY
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }

            if isDrawingArea {
              GeometryReader { _ in
                ZStack {
                  Color.black.opacity(0.08)

                  if let dragStart, let dragEnd {
                    Rectangle()
                      .fill(HomeboardPalette.accent.opacity(0.14))
                      .stroke(HomeboardPalette.accent, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                      .frame(
                        width: abs(dragEnd.x - dragStart.x),
                        height: abs(dragEnd.y - dragStart.y)
                      )
                      .position(
                        x: (dragStart.x + dragEnd.x) / 2,
                        y: (dragStart.y + dragEnd.y) / 2
                      )
                  }
                }
                .contentShape(Rectangle())
                .gesture(
                  DragGesture(
                    minimumDistance: 8,
                    coordinateSpace: .named("shared-search-map")
                  )
                    .onChanged { value in
                      dragStart = value.startLocation
                      dragEnd = value.location
                    }
                    .onEnded { value in
                      defer {
                        dragStart = nil
                        dragEnd = nil
                        isDrawingArea = false
                      }
                      let rectangle = CGRect(
                        x: min(value.startLocation.x, value.location.x),
                        y: min(value.startLocation.y, value.location.y),
                        width: abs(value.location.x - value.startLocation.x),
                        height: abs(value.location.y - value.startLocation.y)
                      )
                      guard rectangle.width >= 12, rectangle.height >= 12 else { return }

                      let screenCorners = [
                        CGPoint(x: rectangle.minX, y: rectangle.minY),
                        CGPoint(x: rectangle.maxX, y: rectangle.minY),
                        CGPoint(x: rectangle.maxX, y: rectangle.maxY),
                        CGPoint(x: rectangle.minX, y: rectangle.maxY)
                      ]
                      let mapCorners = screenCorners.compactMap {
                        mapProxy.convert($0, from: .named("shared-search-map"))
                      }
                      guard let bounds = SharedCoordinateBounds(mapCorners) else { return }
                      selectedBounds = bounds
                      selectedScreenRectangle = rectangle
                      selectedListing = nil
                    }
                )
                .overlay(alignment: .top) {
                  Text("Drag over the area you want to search")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(HomeboardPalette.accent)
                    .clipShape(Capsule())
                    .padding(.top, 82)
                }
              }
            }
          }
          .coordinateSpace(name: "shared-search-map")
        }
      } else {
        SharedSearchListSurface(
          listings: visibleCardItems.map(\.listing),
          comparisonScores: isComparisonActive ? comparisonScores : [:],
          topListingIDs: topComparisonListingIDs,
          selectedListingID: selectedListing?.id,
          cleanableListingIDs: cleanableListingIDs,
          cleanSelection: cleanListingSelection,
          isCleaning: isCleaningListings,
          isLoading: appModel.isListingInventoryLoading,
          hasMore: appModel.listingInventoryHasMore,
          onOpen: selectListingFromCards,
          onToggleCleanSelection: { listing in
            guard cleanableListingIDs.contains(listing.id) else { return }
            if cleanListingSelection.contains(listing.id) {
              cleanListingSelection.remove(listing.id)
            } else {
              cleanListingSelection.insert(listing.id)
            }
          },
          onBrowse: { showsListingDiscovery = true },
          onLoadMore: {
            Task {
              await loadCardInventory(append: true)
            }
          }
        )
      }
    }
    .safeAreaInset(edge: .top, spacing: 0) {
      VStack(spacing: 8) {
        SharedSearchHeader(
          board: appModel.board,
          onAdd: { showsListingDiscovery = true },
          onSettings: { showsSettings = true }
        )

        SharedSearchControlBar(
          presentation: $presentation,
          resultCount: displayedResultCount,
          filterCount: activeFilterCount,
          hasArea: selectedBounds != nil,
          drawingArea: isDrawingArea,
          comparisonActive: isComparisonActive,
          comparisonReady: comparisonIsReady,
          cleanableCount: cleanableListingIDs.count,
          isCleaning: isCleaningListings,
          onFilter: { showsFilters = true },
          onClean: {
            withAnimation(.easeInOut(duration: 0.18)) {
              isCleaningListings.toggle()
              cleanListingSelection.removeAll()
            }
          },
          onDraw: {
            presentation = .map
            isDrawingArea.toggle()
          },
          onClearArea: {
            selectedBounds = nil
            selectedScreenRectangle = nil
            isDrawingArea = false
            focusMap()
          }
        )

        if !cardClusterListingIDs.isEmpty {
          SharedClusterCardFilterBar(
            count: visibleCardItems.count,
            onClear: { cardClusterListingIDs = [] }
          )
          .transition(.move(edge: .top).combined(with: .opacity))
        }

        if presentation == .list, isCleaningListings {
          SharedCleanListingsActionBar(
            selectedCount: cleanListingSelection.count,
            onCancel: {
              withAnimation(.easeInOut(duration: 0.18)) {
                isCleaningListings = false
                cleanListingSelection.removeAll()
              }
            },
            onMove: { confirmsCleaningListings = true }
          )
          .transition(.move(edge: .top).combined(with: .opacity))
        }

        if appModel.isListingInventoryLoading || appModel.isRestoredBoardRefreshing {
          HomeboardSkeletonBlock(width: 92, height: 9, cornerRadius: 5)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityLabel("Refreshing map data")
        }
      }
      .padding(.horizontal, 14)
      .padding(.top, 8)
      .padding(.bottom, 8)
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if presentation == .map {
        VStack(spacing: 8) {
          if !visibleMapItems.isEmpty || isComparisonActive {
            SharedGroupCommuteComparisonButton(
              isActive: isComparisonActive,
              action: openComparisonSettings
            )
          }

          if isComparisonActive {
            if let listing = selectedComparisonRouteListing,
               let score = comparisonScores[listing.id] {
              SharedComparisonNodeRouteCard(
                listing: listing,
                score: score,
                tier: comparisonRegionTier(for: score.total),
                routes: selectedComparisonRouteOptions,
                isLoading: loadingComparisonRouteListingID == listing.id,
                onOpen: { expandedComparisonListing = listing },
                onDismiss: {
                  withAnimation(.easeInOut(duration: 0.18)) {
                    selectedComparisonRouteListingID = nil
                    selectedListing = nil
                  }
                }
              )
            } else {
              SharedComparisonTierLegend(
                listingCount: displayedComparisonScoreCount,
                routedListingCount: routedComparisonListingCount,
                routedWorkMemberCount: routableWorkMemberCount,
                isLoadingCommutes: isLoadingComparisonTransit,
                routingCompletedCount: displayedComparisonRoutingCompletedCount,
                routingTotalCount: displayedComparisonRoutingTotalCount,
                routingFailedCount: comparisonRoutingFailedCount,
                commuteAvailable: hasCommuteDestinations
              )
            }
          } else if let listing = currentListing {
            if !commuteRoutes.isEmpty || isLoadingRoutes {
              SharedCommuteRouteStrip(routes: commuteRoutes, isLoading: isLoadingRoutes)
            }

            SharedMapPreviewCard(listing: listing) {
              detailListing = listing
            }
          } else if !isComparisonActive {
            SharedMapEmptyCard(
              city: appModel.board.city,
              onBrowse: { showsListingDiscovery = true }
            )
          }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(
          LinearGradient(
            colors: [
              .clear,
              HomeboardPalette.background.opacity(0.72),
              HomeboardPalette.background.opacity(0.96)
            ],
            startPoint: .top,
            endPoint: .bottom
          )
          .ignoresSafeArea()
        )
      }
    }
    .toolbar(.hidden, for: .navigationBar)
    .onAppear {
      restoreComparisonSettings()
      prepareMapItems()
      focusMap()
      let region = visibleRegion ?? defaultMapRegion()
      Task {
        await loadMapInventory(in: region)
      }
    }
    .onChange(of: searchListings.map(\.id)) {
      prepareMapItems()
    }
    .onChange(of: filters) {
      rebuildMapPresentation()
      if !isComparisonActive {
        Task {
          if presentation == .map {
            await loadMapInventory(in: visibleRegion ?? defaultMapRegion())
          } else {
            await loadCardInventory()
          }
        }
      }
    }
    .onChange(of: comparisonRanks) {
      storedComparisonPriorities = SharedComparisonCriterion.allCases
        .map { "\($0.rawValue):\(comparisonRanks[$0] ?? 4)" }
        .joined(separator: ",")
      rebuildMapPresentation()
    }
    .onChange(of: isComparisonActive) {
      selectedListing = nil
      commuteRoutes = []
      selectedComparisonRouteListingID = nil
      loadingComparisonRouteListingID = nil
      rebuildMapPresentation()
      focusMap()
    }
    .task(
      id: "\(isComparisonActive)|\(storedComparisonCity)|\(commuteEvidenceSignature)|\(comparisonRoutingSignature)"
    ) {
      guard isComparisonActive else { return }
      await resolveComparisonCommuteDestinations()
      focusMap()
      await resolveComparisonCommuteEvidence()
      rebuildMapPresentation()
    }
    .onChange(of: selectedBounds) {
      rebuildMapPresentation()
    }
    .task(id: searchListings.map(\.id).joined(separator: "|")) {
      prepareMapItems()
      await resolveListingCoordinates()
    }
    .task(id: "\(currentListing?.id ?? "none")|\(resolvedCoordinates.count)|\(commuteEvidenceSignature)") {
      if !isComparisonActive {
        await resolveCommuteRoutes()
      }
    }
    .onChange(of: presentation) {
      if presentation != .list {
        isCleaningListings = false
        cleanListingSelection.removeAll()
      }
      if !isComparisonActive {
        Task {
          if presentation == .map {
            await loadMapInventory(in: visibleRegion ?? defaultMapRegion())
          } else {
            await loadCardInventory()
          }
        }
      }
    }
    .confirmationDialog(
      "Move selected listings?",
      isPresented: $confirmsCleaningListings,
      titleVisibility: .visible
    ) {
      Button("Move to Recently Deleted", role: .destructive) {
        appModel.moveListingsToRecentlyDeleted(ids: cleanListingSelection)
        cleanListingSelection.removeAll()
        isCleaningListings = false
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("This removes the selected listings from the shared board for everyone. They can be restored from Settings for seven days.")
    }
    .sheet(isPresented: $showsAddListing, onDismiss: {
      appModel.resolvePendingSharedListingImport()
      appModel.consumeSharedListingImport()
    }) {
      AddSharedListingSheet(initialImport: appModel.pendingSharedListingImport)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .sheet(isPresented: $showsListingDiscovery) {
      SharedListingDiscoverySheet(city: appModel.board.city)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .sheet(item: $detailListing) { listing in
      SharedListingDetailView(listing: listing)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .sheet(item: $expandedComparisonListing) { listing in
      if let score = comparisonScores[listing.id] {
        SharedComparisonNodeDetailSheet(
          listing: listing,
          score: score,
          tier: comparisonRegionTier(for: score.total),
          routes: comparisonCommuteCorridors
            .filter { $0.listingID == listing.id }
            .sorted {
              if $0.targetID == $1.targetID {
                return $0.mode.cardOrder < $1.mode.cardOrder
              }
              return $0.targetID < $1.targetID
            },
          scoredRouteIDs: comparisonCommuteEvidence[listing.id]?.scoredRouteIDs ?? [],
          isLoading: isLoadingComparisonTransit
            || loadingComparisonRouteListingID == listing.id
        )
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
      }
    }
    .sheet(isPresented: $showsSettings) {
      SharedSettingsSheet()
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .sheet(isPresented: $showsFilters) {
      SharedSearchFilterSheet(filters: $filters)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .sheet(isPresented: $showsComparisonSettings) {
      SharedComparisonPrioritySheet(
        ranks: $comparisonRanks,
        cityQuery: $comparisonCityQuery,
        isActive: isComparisonActive,
        listingCount: searchListings.count,
        commuteAvailable: hasCommuteDestinations,
        onActivate: {
          storedComparisonCity = comparisonCityQuery
            .trimmingCharacters(in: .whitespacesAndNewlines)
          isComparisonActive = true
          Task {
            await resolveComparisonCity(focus: true)
          }
        },
        onDisable: { isComparisonActive = false }
      )
      .presentationDetents([.large])
      .presentationDragIndicator(.visible)
      .presentationBackground(HomeboardPalette.background)
    }
    .onChange(of: appModel.pendingSharedListingURL) { _, url in
      if url != nil {
        showsAddListing = true
      }
    }
    .onAppear {
      if appModel.pendingSharedListingImport != nil {
        showsAddListing = true
      }
    }
    .overlayPreferenceValue(SharedCoachmarkAnchorKey.self) { anchors in
      if !appModel.isGuestPreview {
        if firstListingGuidePending || !safariExtensionGuideDismissed {
          SharedListingShareWorkflowGuide(
            onDismiss: {
              firstListingGuidePending = false
              safariExtensionGuideDismissed = true
            }
          )
        } else if !searchGuideDismissed {
          SharedCoachmarkOverlay(
            target: anchors["search-controls"],
            title: "Use the top bar to work with listings",
            message: "Map and Cards change the view. Tap a numbered map cluster to filter Cards to those homes. Filters narrow the results, Area limits the map, and Compare ranks homes by price, commute, space, neighborhood, and features.",
            targetLabel: "MAP · CARDS · FILTERS · COMPARE",
            onDismiss: { searchGuideDismissed = true }
          )
        }
      }
    }
  }

  private func selectListingFromCards(_ listing: ListingPreview) {
    selectedListing = listing
    if isComparisonActive,
       let item = preparedMapItems.first(where: { $0.listing.id == listing.id }) {
      selectedComparisonRouteListingID = listing.id
      Task {
        await loadComparisonRouteOptions(for: item)
      }
    } else {
      detailListing = listing
    }
  }

  private func defaultMapRegion() -> MKCoordinateRegion {
    MKCoordinateRegion(
      center: SharedListingLocation.boardCenter(appModel.board.city),
      span: MKCoordinateSpan(latitudeDelta: 0.16, longitudeDelta: 0.16)
    )
  }

  private func prepareMapItems() {
    preparedMapItems = searchListings.enumerated().map { index, listing in
      let resolvedCoordinate = listing.coordinate ?? resolvedCoordinates[listing.id]
      return SharedListingMapItem(
        listing: listing,
        coordinate: resolvedCoordinate
          ?? SharedListingLocation.coordinate(
            for: listing,
            boardCity: appModel.board.city,
            index: index
          ),
        hasReliableCoordinate: resolvedCoordinate != nil
      )
    }
    rebuildMapPresentation()
  }

  private func rebuildMapPresentation() {
    let filtered = preparedMapItems.filter { item in
      return filters.includes(item.listing)
        && (selectedBounds?.contains(item.coordinate) ?? true)
    }
    filteredMapItems = filtered
    comparisonScores = isComparisonActive
      ? buildComparisonScores(for: filtered)
      : [:]

    if let selectedListing,
       !filtered.contains(where: { $0.listing.id == selectedListing.id }) {
      self.selectedListing = nil
      commuteRoutes = []
    }
    if let selectedComparisonRouteListingID,
       !filtered.contains(where: { $0.listing.id == selectedComparisonRouteListingID }) {
      self.selectedComparisonRouteListingID = nil
    }

    let region = visibleRegion ?? defaultMapRegion()
    let viewportItems = filtered.filter {
      region.contains($0.coordinate, padding: 0.28)
    }
    let visibleItems = viewportItems.isEmpty ? filtered : viewportItems
    renderedClusters = SharedListingMapCluster.build(
      items: visibleItems,
      region: region,
      priorityListingIDs: topComparisonListingIDs
    )
  }

  private var comparisonMetroRegion: MKCoordinateRegion {
    MKCoordinateRegion(
      center: comparisonCityCenter
        ?? SharedListingLocation.boardCenter(
          comparisonCityQuery.isEmpty ? appModel.board.city : comparisonCityQuery
        ),
      span: MKCoordinateSpan(latitudeDelta: 1.0, longitudeDelta: 1.18)
    )
  }

  private var comparisonFocusRegion: MKCoordinateRegion {
    let coordinates = preparedMapItems.map(\.coordinate)
      + comparisonWorkNodes.map(\.coordinate)
    guard let first = coordinates.first else { return comparisonMetroRegion }

    let bounds = coordinates.dropFirst().reduce(
      into: (
        minimumLatitude: first.latitude,
        maximumLatitude: first.latitude,
        minimumLongitude: first.longitude,
        maximumLongitude: first.longitude
      )
    ) { result, coordinate in
      result.minimumLatitude = min(result.minimumLatitude, coordinate.latitude)
      result.maximumLatitude = max(result.maximumLatitude, coordinate.latitude)
      result.minimumLongitude = min(result.minimumLongitude, coordinate.longitude)
      result.maximumLongitude = max(result.maximumLongitude, coordinate.longitude)
    }
    let latitudeDelta = min(
      max((bounds.maximumLatitude - bounds.minimumLatitude) * 1.30, 0.16),
      160
    )
    let longitudeDelta = min(
      max((bounds.maximumLongitude - bounds.minimumLongitude) * 1.30, 0.18),
      340
    )
    return MKCoordinateRegion(
      center: CLLocationCoordinate2D(
        latitude: (bounds.minimumLatitude + bounds.maximumLatitude) / 2,
        longitude: (bounds.minimumLongitude + bounds.maximumLongitude) / 2
      ),
      span: MKCoordinateSpan(
        latitudeDelta: latitudeDelta,
        longitudeDelta: longitudeDelta
      )
    )
  }

  private func comparisonScore(
    for cluster: SharedListingMapCluster
  ) -> SharedListingComparisonScore? {
    let scores = cluster.items.compactMap { comparisonScores[$0.listing.id] }
    guard !scores.isEmpty else { return nil }

    var values: [SharedComparisonCriterion: Int] = [:]
    var weights: [SharedComparisonCriterion: Double] = [:]
    for criterion in SharedComparisonCriterion.allCases {
      let known = scores.compactMap { score in
        score.knownCriteria.contains(criterion) ? score.values[criterion] : nil
      }
      guard !known.isEmpty else { continue }
      values[criterion] = Int(
        (Double(known.reduce(0, +)) / Double(known.count)).rounded()
      )
      let knownWeights = scores.compactMap { $0.weights[criterion] }
      if !knownWeights.isEmpty {
        weights[criterion] = knownWeights.reduce(0, +) / Double(knownWeights.count)
      }
    }

    return SharedListingComparisonScore(
      total: Int(
        (Double(scores.reduce(0) { $0 + $1.total }) / Double(scores.count)).rounded()
      ),
      values: values,
      weights: weights,
      knownCriteria: Set(values.keys),
      details: Dictionary(uniqueKeysWithValues: values.keys.map {
        ($0, "Average across \(scores.count) listings in this map cluster")
      }),
      modelEvidence: Array(
        scores.flatMap(\.modelEvidence).reduce(into: [String]()) { result, item in
          if !result.contains(item) { result.append(item) }
        }.prefix(3)
      )
    )
  }

  private func comparisonRegionTier(for total: Int) -> SharedComparisonRegionTier {
    let totals = comparisonScores.values.map(\.total)
    guard let minimum = totals.min(),
          let maximum = totals.max(),
          maximum - minimum >= 2
    else { return .strong }

    let position = Double(total - minimum) / Double(maximum - minimum)
    switch position {
    case 0.75...: return .best
    case 0.50..<0.75: return .strong
    case 0.25..<0.50: return .tradeoffs
    default: return .weak
    }
  }

  private func comparisonZoneRadius(
    for cluster: SharedListingMapCluster
  ) -> CLLocationDistance {
    let region = visibleRegion ?? comparisonMetroRegion
    let latitudeMeters = region.span.latitudeDelta * 111_000
    let longitudeMeters = region.span.longitudeDelta
      * 111_000
      * max(cos(region.center.latitude * .pi / 180), 0.25)
    let cellRadius = min(latitudeMeters / 8, longitudeMeters / 6) * 0.46
    let densityScale = min(1.28, 1 + log2(Double(max(cluster.items.count, 1))) * 0.08)
    return min(max(cellRadius * densityScale, 320), 12_000)
  }

  private func buildComparisonScores(
    for items: [SharedListingMapItem]
  ) -> [String: SharedListingComparisonScore] {
    guard !items.isEmpty else { return [:] }

    let prices = items.compactMap {
      SharedListingText.numericValue($0.listing.priceLine)
    }
    let spaces = items.compactMap { comparisonSpaceValue($0.listing) }

    var result: [String: SharedListingComparisonScore] = [:]
    for item in items {
      let listing = item.listing
      let commuteEvidence = comparisonCommuteEvidence[listing.id]
      if isLoadingComparisonTransit,
         !comparisonWorkNodes.isEmpty,
         item.hasReliableCoordinate,
         commuteEvidence == nil {
        continue
      }
      let commuteValue = comparisonWorkNodes.isEmpty
        ? nil
        : commuteEvidence?.score
      let relativePrice = SharedListingText.numericValue(listing.priceLine).map {
        relativeComparisonScore(
          $0,
          values: prices,
          higherIsBetter: false
        )
      }
      let relativeSpace = comparisonSpaceValue(listing).map {
        relativeComparisonScore(
          $0,
          values: spaces,
          higherIsBetter: true
        )
      }
      let rawPrice = blendedComparisonScore(
        analysisScore(listing, dimension: "price"),
        ratingScore(listing, dimension: "value"),
        relativePrice
      )
      let activeOffer = listing.activeOffer
      let offerBonus = activeOffer.map { SharedComparisonMath.offerBonusPoints(for: $0) } ?? 0
      let adjustedPrice = rawPrice.map {
        SharedComparisonMath.adjustedPriceScore(baseScore: $0, bonusPoints: offerBonus)
      }

      let criterionValues: [SharedComparisonCriterion: Double?] = [
        .price: adjustedPrice,
        .commute: commuteValue,
        .space: blendedComparisonScore(
          analysisScore(listing, dimension: "space"),
          ratingScore(listing, dimension: "space"),
          relativeSpace,
          modelInsightScore(
            listing,
            categories: ["space", "layout", "storage", "light"]
          )
        ),
        .neighborhood: blendedComparisonScore(
          analysisScore(listing, dimension: "location"),
          ratingScore(listing, dimension: "neighborhood"),
          neighborhoodPreferenceScore(listing),
          modelInsightScore(
            listing,
            categories: ["neighborhood", "noise", "transit", "outdoor"]
          )
        ),
        .features: blendedComparisonScore(
          nil,
          ratingScore(listing, dimension: "amenities"),
          modelPreferenceScore(listing),
          modelInsightScore(
            listing,
            categories: ["amenity", "interior", "building", "light", "layout", "storage", "outdoor", "fee", "risk"]
          )
        )
      ]

      var weightedTotal = 0.0
      var knownWeight = 0.0
      var values: [SharedComparisonCriterion: Int] = [:]
      var rawWeights: [SharedComparisonCriterion: Double] = [:]
      for criterion in SharedComparisonCriterion.allCases {
        guard let optionalValue = criterionValues[criterion],
              let value = optionalValue
        else { continue }
        let rank = min(max(comparisonRanks[criterion] ?? 4, 1), 4)
        let weight = SharedComparisonMath.priorityWeight(for: rank)
        weightedTotal += value * weight
        knownWeight += weight
        values[criterion] = Int(value.rounded())
        rawWeights[criterion] = weight
      }

      guard knownWeight > 0 else { continue }
      let weights = rawWeights.mapValues { $0 / knownWeight }
      let priceDetail: String
      if let activeOffer, offerBonus > 0 {
        priceDetail = "\(listing.priceLine) · includes +\(offerBonus) pts for active offer (\(activeOffer.badgeLabel))"
      } else {
        priceDetail = "\(listing.priceLine) compared with the other visible listings and your budget"
      }
      var details: [SharedComparisonCriterion: String] = [
        .price: priceDetail,
        .space: listing.squareFeet.map { "\($0.formatted()) sq ft plus bedroom, bathroom, and layout evidence" }
          ?? "Bedroom, bathroom, layout, and roommate space evidence",
        .neighborhood: "Saved neighborhood preferences, group ratings, and grounded listing insights",
        .features: "Amenities, finishes, light, layout, and risk evidence found in the listing"
      ]
      if let commuteEvidence,
         commuteEvidence.score != nil,
         commuteEvidence.resolvedDestinations == commuteEvidence.requestedDestinations {
        let walkingNote = commuteEvidence.usedWalkingFallback ? " · walking was the easiest usable route" : ""
        let easeNote = commuteEvidence.averageEaseMinutes == commuteEvidence.averageMinutes
          ? ""
          : " · \(commuteEvidence.averageEaseMinutes) min ease-adjusted"
        details[.commute] = "Best usable Apple routes · \(commuteEvidence.averageMinutes) min average\(easeNote) · \(commuteEvidence.resolvedDestinations)/\(commuteEvidence.requestedDestinations) work destinations · \(commuteEvidence.source?.label ?? "Apple Maps")\(walkingNote)"
      } else if let commuteEvidence {
        if let manualMinutes = commuteEvidence.manualMinutes {
          details[.commute] = "Manual fallback · \(manualMinutes) min · not per-member verified. Commute stays unscored until every destination resolves."
        } else if commuteEvidence.suppressedLongRouteDestinations > 0 {
          details[.commute] = "A clearly impractical endpoint was skipped to keep routing bounded. No actual Apple route was returned for it, so commute remains unknown and unscored."
        } else {
          details[.commute] = "Apple routes found for \(commuteEvidence.resolvedDestinations)/\(commuteEvidence.requestedDestinations) work destinations. Commute stays unscored until every destination resolves."
        }
      } else {
        details[.commute] = comparisonWorkNodes.isEmpty
          ? "Commute excluded because no routable office area is saved"
          : "No usable Apple route was returned, so commute remains unknown and unscored"
      }
      result[listing.id] = SharedListingComparisonScore(
        total: Int((weightedTotal / knownWeight).rounded()),
        values: values,
        weights: weights,
        knownCriteria: Set(values.keys),
        details: details,
        modelEvidence: modelEvidenceLabels(listing)
      )
    }
    return result
  }

  private func analysisScore(
    _ listing: ListingPreview,
    dimension: String
  ) -> Double? {
    let values = listing.analysis?.members.compactMap {
      $0.dimensions[dimension]?.score
    } ?? []
    guard !values.isEmpty else { return nil }
    return values.reduce(0, +) / Double(values.count)
  }

  private func ratingScore(
    _ listing: ListingPreview,
    dimension: String
  ) -> Double? {
    let values = listing.ratings.compactMap { rating -> Double? in
      guard let value = rating.values[dimension] else { return nil }
      return Double(min(max(value, 1), 5) - 1) * 25
    }
    guard !values.isEmpty else { return nil }
    return values.reduce(0, +) / Double(values.count)
  }

  private func blendedComparisonScore(
    _ analysis: Double?,
    _ rating: Double?,
    _ fallback: Double?,
    _ modelEvidence: Double? = nil
  ) -> Double? {
    let parts: [(Double?, Double)] = [
      (analysis, 0.48),
      (rating, 0.27),
      (fallback, 0.18),
      (modelEvidence, 0.07)
    ]
    let known = parts.compactMap { value, weight in
      value.map { ($0, weight) }
    }
    guard !known.isEmpty else { return nil }
    let weight = known.reduce(0) { $0 + $1.1 }
    return known.reduce(0) { $0 + $1.0 * $1.1 } / weight
  }

  private func relativeComparisonScore(
    _ value: Double,
    values: [Double],
    higherIsBetter: Bool
  ) -> Double {
    guard let minimum = values.min(),
          let maximum = values.max(),
          maximum > minimum
    else { return 75 }
    let normalized = (value - minimum) / (maximum - minimum)
    let direction = higherIsBetter ? normalized : 1 - normalized
    return 30 + direction * 70
  }

  private func comparisonSpaceValue(_ listing: ListingPreview) -> Double? {
    if let squareFeet = listing.squareFeet, squareFeet > 0 {
      return Double(squareFeet)
    }
    let bedrooms = Double(listing.bedrooms)
    let bathrooms = Double(listing.bathrooms)
    guard bedrooms != nil || bathrooms != nil else { return nil }
    return (bedrooms ?? 0) * 100 + (bathrooms ?? 0) * 24
  }

  private func modelInsightScore(
    _ listing: ListingPreview,
    categories: Set<String>
  ) -> Double? {
    let evidence = listing.modelInsights.filter {
      $0.confidence >= 0.55 && categories.contains($0.category.lowercased())
    }
    guard !evidence.isEmpty else { return nil }
    let weighted = evidence.reduce(into: (total: 0.0, weight: 0.0)) { result, insight in
      let confidence = min(max(insight.confidence, 0), 1)
      let boundedSentiment = min(max(insight.sentiment, -1), 1)
      result.total += (50 + boundedSentiment * 42) * confidence
      result.weight += confidence
    }
    guard weighted.weight > 0 else { return nil }
    return min(max(weighted.total / weighted.weight, 0), 100)
  }

  private func modelPreferenceScore(_ listing: ListingPreview) -> Double? {
    let searchable = (
      listing.amenities
        + listing.modelInsights.filter { $0.confidence >= 0.55 }.flatMap {
          [$0.label, $0.evidence]
        }
    ).joined(separator: " ").lowercased()
    guard !searchable.isEmpty else { return nil }

    var observations: [Double] = []
    for member in appModel.board.members {
      for value in member.mustHaves ?? [] {
        let token = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard token.count >= 3, searchable.contains(token) else { continue }
        observations.append(92)
      }
      for value in member.dealbreakers {
        let token = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard token.count >= 3, searchable.contains(token) else { continue }
        observations.append(8)
      }
    }
    guard !observations.isEmpty else { return nil }
    return observations.reduce(0, +) / Double(observations.count)
  }

  private func modelEvidenceLabels(_ listing: ListingPreview) -> [String] {
    listing.modelInsights
      .filter { $0.confidence >= 0.55 }
      .sorted {
        if $0.confidence != $1.confidence { return $0.confidence > $1.confidence }
        return abs($0.sentiment) > abs($1.sentiment)
      }
      .prefix(3)
      .map { $0.sentiment < -0.15 ? "Watch: \($0.label)" : $0.label }
  }

  private func neighborhoodPreferenceScore(
    _ listing: ListingPreview
  ) -> Double? {
    let searchable = "\(listing.title) \(listing.location)".lowercased()
    let memberScores = appModel.board.members.compactMap { member -> Double? in
      let preferences = member.neighborhoods
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        .filter { !$0.isEmpty }
      guard !preferences.isEmpty else { return nil }
      return preferences.contains(where: {
        searchable.contains($0) || $0.contains(searchable)
      }) ? 100 : 40
    }
    guard !memberScores.isEmpty else { return nil }
    return memberScores.reduce(0, +) / Double(memberScores.count)
  }

  private func restoreComparisonSettings() {
    let savedParts = storedComparisonPriorities.split(separator: ",")
    let rankedPairs = savedParts.compactMap { part -> (SharedComparisonCriterion, Int)? in
      let components = part.split(separator: ":", maxSplits: 1)
      guard components.count == 2,
            let criterion = SharedComparisonCriterion(rawValue: String(components[0])),
            let rank = Int(components[1]),
            (1...4).contains(rank)
      else { return nil }
      return (criterion, rank)
    }
    if rankedPairs.count == SharedComparisonCriterion.allCases.count {
      comparisonRanks = Dictionary(uniqueKeysWithValues: rankedPairs)
    } else {
      let oldOrder = savedParts.compactMap {
        SharedComparisonCriterion(rawValue: String($0))
      }
      if oldOrder.count == SharedComparisonCriterion.allCases.count,
         Set(oldOrder) == Set(SharedComparisonCriterion.allCases) {
        comparisonRanks = Dictionary(
          uniqueKeysWithValues: oldOrder.enumerated().map {
            ($0.element, min($0.offset + 1, 4))
          }
        )
      }
    }

    comparisonCityQuery = storedComparisonCity
      .trimmingCharacters(in: .whitespacesAndNewlines)
    if comparisonCityQuery.isEmpty {
      comparisonCityQuery = appModel.board.city
    }
    comparisonCityCenter = SharedListingLocation.boardCenter(comparisonCityQuery)
  }

  private func resolveComparisonCity(focus: Bool) async {
    let query = comparisonCityQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return }

    let request = MKLocalSearch.Request()
    request.naturalLanguageQuery = query
    let resolved = try? await MKLocalSearch(request: request).start()
    comparisonCityCenter = resolved?.mapItems.first?.placemark.coordinate
      ?? SharedListingLocation.boardCenter(query)
    storedComparisonCity = query
    rebuildMapPresentation()

    if focus {
      let region = comparisonFocusRegion
      visibleRegion = region
      withAnimation(.easeInOut(duration: 0.24)) {
        cameraPosition = .region(region)
      }
    }
  }

  private func resolveComparisonCommuteDestinations() async {
    let targets = await appModel.commuteService.resolvedTargets(
      scope: commuteScope,
      city: appModel.board.city,
      members: commuteMemberInputs
    )
    commuteDestinationCoordinates = Dictionary(
      uniqueKeysWithValues: targets.map {
        ($0.destination, CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude))
      }
    )
  }

  private func resolveComparisonCommuteEvidence(forceRefresh: Bool = false) async {
    let candidates = preparedMapItems.filter(\.hasReliableCoordinate)
    guard !candidates.isEmpty, hasCommuteDestinations else {
      comparisonCommuteEvidence = [:]
      comparisonCommuteCorridors = []
      isLoadingComparisonTransit = false
      comparisonRoutingCompletedCount = 0
      comparisonRoutingTotalCount = candidates.count
      comparisonRoutingFailedCount = 0
      return
    }

    isLoadingComparisonTransit = true
    comparisonRoutingTotalCount = candidates.count
    comparisonRoutingCompletedCount = 0
    comparisonRoutingFailedCount = 0
    await appModel.commuteService.evaluateListings(
      scope: commuteScope,
      city: appModel.board.city,
      listings: candidates.map { item in
        HomeboardCommuteService.ListingInput(
          id: item.listing.id,
          latitude: item.coordinate.latitude,
          longitude: item.coordinate.longitude,
          locationQuery: SharedListingLocation.geocodingQuery(for: item.listing) ?? item.listing.location,
          manualLine: item.listing.commuteLine
        )
      },
      members: commuteMemberInputs,
      forceRefresh: forceRefresh
    )
    guard !Task.isCancelled else { return }
    let candidateIDs = Set(candidates.map { $0.listing.id })
    comparisonCommuteEvidence = appModel.commuteService.evaluations(for: commuteScope)
      .filter { candidateIDs.contains($0.key) }
    comparisonRoutingCompletedCount = comparisonCommuteEvidence.values.filter {
      $0.state != .loading
    }.count
    comparisonRoutingFailedCount = comparisonCommuteEvidence.values.filter {
      $0.state == .failed || ($0.requestedDestinations > 0 && $0.score == nil)
    }.count
    rebuildComparisonCommuteCorridors(from: comparisonCommuteEvidence)
    rebuildMapPresentation()
    isLoadingComparisonTransit = false
  }

  private func loadComparisonRouteOptions(
    for item: SharedListingMapItem
  ) async {
    guard isComparisonActive, item.hasReliableCoordinate, hasCommuteDestinations else { return }
    loadingComparisonRouteListingID = item.listing.id
    defer {
      if loadingComparisonRouteListingID == item.listing.id {
        loadingComparisonRouteListingID = nil
      }
    }
    let targets = await appModel.commuteService.resolvedTargets(
      scope: commuteScope,
      city: appModel.board.city,
      members: commuteMemberInputs
    )
    let evidence = await appModel.commuteService.evidence(
      scope: commuteScope,
      listingID: item.listing.id,
      manualLine: item.listing.commuteLine,
      origin: item.coordinate,
      targets: targets,
      expectedDestinationCount: routableWorkMemberCount,
      includeAlternatives: true
    )
    guard !Task.isCancelled else { return }
    comparisonCommuteEvidence[item.listing.id] = evidence
    rebuildComparisonCommuteCorridors(from: comparisonCommuteEvidence)
    rebuildMapPresentation()
  }

  private func rebuildComparisonCommuteCorridors(
    from evidence: [String: SharedComparisonCommuteEvidence]
  ) {
    var grouped: [String: [(
      listingID: String,
      snapshot: SharedComparisonRouteSnapshot
    )]] = [:]
    for (listingID, value) in evidence {
      for snapshot in value.routeSnapshots {
        let key = "\(listingID)|\(snapshot.targetID)|\(snapshot.mode.rawValue)"
        grouped[key, default: []].append((listingID, snapshot))
      }
    }

    comparisonCommuteCorridors = grouped.keys.sorted().compactMap { key in
      guard let routes = grouped[key],
            let first = routes.first
      else { return nil }
      let snapshot = first.snapshot
      let routeCoordinates = snapshot.coordinates.map {
        CLLocationCoordinate2D(
          latitude: $0.latitude,
          longitude: $0.longitude
        )
      }
      guard routeCoordinates.count >= 2 else { return nil }
      let preferred = routes.map { $0.snapshot.preferredMinutes }.min()
        ?? snapshot.preferredMinutes
      let maximum = routes.map { $0.snapshot.maximumMinutes }.min()
        ?? snapshot.maximumMinutes
      let minutes = routes.map { $0.snapshot.minutes }.max()
        ?? snapshot.minutes
      let easeMinutes = routes.map { $0.snapshot.easeMinutes }.max()
        ?? snapshot.easeMinutes
      return SharedComparisonCommuteCorridor(
        id: key,
        listingID: first.listingID,
        targetID: snapshot.targetID,
        memberNames: Array(Set(routes.map { $0.snapshot.memberName })).sorted(),
        destination: snapshot.destination,
        commuteAccesses: Array(Set(routes.compactMap { $0.snapshot.commuteAccess })).sorted(),
        mode: snapshot.mode,
        transitKind: routes.compactMap { $0.snapshot.transitKind }.first,
        minutes: minutes,
        distanceMeters: routes.compactMap { $0.snapshot.distanceMeters }.max(),
        easeMinutes: easeMinutes,
        preferredMinutes: preferred,
        maximumMinutes: max(maximum, preferred + 5),
        polyline: MKPolyline(
          coordinates: routeCoordinates,
          count: routeCoordinates.count
        ),
        legs: Self.comparisonRouteLegs(
          routeID: key,
          from: snapshot.legs
        )
      )
    }

  }

  private static func comparisonRouteLegs(
    routeID: String,
    from legs: [SharedRouteLegResult]
  ) -> [SharedComparisonRouteLeg] {
    legs.enumerated().compactMap { index, leg in
      let coordinates = leg.coordinates.map {
        CLLocationCoordinate2D(
          latitude: $0.latitude,
          longitude: $0.longitude
        )
      }
      guard coordinates.count >= 2 else { return nil }
      return SharedComparisonRouteLeg(
        id: "\(routeID)|leg-\(index)",
        mode: leg.mode,
        transitKind: leg.transitKind,
        minutes: leg.minutes,
        calloutCoordinate: coordinates[coordinates.count / 2]
      )
    }
  }

  private func filterCardsToCluster(_ cluster: SharedListingMapCluster) {
    let selectedIDs = Set(cluster.items.map { $0.listing.id })
    cardClusterListingIDs = selectedIDs == cardClusterListingIDs ? [] : selectedIDs
    selectedListing = nil
    commuteRoutes = []
  }

  private func loadMapInventory(in region: MKCoordinateRegion) async {
    let latitudePadding = region.span.latitudeDelta * 0.2
    let longitudePadding = region.span.longitudeDelta * 0.2
    await appModel.loadListingInventory(
      view: "map",
      minimumLatitude: region.center.latitude - region.span.latitudeDelta / 2 - latitudePadding,
      maximumLatitude: region.center.latitude + region.span.latitudeDelta / 2 + latitudePadding,
      minimumLongitude: region.center.longitude - region.span.longitudeDelta / 2 - longitudePadding,
      maximumLongitude: region.center.longitude + region.span.longitudeDelta / 2 + longitudePadding,
      maximumPrice: filters.maximumPrice,
      minimumBedrooms: filters.minimumBedroomCount,
      query: filters.normalizedLocationQuery
    )
  }

  private func loadCardInventory(append: Bool = false) async {
    await appModel.loadListingInventory(
      view: "cards",
      maximumPrice: filters.maximumPrice,
      minimumBedrooms: filters.minimumBedroomCount,
      query: filters.normalizedLocationQuery,
      append: append
    )
  }

  private func focusMap() {
    if isComparisonActive {
      let region = comparisonFocusRegion
      visibleRegion = region
      cameraPosition = .region(region)
      rebuildMapPresentation()
      return
    }

    let focusItems = isComparisonActive
      ? preparedMapItems.filter { item in
          let key = item.listing.listingId.isEmpty
            ? item.listing.id
            : item.listing.listingId
          return savedListingKeys.contains(key)
        }
      : preparedMapItems
    let center = focusItems.first?.coordinate
      ?? searchListings.compactMap { resolvedCoordinates[$0.id] }.first
      ?? SharedListingLocation.boardCenter(appModel.board.city)
    let span = focusItems.isEmpty ? 0.16 : 0.095
    let region = MKCoordinateRegion(
      center: center,
      span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)
    )
    visibleRegion = region
    cameraPosition = .region(region)
    rebuildMapPresentation()
  }

  private func resolveListingCoordinates() async {
    var next = resolvedCoordinates
    let candidates = searchListings
      .filter {
        $0.coordinate == nil
          && next[$0.id] == nil
      }

    for listing in candidates {
      guard !Task.isCancelled else { return }
      guard let query = SharedListingLocation.geocodingQuery(for: listing) else {
        continue
      }
      if let coordinate = await resolveCoordinate(for: query) {
        next[listing.id] = coordinate
        resolvedCoordinates = next
        prepareMapItems()
      }
    }
  }

  private func resolveCommuteRoutes(for requestedListing: ListingPreview? = nil) async {
    guard let listing = requestedListing ?? selectedListing,
          let origin = mapItems.first(where: { $0.listing.id == listing.id })?.coordinate
    else {
      commuteRoutes = []
      return
    }
    isLoadingRoutes = true
    defer { isLoadingRoutes = false }
    let targets = await appModel.commuteService.resolvedTargets(
      scope: commuteScope,
      city: appModel.board.city,
      members: commuteMemberInputs
    )
    let evidence = await appModel.commuteService.evidence(
      scope: commuteScope,
      listingID: listing.id,
      manualLine: listing.commuteLine,
      origin: origin,
      targets: targets,
      expectedDestinationCount: routableWorkMemberCount
    )
    guard !Task.isCancelled else { return }
    commuteRoutes = evidence.routeSnapshots.compactMap { snapshot in
      let routeID = "\(snapshot.targetID)|\(snapshot.mode.rawValue)"
      guard evidence.scoredRouteIDs.contains(routeID) else { return nil }
      let coordinates = snapshot.coordinates.map(\.mapCoordinate)
      guard coordinates.count >= 2 else { return nil }
      return SharedCommuteRoute(
        id: "\(snapshot.memberID)|\(routeID)",
        memberName: snapshot.memberName,
        destination: snapshot.destination,
        polyline: MKPolyline(coordinates: coordinates, count: coordinates.count),
        color: SharedMemberColors.color(for: snapshot.memberID),
        mode: snapshot.mode,
        minutes: snapshot.minutes,
        distanceMeters: snapshot.distanceMeters,
        source: snapshot.source
      )
    }
  }

  private func resolveCoordinate(for destination: String) async -> CLLocationCoordinate2D? {
    let query = [destination, appModel.board.city]
      .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
      .joined(separator: ", ")
    for attempt in 0..<3 {
      guard !Task.isCancelled else { return nil }
      let request = MKLocalSearch.Request()
      request.naturalLanguageQuery = query
      if let response = try? await MKLocalSearch(request: request).start(),
         let coordinate = response.mapItems.first?.placemark.coordinate {
        return coordinate
      }
      if attempt < 2 {
        try? await Task.sleep(nanoseconds: UInt64(250_000_000 * (attempt + 1)))
      }
    }
    return nil
  }
}

