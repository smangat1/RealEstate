import Foundation
import MapKit
import PhotosUI
import SafariServices
import SwiftUI
import UIKit


// MARK: - Map components

struct SharedWorkNodeMarker: View {
  let workNode: SharedWorkNode

  private var markerTitle: String {
    if workNode.isAdditionalPoint {
      return workNode.memberNames.count == 1
        ? workNode.memberNames[0]
        : "\(workNode.memberNames.count) commute points"
    }
    return workNode.memberNames.count == 1
      ? "\(workNode.memberNames[0])’s work"
      : "\(workNode.memberNames.count) people’s work"
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 5) {
        Image(systemName: workNode.isAdditionalPoint ? "mappin.and.ellipse" : "briefcase.fill")
          .font(.system(size: 9, weight: .bold))
        VStack(alignment: .leading, spacing: 0) {
          Text(markerTitle)
            .font(.caption2.weight(.heavy))
            .lineLimit(1)
          Text("\(workNode.preferredMinutes)–\(workNode.maximumMinutes) min")
            .font(.system(size: 8, weight: .semibold))
            .opacity(0.72)
        }
      }
      .foregroundStyle(Color.black)
      .padding(.horizontal, 9)
      .frame(height: 34)
      .background(HomeboardPalette.success)
      .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .stroke(Color.white.opacity(0.58), lineWidth: 1)
      }

      Triangle()
        .fill(HomeboardPalette.success)
        .frame(width: 11, height: 7)
    }
    .shadow(color: Color.black.opacity(0.28), radius: 5, x: 0, y: 3)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      "\(workNode.isAdditionalPoint ? "Additional commute point" : "Work") for \(workNode.memberNames.joined(separator: ", ")), \(workNode.destination), full commute score from \(workNode.preferredMinutes) to \(workNode.maximumMinutes) minutes"
    )
  }
}

struct SharedRouteLegCallout: View {
  let leg: SharedComparisonRouteLeg
  let color: Color

  var body: some View {
    HStack(spacing: 4) {
      Image(systemName: leg.transportIcon)
        .font(.system(size: 8, weight: .heavy))
      Text(leg.transportLabel)
        .font(.system(size: 8, weight: .heavy))
      Text("~\(leg.minutes)m")
        .font(.system(size: 8, weight: .bold))
        .monospacedDigit()
    }
    .foregroundStyle(Color.black)
    .padding(.horizontal, 7)
    .frame(height: 22)
    .background(color)
    .clipShape(Capsule())
    .overlay {
      Capsule().stroke(Color.white.opacity(0.64), lineWidth: 1)
    }
    .shadow(color: Color.black.opacity(0.28), radius: 4, x: 0, y: 2)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      "\(leg.transportLabel) leg, approximately \(leg.minutes) minutes"
    )
  }
}

struct SharedComparisonTierLegend: View {
  let listingCount: Int
  let routedListingCount: Int
  let routedWorkMemberCount: Int
  let isLoadingCommutes: Bool
  let routingCompletedCount: Int
  let routingTotalCount: Int
  let routingFailedCount: Int
  let commuteAvailable: Bool

  var body: some View {
    VStack(spacing: 7) {
      HStack(spacing: 10) {
        ForEach(SharedComparisonRegionTier.allCases) { tier in
          HStack(spacing: 4) {
            Circle()
              .fill(tier.color)
              .frame(width: 7, height: 7)
            Text(tier.label)
              .font(.system(size: 9, weight: .bold))
              .foregroundStyle(HomeboardPalette.secondaryText)
          }
        }

        Spacer(minLength: 2)

        if isLoadingCommutes {
          Text("\(routingCompletedCount)/\(routingTotalCount) checked")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(HomeboardPalette.accent)
            .monospacedDigit()
        } else {
          Text("\(listingCount) scored")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(HomeboardPalette.tertiaryText)
        }
      }

      HStack(spacing: 7) {
        if commuteAvailable {
          Text(
            isLoadingCommutes
              ? "\(routedListingCount) Apple routes ready · requesting the rest"
              : "\(routedListingCount)/\(max(routingTotalCount, listingCount)) homes · \(routedWorkMemberCount) commute route\(routedWorkMemberCount == 1 ? "" : "s") each"
          )
            .foregroundStyle(HomeboardPalette.primaryText)
        } else {
          Image(systemName: "tram.fill")
            .foregroundStyle(HomeboardPalette.tertiaryText)
          Text("Commute excluded · add an office neighborhood to enable routes")
            .foregroundStyle(HomeboardPalette.tertiaryText)
        }
        Spacer(minLength: 0)
      }
      .font(.caption2.weight(.semibold))

      if isLoadingCommutes, routingTotalCount > 0 {
        ProgressView(
          value: Double(routingCompletedCount),
          total: Double(routingTotalCount)
        )
        .tint(HomeboardPalette.accent)
      } else if routingFailedCount > 0 {
        Text("\(routingFailedCount) home\(routingFailedCount == 1 ? "" : "s") had no usable Apple route after retries")
          .font(.system(size: 9, weight: .semibold))
          .foregroundStyle(HomeboardPalette.tertiaryText)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
    .background(HomeboardPalette.surface.opacity(0.96))
    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 15, style: .continuous)
        .stroke(HomeboardPalette.border, lineWidth: 1)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      "Comparison tiers from green best fit to red weakest fit. \(listingCount) listings scored and \(routedListingCount) listings routed."
    )
  }
}

struct SharedComparisonNodeRouteCard: View {
  private struct DestinationGroup: Identifiable {
    let id: String
    let destination: String
    let memberNames: [String]
    let routes: [SharedComparisonCommuteCorridor]

    var recommendedRoute: SharedComparisonCommuteCorridor? {
      let usable = routes.filter { route in
        if route.mode == .walking && route.minutes > 30 {
          return false
        }
        return route.easeMinutes < 999
      }
      return usable.min { $0.easeMinutes < $1.easeMinutes }
    }
  }

  let listing: ListingPreview
  let score: SharedListingComparisonScore
  let tier: SharedComparisonRegionTier
  let routes: [SharedComparisonCommuteCorridor]
  let isLoading: Bool
  let onOpen: () -> Void
  let onDismiss: () -> Void

  private var destinationGroups: [DestinationGroup] {
    let grouped = Dictionary(grouping: routes, by: \.targetID)
    return grouped.keys.sorted().compactMap { targetID in
      guard let values = grouped[targetID],
            let first = values.first
      else { return nil }
      var routeByMode: [SharedCommuteMode: SharedComparisonCommuteCorridor] = [:]
      for route in values {
        if let existing = routeByMode[route.mode] {
          if route.easeMinutes < existing.easeMinutes {
            routeByMode[route.mode] = route
          }
        } else {
          routeByMode[route.mode] = route
        }
      }
      return DestinationGroup(
        id: targetID,
        destination: first.destination,
        memberNames: Array(Set(values.flatMap(\.memberNames))).sorted(),
        routes: routeByMode.values.sorted {
          $0.mode.cardOrder < $1.mode.cardOrder
        }
      )
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 10) {
        Button(action: onOpen) {
          HStack(spacing: 10) {
            ZStack {
              Circle()
                .fill(tier.color.opacity(0.16))
              Circle()
                .stroke(tier.color, lineWidth: 2)
              Text(score.total.formatted())
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(tier.color)
            }
            .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 2) {
              Text(listing.title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(HomeboardPalette.primaryText)
                .lineLimit(1)
              Text("\(tier.label) fit · \(listing.priceLine)")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(HomeboardPalette.secondaryText)
                .lineLimit(1)
            }

            Image(systemName: "chevron.up")
              .font(.caption2.weight(.heavy))
              .foregroundStyle(HomeboardPalette.tertiaryText)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(HomeboardAreaButtonStyle())
        .accessibilityLabel("Open score explanation for \(listing.title)")

        if isLoading {
          ProgressView()
            .controlSize(.small)
            .tint(HomeboardPalette.accent)
        }

        Button(action: onDismiss) {
          Image(systemName: "xmark")
            .font(.caption.weight(.bold))
            .foregroundStyle(HomeboardPalette.primaryText)
            .frame(width: 30, height: 30)
            .background(Color.white.opacity(0.08))
            .clipShape(Circle())
        }
        .buttonStyle(HomeboardAreaButtonStyle())
        .accessibilityLabel("Dismiss route details")
      }

      if !score.modelEvidence.isEmpty {
        HStack(alignment: .top, spacing: 6) {
          Image(systemName: "sparkles")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(HomeboardPalette.accent)
          Text("Listing evidence · \(score.modelEvidence.prefix(2).joined(separator: " · "))")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(HomeboardPalette.secondaryText)
            .lineLimit(2)
        }
      }

      if destinationGroups.isEmpty {
        if isLoading {
          VStack(alignment: .leading, spacing: 8) {
            HomeboardSkeletonBlock(height: 29, cornerRadius: 14)
            HomeboardSkeletonBlock(width: 218, height: 9, cornerRadius: 5)
          }
          .accessibilityElement(children: .ignore)
          .accessibilityLabel("Checking drive, transit, and walking times")
        } else {
          HStack(spacing: 8) {
            Image(systemName: "briefcase")
              .foregroundStyle(HomeboardPalette.accent)
            Text("Add a work destination to compare routes.")
              .font(.caption.weight(.semibold))
              .foregroundStyle(HomeboardPalette.secondaryText)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      } else {
        ForEach(Array(destinationGroups.prefix(2))) { group in
          VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
              Image(systemName: "briefcase.fill")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(HomeboardPalette.success)
              Text(group.destination)
                .font(.caption2.weight(.bold))
                .foregroundStyle(HomeboardPalette.primaryText)
                .lineLimit(1)
              if !group.memberNames.isEmpty {
                Text("· \(group.memberNames.joined(separator: ", "))")
                  .font(.caption2)
                  .foregroundStyle(HomeboardPalette.tertiaryText)
                  .lineLimit(1)
              }
            }

            HStack(spacing: 6) {
              ForEach(group.routes) { route in
                routePill(
                  route,
                  isRecommended: route.id == group.recommendedRoute?.id
                )
              }
            }

            if let recommended = group.recommendedRoute {
              Text("Best usable route: \(recommended.transportLabel) · \(formattedMinutes(recommended.minutes)) · \(recommended.distanceLabel)")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(HomeboardPalette.success)
            }
          }
        }

        if destinationGroups.count > 2 {
          Text("+\(destinationGroups.count - 2) more work destinations")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(HomeboardPalette.tertiaryText)
        }
      }
    }
    .padding(12)
    .background(HomeboardPalette.surface.opacity(0.98))
    .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 17, style: .continuous)
        .stroke(tier.color.opacity(0.28), lineWidth: 1)
    }
    .shadow(color: Color.black.opacity(0.30), radius: 12, x: 0, y: 6)
    .transition(.move(edge: .bottom).combined(with: .opacity))
  }

  private func routePill(
    _ route: SharedComparisonCommuteCorridor,
    isRecommended: Bool
  ) -> some View {
    HStack(spacing: 4) {
      if isRecommended {
        Image(systemName: "checkmark")
          .font(.system(size: 8, weight: .heavy))
      }
      Image(systemName: route.transportIcon)
        .font(.system(size: 9, weight: .bold))
      Text(route.transportLabel)
        .font(.system(size: 9, weight: .bold))
      Text(formattedMinutes(route.minutes))
        .font(.system(size: 9, weight: .heavy))
        .monospacedDigit()
    }
    .foregroundStyle(route.tier.color)
    .padding(.horizontal, 8)
    .frame(height: 27)
    .background(
      (isRecommended ? HomeboardPalette.success : route.tier.color)
        .opacity(isRecommended ? 0.20 : 0.12)
    )
    .clipShape(Capsule())
    .overlay {
      Capsule().stroke(
        (isRecommended ? HomeboardPalette.success : route.tier.color).opacity(0.30),
        lineWidth: isRecommended ? 1.5 : 1
      )
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      "\(route.transportLabel), \(route.minutes) minutes, \(route.distanceLabel), \(isRecommended ? "best usable route" : route.tier.accessibilityLabel)"
    )
  }

  private func formattedMinutes(_ minutes: Int) -> String {
    guard minutes >= 60 else { return "\(minutes)m" }
    let hours = minutes / 60
    let remainder = minutes % 60
    return remainder == 0 ? "\(hours)h" : "\(hours)h \(remainder)m"
  }
}

struct SharedComparisonNodeDetailSheet: View {
  @Environment(\.dismiss) private var dismiss
  let listing: ListingPreview
  let score: SharedListingComparisonScore
  let tier: SharedComparisonRegionTier
  let routes: [SharedComparisonCommuteCorridor]
  let scoredRouteIDs: Set<String>
  let isLoading: Bool

  var body: some View {
    NavigationStack {
      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 18) {
          HStack(spacing: 14) {
            ZStack {
              Circle().fill(tier.color.opacity(0.16))
              Circle().stroke(tier.color, lineWidth: 2.5)
              Text(score.total.formatted())
                .font(.title3.weight(.heavy))
                .foregroundStyle(tier.color)
            }
            .frame(width: 58, height: 58)

            VStack(alignment: .leading, spacing: 4) {
              Text(listing.title)
                .font(.headline.weight(.bold))
                .foregroundStyle(HomeboardPalette.primaryText)
                .lineLimit(2)
              Text("\(tier.label) fit · \(listing.priceLine)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tier.color)
              if !listing.address.isEmpty {
                Text(listing.address)
                  .font(.caption)
                  .foregroundStyle(HomeboardPalette.secondaryText)
                  .lineLimit(2)
              }
            }
          }

          VStack(alignment: .leading, spacing: 10) {
            Text("Why it scored \(score.total)")
              .font(.headline.weight(.bold))
              .foregroundStyle(HomeboardPalette.primaryText)

            Text("The contribution shows how much each known factor added to the 100-point total after your priority order was applied.")
              .font(.caption)
              .foregroundStyle(HomeboardPalette.secondaryText)
              .fixedSize(horizontal: false, vertical: true)

            ForEach(SharedComparisonCriterion.allCases) { criterion in
              scoreRow(criterion)
            }
          }
          .padding(14)
          .homeboardInsetSurface(cornerRadius: 18)

          if !score.modelEvidence.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
              Label("Listing evidence", systemImage: "sparkles")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(HomeboardPalette.accent)
              Text(score.modelEvidence.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(HomeboardPalette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .homeboardInsetSurface(cornerRadius: 18, accent: HomeboardPalette.accent)
          }

          VStack(alignment: .leading, spacing: 10) {
            HStack {
              Text("Routes to work")
                .font(.headline.weight(.bold))
                .foregroundStyle(HomeboardPalette.primaryText)
              Spacer()
              if isLoading {
                ProgressView()
                  .controlSize(.small)
                  .tint(HomeboardPalette.accent)
              }
            }

            if routes.isEmpty {
              if isLoading {
                VStack(spacing: 9) {
                  HomeboardSkeletonBlock(height: 54, cornerRadius: 13)
                  HomeboardSkeletonBlock(height: 54, cornerRadius: 13)
                  HomeboardSkeletonBlock(width: 196, height: 11, cornerRadius: 5)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Calculating drive, transit, and walking routes")
              } else {
                Text("No routable work destination is available yet.")
                  .font(.subheadline)
                  .foregroundStyle(HomeboardPalette.secondaryText)
              }
            } else {
              ForEach(routes) { route in
                routeRow(route)
              }
            }
          }
          .padding(14)
          .homeboardInsetSurface(cornerRadius: 18)
        }
        .padding(18)
        .padding(.bottom, 24)
      }
      .background(WorkspaceBackgroundView())
      .navigationTitle("Comparison details")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { dismiss() }
            .foregroundStyle(HomeboardPalette.accent)
        }
      }
      .toolbarBackground(HomeboardPalette.background, for: .navigationBar)
      .toolbarBackground(.visible, for: .navigationBar)
    }
  }

  @ViewBuilder
  private func scoreRow(_ criterion: SharedComparisonCriterion) -> some View {
    let value = score.values[criterion]
    let weight = score.weights[criterion]

    VStack(alignment: .leading, spacing: 5) {
      HStack(spacing: 9) {
        Image(systemName: criterion.icon)
          .font(.caption.weight(.bold))
          .foregroundStyle(HomeboardPalette.accent)
          .frame(width: 20)
        Text(criterion.label)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(HomeboardPalette.primaryText)
        Spacer()
        if let value, let weight {
          Text("\(value)/100")
            .font(.caption.weight(.bold))
            .foregroundStyle(HomeboardPalette.primaryText)
            .monospacedDigit()
          Text("\(Int((weight * 100).rounded()))% · +\(Int((Double(value) * weight).rounded()))")
            .font(.caption2.weight(.bold))
            .foregroundStyle(HomeboardPalette.accent)
            .monospacedDigit()
        } else {
          Text("Not scored")
            .font(.caption.weight(.semibold))
            .foregroundStyle(HomeboardPalette.tertiaryText)
        }
      }

      if let detail = score.details[criterion], value != nil {
        Text(detail)
          .font(.caption2)
          .foregroundStyle(HomeboardPalette.secondaryText)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.leading, 29)
      }
    }
    .padding(.vertical, 5)
  }

  private func routeRow(_ route: SharedComparisonCommuteCorridor) -> some View {
    let routeID = "\(route.targetID)|\(route.mode.rawValue)"
    let contributed = scoredRouteIDs.contains(routeID)
    return HStack(spacing: 10) {
      Image(systemName: route.transportIcon)
        .font(.subheadline.weight(.bold))
        .foregroundStyle(route.tier.color)
        .frame(width: 26, height: 26)
        .background(route.tier.color.opacity(0.12))
        .clipShape(Circle())

      VStack(alignment: .leading, spacing: 2) {
        Text("\(route.transportLabel) to \(route.destination)")
          .font(.caption.weight(.bold))
          .foregroundStyle(HomeboardPalette.primaryText)
          .lineLimit(2)
        Text("\(route.memberNames.joined(separator: ", ")) · full score \(route.preferredMinutes)–\(route.maximumMinutes) min")
          .font(.caption2)
          .foregroundStyle(HomeboardPalette.secondaryText)
          .lineLimit(2)
      }

      Spacer(minLength: 6)

      VStack(alignment: .trailing, spacing: 2) {
        Text(formattedMinutes(route.minutes))
          .font(.subheadline.weight(.heavy))
          .foregroundStyle(route.tier.color)
          .monospacedDigit()
        Text(route.distanceLabel)
          .font(.system(size: 8, weight: .semibold))
          .foregroundStyle(HomeboardPalette.tertiaryText)
          .monospacedDigit()
        if route.easeMinutes >= 999 {
          Text("not usable by all")
            .font(.system(size: 8, weight: .semibold))
            .foregroundStyle(HomeboardPalette.danger)
        } else if abs(route.easeMinutes - route.minutes) >= 3 {
          Text("ease \(formattedMinutes(route.easeMinutes))")
            .font(.system(size: 8, weight: .semibold))
            .foregroundStyle(HomeboardPalette.tertiaryText)
            .monospacedDigit()
        }
        if contributed {
          Text("SCORED")
            .font(.system(size: 8, weight: .heavy))
            .tracking(0.7)
            .foregroundStyle(HomeboardPalette.success)
        }
      }
    }
    .padding(10)
    .background(Color.white.opacity(contributed ? 0.065 : 0.035))
    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 13, style: .continuous)
        .stroke(contributed ? HomeboardPalette.success.opacity(0.26) : Color.white.opacity(0.06), lineWidth: 1)
    }
  }

  private func formattedMinutes(_ minutes: Int) -> String {
    guard minutes >= 60 else { return "\(minutes)m" }
    let hours = minutes / 60
    let remainder = minutes % 60
    return remainder == 0 ? "\(hours)h" : "\(hours)h \(remainder)m"
  }
}

struct SharedSearchControlBar: View {
  @Binding var presentation: SharedSearchPresentation
  let resultCount: Int
  let filterCount: Int
  let hasArea: Bool
  let drawingArea: Bool
  let comparisonActive: Bool
  let comparisonReady: Bool
  let cleanableCount: Int
  let isCleaning: Bool
  let onFilter: () -> Void
  let onClean: () -> Void
  let onDraw: () -> Void
  let onClearArea: () -> Void

  var body: some View {
    HStack(spacing: 6) {
      HStack(spacing: 3) {
        ForEach(SharedSearchPresentation.allCases, id: \.self) { option in
          Button {
            withAnimation(.easeInOut(duration: 0.18)) { presentation = option }
          } label: {
            Image(systemName: option == .map ? "map.fill" : "rectangle.grid.1x2.fill")
              .font(.caption.weight(.bold))
              .foregroundStyle(presentation == option ? HomeboardPalette.buttonText : HomeboardPalette.secondaryText)
              .frame(width: 34, height: 32)
              .background(presentation == option ? HomeboardPalette.accent : Color.clear)
              .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
          }
          .buttonStyle(HomeboardAreaButtonStyle())
        }
      }
      .padding(3)
      .background(HomeboardPalette.surfaceDeep.opacity(0.88))
      .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

      Label(
        comparisonActive
          ? comparisonReady ? "\(resultCount)" : "\(resultCount)/2"
          : "\(resultCount)",
        systemImage: comparisonActive ? "chart.bar.xaxis" : "house.fill"
      )
        .font(.caption.weight(.semibold))
        .lineLimit(1)
        .fixedSize()
        .foregroundStyle(
          comparisonActive && !comparisonReady
            ? Color(red: 0.98, green: 0.70, blue: 0.34)
            : HomeboardPalette.secondaryText
        )
        .accessibilityLabel(
          comparisonActive
            ? comparisonReady
              ? "\(resultCount) listings compared"
              : "\(resultCount) of 2 listings needed"
            : "\(resultCount) listings"
        )

      Spacer(minLength: 2)

      Button(action: onFilter) {
        Label(filterCount > 0 ? "Filters \(filterCount)" : "Filters", systemImage: "slider.horizontal.3")
          .font(.caption.weight(.bold))
          .lineLimit(1)
          .fixedSize(horizontal: true, vertical: false)
          .foregroundStyle(filterCount > 0 ? HomeboardPalette.buttonText : HomeboardPalette.primaryText)
          .padding(.horizontal, 12)
          .frame(width: filterCount > 0 ? 94 : 86)
          .frame(height: 36)
          .background(filterCount > 0 ? HomeboardPalette.accent : HomeboardPalette.surfaceDeep.opacity(0.88))
          .clipShape(Capsule())
      }
      .buttonStyle(HomeboardAreaButtonStyle())
      .layoutPriority(2)

      if presentation == .map {
        Button(action: hasArea ? onClearArea : onDraw) {
          Label(
            hasArea ? "Clear" : "Area",
            systemImage: hasArea ? "xmark" : drawingArea ? "pencil.and.outline" : "square.dashed"
          )
          .font(.caption.weight(.bold))
          .lineLimit(1)
          .fixedSize(horizontal: true, vertical: false)
          .foregroundStyle((hasArea || drawingArea) ? HomeboardPalette.buttonText : HomeboardPalette.primaryText)
          .padding(.horizontal, 9)
          .frame(width: 76)
          .frame(height: 36)
          .background((hasArea || drawingArea) ? HomeboardPalette.accent : HomeboardPalette.surfaceDeep.opacity(0.88))
          .clipShape(Capsule())
        }
        .buttonStyle(HomeboardAreaButtonStyle())
        .layoutPriority(2)
        .accessibilityLabel(hasArea ? "Clear drawn search area" : "Draw a search area")
      } else {
        Button(action: onClean) {
          Text("Clean listings")
            .font(.caption.weight(.bold))
            .lineLimit(1)
            .minimumScaleFactor(0.82)
            .foregroundStyle(
              isCleaning ? HomeboardPalette.buttonText : HomeboardPalette.primaryText
            )
            .padding(.horizontal, 10)
            .frame(width: 104, height: 36)
            .background(
              isCleaning ? HomeboardPalette.accent : HomeboardPalette.surfaceDeep.opacity(0.88)
            )
            .clipShape(Capsule())
        }
        .buttonStyle(HomeboardAreaButtonStyle())
        .disabled(cleanableCount == 0)
        .opacity(cleanableCount == 0 ? 0.46 : 1)
        .layoutPriority(2)
        .accessibilityHint(
          cleanableCount == 0
            ? "Save a listing before cleaning the shared board."
            : "Choose saved listings to move to Recently Deleted."
        )
      }
    }
    .padding(.horizontal, 6)
    .frame(height: 46)
    .background(HomeboardPalette.surface.opacity(0.94))
    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 15, style: .continuous)
        .stroke(HomeboardPalette.border, lineWidth: 1)
    }
    .sharedCoachmarkTarget("search-controls")
  }
}

struct SharedCleanListingsActionBar: View {
  let selectedCount: Int
  let onCancel: () -> Void
  let onMove: () -> Void

  var body: some View {
    HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 2) {
        Text(selectedCount == 0 ? "Choose saved listings" : "\(selectedCount) selected")
          .font(.caption.weight(.bold))
          .foregroundStyle(HomeboardPalette.primaryText)
        Text("Only listings already on this board can be moved.")
          .font(.caption2)
          .foregroundStyle(HomeboardPalette.secondaryText)
          .lineLimit(1)
      }

      Spacer(minLength: 4)

      Button("Cancel", action: onCancel)
        .font(.caption.weight(.semibold))
        .foregroundStyle(HomeboardPalette.secondaryText)
        .buttonStyle(HomeboardAreaButtonStyle())

      Button(action: onMove) {
        Label("Move", systemImage: "trash")
          .font(.caption.weight(.bold))
          .foregroundStyle(HomeboardPalette.buttonText)
          .padding(.horizontal, 12)
          .frame(height: 36)
          .background(HomeboardPalette.accent)
          .clipShape(Capsule())
      }
      .buttonStyle(HomeboardAreaButtonStyle())
      .disabled(selectedCount == 0)
      .opacity(selectedCount == 0 ? 0.42 : 1)
    }
    .padding(.horizontal, 12)
    .frame(height: 54)
    .background(HomeboardPalette.surface.opacity(0.97))
    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 15, style: .continuous)
        .stroke(HomeboardPalette.border, lineWidth: 1)
    }
  }
}

struct SharedGroupCommuteComparisonButton: View {
  let isActive: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label("Compare group commutes", systemImage: "arrow.triangle.branch")
        .font(.caption.weight(.bold))
        .foregroundStyle(Color.black)
        .padding(.horizontal, 13)
        .frame(height: 36)
        .background(HomeboardPalette.accent)
        .clipShape(Capsule())
        .contentShape(Capsule())
    }
    .buttonStyle(HomeboardAreaButtonStyle())
    .frame(maxWidth: .infinity, alignment: .trailing)
    .accessibilityLabel(
      isActive ? "Adjust the group commute comparison map" : "Open the group commute comparison map"
    )
  }
}

struct SharedComparisonPrioritySheet: View {
  @Environment(\.dismiss) private var dismiss
  @Binding var ranks: [SharedComparisonCriterion: Int]
  @Binding var cityQuery: String
  let isActive: Bool
  let listingCount: Int
  let commuteAvailable: Bool
  let onActivate: () -> Void
  let onDisable: () -> Void

  private func criteria(at rank: Int) -> [SharedComparisonCriterion] {
    SharedComparisonCriterion.allCases
      .filter { ranks[$0] == rank }
      .sorted { $0.rawValue < $1.rawValue }
  }

  private func percentage(for criterion: SharedComparisonCriterion) -> Int {
    guard criterion != .commute || commuteAvailable else { return 0 }
    let activeCriteria = SharedComparisonCriterion.allCases.filter {
      $0 != .commute || commuteAvailable
    }
    let totalWeight = activeCriteria.reduce(0) {
      $0 + SharedComparisonMath.priorityWeight(for: ranks[$1] ?? 4)
    }
    let criterionWeight = SharedComparisonMath.priorityWeight(for: ranks[criterion] ?? 4)
    return Int((criterionWeight / totalWeight * 100).rounded())
  }

  private func levelLabel(_ rank: Int) -> String {
    switch rank {
    case 1: "Most important"
    case 2: "Very important"
    case 3: "Important"
    default: "Lower priority"
    }
  }

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        VStack(alignment: .leading, spacing: 10) {
          Text("Shape the comparison")
            .font(.title3.weight(.bold))
            .foregroundStyle(HomeboardPalette.primaryText)
          Text(
            "Use the arrow buttons to move a factor. Factors can share a level when they matter equally."
          )
          .font(.subheadline)
          .foregroundStyle(HomeboardPalette.secondaryText)
          .fixedSize(horizontal: false, vertical: true)

          HStack(spacing: 9) {
            Image(systemName: "building.2.crop.circle")
              .foregroundStyle(HomeboardPalette.accent)
            TextField("City or metro area", text: $cityQuery)
              .textInputAutocapitalization(.words)
              .autocorrectionDisabled()
              .foregroundStyle(HomeboardPalette.primaryText)
              .submitLabel(.done)
          }
          .padding(.horizontal, 12)
          .frame(height: 44)
          .background(Color.white.opacity(0.06))
          .clipShape(Capsule())
          .overlay {
            Capsule()
              .stroke(Color.white.opacity(0.08), lineWidth: 1)
          }

          if !commuteAvailable {
            Label(
              "Commute is off because everyone skipped it or no office area is saved. Add an office neighborhood to enable commute grading.",
              systemImage: "tram.fill"
            )
            .font(.caption.weight(.semibold))
            .foregroundStyle(HomeboardPalette.tertiaryText)
            .fixedSize(horizontal: false, vertical: true)
            .padding(11)
            .background(HomeboardPalette.surfaceDeep.opacity(0.42))
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 10)

        ScrollView(.vertical, showsIndicators: false) {
          LazyVStack(spacing: 12) {
            ForEach(1...4, id: \.self) { rank in
              VStack(alignment: .leading, spacing: 9) {
                HStack {
                  Text("#\(rank)")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(rank == 1 ? HomeboardPalette.success : HomeboardPalette.accent)
                    .frame(width: 26, alignment: .leading)

                  Text(levelLabel(rank))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HomeboardPalette.secondaryText)

                  Spacer()

                  Text("\(Int(SharedComparisonMath.priorityWeight(for: rank)))× weight")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(HomeboardPalette.tertiaryText)
                }

                if criteria(at: rank).isEmpty {
                  Text("No factors at this level")
                    .font(.caption)
                    .foregroundStyle(HomeboardPalette.tertiaryText)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(HomeboardPalette.surface.opacity(0.34))
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                } else {
                  ForEach(criteria(at: rank)) { criterion in
                    let commuteDisabled = criterion == .commute && !commuteAvailable
                    HStack(spacing: 11) {
                      Image(systemName: criterion.icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(commuteDisabled ? HomeboardPalette.tertiaryText : HomeboardPalette.buttonText)
                        .frame(width: 34, height: 34)
                        .background(commuteDisabled ? HomeboardPalette.surfaceDeep : HomeboardPalette.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                      VStack(alignment: .leading, spacing: 2) {
                        Text(criterion.label)
                          .font(.subheadline.weight(.bold))
                          .foregroundStyle(HomeboardPalette.primaryText)
                        Text(commuteDisabled ? "Unavailable until an office area is saved" : criterion.explanation)
                          .font(.caption2)
                          .foregroundStyle(HomeboardPalette.secondaryText)
                          .lineLimit(1)
                      }

                      Spacer(minLength: 4)

                      VStack(spacing: 5) {
                        Text(commuteDisabled ? "Off" : "\(percentage(for: criterion))%")
                          .font(.caption2.weight(.heavy))
                          .foregroundStyle(HomeboardPalette.accent)

                        HStack(spacing: 5) {
                          priorityMoveButton(
                            icon: "chevron.up",
                            label: "Move \(criterion.label) up",
                            disabled: rank == 1 || commuteDisabled
                          ) {
                            move(criterion, to: rank - 1)
                          }

                          priorityMoveButton(
                            icon: "chevron.down",
                            label: "Move \(criterion.label) down",
                            disabled: rank == 4 || commuteDisabled
                          ) {
                            move(criterion, to: rank + 1)
                          }
                        }
                      }
                    }
                    .padding(10)
                    .frame(minHeight: 68)
                    .background(HomeboardPalette.surface.opacity(0.72))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay {
                      RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(HomeboardPalette.border, lineWidth: 1)
                    }
                    .opacity(commuteDisabled ? 0.46 : 1)
                    .accessibilityHint(
                      commuteDisabled
                        ? "Add an office neighborhood or address in Edit search brief to enable commute grading."
                        : criterion.explanation
                    )
                  }
                }
              }
              .padding(12)
              .background(HomeboardPalette.surfaceDeep.opacity(0.48))
              .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
              .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                  .stroke(HomeboardPalette.border, lineWidth: 1)
              }
            }
          }

          Text(
            commuteAvailable
              ? "Weights are normalized to 100%. Comparison mode asks Apple Maps for routes for every listing and saved workplace, retries transient failures, and labels fresh, cached, or stale evidence. Other missing facts stay unknown."
              : "Weights are normalized to 100% without commute. Commute stays excluded until someone saves an office neighborhood or address and does not skip matching."
          )
          .font(.caption2)
          .foregroundStyle(HomeboardPalette.secondaryText)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.vertical, 12)
        }
        .padding(.horizontal, 18)

        VStack(spacing: 10) {
          Button {
            onActivate()
            dismiss()
          } label: {
            Text(
              listingCount == 0
                ? "No listings available"
                : isActive
                  ? "Update comparison map"
                  : "Show comparison map"
            )
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Color.black)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(
              listingCount == 0
                ? HomeboardPalette.tertiaryText
                : HomeboardPalette.success
            )
            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
          }
          .buttonStyle(HomeboardAreaButtonStyle())
          .disabled(
            listingCount == 0
              || cityQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          )

          if isActive {
            Button("Turn off comparison colors") {
              onDisable()
              dismiss()
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(HomeboardPalette.secondaryText)
          }
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 16)
      }
      .navigationTitle("Comparison")
      .navigationBarTitleDisplayMode(.inline)
      .background(HomeboardPalette.background.ignoresSafeArea())
    }
  }

  private func move(
    _ criterion: SharedComparisonCriterion,
    to rank: Int
  ) {
    withAnimation(.snappy(duration: 0.22)) {
      ranks[criterion] = min(max(rank, 1), 4)
    }
  }

  private func priorityMoveButton(
    icon: String,
    label: String,
    disabled: Bool,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Image(systemName: icon)
        .font(.caption.weight(.heavy))
        .foregroundStyle(disabled ? HomeboardPalette.tertiaryText : HomeboardPalette.primaryText)
        .frame(width: 34, height: 34)
        .background(HomeboardPalette.surfaceDeep.opacity(disabled ? 0.30 : 0.82))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
    .buttonStyle(HomeboardAreaButtonStyle())
    .disabled(disabled)
    .accessibilityLabel(label)
  }
}

struct SharedSearchFilterSheet: View {
  @Environment(\.dismiss) private var dismiss
  @Binding var filters: SharedSearchFilters

  var body: some View {
    NavigationStack {
      VStack(alignment: .leading, spacing: 18) {
        Text("Only filters that can be checked against saved listing data are applied.")
          .font(.subheadline)
          .foregroundStyle(HomeboardPalette.secondaryText)

        SharedFilterField(title: "Maximum monthly rent", placeholder: "$5,000", text: $filters.maxPrice, keyboard: .numberPad)
        SharedFilterField(title: "Minimum bedrooms", placeholder: "2", text: $filters.minimumBedrooms, keyboard: .decimalPad)
        SharedFilterField(title: "Neighborhood or address", placeholder: "Astoria", text: $filters.locationQuery, keyboard: .default)

        Spacer()

        HStack(spacing: 10) {
          Button("Clear") {
            filters = SharedSearchFilters()
          }
          .font(.subheadline.weight(.bold))
          .foregroundStyle(HomeboardPalette.primaryText)
          .frame(maxWidth: .infinity)
          .frame(height: 48)
          .background(Color.white.opacity(0.06))
          .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

          Button("Show results") { dismiss() }
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Color.black)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(HomeboardPalette.accent)
            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(HomeboardAreaButtonStyle())
      }
      .padding(18)
      .navigationTitle("Search filters")
      .navigationBarTitleDisplayMode(.inline)
      .background(HomeboardPalette.background.ignoresSafeArea())
    }
  }
}

struct SharedFilterField: View {
  let title: String
  let placeholder: String
  @Binding var text: String
  let keyboard: UIKeyboardType

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(title)
        .font(.caption.weight(.bold))
        .foregroundStyle(HomeboardPalette.secondaryText)
      TextField(placeholder, text: $text)
        .keyboardType(keyboard)
        .textInputAutocapitalization(keyboard == .default ? .words : .never)
        .font(.body)
        .foregroundStyle(HomeboardPalette.primaryText)
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
  }
}

struct SharedSearchListSurface: View {
  @Environment(AppModel.self) private var appModel
  let listings: [ListingPreview]
  let comparisonScores: [String: SharedListingComparisonScore]
  let topListingIDs: Set<String>
  let selectedListingID: String?
  let cleanableListingIDs: Set<ListingPreview.ID>
  let cleanSelection: Set<ListingPreview.ID>
  let isCleaning: Bool
  let isLoading: Bool
  let hasMore: Bool
  let onOpen: (ListingPreview) -> Void
  let onToggleCleanSelection: (ListingPreview) -> Void
  let onBrowse: () -> Void
  let onLoadMore: () -> Void

  var body: some View {
    ZStack {
      WorkspaceBackgroundView()

      if listings.isEmpty && isLoading {
        ScrollView(.vertical, showsIndicators: false) {
          LazyVStack(spacing: 12) {
            ForEach(0..<4, id: \.self) { _ in
              HomeboardListingSkeletonCard()
            }
          }
          .padding(.horizontal, 16)
          .padding(.top, 10)
          .padding(.bottom, 34)
        }
        .scrollDisabled(true)
        .accessibilityLabel("Loading listings")
      } else if listings.isEmpty {
        SharedMapEmptyCard(city: "the selected search", onBrowse: onBrowse)
          .padding(.horizontal, 16)
      } else {
        ScrollView(.vertical, showsIndicators: false) {
          LazyVStack(spacing: 12) {
            ForEach(listings) { listing in
              let canClean = cleanableListingIDs.contains(listing.id)
              let isSelectedForCleaning = cleanSelection.contains(listing.id)
              Button {
                if isCleaning {
                  if canClean { onToggleCleanSelection(listing) }
                } else {
                  onOpen(listing)
                }
              } label: {
                HStack(spacing: 13) {
                  if let score = comparisonScores[listing.id] {
                    SharedComparisonScoreArtwork(
                      score: score,
                      isTopResult: topListingIDs.contains(listing.id)
                    )
                    .frame(width: 118, height: 106)
                  } else {
                    SharedListingArtwork(listing: listing, height: 106, cornerRadius: 16)
                      .frame(width: 118)
                  }

                  VStack(alignment: .leading, spacing: 6) {
                    Text(listing.priceLine)
                      .font(.headline.weight(.bold))
                      .foregroundStyle(HomeboardPalette.primaryText)
                    Text(listing.title)
                      .font(.subheadline.weight(.semibold))
                      .foregroundStyle(HomeboardPalette.primaryText)
                      .lineLimit(2)
                    Text(SharedListingText.detailLine(listing))
                      .font(.caption)
                      .foregroundStyle(HomeboardPalette.secondaryText)
                      .lineLimit(2)
                    Label(sharedCommuteSummary(listing, appModel: appModel), systemImage: "tram.fill")
                      .font(.caption2.weight(.semibold))
                      .foregroundStyle(HomeboardPalette.accent)
                      .lineLimit(2)
                    if let offer = listing.activeOffer {
                      SharedActiveOfferBanner(offer: offer, compact: true)
                    }
                  }
                  Spacer(minLength: 0)
                  if isCleaning {
                    if canClean {
                      Image(systemName: isSelectedForCleaning ? "checkmark.circle.fill" : "circle")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(
                          isSelectedForCleaning ? HomeboardPalette.accent : HomeboardPalette.secondaryText
                        )
                    } else {
                      Text("Not saved")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(HomeboardPalette.tertiaryText)
                    }
                  } else {
                    Image(systemName: "chevron.right")
                      .font(.caption.weight(.bold))
                      .foregroundStyle(HomeboardPalette.tertiaryText)
                  }
                }
                .padding(12)
                .sharedSurface(cornerRadius: 20)
                .overlay {
                  if isSelectedForCleaning || (!isCleaning && selectedListingID == listing.id) {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                      .stroke(HomeboardPalette.accent, lineWidth: 2)
                  }
                }
                .opacity(isCleaning && !canClean ? 0.56 : 1)
              }
              .buttonStyle(HomeboardAreaButtonStyle())
              .disabled(isCleaning && !canClean)
              .accessibilityLabel(
                isCleaning
                  ? canClean
                    ? "\(listing.title), \(isSelectedForCleaning ? "selected" : "not selected")"
                    : "\(listing.title), not saved to this board"
                  : listing.title
              )
            }

            if isLoading {
              VStack(spacing: 12) {
                HomeboardListingSkeletonCard()
                HomeboardListingSkeletonCard()
              }
              .padding(.top, 2)
              .accessibilityElement(children: .ignore)
              .accessibilityLabel("Loading more places")
            } else if hasMore {
              Color.clear
                .frame(height: 1)
                .onAppear(perform: onLoadMore)
            }
          }
          .frame(maxWidth: .infinity)
          .padding(.horizontal, 16)
          .padding(.top, 10)
          .padding(.bottom, 34)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .vertical)
      }
    }
  }
}

struct SharedComparisonScoreArtwork: View {
  let score: SharedListingComparisonScore
  let isTopResult: Bool

  var body: some View {
    ZStack {
      LinearGradient(
        colors: [
          score.color.opacity(isTopResult ? 0.42 : 0.26),
          HomeboardPalette.surfaceDeep
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
      )

      VStack(spacing: 3) {
        if isTopResult {
          Label("TOP MATCH", systemImage: "sparkles")
            .font(.system(size: 8, weight: .heavy))
            .tracking(0.6)
        } else {
          Text("MATCH")
            .font(.system(size: 8, weight: .heavy))
            .tracking(0.8)
        }

        Text(score.total.formatted())
          .font(.system(size: 34, weight: .black, design: .rounded))
          .monospacedDigit()

        Text(score.label)
          .font(.system(size: 9, weight: .bold))
      }
      .foregroundStyle(score.color)
    }
    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 16, style: .continuous)
        .stroke(score.color.opacity(isTopResult ? 0.9 : 0.42), lineWidth: 2)
    }
    .shadow(
      color: isTopResult ? score.color.opacity(0.28) : .clear,
      radius: 8,
      x: 0,
      y: 3
    )
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      "\(isTopResult ? "Top match" : "Comparison score"), \(score.total) out of 100"
    )
  }
}

struct SharedClusterCardFilterBar: View {
  let count: Int
  let onClear: () -> Void

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: "point.3.connected.trianglepath.dotted")
      Text("Filtered to selected cluster · \(count)")
      Spacer(minLength: 0)
      Button(action: onClear) {
        Image(systemName: "xmark")
          .font(.caption.weight(.bold))
          .foregroundStyle(HomeboardPalette.accent)
          .frame(width: 36, height: 36)
          .contentShape(Rectangle())
      }
      .buttonStyle(HomeboardAreaButtonStyle())
      .accessibilityLabel("Clear selected cluster filter")
    }
    .font(.caption.weight(.bold))
    .foregroundStyle(HomeboardPalette.primaryText)
    .padding(.horizontal, 12)
    .frame(height: 38)
    .background(HomeboardPalette.surface.opacity(0.96))
    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 13, style: .continuous)
        .stroke(HomeboardPalette.border, lineWidth: 1)
    }
    .accessibilityLabel("Cards filtered to \(count) listings from the selected map cluster")
  }
}

struct SharedCommuteRouteStrip: View {
  let routes: [SharedCommuteRoute]
  let isLoading: Bool

  var body: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 8) {
        if isLoading && routes.isEmpty {
          ForEach(0..<3, id: \.self) { index in
            HomeboardSkeletonBlock(
              width: index == 2 ? 96 : 126,
              height: 40,
              cornerRadius: 20
            )
          }
          .accessibilityHidden(true)
        }

        ForEach(routes) { route in
          HStack(spacing: 7) {
            Circle().fill(route.color).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
              Text(route.memberName)
                .font(.caption2.weight(.bold))
                .foregroundStyle(HomeboardPalette.primaryText)
              Text("\(route.mode.label) · \(route.duration) · \(route.distance) · \(route.source == .appleLive ? "live" : route.source == .appleStaleCache ? "stale cache" : "cached")")
                .font(.caption2)
                .foregroundStyle(HomeboardPalette.secondaryText)
            }
          }
          .padding(.horizontal, 11)
          .frame(height: 40)
          .background(HomeboardPalette.surfaceDeep.opacity(0.90))
          .clipShape(Capsule())
        }
      }
    }
  }
}

enum SharedMemberColors {
  static let values: [Color] = [
    HomeboardPalette.accent,
    Color(red: 0.82, green: 0.62, blue: 0.32),
    Color(red: 0.37, green: 0.62, blue: 0.46),
    Color(red: 0.79, green: 0.48, blue: 0.36),
    Color(red: 0.76, green: 0.42, blue: 0.44),
    Color(red: 0.54, green: 0.59, blue: 0.34)
  ]

  static func color(at index: Int) -> Color {
    values[index % values.count]
  }

  static func color(for identifier: String) -> Color {
    let scalarSum = identifier.unicodeScalars.reduce(0) { $0 + Int($1.value) }
    return color(at: scalarSum)
  }
}

struct SharedSearchHeader: View {
  let board: MobileBoard
  let onAdd: () -> Void
  let onSettings: () -> Void

  var body: some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(board.title)
          .font(.subheadline.weight(.bold))
          .foregroundStyle(HomeboardPalette.primaryText)
          .lineLimit(1)

        Text(board.city.isEmpty ? "Search area still open" : board.city)
          .font(.caption)
          .foregroundStyle(HomeboardPalette.secondaryText)
          .lineLimit(1)
      }

      Spacer(minLength: 6)

      SharedAvatarStack(
        members: board.members.filter { $0.status != "commute point" },
        size: 27
      )

      Button(action: onSettings) {
        Image(systemName: "gearshape.fill")
          .font(.subheadline.weight(.bold))
          .foregroundStyle(HomeboardPalette.secondaryText)
          .frame(width: 34, height: 34)
          .background(Color.white.opacity(0.06))
          .clipShape(Circle())
      }
      .buttonStyle(HomeboardAreaButtonStyle())

      Button(action: onAdd) {
        Image(systemName: "plus")
          .font(.subheadline.weight(.bold))
          .foregroundStyle(Color.black)
          .frame(width: 36, height: 36)
          .background(HomeboardPalette.accent)
          .clipShape(Circle())
      }
      .buttonStyle(HomeboardAreaButtonStyle())
      .sharedCoachmarkTarget("search-add")
    }
    .padding(.leading, 16)
    .padding(.trailing, 8)
    .frame(height: 54)
    .background(HomeboardPalette.surface.opacity(0.96))
    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 18, style: .continuous)
        .stroke(HomeboardPalette.border, lineWidth: 1)
    }
    .shadow(color: Color.black.opacity(0.22), radius: 10, x: 0, y: 5)
  }
}

struct SharedSelectedTransportPopup: View {
  private struct Badge: Identifiable {
    let icon: String
    let label: String

    var id: String { "\(icon)|\(label)" }
  }

  let routes: [SharedComparisonCommuteCorridor]
  let isLoading: Bool

  private var badges: [Badge] {
    var seen = Set<String>()
    return routes
      .sorted {
        if $0.mode.cardOrder == $1.mode.cardOrder {
          return $0.transportLabel < $1.transportLabel
        }
        return $0.mode.cardOrder < $1.mode.cardOrder
      }
      .compactMap { route in
        let badge = Badge(icon: route.transportIcon, label: route.transportLabel)
        return seen.insert(badge.id).inserted ? badge : nil
      }
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 7) {
        if badges.isEmpty {
          if isLoading {
            ProgressView()
              .controlSize(.mini)
              .tint(HomeboardPalette.primaryText)
            Text("Finding route")
              .font(.system(size: 9, weight: .bold))
          } else {
            Image(systemName: "exclamationmark.triangle.fill")
              .font(.system(size: 9, weight: .bold))
            Text("Route unavailable")
              .font(.system(size: 9, weight: .bold))
          }
        } else {
          ForEach(Array(badges.prefix(3))) { badge in
            Label(badge.label, systemImage: badge.icon)
              .font(.system(size: 9, weight: .heavy))
              .lineLimit(1)
          }
        }
      }
      .foregroundStyle(HomeboardPalette.primaryText)
      .padding(.horizontal, 9)
      .frame(height: 25)
      .background(HomeboardPalette.surface.opacity(0.98))
      .clipShape(Capsule())
      .overlay {
        Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1)
      }
      .shadow(color: Color.black.opacity(0.28), radius: 5, x: 0, y: 2)

      Triangle()
        .fill(HomeboardPalette.surface.opacity(0.98))
        .frame(width: 10, height: 6)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      badges.isEmpty
        ? (isLoading ? "Finding transport type" : "Route unavailable")
        : "Transport: \(badges.map(\.label).joined(separator: ", "))"
    )
  }
}

struct SharedPriceMarker: View {
  let text: String
  let isSelected: Bool
  let comparisonScore: SharedListingComparisonScore?
  let comparisonColor: Color?
  let isHighlighted: Bool

  private var markerColor: Color {
    comparisonColor
      ?? comparisonScore?.color
      ?? (isSelected ? HomeboardPalette.accent : HomeboardPalette.accentStrong)
  }

  var body: some View {
    if comparisonScore != nil {
      ZStack {
        if isHighlighted {
          Circle()
            .fill(markerColor.opacity(0.20))
            .frame(width: 48, height: 48)
          Circle()
            .stroke(markerColor.opacity(0.92), lineWidth: 2)
            .frame(width: 43, height: 43)
        }

        Text(text)
          .font(.caption.weight(.heavy))
          .monospacedDigit()
          .foregroundStyle(Color.black)
          .frame(width: isHighlighted ? 37 : 34, height: isHighlighted ? 37 : 34)
          .background(markerColor)
          .clipShape(Circle())
      }
      .scaleEffect(isSelected ? 1.1 : 1)
      .shadow(
        color: isHighlighted ? markerColor.opacity(0.46) : Color.black.opacity(0.26),
        radius: isHighlighted ? 9 : 4,
        x: 0,
        y: isHighlighted ? 4 : 2
      )
      .accessibilityHint(isHighlighted ? "One of the five highest comparison scores" : "")
    } else {
      VStack(spacing: 0) {
        Text(text)
          .font(.caption2.weight(.heavy))
          .foregroundStyle(isSelected ? Color.black : Color.white)
          .padding(.horizontal, 10)
          .frame(height: 30)
          .background(markerColor)
          .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

        Triangle()
          .fill(markerColor)
          .frame(width: 11, height: 7)
      }
      .scaleEffect(isSelected ? 1.08 : 1)
      .shadow(color: Color.black.opacity(0.3), radius: 6, x: 0, y: 3)
    }
  }
}

struct Triangle: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: rect.minX, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
    path.closeSubpath()
    return path
  }
}

struct SharedMapPreviewCard: View {
  @Environment(AppModel.self) private var appModel
  let listing: ListingPreview
  let onOpen: () -> Void

  var body: some View {
    Button(action: onOpen) {
      HStack(spacing: 12) {
        SharedListingArtwork(listing: listing, height: 96, cornerRadius: 16)
          .frame(width: 112)

        VStack(alignment: .leading, spacing: 6) {
          HStack(alignment: .firstTextBaseline) {
            Text(listing.priceLine)
              .font(.headline.weight(.bold))
              .foregroundStyle(HomeboardPalette.primaryText)
              .lineLimit(1)

            Spacer(minLength: 6)

            SharedStatusDot(status: listing.status)
          }

          Text(listing.title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(HomeboardPalette.primaryText)
            .lineLimit(1)

          Text(SharedListingText.detailLine(listing))
            .font(.caption)
            .foregroundStyle(HomeboardPalette.secondaryText)
            .lineLimit(1)

          HStack(spacing: 5) {
            Image(systemName: "tram.fill")
            Text(sharedCommuteSummary(listing, appModel: appModel))
              .lineLimit(2)
          }
          .font(.caption2.weight(.semibold))
          .foregroundStyle(HomeboardPalette.accent)

          if let offer = listing.activeOffer {
            SharedActiveOfferBanner(offer: offer, compact: true)
          }
        }

        Image(systemName: "chevron.right")
          .font(.caption.weight(.bold))
          .foregroundStyle(HomeboardPalette.tertiaryText)
      }
      .padding(10)
      .background(.ultraThinMaterial)
      .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
          .stroke(Color.white.opacity(0.1), lineWidth: 1)
      }
      .shadow(color: Color.black.opacity(0.38), radius: 20, x: 0, y: 10)
    }
    .buttonStyle(HomeboardAreaButtonStyle())
  }
}

struct SharedMapEmptyCard: View {
  let city: String
  let onBrowse: () -> Void

  var body: some View {
    HStack(spacing: 14) {
      Image(systemName: "building.2.crop.circle")
        .font(.title2)
        .foregroundStyle(Color(red: 0.98, green: 0.72, blue: 0.42))
        .frame(width: 50, height: 50)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

      VStack(alignment: .leading, spacing: 4) {
        Text("No listings match this view")
          .font(.subheadline.weight(.bold))
          .foregroundStyle(HomeboardPalette.primaryText)
        Text("Try a wider map area, or browse in Safari and tap a listing pill to save a place in \(city.isEmpty ? "this search" : city).")
          .font(.caption)
          .foregroundStyle(HomeboardPalette.secondaryText)
          .fixedSize(horizontal: false, vertical: true)
      }

      Spacer(minLength: 4)

      Button("Find listings", action: onBrowse)
        .font(.caption.weight(.bold))
        .foregroundStyle(Color.black)
        .padding(.horizontal, 14)
        .frame(height: 36)
        .background(HomeboardPalette.accent)
        .clipShape(Capsule())
        .buttonStyle(HomeboardAreaButtonStyle())
    }
    .padding(12)
    .background(.ultraThinMaterial)
    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 22, style: .continuous)
        .stroke(Color.white.opacity(0.1), lineWidth: 1)
    }
  }
}

struct SharedRentalSource: Identifiable {
  let name: String
  let detail: String
  let systemName: String
  let url: URL

  var id: String { name }
}

struct SharedListingDiscoverySheet: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  @State private var showsLinkEntry = false
  @State private var showsSafariSetup = false
  let city: String

  private var destinationLabel: String {
    let cleaned = city.trimmingCharacters(in: .whitespacesAndNewlines)
    return cleaned.isEmpty ? "your search area" : cleaned
  }

  private var sources: [SharedRentalSource] {
    var values = [
      SharedRentalSource(
        name: "Zillow",
        detail: "Open its rental search",
        systemName: "house.fill",
        url: URL(string: "https://www.zillow.com/homes/for_rent/")!
      ),
      SharedRentalSource(
        name: "Apartments.com",
        detail: "Browse apartments and rentals",
        systemName: "building.2.fill",
        url: URL(string: "https://www.apartments.com/")!
      ),
      SharedRentalSource(
        name: "Realtor.com",
        detail: "Open its rental listings",
        systemName: "building.columns.fill",
        url: URL(string: "https://www.realtor.com/apartments/")!
      )
    ]

    let normalizedCity = city.lowercased()
    if normalizedCity.contains("new york") || normalizedCity.contains("nyc") {
      values.append(
        SharedRentalSource(
          name: "StreetEasy",
          detail: "Browse New York City rentals",
          systemName: "tram.fill",
          url: URL(string: "https://streeteasy.com/for-rent/nyc")!
        )
      )
    }

    values.append(
      SharedRentalSource(
        name: "Search the web",
        detail: "Use any rental site you prefer",
        systemName: "safari.fill",
        url: webSearchURL
      )
    )
    return values
  }

  private var webSearchURL: URL {
    var components = URLComponents(string: "https://www.google.com/search")!
    components.queryItems = [
      URLQueryItem(name: "q", value: "rental listings in \(destinationLabel)")
    ]
    return components.url!
  }

  var body: some View {
    NavigationStack {
      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 18) {
          SharedPageHeader(
            eyebrow: destinationLabel,
            title: "Add a place",
            subtitle: "Open a listing in Safari, then tap its Homeboard pill to save."
          )

          Button { showsLinkEntry = true } label: {
            Label("Paste a listing link", systemImage: "link.badge.plus")
              .font(.subheadline.weight(.bold))
              .foregroundStyle(HomeboardPalette.buttonText)
              .frame(maxWidth: .infinity, minHeight: 50)
              .background(HomeboardPalette.accent, in: RoundedRectangle(cornerRadius: 16))
          }
          .buttonStyle(HomeboardAreaButtonStyle())

          VStack(spacing: 0) {
            ForEach(Array(sources.enumerated()), id: \.element.id) { index, source in
              Button {
                dismiss()
                openURL(source.url)
              } label: {
                HStack(spacing: 13) {
                  Image(systemName: source.systemName)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(HomeboardPalette.accent)
                    .frame(width: 40, height: 40)
                    .background(HomeboardPalette.surfaceDeep.opacity(0.72))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                  VStack(alignment: .leading, spacing: 3) {
                    Text(source.name)
                      .font(.subheadline.weight(.bold))
                      .foregroundStyle(HomeboardPalette.primaryText)
                    Text(source.detail)
                      .font(.caption)
                      .foregroundStyle(HomeboardPalette.secondaryText)
                  }

                  Spacer()

                  Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(HomeboardPalette.tertiaryText)
                }
                .padding(.horizontal, 13)
                .frame(minHeight: 62)
              }
              .buttonStyle(HomeboardAreaButtonStyle())

              if index < sources.count - 1 {
                SharedDivider()
              }
            }
          }
          .sharedSurface(cornerRadius: 19)

          Button { showsSafariSetup = true } label: {
            HStack(spacing: 12) {
              Image(systemName: "puzzlepiece.extension")
              VStack(alignment: .leading, spacing: 4) {
                Text("Set up Safari capture").font(.subheadline.weight(.semibold))
                Text("Enable once. Save with a tap.")
                  .font(.caption)
                  .foregroundStyle(HomeboardPalette.secondaryText)
              }
              Spacer()
              Image(systemName: "chevron.right").font(.caption.weight(.bold))
            }
            .foregroundStyle(HomeboardPalette.accent)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(14)
            .sharedSurface(cornerRadius: 16)
          }
          .buttonStyle(HomeboardAreaButtonStyle())

          Text("Homeboard keeps the original source attached so everyone can verify the listing before the group acts on it.")
            .font(.caption2)
            .foregroundStyle(HomeboardPalette.tertiaryText)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .padding(.bottom, 20)
      }
      .background(WorkspaceBackgroundView())
      .navigationTitle("Add a listing")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { dismiss() }
            .foregroundStyle(HomeboardPalette.accent)
        }
      }
      .toolbarBackground(HomeboardPalette.background, for: .navigationBar)
      .toolbarBackground(.visible, for: .navigationBar)
    }
    .sheet(isPresented: $showsLinkEntry) {
      AddSharedListingSheet()
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .sheet(isPresented: $showsSafariSetup) {
      SharedSafariSaveGuideSheet()
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
  }
}

struct SharedListingMapItem: Identifiable {
  let listing: ListingPreview
  let coordinate: CLLocationCoordinate2D
  let hasReliableCoordinate: Bool
  var id: String { listing.id }
}

struct SharedListingMapCluster: Identifiable {
  let id: String
  let coordinate: CLLocationCoordinate2D
  let items: [SharedListingMapItem]

  var singleItem: SharedListingMapItem? {
    items.count == 1 ? items[0] : nil
  }

  var accessibilityLabel: String {
    singleItem?.listing.title ?? "\(items.count) listings"
  }

  static func expanded(
    _ item: SharedListingMapItem,
    coordinate: CLLocationCoordinate2D? = nil
  ) -> SharedListingMapCluster {
    SharedListingMapCluster(
      id: "expanded:\(item.id)",
      coordinate: coordinate ?? item.coordinate,
      items: [item]
    )
  }

  static func spreadExpanded(
    items: [SharedListingMapItem],
    region: MKCoordinateRegion
  ) -> [SharedListingMapCluster] {
    let groups = Dictionary(grouping: items) { item in
      let latitude = Int((item.coordinate.latitude * 100_000).rounded())
      let longitude = Int((item.coordinate.longitude * 100_000).rounded())
      return "\(latitude):\(longitude)"
    }

    return groups.keys.sorted().flatMap { key -> [SharedListingMapCluster] in
      guard let group = groups[key] else { return [] }
      guard group.count > 1 else {
        return group.map { expanded($0) }
      }

      let latitudeRadius = max(region.span.latitudeDelta * 0.035, 0.00018)
      let longitudeRadius = max(region.span.longitudeDelta * 0.035, 0.00018)
      return group.enumerated().map { index, item in
        let angle = (Double(index) / Double(group.count)) * 2 * Double.pi
        let coordinate = CLLocationCoordinate2D(
          latitude: item.coordinate.latitude + cos(angle) * latitudeRadius,
          longitude: item.coordinate.longitude + sin(angle) * longitudeRadius
        )
        return expanded(item, coordinate: coordinate)
      }
    }
  }

  static func build(
    items: [SharedListingMapItem],
    region: MKCoordinateRegion,
    priorityListingIDs: Set<String> = []
  ) -> [SharedListingMapCluster] {
    guard !items.isEmpty else { return [] }

    let priorityItems = items.filter {
      priorityListingIDs.contains($0.listing.id)
    }
    let clusteredItems = items.filter {
      !priorityListingIDs.contains($0.listing.id)
    }

    let latitudeCell = max(region.span.latitudeDelta / 8, 0.00035)
    let longitudeCell = max(region.span.longitudeDelta / 6, 0.00035)
    let minimumLatitude = region.center.latitude - region.span.latitudeDelta / 2
    let minimumLongitude = region.center.longitude - region.span.longitudeDelta / 2

    var buckets: [String: [SharedListingMapItem]] = [:]
    for item in clusteredItems {
      let row = Int(floor((item.coordinate.latitude - minimumLatitude) / latitudeCell))
      let column = Int(floor((item.coordinate.longitude - minimumLongitude) / longitudeCell))
      buckets["\(row):\(column)", default: []].append(item)
    }

    let clusters: [SharedListingMapCluster] = buckets.keys.sorted().compactMap {
      key -> SharedListingMapCluster? in
      guard let bucket = buckets[key], !bucket.isEmpty else { return nil }
      let latitude = bucket.reduce(0) { $0 + $1.coordinate.latitude } / Double(bucket.count)
      let longitude = bucket.reduce(0) { $0 + $1.coordinate.longitude } / Double(bucket.count)
      return SharedListingMapCluster(
        id: key,
        coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
        items: bucket
      )
    }
    return clusters + priorityItems.map { expanded($0) }
  }
}

struct SharedListingClusterMarker: View {
  let count: Int
  let isSelected: Bool
  let comparisonScore: SharedListingComparisonScore?
  let comparisonColor: Color?

  private var markerColor: Color {
    comparisonColor ?? comparisonScore?.color ?? HomeboardPalette.accentStrong
  }

  var body: some View {
    if comparisonScore != nil {
      HStack(spacing: 3) {
        Image(systemName: "building.2.fill")
          .font(.system(size: 8, weight: .bold))
        Text(count.formatted())
          .font(.caption.weight(.heavy))
          .monospacedDigit()
      }
      .foregroundStyle(Color.black)
      .frame(width: 36, height: 36)
      .background(markerColor)
      .clipShape(Circle())
      .overlay {
        Circle().stroke(
          isSelected ? HomeboardPalette.success : Color.white.opacity(0.45),
          lineWidth: isSelected ? 3 : 1
        )
      }
      .shadow(color: Color.black.opacity(0.24), radius: 4, x: 0, y: 2)
    } else {
      HStack(spacing: 5) {
        Image(systemName: "building.2.fill")
          .font(.caption2.weight(.bold))
        Text(count.formatted())
          .font(.caption.weight(.heavy))
          .monospacedDigit()
      }
      .foregroundStyle(Color.white)
      .padding(.horizontal, 11)
      .frame(height: 34)
      .background(markerColor)
      .clipShape(Capsule())
      .overlay {
        Capsule().stroke(
          isSelected ? HomeboardPalette.success : Color.white.opacity(0.22),
          lineWidth: isSelected ? 3 : 1
        )
      }
      .shadow(color: markerColor.opacity(0.34), radius: 8, x: 0, y: 4)
    }
  }
}

extension MKCoordinateRegion {
  func contains(_ coordinate: CLLocationCoordinate2D, padding: Double) -> Bool {
    let latitudePadding = span.latitudeDelta * padding
    let longitudePadding = span.longitudeDelta * padding
    let minimumLatitude = center.latitude - span.latitudeDelta / 2 - latitudePadding
    let maximumLatitude = center.latitude + span.latitudeDelta / 2 + latitudePadding
    let minimumLongitude = center.longitude - span.longitudeDelta / 2 - longitudePadding
    let maximumLongitude = center.longitude + span.longitudeDelta / 2 + longitudePadding
    return (minimumLatitude...maximumLatitude).contains(coordinate.latitude)
      && (minimumLongitude...maximumLongitude).contains(coordinate.longitude)
  }
}

