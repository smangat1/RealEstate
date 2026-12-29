import Foundation
import MapKit
import PhotosUI
import SafariServices
import SwiftUI
import UIKit


struct SharedShortlistView: View {
  @Environment(AppModel.self) private var appModel
  @State private var filter = SharedListingFilter.active
  @State private var selectedListing: ListingPreview?
  @State private var showsListingDiscovery = false
  @State private var comparisonSelection: Set<String> = []
  @State private var showsComparison = false
  @State private var showsComparisonLimit = false
  @State private var showsSettings = false
  @State private var showsRecentlyDeleted = false
  @AppStorage("homeboard.guide.shortlist.dismissed") private var shortlistGuideDismissed = false

  private var listings: [ListingPreview] {
    appModel.board.shortlist.filter(filter.includes)
  }

  private var comparisonListings: [ListingPreview] {
    appModel.board.shortlist.filter { comparisonSelection.contains($0.id) }
  }

  var body: some View {
    ZStack {
      WorkspaceBackgroundView()

      ScrollView(.vertical, showsIndicators: false) {
        LazyVStack(alignment: .leading, spacing: 14) {
          SharedPageHeader(
            eyebrow: appModel.board.city,
            title: "Shortlist",
            subtitle: "Saved places, group votes, and your next move."
          ) {
            HStack(spacing: 8) {
              Button {
                showsSettings = true
              } label: {
                Image(systemName: "gearshape.fill")
                  .font(.subheadline.weight(.bold))
                  .foregroundStyle(HomeboardPalette.secondaryText)
                  .frame(width: 40, height: 40)
                  .background(Color.white.opacity(0.06))
                  .clipShape(Circle())
              }
              .buttonStyle(HomeboardAreaButtonStyle())
              .accessibilityLabel("Board settings")

              Button {
                showsListingDiscovery = true
              } label: {
                Image(systemName: "plus")
                  .font(.headline.weight(.bold))
                  .foregroundStyle(Color.black)
                  .frame(width: 40, height: 40)
                  .background(HomeboardPalette.accent)
                  .clipShape(Circle())
              }
              .buttonStyle(HomeboardAreaButtonStyle())
              .accessibilityLabel("Add a listing")
            }
          }

          SharedFilterBar(selection: $filter, counts: statusCounts)

          if !appModel.recentlyDeletedListings.isEmpty {
            HStack(spacing: 8) {
              Image(systemName: "trash.fill")
                .font(.caption)
                .foregroundStyle(HomeboardPalette.danger)
              Text("\(appModel.recentlyDeletedListings.count) recently deleted listing\(appModel.recentlyDeletedListings.count == 1 ? "" : "s")")
                .font(.caption.weight(.semibold))
                .foregroundStyle(HomeboardPalette.secondaryText)
              Spacer()
              Button("Review / Restore") {
                showsRecentlyDeleted = true
              }
              .font(.caption.weight(.bold))
              .foregroundStyle(HomeboardPalette.accent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
          }

          if appModel.isBoardLoading && appModel.board.shortlist.isEmpty {

            ForEach(0..<3, id: \.self) { _ in
              HomeboardListingSkeletonCard()
            }
          } else if listings.isEmpty {
            if appModel.board.shortlist.isEmpty {
              SharedShortlistEmptyState(onBrowse: { showsListingDiscovery = true })
            } else {
              VStack(spacing: 14) {
                SharedInlineEmpty(
                  icon: "line.3.horizontal.decrease.circle",
                  title: "No \(filter.title.lowercased()) places",
                  message: "Your saved places are still here. Try another stage."
                )
                Button("Show all saved places") { filter = .all }
                  .font(.subheadline.weight(.bold))
                  .foregroundStyle(HomeboardPalette.accent)
                  .frame(maxWidth: .infinity, minHeight: 44)
                  .buttonStyle(HomeboardAreaButtonStyle())
              }
            }
          } else {
            ForEach(listings) { listing in
              SharedShortlistRow(
                listing: listing,
                memberCount: max(appModel.board.members.filter { $0.status != "commute point" }.count, 1),
                isSelectedForComparison: comparisonSelection.contains(listing.id),
                onOpen: { selectedListing = listing },
                onCompare: { toggleComparison(listing) }
              )
            }
          }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 24)
      }
      .scrollBounceBehavior(.basedOnSize, axes: .vertical)
      .refreshable {
        await appModel.refreshCurrentBoard()
      }
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if !comparisonSelection.isEmpty {
        HStack(spacing: 12) {
          Button {
            appModel.trackComparisonOpened(listingIds: comparisonListings.map(\.id))
            showsComparison = true
          } label: {
            Label(
              comparisonSelection.count == 1 ? "Select one more place" : "Compare \(comparisonSelection.count) places",
              systemImage: "arrow.left.arrow.right"
            )
            .font(.subheadline.weight(.bold))
            .foregroundStyle(HomeboardPalette.buttonText)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(HomeboardPalette.accent.opacity(comparisonSelection.count == 1 ? 0.65 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
          }
          .buttonStyle(HomeboardAreaButtonStyle())
          .disabled(comparisonSelection.count < 2)

          Button("Clear") { comparisonSelection.removeAll() }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(HomeboardPalette.accent)
            .frame(minWidth: 44, minHeight: 44)
            .buttonStyle(HomeboardAreaButtonStyle())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(HomeboardPalette.background)
      }
    }
    .onChange(of: appModel.board.shortlist.map(\.id)) { _, ids in
      comparisonSelection.formIntersection(Set(ids))
    }
    .task(id: sharedCommuteRefreshSignature(appModel)) {
      await refreshSharedCommutes(appModel)
    }
    .alert("Compare up to 3 places", isPresented: $showsComparisonLimit) {
      Button("Got it", role: .cancel) { }
    } message: {
      Text("Deselect a place before adding another, or tap Clear to start again.")
    }
    .toolbar(.hidden, for: .navigationBar)
    .sheet(isPresented: $showsListingDiscovery) {
      SharedListingDiscoverySheet(city: appModel.board.city)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .sheet(item: $selectedListing) { listing in
      SharedListingDetailView(listing: listing)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .sheet(isPresented: $showsComparison) {
      SharedComparisonSheet(listings: comparisonListings)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .sheet(isPresented: $showsSettings) {
      SharedSettingsSheet()
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .sheet(isPresented: $showsRecentlyDeleted) {
      SharedRecentlyDeletedSheet()
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .overlayPreferenceValue(SharedCoachmarkAnchorKey.self) { anchors in
      if !shortlistGuideDismissed {
        SharedCoachmarkOverlay(
          target: anchors["shortlist-filters"],
          title: "This is the group’s shared memory",
          message: "Use stages to keep active places separate from tours, applications, and passes. Open any card to add the group note.",
          targetLabel: "FILTER BY STAGE",
          onDismiss: { shortlistGuideDismissed = true }
        )
      }
    }
  }

  private var statusCounts: [SharedListingFilter: Int] {
    Dictionary(uniqueKeysWithValues: SharedListingFilter.allCases.map { stage in
      (stage, appModel.board.shortlist.filter(stage.includes).count)
    })
  }

  private func toggleComparison(_ listing: ListingPreview) {
    if comparisonSelection.contains(listing.id) {
      comparisonSelection.remove(listing.id)
      return
    }

    guard comparisonSelection.count < 3 else {
      showsComparisonLimit = true
      return
    }
    comparisonSelection.insert(listing.id)
  }
}

// MARK: - Shared list components

enum SharedListingFilter: String, CaseIterable, Identifiable {
  case active
  case touring
  case applied
  case passed
  case all

  var id: String { rawValue }
  var title: String { rawValue.capitalized }

  func includes(_ listing: ListingPreview) -> Bool {
    let status = listing.status.lowercased()
    let workflow = listing.workflowStatus.lowercased()
    let passed = ["passed", "rejected"].contains(status)
    switch self {
    case .active: return !passed && workflow != "decided"
    case .touring: return !passed && (status == "toured" || workflow == "viewing")
    case .applied: return !passed && (status == "applied" || workflow == "applying")
    case .passed: return passed
    case .all: return true
    }
  }
}

struct SharedFilterBar: View {
  @Binding var selection: SharedListingFilter
  let counts: [SharedListingFilter: Int]

  var body: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 8) {
        ForEach(SharedListingFilter.allCases) { filter in
          Button {
            withAnimation(.snappy(duration: 0.2)) {
              selection = filter
            }
          } label: {
            HStack(spacing: 6) {
              Text(filter.title)
              Text("\(counts[filter, default: 0])")
                .foregroundStyle(selection == filter ? Color.black.opacity(0.58) : HomeboardPalette.tertiaryText)
            }
            .font(.caption.weight(.bold))
            .foregroundStyle(selection == filter ? Color.black : HomeboardPalette.secondaryText)
            .padding(.horizontal, 13)
            .frame(height: 34)
            .background(selection == filter ? HomeboardPalette.accent : Color.white.opacity(0.055))
            .clipShape(Capsule())
          }
          .buttonStyle(HomeboardAreaButtonStyle())
        }
      }
    }
    .sharedCoachmarkTarget("shortlist-filters")
  }
}

struct SharedShortlistRow: View {
  @Environment(AppModel.self) private var appModel
  let listing: ListingPreview
  let memberCount: Int
  let isSelectedForComparison: Bool
  let onOpen: () -> Void
  let onCompare: () -> Void

  var body: some View {
    VStack(spacing: 0) {
      Button(action: onOpen) {
        HStack(alignment: .top, spacing: 12) {
          SharedListingArtwork(listing: listing, height: 112, cornerRadius: 16)
            .frame(width: 118)

          VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: 8) {
              Text(listing.priceLine)
                .font(.headline.weight(.bold))
                .foregroundStyle(HomeboardPalette.primaryText)
                .lineLimit(1)
              Spacer(minLength: 0)
              SharedStatusDot(status: listing.workflowStatus)
            }

            Text(listing.title)
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(HomeboardPalette.primaryText)
              .lineLimit(2)

            Text(SharedListingText.detailLine(listing))
              .font(.caption)
              .foregroundStyle(HomeboardPalette.secondaryText)
              .lineLimit(1)

            Label(sharedCommuteSummary(listing, appModel: appModel), systemImage: "tram.fill")
              .font(.caption2.weight(.semibold))
              .foregroundStyle(HomeboardPalette.accent)
              .lineLimit(2)

            HStack(spacing: 7) {
              SharedMiniAvatars(count: memberCount)
              Text(listing.groupNote.isEmpty ? "Waiting on group notes" : "Group note added")
                .font(.caption2)
                .foregroundStyle(HomeboardPalette.tertiaryText)
                .lineLimit(1)
            }
          }
        }
        .padding(12)
      }
      .buttonStyle(HomeboardAreaButtonStyle())

      if let offer = listing.activeOffer {
        SharedActiveOfferBanner(offer: offer, compact: true)
          .padding(.horizontal, 12)
          .padding(.bottom, 8)
      }

      Divider()
        .overlay(Color.white.opacity(0.07))

      HStack {
        Text(listing.fitLabel)
          .font(.caption.weight(.semibold))
          .foregroundStyle(HomeboardPalette.secondaryText)
          .lineLimit(1)

        Spacer()

        Button(action: onCompare) {
          Label(
            isSelectedForComparison ? "Selected" : "Compare",
            systemImage: isSelectedForComparison ? "checkmark.circle.fill" : "plus.circle"
          )
          .font(.caption.weight(.bold))
          .foregroundStyle(isSelectedForComparison ? HomeboardPalette.success : HomeboardPalette.accent)
        }
        .buttonStyle(HomeboardAreaButtonStyle())
      }
      .padding(.horizontal, 14)
      .frame(height: 42)
    }
    .sharedSurface(cornerRadius: 20)
  }
}

struct SharedShortlistEmptyState: View {
  let onBrowse: () -> Void
  @Environment(AppModel.self) private var appModel

  var body: some View {
    VStack(spacing: 16) {
      Image(systemName: "building.2")
        .font(.system(size: 34, weight: .light))
        .foregroundStyle(Color(red: 0.98, green: 0.72, blue: 0.42))

      VStack(spacing: 6) {
        Text("Nothing shortlisted yet")
          .font(.headline)
          .foregroundStyle(HomeboardPalette.primaryText)
        Text("Browse in Safari and tap a Homeboard listing pill to save a place here. You can also add a listing link.")
          .font(.subheadline)
          .foregroundStyle(HomeboardPalette.secondaryText)
          .multilineTextAlignment(.center)
      }

      HStack(spacing: 10) {
        Button("Search") {
          appModel.openBoardTab(.board)
        }
        .font(.subheadline.weight(.bold))
        .foregroundStyle(Color.black)
        .padding(.horizontal, 18)
        .frame(height: 44)
        .background(HomeboardPalette.accent)
        .clipShape(Capsule())
        .buttonStyle(HomeboardAreaButtonStyle())

        Button("Add a listing", action: onBrowse)
          .font(.subheadline.weight(.bold))
          .foregroundStyle(HomeboardPalette.primaryText)
          .padding(.horizontal, 18)
          .frame(height: 44)
          .background(Color.white.opacity(0.07))
          .clipShape(Capsule())
          .buttonStyle(HomeboardAreaButtonStyle())
      }
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 48)
    .padding(.horizontal, 24)
    .sharedSurface(cornerRadius: 22)
  }
}

// MARK: - Reusable visual components

struct SharedPageHeader<Trailing: View>: View {
  let eyebrow: String
  let title: String
  let subtitle: String
  @ViewBuilder let trailing: () -> Trailing

  init(
    eyebrow: String,
    title: String,
    subtitle: String,
    @ViewBuilder trailing: @escaping () -> Trailing
  ) {
    self.eyebrow = eyebrow
    self.title = title
    self.subtitle = subtitle
    self.trailing = trailing
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 6) {
          if !eyebrow.isEmpty {
            Text(eyebrow.uppercased())
              .font(.caption2.weight(.bold))
              .tracking(1.6)
              .foregroundStyle(HomeboardPalette.accent)
          }

          Text(title)
            .font(.system(size: 29, weight: .bold, design: .serif))
            .foregroundStyle(HomeboardPalette.primaryText)
            .fixedSize(horizontal: false, vertical: true)
        }

        Spacer(minLength: 4)
        trailing()
      }

      Text(subtitle)
        .font(.subheadline)
        .foregroundStyle(HomeboardPalette.secondaryText)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}

extension SharedPageHeader where Trailing == EmptyView {
  init(eyebrow: String, title: String, subtitle: String) {
    self.init(eyebrow: eyebrow, title: title, subtitle: subtitle) {
      EmptyView()
    }
  }
}

struct SharedSectionTitle: View {
  let title: String
  let trailing: String?

  var body: some View {
    HStack(alignment: .firstTextBaseline) {
      Text(title)
        .font(.headline)
        .foregroundStyle(HomeboardPalette.primaryText)

      Spacer()

      if let trailing, !trailing.isEmpty {
        Text(trailing)
          .font(.caption)
          .foregroundStyle(HomeboardPalette.tertiaryText)
      }
    }
  }
}

struct SharedListingShareWorkflowGuide: View {
  let onDismiss: () -> Void
  @State private var practiceComplete = false

  var body: some View {
    ZStack {
      Color.black.opacity(0.78)
        .ignoresSafeArea()

      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 12) {
          ZStack(alignment: .bottomTrailing) {
            SharedHomeboardAppIcon(size: 42)

            Image(systemName: "puzzlepiece.extension.fill")
              .font(.system(size: 9, weight: .bold))
              .foregroundStyle(HomeboardPalette.buttonText)
              .frame(width: 18, height: 18)
              .background(HomeboardPalette.accent)
              .clipShape(Circle())
              .overlay {
                Circle().stroke(HomeboardPalette.surface, lineWidth: 2)
              }
              .offset(x: 3, y: 3)
          }

          VStack(alignment: .leading, spacing: 3) {
            Text("Save from Safari")
              .font(.title3.weight(.bold))
              .foregroundStyle(HomeboardPalette.primaryText)
            Text("Enable once. Open a listing. Tap its pill.")
              .font(.caption)
              .foregroundStyle(HomeboardPalette.secondaryText)
          }
        }

        SharedSafariExtensionSetupCard(compact: true)
        SharedSafariActionPreview { practiceComplete = true }

        Button(action: onDismiss) {
          HStack {
            Text("Got it")
            Spacer()
            Image(systemName: "checkmark")
          }
          .font(.subheadline.weight(.bold))
          .foregroundStyle(HomeboardPalette.buttonText)
          .padding(.horizontal, 16)
          .frame(height: 46)
          .background(HomeboardPalette.accent)
          .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(HomeboardAreaButtonStyle())
        .disabled(!practiceComplete)
        .opacity(practiceComplete ? 1 : 0.4)
      }
      .padding(16)
      .frame(maxWidth: 390)
      .background(HomeboardPalette.surface.opacity(0.99))
      .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
          .stroke(HomeboardPalette.borderStrong.opacity(0.55), lineWidth: 1)
      }
      .shadow(color: Color.black.opacity(0.50), radius: 28, x: 0, y: 16)
      .padding(.horizontal, 18)
      .padding(.vertical, 20)
    }
    .transition(.opacity.combined(with: .scale(scale: 0.97)))
    .zIndex(110)
  }
}

enum SafariGesturePracticeStep: Int {
  case swipeLeft, swipeRight, swipeDown, complete

  enum Gesture { case left, right, down }

  var instruction: String {
    switch self {
    case .swipeLeft: "Swipe left to the next unit"
    case .swipeRight: "Swipe right to go back"
    case .swipeDown: "Swipe down to dismiss"
    case .complete: "You're ready. Tap a pill to save."
    }
  }

  mutating func record(_ gesture: Gesture) {
    switch (self, gesture) {
    case (.swipeLeft, .left): self = .swipeRight
    case (.swipeRight, .right): self = .swipeDown
    case (.swipeDown, .down): self = .complete
    default: break
    }
  }
}

struct SharedSafariActionPreview: View {
  let onPracticeComplete: () -> Void
  @State private var centeredUnit: String? = "4B"
  @State private var practiceStep = SafariGesturePracticeStep.swipeLeft
  @GestureState private var downwardOffset: CGFloat = 0

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack {
        Text("TRY IT")
        Spacer()
        Text(practiceStep == .complete ? "Complete" : "\(practiceStep.rawValue + 1) of 3")
      }
      .font(.system(size: 9, weight: .bold))
      .foregroundStyle(HomeboardPalette.tertiaryText)
      .padding(.horizontal, 4)

      GeometryReader { proxy in
        let pillWidth = min(280, max(224, proxy.size.width - 52))
        let units = [
          (id: "4B", title: "Unit 4B", facts: "3 beds · 1 bath", price: "$4,850"),
          (id: "7A", title: "Unit 7A", facts: "2 beds · 2 baths", price: "$4,400"),
          (id: "edit", title: "Edit details", facts: "Change anything", price: "Edit →")
        ]

        ScrollView(.horizontal, showsIndicators: false) {
          LazyHStack(spacing: 10) {
            ForEach(units, id: \.id) { item in
              safariListingPill(
                place: item.title,
                facts: item.facts,
                price: item.price,
                isCentered: centeredUnit == item.id
              )
              .frame(width: pillWidth)
              .id(item.id)
            }
          }
          .scrollTargetLayout()
          .padding(.horizontal, max(0, (proxy.size.width - pillWidth) / 2))
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $centeredUnit, anchor: .center)
        .onChange(of: centeredUnit) { oldValue, newValue in
          let ids = units.map(\.id)
          guard let oldValue, let newValue,
                let oldIndex = ids.firstIndex(of: oldValue),
                let newIndex = ids.firstIndex(of: newValue), oldIndex != newIndex else { return }
          practiceStep.record(newIndex > oldIndex ? .left : .right)
        }
        .simultaneousGesture(
          DragGesture(minimumDistance: 16)
            .updating($downwardOffset) { value, state, _ in
              if practiceStep == .swipeDown,
                 value.translation.height > abs(value.translation.width) * 1.15 {
                state = max(0, value.translation.height)
              }
            }
            .onEnded { value in
              if value.translation.height > 56,
                 value.translation.height > abs(value.translation.width) * 1.15 {
                finishDismissPractice()
              }
            }
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Practice unit carousel")
        .accessibilityHint(practiceStep.instruction)
        .accessibilityAction(named: Text("Next unit")) { centeredUnit = "7A" }
        .accessibilityAction(named: Text("Previous unit")) { centeredUnit = "4B" }
        .accessibilityAction(named: Text("Dismiss preview")) { finishDismissPractice() }
        .offset(y: practiceStep == .complete ? 75 : downwardOffset)
        .opacity(practiceStep == .complete ? 0 : 1)
        .allowsHitTesting(practiceStep != .complete)
        .accessibilityHidden(practiceStep == .complete)
        .animation(.easeOut(duration: 0.2), value: practiceStep)
      }
      .frame(height: 60)
      .clipped()

      Label(practiceStep.instruction, systemImage: practiceStep == .complete ? "checkmark.circle.fill" : "hand.draw.fill")
        .font(.caption.weight(.semibold))
        .foregroundStyle(HomeboardPalette.secondaryText)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(10)
    .background(Color.black.opacity(0.10))
    .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
  }

  private func finishDismissPractice() {
    guard practiceStep == .swipeDown else { return }
    practiceStep.record(.down)
    onPracticeComplete()
  }

  private func safariListingPill(
    place: String,
    facts: String,
    price: String,
    isCentered: Bool
  ) -> some View {
    HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 2) {
        Text(place)
          .font(.caption.weight(.bold))
          .foregroundStyle(HomeboardPalette.accent)
        Text(facts)
          .font(.system(size: 9, weight: .semibold))
          .foregroundStyle(HomeboardPalette.secondaryText)
      }

      Text(price)
        .font(.caption.weight(.heavy))
        .foregroundStyle(HomeboardPalette.primaryText)
    }
    .padding(.horizontal, 14)
    .frame(height: 56)
    .background(HomeboardPalette.surfaceDeep.opacity(0.98))
    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 18, style: .continuous)
        .stroke(HomeboardPalette.accent.opacity(isCentered ? 0.55 : 0.25), lineWidth: 1)
    }
    .shadow(color: Color.black.opacity(isCentered ? 0.22 : 0.08), radius: 10, x: 0, y: 5)
    .scaleEffect(isCentered ? 1 : 0.94)
    .opacity(isCentered ? 1 : 0.58)
    .animation(.easeOut(duration: 0.16), value: isCentered)
  }
}

struct SharedHomeboardAppIcon: View {
  let size: CGFloat

  var body: some View {
    Group {
      if let image = Self.installedAppIcon {
        Image(uiImage: image)
          .resizable()
          .scaledToFill()
      } else {
        ZStack {
          HomeboardPalette.backgroundSecondary
          Image(systemName: "building.2.fill")
            .font(.system(size: size * 0.38, weight: .bold))
            .foregroundStyle(HomeboardPalette.accent)
        }
      }
    }
    .frame(width: size, height: size)
    .clipShape(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
    .accessibilityHidden(true)
  }

  private static let installedAppIcon: UIImage? = {
    let iconDictionaries = [
      Bundle.main.infoDictionary?["CFBundleIcons"],
      Bundle.main.infoDictionary?["CFBundleIcons~ipad"]
    ]

    for case let iconDictionary as [String: Any] in iconDictionaries {
      guard
        let primaryIcon = iconDictionary["CFBundlePrimaryIcon"] as? [String: Any],
        let files = primaryIcon["CFBundleIconFiles"] as? [String]
      else { continue }

      for filename in files.reversed() {
        if let image = UIImage(named: filename) {
          return image
        }
        if let path = Bundle.main.path(forResource: filename, ofType: "png"),
           let image = UIImage(contentsOfFile: path) {
          return image
        }
      }
    }

    return nil
  }()
}

struct SharedCoachmarkAnchorKey: PreferenceKey {
  static var defaultValue: [String: Anchor<CGRect>] = [:]

  static func reduce(
    value: inout [String: Anchor<CGRect>],
    nextValue: () -> [String: Anchor<CGRect>]
  ) {
    value.merge(nextValue(), uniquingKeysWith: { _, next in next })
  }
}

struct SharedCoachmarkDimmingShape: Shape {
  let spotlightRect: CGRect
  let cornerRadius: CGFloat

  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.addRect(rect)
    path.addRoundedRect(
      in: spotlightRect,
      cornerSize: CGSize(width: cornerRadius, height: cornerRadius)
    )
    return path
  }
}

struct SharedCoachmarkOverlay: View {
  let target: Anchor<CGRect>?
  let title: String
  let message: String
  let targetLabel: String
  let actionLabel: String
  let stepLabel: String?
  let onClose: () -> Void
  let onDismiss: () -> Void
  @State private var isPulsing = false

  init(
    target: Anchor<CGRect>?,
    title: String,
    message: String,
    targetLabel: String,
    actionLabel: String = "Got it",
    stepLabel: String? = nil,
    onClose: (() -> Void)? = nil,
    onDismiss: @escaping () -> Void
  ) {
    self.target = target
    self.title = title
    self.message = message
    self.targetLabel = targetLabel
    self.actionLabel = actionLabel
    self.stepLabel = stepLabel
    self.onClose = onClose ?? onDismiss
    self.onDismiss = onDismiss
  }

  var body: some View {
    GeometryReader { geometry in
      let fallback = CGRect(
        x: geometry.size.width - 76,
        y: geometry.safeAreaInsets.top + 20,
        width: 48,
        height: 48
      )
      let targetRect = target.map { geometry[$0] } ?? fallback
      let spotlightRect = targetRect.insetBy(dx: -10, dy: -9)
      let spotlightCornerRadius = min(max(spotlightRect.height * 0.08, 14), 28)
      let cardAtTop = targetRect.midY > geometry.size.height * 0.50
      let labelFitsBelow = spotlightRect.maxY + 44 < geometry.size.height - geometry.safeAreaInsets.bottom
      let labelY = labelFitsBelow ? spotlightRect.maxY + 22 : spotlightRect.minY - 22
      let topOverflow = max(geometry.safeAreaInsets.top, 80)

      ZStack {
        Color.black.opacity(0.76)
          .frame(width: geometry.size.width, height: topOverflow)
          .position(
            x: geometry.size.width / 2,
            y: -(topOverflow / 2) + 0.5
          )

        SharedCoachmarkDimmingShape(
          spotlightRect: spotlightRect,
          cornerRadius: spotlightCornerRadius
        )
        .fill(Color.black.opacity(0.76), style: FillStyle(eoFill: true))

        RoundedRectangle(cornerRadius: spotlightCornerRadius, style: .continuous)
          .stroke(HomeboardPalette.accent, lineWidth: 2)
          .frame(width: spotlightRect.width, height: spotlightRect.height)
          .position(x: spotlightRect.midX, y: spotlightRect.midY)
          .shadow(color: HomeboardPalette.accent.opacity(isPulsing ? 0.68 : 0.38), radius: isPulsing ? 15 : 7)

        Text(targetLabel)
          .font(.caption2.weight(.heavy))
          .tracking(1.2)
          .foregroundStyle(HomeboardPalette.accent)
          .padding(.horizontal, 10)
          .frame(height: 27)
          .background(Color.black.opacity(0.9))
          .clipShape(Capsule())
          .overlay {
            Capsule().stroke(HomeboardPalette.accent.opacity(0.35), lineWidth: 1)
          }
          .position(
            x: min(max(spotlightRect.midX, 85), geometry.size.width - 85),
            y: labelY
          )

        VStack(alignment: .leading, spacing: 14) {
          HStack(alignment: .top, spacing: 12) {
            Image(systemName: "sparkles")
              .font(.headline.weight(.semibold))
              .foregroundStyle(HomeboardPalette.accent)
              .frame(width: 38, height: 38)
              .background(HomeboardPalette.accent.opacity(0.11))
              .clipShape(Circle())

            VStack(alignment: .leading, spacing: 5) {
              Text(title)
                .font(.headline)
                .foregroundStyle(HomeboardPalette.primaryText)

              Text(message)
                .font(.subheadline)
                .foregroundStyle(HomeboardPalette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            if let stepLabel {
              Text(stepLabel)
                .font(.caption2.weight(.bold))
                .foregroundStyle(HomeboardPalette.accent)
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(HomeboardPalette.accent.opacity(0.10))
                .clipShape(Capsule())
            }

            Button(action: onClose) {
              Image(systemName: "xmark")
                .font(.caption.weight(.bold))
                .foregroundStyle(HomeboardPalette.tertiaryText)
                .frame(width: 30, height: 30)
                .background(Color.white.opacity(0.05))
                .clipShape(Circle())
            }
            .buttonStyle(HomeboardAreaButtonStyle())
          }

          Button(action: onDismiss) {
            HStack {
              Text(actionLabel)
              Spacer()
              Image(systemName: "arrow.right")
            }
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Color.black)
            .padding(.horizontal, 16)
            .frame(height: 46)
            .background(HomeboardPalette.accent)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
          }
          .buttonStyle(HomeboardAreaButtonStyle())
        }
        .padding(17)
        .frame(width: min(geometry.size.width - 32, 380))
        .background(HomeboardPalette.surface.opacity(0.99))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
          RoundedRectangle(cornerRadius: 22, style: .continuous)
            .stroke(Color.white.opacity(0.09), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.55), radius: 26, x: 0, y: 16)
        .position(
          x: geometry.size.width / 2,
          y: cardAtTop
            ? geometry.safeAreaInsets.top + 150
            : geometry.size.height - geometry.safeAreaInsets.bottom - 175
        )
      }
      .onAppear {
        withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
          isPulsing = true
        }
      }
    }
    .transition(.opacity.combined(with: .scale(scale: 0.985)))
    .zIndex(100)
  }
}

struct SharedInlineEmpty: View {
  let icon: String
  let title: String
  let message: String

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      Image(systemName: icon)
        .font(.headline)
        .foregroundStyle(HomeboardPalette.accent)
        .frame(width: 38, height: 38)
        .background(Color.white.opacity(0.05))
        .clipShape(Circle())

      VStack(alignment: .leading, spacing: 4) {
        Text(title)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(HomeboardPalette.primaryText)
        Text(message)
          .font(.caption)
          .foregroundStyle(HomeboardPalette.secondaryText)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(14)
    .sharedSurface(cornerRadius: 17)
  }
}

struct SharedListingArtwork: View {
  let listing: ListingPreview
  let height: CGFloat
  let cornerRadius: CGFloat

  private static let curatedRentalPhotos = [
    "https://images.unsplash.com/photo-1502672260266-1c1ef2d93688?w=800&auto=format&fit=crop&q=80",
    "https://images.unsplash.com/photo-1560448204-e02f11c3d0e2?w=800&auto=format&fit=crop&q=80",
    "https://images.unsplash.com/photo-1522708323590-d24dbb6b0267?w=800&auto=format&fit=crop&q=80",
    "https://images.unsplash.com/photo-1493809842364-78817add7ffb?w=800&auto=format&fit=crop&q=80",
    "https://images.unsplash.com/photo-1502005229762-ae1b465ab7b4?w=800&auto=format&fit=crop&q=80",
    "https://images.unsplash.com/photo-1484154218962-a197022b5858?w=800&auto=format&fit=crop&q=80"
  ]

  var body: some View {
    GeometryReader { proxy in
      ZStack {
        artwork(size: proxy.size)

        LinearGradient(
          colors: [Color.black.opacity(0.18), .clear, Color.black.opacity(0.64)],
          startPoint: .top,
          endPoint: .bottom
        )

        VStack {
          HStack {
            if let source = listing.exactSources.first {
              Label(
                source.trustStatus == "verified" ? "Verified source" : "Source attached",
                systemImage: source.trustStatus == "verified" ? "checkmark.seal.fill" : "link"
              )
              .font(.caption2.weight(.bold))
              .foregroundStyle(Color.white.opacity(0.88))
              .padding(.horizontal, 9)
              .frame(height: 27)
              .background(Color.black.opacity(0.32))
              .clipShape(Capsule())
            }
            Spacer()
          }

          Spacer()

          HStack(alignment: .bottom) {
            Spacer()

            Text([
              listing.unit.isEmpty ? nil : "Unit \(listing.unit)",
              listing.bedrooms.isEmpty ? nil : "\(listing.bedrooms) bd",
              listing.bathrooms.isEmpty ? nil : "\(listing.bathrooms) ba"
            ].compactMap { $0 }.joined(separator: " · "))
              .font(.caption.weight(.semibold))
              .foregroundStyle(Color.white.opacity(0.82))
              .lineLimit(1)
          }
        }
        .padding(max(min(proxy.size.width * 0.045, 16), 10))
      }
    }
    .frame(maxWidth: .infinity)
    .frame(height: height)
    .clipped()
    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
  }

  @ViewBuilder
  private func artwork(size: CGSize) -> some View {
    if let localPreviewImage {
      Image(uiImage: localPreviewImage)
        .resizable()
        .scaledToFill()
        .frame(width: size.width, height: size.height)
        .clipped()
        .accessibilityLabel("Listing photo")
    } else if let remotePhotoURL {
      AsyncImage(
        url: remotePhotoURL,
        transaction: Transaction(animation: .easeInOut(duration: 0.2))
      ) { phase in
        switch phase {
        case .empty:
          placeholderArtwork
            .overlay {
              ProgressView()
                .tint(Color.white.opacity(0.82))
            }
        case .success(let image):
          image
            .resizable()
            .scaledToFill()
            .frame(width: size.width, height: size.height)
            .clipped()
        case .failure:
          placeholderArtwork
        @unknown default:
          placeholderArtwork
        }
      }
      .accessibilityLabel("Listing photo")
    } else {
      placeholderArtwork
    }
  }

  private var localPreviewImage: UIImage? {
    if let previewID = HomeboardSharedImportStore.previewImageID(from: listing.photoURL),
       let data = HomeboardSharedImportStore.previewImageData(for: previewID) {
      return UIImage(data: data)
    }
    if let id = UUID(uuidString: listing.id),
       let data = HomeboardSharedImportStore.previewImageData(for: id) {
      return UIImage(data: data)
    }
    if let listingUUID = UUID(uuidString: listing.listingId),
       let data = HomeboardSharedImportStore.previewImageData(for: listingUUID) {
      return UIImage(data: data)
    }
    return nil
  }

  private var remotePhotoURL: URL? {
    #if DEBUG
    if UITestFixtureState.enabled { return nil }
    #endif
    let value = listing.photoURL.trimmingCharacters(in: .whitespacesAndNewlines)
    if !value.isEmpty {
      if let url = URL(string: value), ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
        return url
      }
      if value.hasPrefix("/") {
        return URL(string: value, relativeTo: HomeboardConfig.backendBaseURL)
      }
    }
    let key = listing.listingId.isEmpty ? listing.id : listing.listingId
    let hash = abs(key.hashValue)
    let photoStr = Self.curatedRentalPhotos[hash % Self.curatedRentalPhotos.count]
    return URL(string: photoStr)
  }

  private var placeholderArtwork: some View {
    ZStack {
      LinearGradient(
        colors: [
          Color(red: 0.055, green: 0.085, blue: 0.12),
          Color(red: 0.08, green: 0.16, blue: 0.21),
          HomeboardPalette.accentStrong.opacity(0.42)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
      )

      Canvas { context, size in
        let spacing = max(min(size.width / 7, 58), 28)
        var grid = Path()
        stride(from: -spacing, through: size.width + spacing, by: spacing).forEach { x in
          grid.move(to: CGPoint(x: x, y: 0))
          grid.addLine(to: CGPoint(x: x + spacing * 0.7, y: size.height))
        }
        stride(from: CGFloat.zero, through: size.height + spacing, by: spacing).forEach { y in
          grid.move(to: CGPoint(x: 0, y: y))
          grid.addLine(to: CGPoint(x: size.width, y: y - spacing * 0.35))
        }
        context.stroke(
          grid,
          with: .color(Color.white.opacity(0.075)),
          lineWidth: 1
        )

        var route = Path()
        route.move(to: CGPoint(x: -8, y: size.height * 0.74))
        route.addCurve(
          to: CGPoint(x: size.width + 8, y: size.height * 0.28),
          control1: CGPoint(x: size.width * 0.28, y: size.height * 0.82),
          control2: CGPoint(x: size.width * 0.58, y: size.height * 0.16)
        )
        context.stroke(
          route,
          with: .color(HomeboardPalette.accent.opacity(0.62)),
          style: StrokeStyle(lineWidth: 3, lineCap: .round)
        )
      }

      ZStack {
        Circle()
          .fill(HomeboardPalette.accent.opacity(0.18))
          .frame(width: min(height * 0.36, 74), height: min(height * 0.36, 74))
        Image(systemName: "building.2.crop.circle.fill")
          .font(.system(size: min(height * 0.23, 46), weight: .medium))
          .foregroundStyle(HomeboardPalette.accent)
      }
    }
  }
}

struct SharedStatusDot: View {
  let status: String

  var body: some View {
    HStack(spacing: 5) {
      Circle()
        .fill(color)
        .frame(width: 6, height: 6)
      Text(status.capitalized)
        .font(.caption2.weight(.bold))
        .foregroundStyle(HomeboardPalette.secondaryText)
    }
  }

  private var color: Color {
    switch status.lowercased() {
    case "touring": return HomeboardPalette.accent
    case "applied": return HomeboardPalette.success
    case "passed", "rejected": return HomeboardPalette.danger
    default: return HomeboardPalette.accentStrong
    }
  }
}

struct SharedAvatarStack: View {
  let members: [MemberPreferenceCard]
  let size: CGFloat

  var body: some View {
    HStack(spacing: -8) {
      ForEach(Array(members.prefix(3))) { member in
        SharedAvatar(name: member.name, size: size)
          .overlay(Circle().stroke(Color.black.opacity(0.82), lineWidth: 2))
      }

      if members.isEmpty {
        SharedAvatar(name: "You", size: size)
      }

      if members.count > 3 {
        Text("+\(members.count - 3)")
          .font(.caption2.weight(.bold))
          .foregroundStyle(HomeboardPalette.primaryText)
          .frame(width: size, height: size)
          .background(HomeboardPalette.surface)
          .clipShape(Circle())
          .overlay(Circle().stroke(Color.black.opacity(0.82), lineWidth: 2))
      }
    }
  }
}

struct SharedAvatar: View {
  let name: String
  let size: CGFloat

  var body: some View {
    Text(String(name.trimmingCharacters(in: .whitespacesAndNewlines).first ?? "H").uppercased())
      .font(.system(size: size * 0.36, weight: .bold, design: .rounded))
      .foregroundStyle(Color.black)
      .frame(width: size, height: size)
      .background(SharedListingText.avatarColor(name))
      .clipShape(Circle())
  }
}

struct SharedMiniAvatars: View {
  let count: Int

  var body: some View {
    HStack(spacing: -4) {
      ForEach(0..<min(max(count, 1), 3), id: \.self) { index in
        Circle()
          .fill(index == 0 ? HomeboardPalette.accent : HomeboardPalette.accentStrong.opacity(0.8))
          .frame(width: 15, height: 15)
          .overlay(Circle().stroke(HomeboardPalette.surfaceDeep, lineWidth: 1.5))
      }
    }
  }
}

struct SharedTimelineItem: Identifiable {
  let id: String
  let author: String
  let content: String
}

struct SharedTimelineRow: View {
  let item: SharedTimelineItem

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      SharedAvatar(name: item.author, size: 40)

      VStack(alignment: .leading, spacing: 5) {
        HStack {
          Text(item.author)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(HomeboardPalette.primaryText)
          Spacer()
          Text("Roommate message")
            .font(.caption2)
            .foregroundStyle(HomeboardPalette.tertiaryText)
        }

        Text(item.content)
          .font(.subheadline)
          .foregroundStyle(HomeboardPalette.secondaryText)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(14)
    .sharedSurface(cornerRadius: 18)
  }
}

struct SharedBriefCard: View {
  let board: MobileBoard

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        SharedSectionTitle(title: "Group brief", trailing: board.readiness)
      }

      HStack(spacing: 10) {
        SharedBriefMetric(label: "MOVE", value: board.moveInTimeline)
        SharedBriefMetric(label: "GROUP", value: board.groupSize)
      }

      HStack(spacing: 10) {
        SharedBriefMetric(label: "BUDGET", value: board.budgetLine)
        SharedBriefMetric(label: "COMMUTE", value: board.commuteTargets.first ?? "Still open")
      }
    }
    .padding(16)
    .sharedSurface(cornerRadius: 20)
  }
}

struct SharedBriefMetric: View {
  let label: String
  let value: String

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(label)
        .font(.caption2.weight(.bold))
        .tracking(1.2)
        .foregroundStyle(HomeboardPalette.tertiaryText)
      Text(value)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(HomeboardPalette.primaryText)
        .lineLimit(2)
        .minimumScaleFactor(0.82)
    }
    .frame(maxWidth: .infinity, minHeight: 62, alignment: .topLeading)
    .padding(12)
    .background(Color.white.opacity(0.045))
    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
  }
}

struct SharedSettingsRow: View {
  let icon: String
  let title: String
  let subtitle: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 13) {
        Image(systemName: icon)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(HomeboardPalette.accent)
          .frame(width: 36, height: 36)
          .background(Color.white.opacity(0.05))
          .clipShape(Circle())

        VStack(alignment: .leading, spacing: 3) {
          Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(HomeboardPalette.primaryText)
          Text(subtitle)
            .font(.caption)
            .foregroundStyle(HomeboardPalette.secondaryText)
            .lineLimit(1)
        }

        Spacer()

        Image(systemName: "chevron.right")
          .font(.caption.weight(.bold))
          .foregroundStyle(HomeboardPalette.tertiaryText)
      }
      .padding(.horizontal, 14)
      .frame(height: 66)
    }
    .buttonStyle(HomeboardAreaButtonStyle())
  }
}

struct SharedDivider: View {
  var body: some View {
    Divider()
      .overlay(Color.white.opacity(0.07))
      .padding(.leading, 63)
  }
}

struct SharedAddressAutocompleteField: View {
  let title: String
  let prompt: String
  @Binding var text: String
  let city: String

  @StateObject private var addressSearch = OnboardingAddressSearch()
  @FocusState private var isFocused: Bool
  @State private var isResolving = false

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(title)
        .font(.caption.weight(.semibold))
        .foregroundStyle(HomeboardPalette.secondaryText)

      HStack(spacing: 8) {
        TextField(prompt, text: $text)
          .textContentType(.fullStreetAddress)
          .textInputAutocapitalization(.words)
          .autocorrectionDisabled()
          .focused($isFocused)
          .font(.subheadline)
          .foregroundStyle(HomeboardPalette.primaryText)

        if isResolving {
          ProgressView()
            .controlSize(.small)
            .tint(HomeboardPalette.accent)
        } else {
          Image(systemName: "apple.logo")
            .font(.caption.weight(.semibold))
            .foregroundStyle(HomeboardPalette.tertiaryText)
            .accessibilityHidden(true)
        }
      }
      .padding(.horizontal, 12)
      .frame(height: 46)
      .background(Color.white.opacity(0.06))
      .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
          .stroke(
            isFocused ? HomeboardPalette.accent.opacity(0.72) : Color.white.opacity(0.07),
            lineWidth: isFocused ? 1.5 : 1
          )
      }

      if isFocused && !addressSearch.suggestions.isEmpty {
        VStack(spacing: 0) {
          ForEach(Array(addressSearch.suggestions.enumerated()), id: \.offset) { index, suggestion in
            Button {
              select(suggestion)
            } label: {
              HStack(spacing: 11) {
                Image(systemName: "mappin.circle.fill")
                  .foregroundStyle(HomeboardPalette.accent)

                VStack(alignment: .leading, spacing: 2) {
                  Text(suggestion.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HomeboardPalette.primaryText)
                    .lineLimit(1)
                  if !suggestion.subtitle.isEmpty {
                    Text(suggestion.subtitle)
                      .font(.caption)
                      .foregroundStyle(HomeboardPalette.secondaryText)
                      .lineLimit(1)
                  }
                }

                Spacer(minLength: 4)
              }
              .padding(.horizontal, 12)
              .frame(maxWidth: .infinity, alignment: .leading)
              .frame(height: 54)
              .contentShape(Rectangle())
            }
            .buttonStyle(HomeboardAreaButtonStyle())
            .frame(maxWidth: .infinity)

            if index < addressSearch.suggestions.count - 1 {
              Rectangle()
                .fill(HomeboardPalette.border)
                .frame(height: 1)
                .padding(.leading, 44)
            }
          }
        }
        .homeboardInsetSurface(cornerRadius: 16)
      }

      Label("Suggestions from Apple Maps", systemImage: "map.fill")
        .font(.caption2.weight(.medium))
        .foregroundStyle(HomeboardPalette.tertiaryText)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .onAppear {
      addressSearch.primeRegion(city: city)
    }
    .onChange(of: city) { _, nextCity in
      addressSearch.primeRegion(city: nextCity)
      if isFocused {
        addressSearch.update(query: text, city: nextCity)
      }
    }
    .onChange(of: text) { _, value in
      guard isFocused else { return }
      addressSearch.update(query: value, city: city)
    }
    .onChange(of: isFocused) { _, focused in
      if focused {
        addressSearch.update(query: text, city: city)
      } else {
        addressSearch.clear()
      }
    }
    .onDisappear {
      addressSearch.clear()
    }
  }

  private func select(_ suggestion: MKLocalSearchCompletion) {
    isFocused = false
    isResolving = true
    addressSearch.clear()
    Task {
      text = await addressSearch.resolvedAddress(for: suggestion)
      isResolving = false
    }
  }
}

struct SharedField: View {
  let title: String
  let prompt: String
  @Binding var text: String
  var keyboard: UIKeyboardType = .default
  var isMultiline = false

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(title)
        .font(.caption.weight(.semibold))
        .foregroundStyle(HomeboardPalette.secondaryText)

      TextField(prompt, text: $text, axis: isMultiline ? .vertical : .horizontal)
        .lineLimit(isMultiline ? 3...6 : 1...1)
        .keyboardType(keyboard)
        .textInputAutocapitalization(keyboard == .emailAddress || keyboard == .URL ? .never : .sentences)
        .autocorrectionDisabled(keyboard == .emailAddress || keyboard == .URL)
        .font(.subheadline)
        .foregroundStyle(HomeboardPalette.primaryText)
        .padding(.horizontal, 12)
        .padding(.vertical, isMultiline ? 12 : 0)
        .frame(height: isMultiline ? 86 : 44, alignment: isMultiline ? .topLeading : .center)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
          RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke(Color.white.opacity(0.07), lineWidth: 1)
        }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct SharedDetailMetric: View {
  let icon: String
  let value: String

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: icon)
        .foregroundStyle(HomeboardPalette.accent)
      Text(value)
        .lineLimit(2)
    }
    .font(.caption.weight(.semibold))
    .foregroundStyle(HomeboardPalette.secondaryText)
    .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
    .padding(.horizontal, 12)
    .background(Color.white.opacity(0.05))
    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
  }
}

struct SharedDetailSection: View {
  let title: String
  let detail: String

  init(title: String, body: String) {
    self.title = title
    self.detail = body
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(title)
        .font(.headline)
        .foregroundStyle(HomeboardPalette.primaryText)
      Text(detail)
        .font(.subheadline)
        .foregroundStyle(HomeboardPalette.secondaryText)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}

struct SharedBulletSection: View {
  let title: String
  let items: [String]
  let color: Color

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title)
        .font(.headline)
        .foregroundStyle(HomeboardPalette.primaryText)

      ForEach(items, id: \.self) { item in
        HStack(alignment: .top, spacing: 10) {
          Circle()
            .fill(color)
            .frame(width: 6, height: 6)
            .padding(.top, 6)
          Text(item)
            .font(.subheadline)
            .foregroundStyle(HomeboardPalette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
  }
}

struct SharedTokenSection: View {
  let title: String
  let tokens: [String]

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      Text(title)
        .font(.headline)
        .foregroundStyle(HomeboardPalette.primaryText)

      if tokens.isEmpty {
        Text("Nothing recorded yet")
          .font(.subheadline)
          .foregroundStyle(HomeboardPalette.tertiaryText)
      } else {
        SharedFlowLayout(spacing: 7) {
          ForEach(tokens, id: \.self) { token in
            Text(token)
              .font(.caption.weight(.semibold))
              .foregroundStyle(HomeboardPalette.secondaryText)
              .padding(.horizontal, 11)
              .frame(height: 30)
              .background(Color.white.opacity(0.055))
              .clipShape(Capsule())
          }
        }
      }
    }
  }
}

struct SharedFlowLayout: Layout {
  let spacing: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? 0
    var x: CGFloat = 0
    var y: CGFloat = 0
    var lineHeight: CGFloat = 0

    for subview in subviews {
      let size = subview.sizeThatFits(.unspecified)
      if x > 0, x + size.width > width {
        x = 0
        y += lineHeight + spacing
        lineHeight = 0
      }
      x += size.width + spacing
      lineHeight = max(lineHeight, size.height)
    }

    return CGSize(width: width, height: y + lineHeight)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    var x = bounds.minX
    var y = bounds.minY
    var lineHeight: CGFloat = 0

    for subview in subviews {
      let size = subview.sizeThatFits(.unspecified)
      if x > bounds.minX, x + size.width > bounds.maxX {
        x = bounds.minX
        y += lineHeight + spacing
        lineHeight = 0
      }
      subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
      x += size.width + spacing
      lineHeight = max(lineHeight, size.height)
    }
  }
}

extension ListingPreview {
  var coordinate: CLLocationCoordinate2D? {
    guard let latitude, let longitude,
          (-90...90).contains(latitude),
          (-180...180).contains(longitude)
    else { return nil }
    return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
  }
}

enum SharedListingLocation {
  static func boardCenter(_ city: String) -> CLLocationCoordinate2D {
    coordinate(named: city) ?? CLLocationCoordinate2D(latitude: 40.7128, longitude: -74.0060)
  }

  static func coordinate(for listing: ListingPreview, boardCity: String, index: Int) -> CLLocationCoordinate2D {
    if let exact = coordinate(named: listing.address) ?? coordinate(named: listing.location) {
      return exact
    }

    let center = boardCenter(boardCity)
    let angle = Double(index) * 1.87
    let radius = 0.012 + Double(index % 4) * 0.006
    return CLLocationCoordinate2D(
      latitude: center.latitude + cos(angle) * radius,
      longitude: center.longitude + sin(angle) * radius
    )
  }

  static func geocodingQuery(for listing: ListingPreview) -> String? {
    let verifiedAddress = listing.address.trimmingCharacters(in: .whitespacesAndNewlines)
    if !verifiedAddress.isEmpty {
      return verifiedAddress
    }

    for candidate in [listing.title, listing.location] {
      let cleaned = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
      if looksLikeStreetAddress(cleaned) {
        return cleaned
      }
    }
    return nil
  }

  private static func looksLikeStreetAddress(_ value: String) -> Bool {
    value.range(
      of: #"\b\d{1,6}(?:-\d{1,6})?\s+.+\b(?:Street|St|Avenue|Ave|Road|Rd|Boulevard|Blvd|Drive|Dr|Lane|Ln|Place|Pl|Court|Ct|Way|Parkway|Pkwy|Terrace|Ter|Circle|Cir|Crescent|Cres|Plaza|Highway|Hwy|Broadway)\b"#,
      options: [.regularExpression, .caseInsensitive]
    ) != nil
  }

  private static func coordinate(named rawValue: String) -> CLLocationCoordinate2D? {
    let value = rawValue.lowercased()
    let known: [(String, CLLocationCoordinate2D)] = [
      ("williamsburg", .init(latitude: 40.7081, longitude: -73.9571)),
      ("bushwick", .init(latitude: 40.6944, longitude: -73.9213)),
      ("fort greene", .init(latitude: 40.6921, longitude: -73.9742)),
      ("astoria", .init(latitude: 40.7644, longitude: -73.9235)),
      ("midtown", .init(latitude: 40.7549, longitude: -73.9840)),
      ("chelsea", .init(latitude: 40.7465, longitude: -74.0014)),
      ("lower east side", .init(latitude: 40.7150, longitude: -73.9843)),
      ("jersey city", .init(latitude: 40.7178, longitude: -74.0431)),
      ("hoboken", .init(latitude: 40.7430, longitude: -74.0324)),
      ("brooklyn", .init(latitude: 40.6782, longitude: -73.9442)),
      ("new york", .init(latitude: 40.7128, longitude: -74.0060)),
      ("nyc", .init(latitude: 40.7128, longitude: -74.0060)),
      ("los angeles", .init(latitude: 34.0522, longitude: -118.2437)),
      ("san francisco", .init(latitude: 37.7749, longitude: -122.4194)),
      ("chicago", .init(latitude: 41.8781, longitude: -87.6298)),
      ("boston", .init(latitude: 42.3601, longitude: -71.0589))
    ]
    return known.first(where: { value.contains($0.0) })?.1
  }
}

enum SharedListingText {
  static func numericValue(_ raw: String) -> Double? {
    let digits = raw.filter { $0.isNumber || $0 == "." }
    return Double(digits)
  }

  static func compactPrice(_ raw: String) -> String {
    let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !clean.isEmpty else { return "Saved" }

    let digits = clean.filter(\.isNumber)
    if let amount = Int(digits), amount >= 1000 {
      if amount >= 10_000 {
        return "$\(amount / 1000)k"
      }
      return "$\(amount.formatted())"
    }

    return String(clean.prefix(9))
  }

  static func detailLine(_ listing: ListingPreview) -> String {
    var parts: [String] = []
    if !listing.bedrooms.isEmpty { parts.append("\(listing.bedrooms) bd") }
    if !listing.bathrooms.isEmpty { parts.append("\(listing.bathrooms) ba") }
    if !listing.location.isEmpty { parts.append(listing.location) }
    return parts.isEmpty ? "Details still being verified" : parts.joined(separator: " · ")
  }

  static func commuteDestination(_ raw: String) -> String {
    let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !clean.isEmpty else { return "" }
    let lower = clean.lowercased()
    if lower.contains("still open")
      || lower.contains("no commute")
      || lower.contains("not included")
      || lower.contains("work remotely")
      || lower == "commute" {
      return ""
    }
    return clean
      .components(separatedBy: "·").first?
      .components(separatedBy: ", max").first?
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? clean
  }

  static func csv(_ raw: String) -> [String] {
    raw.split(separator: ",")
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
  }

  static func avatarColor(_ name: String) -> Color {
    let colors = [
      HomeboardPalette.accent,
      HomeboardPalette.success,
      Color(red: 0.98, green: 0.72, blue: 0.42),
      Color(red: 0.79, green: 0.48, blue: 0.36)
    ]
    let scalarSum = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
    return colors[scalarSum % colors.count]
  }
}

extension View {
  func sharedCoachmarkTarget(_ id: String) -> some View {
    anchorPreference(key: SharedCoachmarkAnchorKey.self, value: .bounds) { anchor in
      [id: anchor]
    }
  }

  func sharedSurface(cornerRadius: CGFloat) -> some View {
    background(
      RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        .fill(HomeboardPalette.surface.opacity(0.98))
    )
    .overlay {
      RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        .stroke(HomeboardPalette.border, lineWidth: 1)
    }
  }
}

