import Foundation
import MapKit
import PhotosUI
import SafariServices
import SwiftUI
import UIKit


// MARK: - Listing details and editing

struct SharedListingDetailView: View {
  let listing: ListingPreview
  @Environment(AppModel.self) private var appModel
  @Environment(\.dismiss) private var dismiss
  @State private var noteDraft = ""
  @State private var commentDraft = ""
  @State private var ratingDraft = SharedRatingDimension.defaultValues
  @State private var isWritingVeto = false
  @State private var vetoReason = ""
  @State private var showsMoreAboutListing = false
  @State private var confirmsRemoval = false

  private var liveListing: ListingPreview {
    appModel.board.shortlist.first(where: { $0.id == listing.id }) ?? listing
  }

  var body: some View {
    ScrollView(.vertical, showsIndicators: false) {
      VStack(spacing: 0) {
        ZStack(alignment: .top) {
          SharedListingArtwork(listing: liveListing, height: 318, cornerRadius: 0)

          LinearGradient(
            colors: [Color.black.opacity(0.52), .clear, Color.black.opacity(0.82)],
            startPoint: .top,
            endPoint: .bottom
          )

          HStack {
            Button {
              dismiss()
            } label: {
              Image(systemName: "xmark")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.white)
                .frame(width: 40, height: 40)
                .background(.ultraThinMaterial)
                .clipShape(Circle())
            }
            .buttonStyle(HomeboardAreaButtonStyle())

            Spacer()

            BoardSafetyMenu(
              kind: "listing",
              id: liveListing.id,
              author: liveListing.contentAuthorId,
              hasPhoto: !liveListing.photoURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            )
              .foregroundStyle(.white).background(.ultraThinMaterial).clipShape(Circle())
            if let sourceURL = URL(string: liveListing.sourceURL), !liveListing.sourceURL.isEmpty {
              ShareLink(item: sourceURL) {
                Image(systemName: "square.and.arrow.up")
                  .font(.subheadline.weight(.bold))
                  .foregroundStyle(Color.white)
                  .frame(width: 40, height: 40)
                  .background(.ultraThinMaterial)
                  .clipShape(Circle())
              }
              .buttonStyle(HomeboardAreaButtonStyle())
            }

            Menu {
              Button(role: .destructive) {
                confirmsRemoval = true
              } label: {
                Label("Move to Recently Deleted", systemImage: "trash")
              }
            } label: {
              Image(systemName: "ellipsis")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.white)
                .frame(width: 40, height: 40)
                .background(.ultraThinMaterial)
                .clipShape(Circle())
            }
            .buttonStyle(HomeboardAreaButtonStyle())
          }
          .padding(.horizontal, 16)
          .padding(.top, 12)

          VStack(alignment: .leading, spacing: 5) {
            Spacer()

            Text(listing.priceLine)
              .font(.system(size: 30, weight: .bold, design: .rounded))
              .foregroundStyle(Color.white)

            Text(listing.title)
              .font(.title3.weight(.semibold))
              .foregroundStyle(Color.white)
              .lineLimit(2)

            Text(SharedListingText.detailLine(listing))
              .font(.subheadline)
              .foregroundStyle(Color.white.opacity(0.74))
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 18)
          .padding(.bottom, 18)
        }
        .frame(height: 318)

        VStack(alignment: .leading, spacing: 22) {
          if let offer = liveListing.activeOffer {
            SharedActiveOfferBanner(offer: offer)
          }

          if let warning = liveListing.scamWarning {
            SharedListingScamWarningPanel(warning: warning)
          }

          VStack(spacing: 10) {
            SharedDetailMetric(
              icon: "tram.fill",
              value: sharedCommuteSummary(liveListing, appModel: appModel)
            )
            SharedDetailMetric(
              icon: "person.3.fill",
              value: "\(max(appModel.board.members.filter { $0.status != "commute point" }.count, 1)) weighing in"
            )
          }

          if let cost = liveListing.trueMonthlyCost {
            SharedListingMonthlyCostPanel(cost: cost)
          }

          if let analysis = liveListing.analysis {
            SharedListingAnalysisSummaryPanel(analysis: analysis)
          }

          SharedListingDecisionPanel(listing: liveListing)

          SharedListingWorkflowPanel(
            listing: liveListing,
            readiness: appModel.profile.readiness,
            onMarkToured: {
              appModel.updateManualListingStatus(id: liveListing.id, status: "toured")
            },
            onMarkApplied: {
              appModel.updateManualListingStatus(id: liveListing.id, status: "applied")
            }
          )

          if liveListing.status == "toured" || liveListing.status == "applied" {
            SharedListingQuickReviewPanel(listing: liveListing)
          }

          VStack(alignment: .leading, spacing: 12) {
            SharedSectionTitle(title: "Group reaction", trailing: liveListing.reactions.isEmpty ? "Be first" : "\(liveListing.reactions.count) shared")

            HStack(spacing: 8) {
              ForEach([
                ("love", "heart.fill"),
                ("like", "hand.thumbsup.fill"),
                ("maybe", "questionmark"),
                ("pass", "hand.thumbsdown.fill"),
                ("veto", "xmark")
              ], id: \.0) { vote, icon in
                Button {
                  if vote == "veto" {
                    isWritingVeto = true
                  } else {
                    appModel.reactToListing(id: listing.id, vote: vote)
                  }
                } label: {
                  VStack(spacing: 5) {
                    Image(systemName: icon)
                      .font(.subheadline.weight(.bold))
                    Text(vote.capitalized)
                      .font(.caption2.weight(.semibold))
                  }
                  .foregroundStyle(vote == "veto" ? HomeboardPalette.danger : HomeboardPalette.primaryText)
                  .frame(maxWidth: .infinity)
                  .frame(height: 54)
                  .background(Color.white.opacity(0.055))
                  .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(HomeboardAreaButtonStyle())
                .accessibilityIdentifier("homeboard.listing.vote.\(listing.id).\(vote)")
              }
            }

            if isWritingVeto {
              VStack(alignment: .leading, spacing: 8) {
                TextField("What hard limit does this break?", text: $vetoReason, axis: .vertical)
                  .lineLimit(2...4)
                  .font(.subheadline)
                  .foregroundStyle(HomeboardPalette.primaryText)
                  .padding(12)
                  .background(HomeboardPalette.danger.opacity(0.08))
                  .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))

                HStack {
                  Button("Cancel") {
                    isWritingVeto = false
                    vetoReason = ""
                  }
                  Spacer()
                  Button("Share veto") {
                    appModel.reactToListing(id: listing.id, vote: "veto", note: vetoReason)
                    isWritingVeto = false
                    vetoReason = ""
                  }
                  .disabled(vetoReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .font(.subheadline.weight(.semibold))
              }
            }

            if !liveListing.reactions.isEmpty {
              Text(liveListing.reactions.map { "\($0.name): \($0.vote)" }.joined(separator: " · "))
                .accessibilityIdentifier("homeboard.listing.votes.\(liveListing.id)")
                .font(.caption)
                .foregroundStyle(HomeboardPalette.secondaryText)
            }
          }

          VStack(alignment: .leading, spacing: 10) {
            SharedSectionTitle(title: "Discussion", trailing: liveListing.comments.isEmpty ? nil : "\(liveListing.comments.count) notes")

            ForEach(liveListing.comments) { comment in
              VStack(alignment: .leading, spacing: 4) {
                HStack {
                  Text(comment.name).font(.caption.bold()).foregroundStyle(HomeboardPalette.accent)
                  Spacer()
                  BoardSafetyMenu(kind: "comment", id: comment.id, author: comment.authorUserId)
                }
                Text(comment.content)
                  .font(.subheadline)
                  .foregroundStyle(HomeboardPalette.primaryText)
              }
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(12)
              .background(Color.white.opacity(0.045))
              .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            }

            HStack(spacing: 8) {
              TextField("Add context for the group", text: $commentDraft)
                .font(.subheadline)
                .foregroundStyle(HomeboardPalette.primaryText)
                .padding(.horizontal, 13)
                .frame(height: 44)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))

              Button {
                let comment = commentDraft
                commentDraft = ""
                appModel.commentOnListing(id: listing.id, content: comment)
              } label: {
                Image(systemName: "arrow.up")
                  .font(.subheadline.weight(.bold))
                  .foregroundStyle(Color.black)
                  .frame(width: 44, height: 44)
                  .background(HomeboardPalette.accent)
                  .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
              }
              .buttonStyle(HomeboardAreaButtonStyle())
              .disabled(commentDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
          }

          DisclosureGroup(isExpanded: $showsMoreAboutListing) {
            VStack(alignment: .leading, spacing: 18) {
              if let contact = liveListing.contact ?? listing.contact,
                 contact.agentName != nil || contact.agentPhone != nil || contact.agentEmail != nil || contact.brokerage != nil {
                SharedListingContactPanel(contact: contact, listingTitle: liveListing.title)
              }

              SharedListingSourcePanel(listing: liveListing)

              if let split = liveListing.rentSplit ?? listing.rentSplit {
                SharedRentSplitPanel(split: split)
              }

              if let analysis = liveListing.analysis {
                SharedListingAnalysisPanel(analysis: analysis)
              }

              SharedListingRatingsPanel(
                ratings: liveListing.ratings,
                currentUserId: appModel.account?.id ?? "",
                currentUserName: appModel.account?.name ?? "You",
                draft: $ratingDraft,
                onSave: {
                  appModel.rateListing(id: listing.id, ratings: ratingDraft)
                }
              )

              if liveListing.status != "toured" && liveListing.status != "applied" {
                SharedListingQuickReviewPanel(listing: liveListing)
              }

              SharedDetailSection(title: "Why it made the board", body: listing.summary)

              VStack(alignment: .leading, spacing: 10) {
                SharedSectionTitle(title: "Shared note", trailing: nil)

                TextField(
                  "What is the group actually thinking?",
                  text: $noteDraft,
                  axis: .vertical
                )
                .lineLimit(2...5)
                .font(.subheadline)
                .foregroundStyle(HomeboardPalette.primaryText)
                .padding(14)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

                Button {
                  appModel.updateManualListingNote(id: listing.id, note: noteDraft)
                } label: {
                  Text("Save for everyone")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(HomeboardPalette.accent)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .buttonStyle(HomeboardAreaButtonStyle())
              }

              if !listing.highlights.isEmpty {
                SharedBulletSection(title: "What works", items: listing.highlights, color: HomeboardPalette.success)
              }

              if !listing.openRisks.isEmpty {
                SharedBulletSection(title: "Things to check", items: listing.openRisks, color: HomeboardPalette.danger)
              }

              Button(role: .destructive) {
                confirmsRemoval = true
              } label: {
                Text("Move to Recently Deleted")
                  .font(.subheadline.weight(.semibold))
                  .foregroundStyle(HomeboardPalette.danger)
                  .frame(maxWidth: .infinity)
                  .frame(height: 48)
                  .background(Color.white.opacity(0.045))
                  .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
              }
              .buttonStyle(HomeboardAreaButtonStyle())
            }
            .padding(.top, 16)
          } label: {
            HStack(spacing: 10) {
              Image(systemName: "slider.horizontal.3")
                .foregroundStyle(HomeboardPalette.accent)
              VStack(alignment: .leading, spacing: 2) {
                Text("More about this place")
                  .font(.headline)
                  .foregroundStyle(HomeboardPalette.primaryText)
                Text("Rent split, ratings, source, notes, and details")
                  .font(.caption)
                  .foregroundStyle(HomeboardPalette.secondaryText)
              }
            }
          }
          .tint(HomeboardPalette.accent)
          .padding(16)
          .sharedSurface(cornerRadius: 20)
        }
        .padding(18)
        .padding(.bottom, 28)
      }
    }
    .scrollBounceBehavior(.basedOnSize, axes: .vertical)
    .background(HomeboardPalette.background.ignoresSafeArea())
    .onAppear {
      noteDraft = listing.groupNote
      if let current = liveListing.ratings.first(where: { $0.userId == appModel.account?.id }) {
        ratingDraft = SharedRatingDimension.normalized(current.values)
      }
    }
    .alert("Move this listing?", isPresented: $confirmsRemoval) {
      Button("Cancel", role: .cancel) {}
      Button("Move", role: .destructive) {
        appModel.removeManualListing(id: listing.id)
        dismiss()
      }
    } message: {
      Text("It will leave the shared board for everyone and can be restored from Settings for seven days.")
    }
  }
}


struct SharedListingScamWarningPanel: View {
  let warning: ListingScamWarning

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      Image(systemName: "exclamationmark.shield.fill")
        .font(.title3)
        .foregroundStyle(HomeboardPalette.danger)

      VStack(alignment: .leading, spacing: 5) {
        Text("Verify before paying")
          .font(.headline)
          .foregroundStyle(HomeboardPalette.primaryText)
        Text(warning.message)
          .font(.subheadline)
          .foregroundStyle(HomeboardPalette.secondaryText)
          .fixedSize(horizontal: false, vertical: true)
        Text("Board comps only · $\(warning.difference.formatted()) below average")
          .font(.caption.weight(.semibold))
          .foregroundStyle(HomeboardPalette.danger)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(15)
    .background(HomeboardPalette.danger.opacity(0.10))
    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 18, style: .continuous)
        .stroke(HomeboardPalette.danger.opacity(0.30), lineWidth: 1)
    }
  }
}

struct SharedListingMonthlyCostPanel: View {
  let cost: ListingMonthlyCost

  private func money(_ amount: Int) -> String {
    amount < 0 ? "−$\((-amount).formatted())" : "$\(amount.formatted())"
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .firstTextBaseline) {
        VStack(alignment: .leading, spacing: 3) {
          Text(cost.complete ? "TRUE MONTHLY COST" : "KNOWN MONTHLY COST")
            .font(.system(size: 10, weight: .bold))
            .tracking(1.1)
            .foregroundStyle(HomeboardPalette.tertiaryText)
          Text(cost.complete ? "Rent plus disclosed costs" : "Incomplete estimate")
            .font(.caption)
            .foregroundStyle(HomeboardPalette.secondaryText)
        }
        Spacer()
        if let total = cost.knownMonthlyTotal {
          Text("\(money(total))/mo")
            .font(.title3.weight(.bold))
            .foregroundStyle(HomeboardPalette.primaryText)
        } else {
          Text("Needs rent")
            .font(.subheadline.weight(.bold))
            .foregroundStyle(HomeboardPalette.accentSecondary)
        }
      }

      if !cost.lines.isEmpty {
        VStack(spacing: 7) {
          ForEach(cost.lines) { line in
            HStack {
              Text(line.label)
                .foregroundStyle(HomeboardPalette.secondaryText)
              Spacer()
              Text(money(line.monthlyAmount))
                .foregroundStyle(HomeboardPalette.primaryText)
            }
            .font(.caption)
          }
        }
      }

      Text(cost.note)
        .font(.caption2)
        .foregroundStyle(cost.complete ? HomeboardPalette.tertiaryText : HomeboardPalette.accentSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(15)
    .sharedSurface(cornerRadius: 18)
  }
}

struct SharedListingContactPanel: View {
  let contact: ListingContactInfo
  let listingTitle: String

  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      SharedSectionTitle(
        title: "Agent & Reachout",
        trailing: contact.brokerage
      )

      VStack(alignment: .leading, spacing: 4) {
        if let name = contact.agentName, !name.isEmpty {
          HStack(spacing: 6) {
            Image(systemName: "person.crop.circle.fill")
              .font(.subheadline)
              .foregroundStyle(HomeboardPalette.accent)
            Text(name)
              .font(.headline)
              .foregroundStyle(HomeboardPalette.primaryText)
          }
        }

        if let brokerage = contact.brokerage, !brokerage.isEmpty, contact.agentName == nil {
          Text(brokerage)
            .font(.subheadline)
            .foregroundStyle(HomeboardPalette.secondaryText)
        }
      }

      HStack(spacing: 10) {
        if let phone = contact.agentPhone, !phone.isEmpty {
          let cleanedPhone = phone.filter { $0.isNumber || $0 == "+" }
          if let telURL = URL(string: "tel:\(cleanedPhone)") {
            Link(destination: telURL) {
              Label("Call", systemImage: "phone.fill")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.08))
                .foregroundStyle(HomeboardPalette.primaryText)
                .clipShape(Capsule())
            }
          }

          Button {
            MessageDispatcher.presentMessage(recipients: [phone], body: "") { _ in }
          } label: {
            Label("Text", systemImage: "message.fill")
              .font(.caption.weight(.semibold))
              .padding(.horizontal, 12)
              .padding(.vertical, 8)
              .background(Color.white.opacity(0.08))
              .foregroundStyle(HomeboardPalette.primaryText)
              .clipShape(Capsule())
          }
          .buttonStyle(HomeboardAreaButtonStyle())
        }

        if let email = contact.agentEmail, !email.isEmpty {
          Button {
            MessageDispatcher.presentMail(
              recipients: [email],
              subject: "Inquiry: \(listingTitle)",
              body: ""
            ) { _ in }
          } label: {
            Label("Email", systemImage: "envelope.fill")
              .font(.caption.weight(.semibold))
              .padding(.horizontal, 12)
              .padding(.vertical, 8)
              .background(Color.white.opacity(0.08))
              .foregroundStyle(HomeboardPalette.primaryText)
              .clipShape(Capsule())
          }
          .buttonStyle(HomeboardAreaButtonStyle())
        }
      }
    }
    .padding(16)
    .sharedSurface(cornerRadius: 18)
  }
}

struct SharedSafariDestination: Identifiable {
  let id = UUID()
  let url: URL
}

struct SharedListingSourcePanel: View {
  let listing: ListingPreview
  @Environment(AppModel.self) private var appModel
  @State private var sourceDraft = ""
  @State private var safariDestination: SharedSafariDestination?

  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      SharedSectionTitle(
        title: "Listing source",
        trailing: listing.exactSources.isEmpty ? "Required" : "Attached"
      )

      if listing.exactSources.isEmpty {
        Text("Attach the original page for this exact unit before the listing can enter shared discovery.")
          .font(.subheadline)
          .foregroundStyle(HomeboardPalette.secondaryText)

        TextField("Paste the exact listing URL", text: $sourceDraft)
          .textInputAutocapitalization(.never)
          .keyboardType(.URL)
          .font(.subheadline)
          .foregroundStyle(HomeboardPalette.primaryText)
          .padding(12)
          .background(Color.white.opacity(0.055))
          .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))

        if !sourceDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          Button {
            appModel.confirmListingSource(
              id: listing.id,
              url: sourceDraft,
              label: "Confirmed listing page"
            )
          } label: {
            Label("Confirm the attached source", systemImage: "checkmark.seal")
              .font(.subheadline.weight(.bold))
              .foregroundStyle(HomeboardPalette.accent)
              .frame(maxWidth: .infinity)
              .frame(height: 44)
              .background(HomeboardPalette.accent.opacity(0.09))
              .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
          }
          .buttonStyle(HomeboardAreaButtonStyle())
        }
      } else {
        ForEach(listing.exactSources) { source in
          if let url = URL(string: source.url) {
            VStack(alignment: .leading, spacing: 12) {
              Button {
                appModel.openListingSource(source)
                safariDestination = SharedSafariDestination(url: url)
              } label: {
                HStack(spacing: 10) {
                  Image(systemName: source.trustStatus == "verified" ? "checkmark.seal.fill" : "link.circle.fill")
                    .foregroundStyle(source.trustStatus == "verified" ? HomeboardPalette.success : HomeboardPalette.accent)
                  VStack(alignment: .leading, spacing: 3) {
                    Text(source.label)
                      .font(.subheadline.weight(.semibold))
                      .foregroundStyle(HomeboardPalette.primaryText)
                    Text(sourceStatusLine(source))
                      .font(.caption)
                      .foregroundStyle(HomeboardPalette.secondaryText)
                  }
                  Spacer()
                  Image(systemName: "safari")
                    .foregroundStyle(HomeboardPalette.accent)
                }
                .contentShape(Rectangle())
              }
              .buttonStyle(HomeboardAreaButtonStyle())

              if let warning = source.warning, !warning.isEmpty {
                Text(warning)
                  .font(.caption)
                  .foregroundStyle(HomeboardPalette.secondaryText)
                  .fixedSize(horizontal: false, vertical: true)
              }

              HStack(spacing: 8) {
                if source.catalogSourceId != nil {
                  Button {
                    appModel.attestListingSource(source)
                  } label: {
                    Label("Exact listing", systemImage: "checkmark")
                  }
                  .buttonStyle(HomeboardAreaButtonStyle())

                  Menu {
                    Button("Wrong unit", role: .destructive) {
                      appModel.reportListingSource(source, reason: "incorrect_unit")
                    }
                    Button("No longer available", role: .destructive) {
                      appModel.reportListingSource(source, reason: "unavailable")
                    }
                    Button("Details conflict", role: .destructive) {
                      appModel.reportListingSource(source, reason: "conflicting_details")
                    }
                    Button("Broken link", role: .destructive) {
                      appModel.reportListingSource(source, reason: "broken_link")
                    }
                  } label: {
                    Label("Report", systemImage: "exclamationmark.bubble")
                  }
                }

                ShareLink(item: url) {
                  Label("Share", systemImage: "square.and.arrow.up")
                }
              }
              .font(.caption.weight(.bold))
              .foregroundStyle(HomeboardPalette.accent)
            }
            .padding(13)
            .background(
              (source.trustStatus == "verified" ? HomeboardPalette.success : HomeboardPalette.accent)
                .opacity(0.07)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
          }
        }
      }
    }
    .padding(16)
    .sharedSurface(cornerRadius: 20)
    .onAppear {
      sourceDraft = listing.sourceURL
    }
    .sheet(item: $safariDestination) { destination in
      InAppSafariView(url: destination.url)
        .ignoresSafeArea()
    }
  }

  private func sourceStatusLine(_ source: ListingSourceLink) -> String {
    let status = (source.trustStatus ?? "board_only")
      .replacingOccurrences(of: "_", with: " ")
      .capitalized
    let confirmations = source.confirmationCount ?? 0
    let boards = source.boardCount ?? 0
    return "\(status) · \(confirmations) confirmations · \(boards) boards"
  }
}

struct SharedListingAnalysisSummaryPanel: View {
  let analysis: GroupListingAnalysis

  private var hardFailureCount: Int {
    analysis.members.reduce(0) { $0 + $1.hardFailures.count }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("Group fit")
          .font(.headline)
          .foregroundStyle(HomeboardPalette.primaryText)
        Spacer()
        Text(analysis.rankingLabel.capitalized)
          .font(.caption.weight(.bold))
          .foregroundStyle(hardFailureCount == 0 ? HomeboardPalette.success : HomeboardPalette.danger)
      }

      Text(analysis.verdict)
        .font(.subheadline)
        .foregroundStyle(HomeboardPalette.secondaryText)
        .fixedSize(horizontal: false, vertical: true)

      HStack(spacing: 8) {
        Label(
          "\(analysis.confidence.capitalized) confidence",
          systemImage: analysis.confidence == "high" ? "checkmark.seal.fill" : "questionmark.diamond"
        )
        if hardFailureCount > 0 {
          Label("\(hardFailureCount) hard limit\(hardFailureCount == 1 ? "" : "s")", systemImage: "exclamationmark.octagon.fill")
        }
      }
      .font(.caption.weight(.semibold))
      .foregroundStyle(hardFailureCount == 0 ? HomeboardPalette.accent : HomeboardPalette.danger)
    }
    .padding(16)
    .sharedSurface(cornerRadius: 20)
  }
}

struct SharedListingAnalysisPanel: View {
  let analysis: GroupListingAnalysis

  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      SharedSectionTitle(
        title: "Calculated group fit",
        trailing: analysis.rankingLabel.capitalized
      )

      Text(analysis.verdict)
        .font(.subheadline)
        .foregroundStyle(HomeboardPalette.primaryText)
        .fixedSize(horizontal: false, vertical: true)

      Text(analysis.confidenceReason)
        .font(.caption)
        .foregroundStyle(HomeboardPalette.secondaryText)

      Label(
        "\(analysis.confidence.capitalized) confidence",
        systemImage: analysis.confidence == "high" ? "checkmark.seal.fill" : "questionmark.diamond"
      )
      .font(.caption.weight(.bold))
      .foregroundStyle(analysis.confidence == "high" ? HomeboardPalette.success : Color.orange)

      ForEach(analysis.members) { member in
        VStack(alignment: .leading, spacing: 5) {
          HStack {
            Text(member.name)
              .font(.subheadline.weight(.bold))
              .foregroundStyle(HomeboardPalette.primaryText)
            Spacer()
            if !member.hardFailures.isEmpty {
              Text("Hard limit")
                .font(.caption.weight(.bold))
                .foregroundStyle(HomeboardPalette.danger)
            }
          }
          Text(member.explanation)
            .font(.caption)
            .foregroundStyle(HomeboardPalette.secondaryText)
          ForEach(member.hardFailures, id: \.self) { failure in
            Label(failure, systemImage: "exclamationmark.octagon.fill")
              .font(.caption)
              .foregroundStyle(HomeboardPalette.danger)
          }
        }
        .padding(12)
        .background(Color.white.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
      }
    }
    .padding(16)
    .sharedSurface(cornerRadius: 20)
  }
}

struct SharedListingWorkflowPanel: View {
  let listing: ListingPreview
  let readiness: RentalReadiness
  let onMarkToured: () -> Void
  let onMarkApplied: () -> Void

  private var toured: Bool {
    ["toured", "applied"].contains(listing.status)
  }

  private var applied: Bool { listing.status == "applied" }
  private var documentsReady: Bool { readiness.hasOfferLetter && readiness.hasProofOfIncome }

  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      SharedSectionTitle(title: "Listing checklist", trailing: "\([toured, documentsReady, applied].filter { $0 }.count)/3")

      ForEach([
        ("Tour completed", toured),
        ("Core documents ready", documentsReady),
        ("Application submitted · waiting", applied),
      ], id: \.0) { item in
        HStack(spacing: 9) {
          Image(systemName: item.1 ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(item.1 ? HomeboardPalette.success : HomeboardPalette.tertiaryText)
          Text(item.0)
            .font(.subheadline)
            .foregroundStyle(item.1 ? HomeboardPalette.primaryText : HomeboardPalette.secondaryText)
        }
      }

      HStack(spacing: 9) {
        if !toured {
          Button("Mark toured", action: onMarkToured)
            .buttonStyle(.borderedProminent)
            .tint(HomeboardPalette.accent)
        } else if !applied {
          Button("Mark applied", action: onMarkApplied)
            .buttonStyle(.borderedProminent)
            .tint(HomeboardPalette.accent)
        }
      }
      .font(.caption.weight(.bold))

      if !toured {
        DisclosureGroup("Pre-tour checks") {
          VStack(alignment: .leading, spacing: 7) {
            Label("Run water and check pressure", systemImage: "drop.fill")
            Label("Check cell signal in every bedroom", systemImage: "antenna.radiowaves.left.and.right")
            Label("Pause for street, hallway, and neighbor noise", systemImage: "ear.fill")
            Label("Confirm locks, outlets, windows, and signs of pests", systemImage: "checkmark.shield.fill")
          }
          .font(.caption)
          .foregroundStyle(HomeboardPalette.secondaryText)
          .padding(.top, 7)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(HomeboardPalette.primaryText)
        .tint(HomeboardPalette.accent)
      }
    }
    .padding(16)
    .sharedSurface(cornerRadius: 20)
  }
}

struct SharedListingQuickReviewPanel: View {
  let listing: ListingPreview
  @Environment(AppModel.self) private var appModel
  @State private var tourIntent = "maybe"
  @State private var interiorAppeal = 3
  @State private var naturalLight = "unknown"
  @State private var mainConcern = ""
  @State private var sourceViewed = false

  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      SharedSectionTitle(
        title: listing.status == "toured" || listing.status == "applied" ? "Post-tour rating" : "Quick gallery review",
        trailing: "\(listing.reviews.count) complete"
      )

      Picker("Would you tour?", selection: $tourIntent) {
        Text("Tour").tag("yes")
        Text("Maybe").tag("maybe")
        Text("No").tag("no")
      }
      .pickerStyle(.segmented)

      HStack {
        Text("Interior appeal")
          .font(.subheadline)
          .foregroundStyle(HomeboardPalette.primaryText)
        Spacer()
        Stepper("\(interiorAppeal)/5", value: $interiorAppeal, in: 1...5)
          .labelsHidden()
        Text("\(interiorAppeal)/5")
          .font(.subheadline.weight(.bold))
          .foregroundStyle(HomeboardPalette.accent)
      }

      Picker("Natural light", selection: $naturalLight) {
        Text("Unknown").tag("unknown")
        Text("Poor").tag("poor")
        Text("Fair").tag("fair")
        Text("Good").tag("good")
        Text("Excellent").tag("excellent")
      }
      .pickerStyle(.menu)
      .tint(HomeboardPalette.accent)

      TextField("Main concern (optional)", text: $mainConcern, axis: .vertical)
        .lineLimit(2...4)
        .font(.subheadline)
        .foregroundStyle(HomeboardPalette.primaryText)
        .padding(12)
        .background(Color.white.opacity(0.055))
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))

      Toggle(
        listing.status == "toured" || listing.status == "applied" ? "I toured this place" : "I opened the exact source",
        isOn: $sourceViewed
      )
        .font(.subheadline)
        .tint(HomeboardPalette.accent)

      Button("Share quick review") {
        appModel.reviewListing(
          id: listing.id,
          tourIntent: tourIntent,
          interiorAppeal: interiorAppeal,
          naturalLight: naturalLight,
          mainConcern: mainConcern,
          sourceViewed: sourceViewed
        )
      }
      .font(.subheadline.weight(.bold))
      .foregroundStyle(Color.black)
      .frame(maxWidth: .infinity)
      .frame(height: 46)
      .background(HomeboardPalette.accent)
      .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
      .buttonStyle(HomeboardAreaButtonStyle())
    }
    .padding(16)
    .sharedSurface(cornerRadius: 20)
  }
}

struct SharedListingDecisionPanel: View {
  let listing: ListingPreview
  @Environment(AppModel.self) private var appModel
  @State private var decisionType = ListingPollType.requestViewing
  @State private var isSubmitting = false
  @State private var error: String?
  @State private var didSaveVote = false

  private var latestDecision: ListingDecisionSummary? {
    listing.openDecision(for: decisionType)
  }

  private var groupMemberCount: Int {
    appModel.board.members.filter { !$0.userId.isEmpty && $0.status != "commute point" }.count
  }

  private var canUseGroupDecision: Bool { groupMemberCount >= 2 }

  private var decisionStatus: String {
    guard let latestDecision else { return "Start together" }
    return "Resolved \(latestDecision.groupResolvedCount)/\(latestDecision.groupRequiredCount)"
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      SharedSectionTitle(title: "Group decision", trailing: decisionStatus)

      Picker("Decision", selection: $decisionType) {
        ForEach(ListingPollType.allCases) { type in Text(type.title).tag(type) }
      }
      .pickerStyle(.segmented)

      Text(decisionType.question)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(HomeboardPalette.primaryText)

      if let decision = latestDecision {
        SharedPollResults(decision: decision)
      } else {
        Text("Tap your response to start. Everyone else answers from Group.")
          .font(.caption)
          .foregroundStyle(HomeboardPalette.secondaryText)
        if let previous = listing.decisions.first(where: { $0.type == decisionType.rawValue && $0.closedAt != nil }) {
          DisclosureGroup("Previous poll · closed") {
            SharedPollResults(decision: previous)
          }
          .font(.caption)
          .foregroundStyle(HomeboardPalette.secondaryText)
          .tint(HomeboardPalette.accent)
        }
      }

      if !canUseGroupDecision {
        Label("Invite another member before deciding", systemImage: "person.badge.plus")
          .font(.caption.weight(.semibold))
          .foregroundStyle(HomeboardPalette.secondaryText)
      }

      SharedPollChoices(selected: latestDecision?.choice(for: appModel.account?.id)) { choice in
        guard !isSubmitting else { return }
        isSubmitting = true
        error = nil
        didSaveVote = false
        Task {
          didSaveVote = await appModel.voteOnListingDecision(id: listing.id, type: decisionType.rawValue, choice: choice)
          if !didSaveVote { error = appModel.boardError ?? "Couldn’t save your vote. Please try again." }
          isSubmitting = false
        }
      }
      .disabled(!canUseGroupDecision)

      if isSubmitting {
        ProgressView("Sharing your vote…").font(.caption).tint(HomeboardPalette.accent)
      } else if let error {
        Text(error).font(.caption).foregroundStyle(HomeboardPalette.danger)
      } else if didSaveVote {
        Label("Vote saved", systemImage: "checkmark.circle.fill")
          .font(.caption).foregroundStyle(HomeboardPalette.success)
      }

      Menu {
        ForEach([
          ("considering", "Considering"),
          ("shortlisted", "Shortlisted"),
          ("viewing", "Viewing"),
          ("applying", "Applying")
        ], id: \.0) { status, label in
          Button(label) {
            appModel.moveListing(id: listing.id, to: status)
          }
        }
      } label: {
        Label("Stage: \(listing.workflowStatus.replacingOccurrences(of: "_", with: " ").capitalized)", systemImage: "arrow.triangle.branch")
          .font(.subheadline.weight(.bold))
          .foregroundStyle(HomeboardPalette.primaryText)
          .frame(maxWidth: .infinity)
          .frame(height: 46)
          .background(Color.white.opacity(0.06))
          .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
      }
    }
    .padding(16)
    .sharedSurface(cornerRadius: 20)
    .disabled(isSubmitting)
    .onChange(of: decisionType) { _, _ in
      error = nil
      didSaveVote = false
    }
  }
}

struct SharedRentSplitPanel: View {
  let split: RentSplitPreview

  private var statusLabel: String {
    switch split.status {
    case "ready": return "Comfortable"
    case "stretch": return "Stretch"
    case "over_budget": return "Over group limit"
    default: return "Needs budgets"
    }
  }

  private var statusColor: Color {
    switch split.status {
    case "ready": return HomeboardPalette.success
    case "stretch": return Color.orange
    case "over_budget": return HomeboardPalette.danger
    default: return HomeboardPalette.accent
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        VStack(alignment: .leading, spacing: 3) {
          Text("Fair rent split")
            .font(.headline)
            .foregroundStyle(HomeboardPalette.primaryText)
          Text("Equal relative burden")
            .font(.caption)
            .foregroundStyle(HomeboardPalette.secondaryText)
        }
        Spacer()
        Text(statusLabel)
          .font(.caption.weight(.bold))
          .foregroundStyle(statusColor)
      }

      if split.shares.isEmpty {
        Text(split.summary)
          .font(.subheadline)
          .foregroundStyle(HomeboardPalette.secondaryText)
          .fixedSize(horizontal: false, vertical: true)
      } else {
        ForEach(split.shares) { share in
          HStack(spacing: 12) {
            SharedAvatar(name: share.name, size: 34)
            VStack(alignment: .leading, spacing: 2) {
              Text(share.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(HomeboardPalette.primaryText)
              Text("\(share.percentOfComfortableBudget)% of their comfortable max")
                .font(.caption)
                .foregroundStyle(HomeboardPalette.secondaryText)
            }
            Spacer()
            Text("$\(share.amount.formatted())")
              .font(.headline.weight(.bold))
              .foregroundStyle(HomeboardPalette.primaryText)
          }
        }

        Text(split.summary)
          .font(.caption)
          .foregroundStyle(HomeboardPalette.secondaryText)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(16)
    .sharedSurface(cornerRadius: 20)
  }
}

struct SharedRatingDimension: Identifiable {
  let id: String
  let label: String

  static let all: [SharedRatingDimension] = [
    .init(id: "value", label: "Value"),
    .init(id: "commute", label: "Commute"),
    .init(id: "space", label: "Space"),
    .init(id: "neighborhood", label: "Area"),
    .init(id: "amenities", label: "Amenities"),
    .init(id: "confidence", label: "Confidence")
  ]

  static let defaultValues = Dictionary(uniqueKeysWithValues: all.map { ($0.id, 3) })

  static func normalized(_ values: [String: Int]) -> [String: Int] {
    Dictionary(uniqueKeysWithValues: all.map { dimension in
      (dimension.id, min(max(values[dimension.id] ?? 3, 1), 5))
    })
  }
}

struct SharedListingRatingsPanel: View {
  let ratings: [ListingDimensionRating]
  let currentUserId: String
  let currentUserName: String
  @Binding var draft: [String: Int]
  let onSave: () -> Void

  private var chartRatings: [ListingDimensionRating] {
    var values = ratings.filter { $0.userId != currentUserId }
    values.append(
      ListingDimensionRating(
        id: "current-draft",
        memberId: "current-draft",
        userId: currentUserId,
        name: currentUserName.isEmpty ? "You" : currentUserName,
        values: SharedRatingDimension.normalized(draft),
        updatedAt: ""
      )
    )
    return values
  }

  private var overlapRead: String {
    guard chartRatings.count > 1 else { return "Waiting for another member’s read" }
    let spreads = SharedRatingDimension.all.map { dimension -> Int in
      let values = chartRatings.map { $0.values[dimension.id] ?? 3 }
      return (values.max() ?? 3) - (values.min() ?? 3)
    }
    let average = Double(spreads.reduce(0, +)) / Double(max(spreads.count, 1))
    if average <= 0.8 { return "Strong group overlap" }
    if average <= 1.6 { return "Mostly aligned, with a few tradeoffs" }
    return "Different reads. Discuss this."
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      SharedSectionTitle(title: "Roommate impressions", trailing: overlapRead)

      Text("Each shape is one person. The closer the shapes overlap, the more similarly the group sees this home.")
        .font(.caption)
        .foregroundStyle(HomeboardPalette.secondaryText)

      SharedRadarChart(ratings: chartRatings)
        .frame(height: 286)

      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 12) {
          ForEach(chartRatings) { rating in
            HStack(spacing: 6) {
              Circle()
                .fill(SharedMemberColors.color(for: rating.userId.isEmpty ? rating.name : rating.userId))
                .frame(width: 8, height: 8)
              Text(rating.userId == currentUserId ? "You" : rating.name)
                .font(.caption2.weight(.bold))
                .foregroundStyle(HomeboardPalette.secondaryText)
            }
          }
        }
      }

      Divider().overlay(Color.white.opacity(0.07))

      ForEach(SharedRatingDimension.all) { dimension in
        HStack(spacing: 10) {
          Text(dimension.label)
            .font(.caption.weight(.semibold))
            .foregroundStyle(HomeboardPalette.primaryText)
            .frame(width: 78, alignment: .leading)

          HStack(spacing: 6) {
            ForEach(1...5, id: \.self) { value in
              Button {
                withAnimation(.snappy(duration: 0.16)) { draft[dimension.id] = value }
              } label: {
                Text("\(value)")
                  .font(.caption2.weight(.bold))
                  .foregroundStyle(draft[dimension.id] == value ? Color.black : HomeboardPalette.secondaryText)
                  .frame(maxWidth: .infinity)
                  .frame(height: 30)
                  .background(draft[dimension.id] == value ? HomeboardPalette.accent : Color.white.opacity(0.055))
                  .clipShape(Circle())
              }
              .buttonStyle(HomeboardAreaButtonStyle())
            }
          }
        }
      }

      Button(action: onSave) {
        Text("Share my read with the group")
          .font(.subheadline.weight(.bold))
          .foregroundStyle(Color.black)
          .frame(maxWidth: .infinity)
          .frame(height: 48)
          .background(HomeboardPalette.accent)
          .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
      }
      .buttonStyle(HomeboardAreaButtonStyle())
    }
    .padding(16)
    .sharedSurface(cornerRadius: 22)
  }
}

struct SharedRadarChart: View {
  let ratings: [ListingDimensionRating]

  var body: some View {
    Canvas { context, size in
      let center = CGPoint(x: size.width / 2, y: size.height / 2)
      let radius = min(size.width, size.height) * 0.34
      let count = SharedRatingDimension.all.count

      for level in 1...5 {
        var grid = Path()
        for index in 0..<count {
          let point = radarPoint(index: index, value: Double(level) / 5, center: center, radius: radius, count: count)
          index == 0 ? grid.move(to: point) : grid.addLine(to: point)
        }
        grid.closeSubpath()
        context.stroke(grid, with: .color(Color.white.opacity(level == 5 ? 0.22 : 0.09)), lineWidth: level == 5 ? 1.2 : 0.8)
      }

      for index in 0..<count {
        var axis = Path()
        axis.move(to: center)
        axis.addLine(to: radarPoint(index: index, value: 1, center: center, radius: radius, count: count))
        context.stroke(axis, with: .color(Color.white.opacity(0.11)), lineWidth: 0.8)

        let labelPoint = radarPoint(index: index, value: 1.23, center: center, radius: radius, count: count)
        let label = Text(SharedRatingDimension.all[index].label)
          .font(.caption2.weight(.bold))
          .foregroundStyle(HomeboardPalette.secondaryText)
        context.draw(label, at: labelPoint, anchor: .center)
      }

      for rating in ratings {
        var polygon = Path()
        for (index, dimension) in SharedRatingDimension.all.enumerated() {
          let value = Double(min(max(rating.values[dimension.id] ?? 3, 1), 5)) / 5
          let point = radarPoint(index: index, value: value, center: center, radius: radius, count: count)
          index == 0 ? polygon.move(to: point) : polygon.addLine(to: point)
        }
        polygon.closeSubpath()
        let color = SharedMemberColors.color(for: rating.userId.isEmpty ? rating.name : rating.userId)
        context.fill(polygon, with: .color(color.opacity(0.16)))
        context.stroke(polygon, with: .color(color.opacity(0.95)), lineWidth: 2.2)
      }
    }
    .accessibilityLabel("Overlapping group rating chart")
  }

  private func radarPoint(
    index: Int,
    value: Double,
    center: CGPoint,
    radius: CGFloat,
    count: Int
  ) -> CGPoint {
    let angle = (-Double.pi / 2) + (Double(index) * 2 * Double.pi / Double(count))
    return CGPoint(
      x: center.x + cos(angle) * radius * value,
      y: center.y + sin(angle) * radius * value
    )
  }
}

struct SharedCapturedListingSummary: View {
  let imported: HomeboardSharedImportStore.PendingImport

  private var sourceLabel: String {
    imported.sourceName ?? URL(string: imported.url)?.host ?? "Safari"
  }

  private var facts: [String] {
    [
      imported.price.map { "$\(Int($0.rounded()).formatted()) / mo" },
      imported.bedrooms.map {
        $0 == 0 ? "Studio" : "\($0.formatted(.number.precision(.fractionLength(0...1)))) bd"
      },
      imported.bathrooms.map {
        "\($0.formatted(.number.precision(.fractionLength(0...1)))) ba"
      },
      imported.squareFeet.map { "\($0.formatted()) sq ft" },
      imported.availableDate.map { "Available \($0)" }
    ]
    .compactMap { $0 }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      if let imageURL = imported.imageURL.flatMap(URL.init(string:)) {
        AsyncImage(url: imageURL) { phase in
          switch phase {
          case .success(let image):
            image
              .resizable()
              .scaledToFill()
          default:
            LinearGradient(
              colors: [
                HomeboardPalette.accent.opacity(0.18),
                HomeboardPalette.surfaceDeep
              ],
              startPoint: .topLeading,
              endPoint: .bottomTrailing
            )
          }
        }
        .frame(height: 128)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
      }

      HStack(spacing: 9) {
        Image(systemName: "safari.fill")
          .foregroundStyle(HomeboardPalette.accent)

        VStack(alignment: .leading, spacing: 2) {
          Text(sourceLabel)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(HomeboardPalette.primaryText)
          Text(
            imported.extractionConfidence == "high"
              ? "Listing facts captured"
              : "Source captured · confirm missing facts"
          )
          .font(.caption)
          .foregroundStyle(HomeboardPalette.secondaryText)
        }

        Spacer()

        Image(systemName: "checkmark.circle.fill")
          .foregroundStyle(HomeboardPalette.success)
      }

      if !facts.isEmpty {
        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 84), spacing: 7)],
          alignment: .leading,
          spacing: 7
        ) {
          ForEach(facts, id: \.self) { fact in
            Text(fact)
              .font(.caption.weight(.bold))
              .foregroundStyle(HomeboardPalette.primaryText)
              .padding(.horizontal, 9)
              .frame(height: 30)
              .frame(maxWidth: .infinity)
              .background(Color.white.opacity(0.055))
              .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
          }
        }
      }
    }
    .padding(14)
    .sharedSurface(cornerRadius: 19)
  }
}

struct AddSharedListingSheet: View {
  @Environment(AppModel.self) private var appModel
  @Environment(\.dismiss) private var dismiss
  @State private var title = ""
  @State private var unit = ""
  @State private var location = ""
  @State private var price = ""
  @State private var bedrooms = ""
  @State private var bathrooms = ""
  @State private var summary = ""
  @State private var note = ""
  @State private var sourceURL: String
  @State private var photoURL: String
  @State private var isSaving = false
  @State private var isInspectingLink = false
  @State private var showsCaptureGuide = false
  @State private var importPreview: ListingImportPreviewResponse?
  @State private var importError: String?
  @State private var saveError: String? = nil
  private let initialImport: HomeboardSharedImportStore.PendingImport?
  private let importedAmenities: [String]
  private let importedModelInsights: [HomeboardListingInsight]

  init(initialImport: HomeboardSharedImportStore.PendingImport? = nil) {
    self.initialImport = initialImport
    importedAmenities = initialImport?.amenities ?? []
    importedModelInsights = initialImport?.modelInsights ?? []
    let formattedNumber: (Double?) -> String = { value in
      guard let value else { return "" }
      return value.rounded() == value
        ? String(Int(value))
        : String(format: "%.1f", value)
    }

    _title = State(initialValue: initialImport?.address ?? initialImport?.pageTitle ?? "")
    _unit = State(initialValue: initialImport?.unit ?? "")
    _location = State(initialValue: initialImport?.neighborhood ?? initialImport?.city ?? "")
    _price = State(initialValue: initialImport?.price.map { "$\(Int($0.rounded())) / month" } ?? "")
    _bedrooms = State(initialValue: formattedNumber(initialImport?.bedrooms))
    _bathrooms = State(initialValue: formattedNumber(initialImport?.bathrooms))
    _summary = State(initialValue: initialImport?.summary ?? "")
    _sourceURL = State(initialValue: initialImport?.canonicalURL ?? initialImport?.url ?? "")
    _photoURL = State(initialValue: initialImport?.imageURL ?? "")
  }

  private var hasRequiredFacts: Bool {
    !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && numericValue(price) != nil
      && Double(bedrooms) != nil
      && Double(bathrooms) != nil
  }

  var body: some View {
    NavigationStack {
      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 18) {
          SharedPageHeader(
            eyebrow: initialImport == nil ? "Shared listing" : "Collected from Safari",
            title: initialImport == nil ? "Review this rental" : "Save this rental",
            subtitle: initialImport == nil
              ? "Confirm the core facts Homeboard received from the original listing page."
              : "Homeboard brought over everything the source exposed. Confirm only what is still missing."
          )

          if let initialImport {
            SharedCapturedListingSummary(imported: initialImport)

            Button {
              showsCaptureGuide = true
            } label: {
              HStack(spacing: 9) {
                Image(systemName: "info.circle")
                  .foregroundStyle(HomeboardPalette.accent)
                Text("How Homeboard captured these details")
                  .font(.caption.weight(.semibold))
                  .foregroundStyle(HomeboardPalette.secondaryText)
                Spacer()
                Image(systemName: "chevron.right")
                  .font(.caption2.weight(.bold))
                  .foregroundStyle(HomeboardPalette.tertiaryText)
              }
              .padding(.horizontal, 13)
              .frame(height: 42)
              .sharedSurface(cornerRadius: 14)
            }
            .buttonStyle(HomeboardAreaButtonStyle())
          }

          SharedField(title: "Exact street address", prompt: "219 Kent Ave", text: $title)
            .accessibilityIdentifier("homeboard.listing.field.title")

          HStack(spacing: 10) {
            SharedField(title: "Unit (optional)", prompt: "3B", text: $unit)
            SharedField(title: "Price", prompt: "$4,800 / month", text: $price)
            .accessibilityIdentifier("homeboard.listing.field.price")
          }

          SharedField(title: "Neighborhood", prompt: "Williamsburg", text: $location)

          HStack(spacing: 10) {
            SharedField(title: "Beds", prompt: "3", text: $bedrooms, keyboard: .decimalPad)
            .accessibilityIdentifier("homeboard.listing.field.bedrooms")
            SharedField(title: "Baths", prompt: "2", text: $bathrooms, keyboard: .decimalPad)
            .accessibilityIdentifier("homeboard.listing.field.bathrooms")
          }

          if !importedAmenities.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
              Text("Good things found")
                .font(.caption.weight(.bold))
                .foregroundStyle(HomeboardPalette.secondaryText)
              Text(importedAmenities.prefix(8).map { "• \($0.capitalized)" }.joined(separator: "   "))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(HomeboardPalette.accent)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(13)
            .sharedSurface(cornerRadius: 14)
          }

          let groundedInsights = importedModelInsights.filter { $0.confidence >= 0.55 }
          if !groundedInsights.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
              Text("Details Homeboard noticed")
                .font(.caption.weight(.bold))
                .foregroundStyle(HomeboardPalette.secondaryText)
              Text(
                groundedInsights.prefix(4).map {
                  "• \($0.label)"
                }.joined(separator: "   ")
              )
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(HomeboardPalette.accent)
              .fixedSize(horizontal: false, vertical: true)
            }
            .padding(13)
            .sharedSurface(cornerRadius: 14)
          }

          HStack(spacing: 10) {
            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
              .foregroundStyle(HomeboardPalette.accent)
            VStack(alignment: .leading, spacing: 2) {
              Text("Group commutes are calculated for you")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(HomeboardPalette.primaryText)
              Text("Homeboard compares this address against each member's saved destination.")
                .font(.caption)
                .foregroundStyle(HomeboardPalette.secondaryText)
            }
          }
          .padding(13)
          .sharedSurface(cornerRadius: 14)
          VStack(alignment: .leading, spacing: 10) {
            SharedField(title: "Listing link (optional)", prompt: "Add one only if a page exists", text: $sourceURL, keyboard: .URL)
              .accessibilityIdentifier("homeboard.listing.url")

            if !sourceURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
              Button {
                inspectListingLink()
              } label: {
                HStack(spacing: 8) {
                  if isInspectingLink {
                    ProgressView()
                      .tint(HomeboardPalette.accent)
                  } else {
                    Image(systemName: "link.badge.plus")
                  }
                  Text(isInspectingLink ? "Checking link…" : "Confirm link and prefill")
                  Spacer()
                  Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(HomeboardPalette.accent)
                .padding(13)
                .sharedSurface(cornerRadius: 14)
              }
              .buttonStyle(HomeboardAreaButtonStyle())
              .disabled(isInspectingLink)
              .accessibilityIdentifier("homeboard.listing.prefill")
            }

            if let preview = importPreview {
              VStack(alignment: .leading, spacing: 6) {
                Label("\(preview.provider) link ready", systemImage: "checkmark.circle.fill")
                  .font(.subheadline.weight(.semibold))
                  .foregroundStyle(HomeboardPalette.success)

                Text(preview.notice)
                  .font(.caption)
                  .foregroundStyle(HomeboardPalette.secondaryText)

                if !preview.missingEssentialFields.isEmpty {
                  Text("Confirm before saving: \(preview.missingEssentialFields.joined(separator: ", ")).")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.orange)
                }
              }
              .padding(13)
              .background(HomeboardPalette.success.opacity(0.08))
              .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if let importError {
              Text(importError)
                .font(.caption)
                .foregroundStyle(HomeboardPalette.danger)
            }
          }
          SharedField(title: "Why it is still alive", prompt: "Good train access and light; layout needs checking.", text: $summary, isMultiline: true)
          SharedField(title: "Shared note", prompt: "What should roommates know before reacting?", text: $note, isMultiline: true)

          Button {
            Task {
              isSaving = true
              let coordinate = await resolveListingCoordinate()
              saveError = nil
              appModel.boardError = nil
              appModel.addManualListing(
                title: title,
                location: location,
                priceLine: price,
                commuteLine: "See comparison map",
                summary: summary,
                fitLabel: "Group contender",
                sourceURL: sourceURL,
                groupNote: note,
                photoURL: photoURL,
                unit: unit,
                bedrooms: bedrooms,
                bathrooms: bathrooms,
                squareFeet: initialImport?.squareFeet,
                availableDate: initialImport?.availableDate,
                amenities: importedAmenities,
                modelInsights: importedModelInsights,
                address: title,
                latitude: coordinate?.latitude,
                longitude: coordinate?.longitude
              )
              isSaving = false
              if let err = appModel.boardError {
                saveError = err
                appModel.boardError = nil
              } else {
                appModel.resolvePendingSharedListingImport()
                dismiss()
              }
            }
          } label: {
            HStack(spacing: 9) {
              if isSaving { ProgressView().tint(.black) }
              Text(isSaving ? "Saving…" : "Add to the group shortlist")
            }
              .font(.headline.weight(.bold))
              .foregroundStyle(Color.black)
              .frame(maxWidth: .infinity)
              .frame(height: 54)
              .background(HomeboardPalette.accent)
              .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
          }
          .buttonStyle(HomeboardAreaButtonStyle())
          .disabled(!hasRequiredFacts || isSaving)
          .accessibilityIdentifier("homeboard.listing.save")
          .opacity(hasRequiredFacts ? 1 : 0.55)

          if !hasRequiredFacts {
            Text("An address, rent, bedroom count, and bathroom count are required before this listing can be saved.")
              .font(.caption)
              .foregroundStyle(HomeboardPalette.secondaryText)
          }

          if let error = saveError {
            Text(error)
              .font(.footnote)
              .foregroundStyle(HomeboardPalette.danger)
          }
        }
        .padding(18)
        .padding(.bottom, 30)
      }
      .background(WorkspaceBackgroundView())
      .onAppear {
        saveError = nil
      }
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Cancel") { dismiss() }
            .foregroundStyle(HomeboardPalette.accent)
        }
        ToolbarItemGroup(placement: .keyboard) {
          Spacer()
          Button("Done") {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
          }
        }
      }
      .toolbarBackground(HomeboardPalette.background, for: .navigationBar)
      .toolbarBackground(.visible, for: .navigationBar)
      .sheet(isPresented: $showsCaptureGuide) {
        SharedSafariSaveGuideSheet()
          .presentationDetents([.large])
          .presentationDragIndicator(.visible)
          .presentationBackground(HomeboardPalette.background)
      }
      .onChange(of: sourceURL) {
        importPreview = nil
        importError = nil
      }
    }
  }

  private func inspectListingLink() {
    let value = sourceURL.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else { return }
    isInspectingLink = true
    importError = nil
    Task {
      do {
        let preview = try await appModel.previewExternalListing(
          url: value,
          address: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : title,
          unit: unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : unit,
          price: numericValue(price),
          bedrooms: Double(bedrooms),
          bathrooms: Double(bathrooms)
        )
        sourceURL = preview.normalizedUrl
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let suggestedAddress = preview.suggestedAddress {
          title = suggestedAddress
        }
        if unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let suggestedUnit = preview.suggestedUnit {
          unit = suggestedUnit
        }
        importPreview = preview
      } catch {
        importError = error.localizedDescription
      }
      isInspectingLink = false
    }
  }

  private func numericValue(_ input: String) -> Double? {
    Double(input.filter { $0.isNumber || $0 == "." })
  }

  private func resolveListingCoordinate() async -> CLLocationCoordinate2D? {
    #if DEBUG
    if UITestFixtureState.enabled { return nil }
    #endif
    if let latitude = initialImport?.latitude,
       let longitude = initialImport?.longitude,
       (-90...90).contains(latitude),
       (-180...180).contains(longitude) {
      return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    let query = [title, location, appModel.board.city]
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
      .joined(separator: ", ")
    guard !query.isEmpty else { return nil }
    let request = MKLocalSearch.Request()
    request.naturalLanguageQuery = query
    return try? await MKLocalSearch(request: request).start().mapItems.first?.placemark.coordinate
  }
}

struct SharedComparisonSheet: View {
  let listings: [ListingPreview]
  @Environment(AppModel.self) private var appModel
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(alignment: .top, spacing: 12) {
          ForEach(listings) { listing in
            VStack(alignment: .leading, spacing: 13) {
              SharedListingArtwork(listing: listing, height: 150, cornerRadius: 16)

              if let offer = listing.activeOffer {
                SharedActiveOfferBanner(offer: offer, compact: true)
              }

              Text(listing.priceLine)
                .font(.title3.weight(.bold))
                .foregroundStyle(HomeboardPalette.primaryText)

              Text(listing.title)
                .font(.headline)
                .foregroundStyle(HomeboardPalette.primaryText)
                .lineLimit(2)

              Label(sharedCommuteSummary(listing, appModel: appModel), systemImage: "tram.fill")
                .font(.caption)
                .foregroundStyle(HomeboardPalette.accent)

              Text(listing.summary)
                .font(.subheadline)
                .foregroundStyle(HomeboardPalette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

              if !listing.openRisks.isEmpty {
                Text("Watch: \(listing.openRisks[0])")
                  .font(.caption)
                  .foregroundStyle(HomeboardPalette.danger)
                  .fixedSize(horizontal: false, vertical: true)
              }
            }
            .frame(width: 250, alignment: .topLeading)
            .padding(14)
            .sharedSurface(cornerRadius: 20)
          }
        }
        .padding(16)
      }
      .background(WorkspaceBackgroundView())
      .navigationTitle("Side by side")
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

}

