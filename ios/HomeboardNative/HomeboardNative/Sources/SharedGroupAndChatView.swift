import Foundation
import MapKit
import PhotosUI
import SafariServices
import SwiftUI
import UIKit


struct SharedGroupView: View {
  @Environment(AppModel.self) private var appModel
  @State private var copiedInvite = false
  @State private var selectedMember: MemberPreferenceCard?
  @State private var selectedCommutePoint: MemberPreferenceCard?
  @State private var showsAddCommutePoint = false
  @State private var showsInviteMember = false
  @AppStorage("homeboard.guide.commute-points.dismissed") private var commutePointGuideDismissed = false

  private var pendingInvites: [BoardInvitationSummary] {
    appModel.board.invitations.filter { $0.status == "pending" }
  }

  private var isCurrentUserOwner: Bool {
    guard let userId = appModel.account?.id else { return false }
    return appModel.board.members.first(where: { $0.userId == userId })?.role == "owner"
  }

  private var people: [MemberPreferenceCard] {
    appModel.board.members.filter { $0.status != "commute point" }
  }

  private var commutePoints: [MemberPreferenceCard] {
    appModel.board.members.filter { $0.status == "commute point" }
  }

  var body: some View {
    ZStack {
      WorkspaceBackgroundView()

      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 18) {
          SharedPageHeader(
            eyebrow: "\(people.count) member\(people.count == 1 ? "" : "s")",
            title: "One search, seen together",
            subtitle: "Budgets, commutes, and red lines stay attached to the people who care about them."
          ) {
            if isCurrentUserOwner {
              Button {
                showsInviteMember = true
              } label: {
                Image(systemName: "person.badge.plus")
                  .font(.headline.weight(.bold))
                  .foregroundStyle(Color.black)
                  .frame(width: 42, height: 42)
                  .background(HomeboardPalette.accent)
                  .clipShape(Circle())
              }
              .buttonStyle(HomeboardAreaButtonStyle())
            }
          }

          if isCurrentUserOwner {
            SharedInviteCard(
              board: appModel.board,
              copied: copiedInvite,
              onCopy: {
                UIPasteboard.general.string = HomeboardConfig.publicWebBaseURL
                  .appending(path: "invite/\(appModel.board.inviteCode)")
                  .absoluteString
                copiedInvite = true
              },
              onInvite: { showsInviteMember = true },
              onAddCommutePoint: { showsAddCommutePoint = true }
            )
          }

          if !commutePointGuideDismissed {
            SharedCommutePointTutorialCard {
              commutePointGuideDismissed = true
            }
          }

          VStack(alignment: .leading, spacing: 12) {
            SharedSectionTitle(title: "People", trailing: "Tap to see preferences")

            if people.isEmpty {
              SharedInlineEmpty(
                icon: "person.2",
                title: "No profiles yet",
                message: "Invite the first person so the board has someone to optimize for."
              )
            } else {
              ForEach(people) { member in
                HStack {
                  Button { selectedMember = member } label: { SharedMemberRow(member: member) }
                    .buttonStyle(HomeboardAreaButtonStyle())
                  BoardSafetyMenu(kind: "member", id: member.userId, author: member.userId)
                }
              }
            }
          }


          if isCurrentUserOwner || !commutePoints.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
              SharedSectionTitle(
                title: "Additional commute points",
                trailing: commutePoints.isEmpty ? nil : "\(commutePoints.count)"
              )

              if commutePoints.isEmpty {
                Button {
                  showsAddCommutePoint = true
                } label: {
                  Label("Add a commute point", systemImage: "mappin.and.ellipse")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(HomeboardPalette.buttonText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(HomeboardPalette.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(HomeboardAreaButtonStyle())
              } else {
                ForEach(commutePoints) { point in
                  Button {
                    selectedCommutePoint = point
                  } label: {
                    SharedCommutePointRow(point: point)
                  }
                  .buttonStyle(HomeboardAreaButtonStyle())
                }

                if isCurrentUserOwner {
                  Button {
                    showsAddCommutePoint = true
                  } label: {
                    Label("Add another commute point", systemImage: "plus.circle.fill")
                      .font(.subheadline.weight(.bold))
                      .foregroundStyle(HomeboardPalette.accent)
                      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                      .contentShape(Rectangle())
                  }
                  .buttonStyle(HomeboardAreaButtonStyle())
                }
              }
            }
          }

          if isCurrentUserOwner && !pendingInvites.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
              SharedSectionTitle(title: "Pending invites", trailing: "\(pendingInvites.count)")

              ForEach(pendingInvites) { invitation in
                HStack(spacing: 12) {
                  Image(systemName: "link.badge.plus")
                    .foregroundStyle(HomeboardPalette.accent)

                  VStack(alignment: .leading, spacing: 3) {
                    Text("Single-use invite link")
                      .font(.subheadline.weight(.semibold))
                      .foregroundStyle(HomeboardPalette.primaryText)
                      .lineLimit(1)
                    Text("Waiting to join")
                      .font(.caption)
                      .foregroundStyle(HomeboardPalette.secondaryText)
                  }

                  Spacer()

                  Button("Cancel", role: .destructive) {
                    appModel.revokeInvite(invitation)
                  }
                  .font(.caption.weight(.bold))
                }
                .padding(14)
                .sharedSurface(cornerRadius: 16)
              }
            }
          }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 38)
      }
      .refreshable {
        await appModel.refreshCurrentBoard()
      }
    }
    .toolbar(.hidden, for: .navigationBar)
    .sheet(item: $selectedMember) { member in
      SharedMemberDetailSheet(member: member)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .sheet(item: $selectedCommutePoint) { point in
      SharedCommutePointDetailSheet(point: point)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .sheet(isPresented: $showsAddCommutePoint) {
      AddSharedCommutePointSheet()
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .sheet(isPresented: $showsInviteMember) {
      InviteSharedMemberSheet()
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
  }
}

struct SharedUpdatesView: View {
  @Environment(AppModel.self) private var appModel
  @Environment(\.dismiss) private var dismiss
  var showsBackButton = false
  @State private var updateDraft = ""
  @State private var showsSettings = false
  @State private var reportTarget: BoardMessage?
  @State private var blockTarget: BoardMessage?
  @State private var updatesGuideStep = 0
  @FocusState private var updateFieldFocused: Bool
  @AppStorage("homeboard.guide.updates.dismissed") private var updatesGuideDismissed = false

  private var visibleBoardMessages: [BoardMessage] {
    appModel.visibleBoardMessages
  }

  private var timeline: [SharedTimelineItem] {
    var seenIDs = Set<String>()
    var items: [SharedTimelineItem] = []
    for (index, msg) in visibleBoardMessages.filter({ $0.role == "user" }).enumerated() {
      var itemID = "message-\(msg.id)"
      if seenIDs.contains(itemID) {
        itemID = "message-\(msg.id)-\(index)"
      }
      seenIDs.insert(itemID)
      items.append(
        SharedTimelineItem(
          id: itemID,
          author: msg.authorName?.isEmpty == false ? msg.authorName! : "Member",
          content: msg.content
        )
      )
    }
    return items
  }

  var body: some View {
    @Bindable var appModel = appModel

    ZStack {
      WorkspaceBackgroundView()

      ScrollViewReader { scrollProxy in
        ScrollView(.vertical, showsIndicators: false) {
          LazyVStack(alignment: .leading, spacing: 14) {
            SharedPageHeader(
              eyebrow: "Shared space",
              title: "Group",
              subtitle: "One conversation. Every decision answered together."
            ) {
              HStack(spacing: 8) {
                if showsBackButton {
                  Button {
                    dismiss()
                  } label: {
                    Image(systemName: "chevron.left")
                      .font(.subheadline.weight(.bold))
                      .foregroundStyle(HomeboardPalette.primaryText)
                      .frame(width: 40, height: 40)
                      .background(Color.white.opacity(0.06))
                      .clipShape(Circle())
                  }
                  .buttonStyle(HomeboardAreaButtonStyle())
                  .accessibilityLabel("Back to Group")
                }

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
                .accessibilityIdentifier("homeboard.settings.open")
              }
            }

            SharedDecisionHub()
              .sharedCoachmarkTarget("updates-decisions")
              .id("updates-guide-decisions")

            SharedSectionTitle(
              title: "Conversation",
              trailing: visibleBoardMessages.isEmpty ? "No messages yet" : "\(visibleBoardMessages.count) message\(visibleBoardMessages.count == 1 ? "" : "s")"
            )

            if appModel.isBoardLoading && visibleBoardMessages.isEmpty {
              VStack(spacing: 12) {
                ForEach(0..<3, id: \.self) { _ in
                  HStack(alignment: .top, spacing: 12) {
                    HomeboardSkeletonBlock(width: 38, height: 38, cornerRadius: 19)
                    VStack(alignment: .leading, spacing: 8) {
                      HomeboardSkeletonBlock(width: 112, height: 12, cornerRadius: 5)
                      HomeboardSkeletonBlock(height: 13, cornerRadius: 5)
                      HomeboardSkeletonBlock(width: 196, height: 13, cornerRadius: 5)
                    }
                  }
                  .padding(14)
                  .sharedSurface(cornerRadius: 18)
                }
              }
            } else if visibleBoardMessages.isEmpty {
              SharedInlineEmpty(
                icon: "bubble.left.and.bubble.right",
                title: "Start the group conversation",
                message: "Send the first message so everyone starts with the same context."
              )
            } else {
              ForEach(visibleBoardMessages) { msg in
                chatMessage(msg, scrollProxy: scrollProxy)
                  .id("message-\(msg.id)")
              }
            }

            Color.clear
              .frame(height: 1)
              .id("chat-bottom-anchor")

          }
          .padding(.horizontal, 16)
          .padding(.top, 14)
          .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .vertical)
        .scrollDismissesKeyboard(.interactively)
        .refreshable {
          await appModel.refreshCurrentBoard()
        }
        .task {
          try? await Task.sleep(nanoseconds: 180_000_000)
          guard updatesGuideDismissed || updatesGuideStep > 0 else { return }
          scrollProxy.scrollTo("chat-bottom-anchor", anchor: .bottom)
        }
        .onChange(of: updatesGuideDismissed) { _, isDismissed in
          guard !isDismissed else { return }
          withAnimation(.easeInOut(duration: 0.3)) {
            updatesGuideStep = 0
            scrollProxy.scrollTo("updates-guide-decisions", anchor: .top)
          }
        }
        .onChange(of: visibleBoardMessages.count) { _, _ in
          withAnimation(.easeOut(duration: 0.25)) {
            scrollProxy.scrollTo("chat-bottom-anchor", anchor: .bottom)
          }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
          withAnimation(.easeOut(duration: 0.25)) {
            scrollProxy.scrollTo("chat-bottom-anchor", anchor: .bottom)
          }
        }
      }
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      VStack(alignment: .leading, spacing: 7) {
        if let replyID = appModel.replyToBoardMessageId,
           visibleBoardMessages.contains(where: { $0.id == replyID }) {
          replyComposerChip(replyID: replyID)
        }

        if let error = appModel.boardError {
          Text(error)
            .accessibilityIdentifier("homeboard.chat.boardError")
            .font(.caption.weight(.semibold))
            .foregroundStyle(HomeboardPalette.danger)
            .fixedSize(horizontal: false, vertical: true)
        }

        HStack(alignment: .center, spacing: 10) {
          TextField("Message your roommates...", text: $updateDraft)
          .accessibilityIdentifier("homeboard.chat.field")
          .focused($updateFieldFocused)
          .submitLabel(.send)
          .onSubmit(submitUpdate)
          .onChange(of: updateDraft) { _, newValue in
            if newValue.contains("\n") {
              updateDraft = newValue.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
              submitUpdate()
            }
          }
          .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
              Spacer()
              Button("Done") {
                updateFieldFocused = false
              }
            }
          }
          .font(.subheadline)
          .foregroundStyle(HomeboardPalette.primaryText)
          .padding(.horizontal, 15)
          .padding(.vertical, 13)
          .background(Color.white.opacity(0.07))
          .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))

          Button {
            submitUpdate()
          } label: {
            Group {
              if appModel.isPostingBoardUpdate {
                ProgressView()
                  .tint(Color.black)
              } else {
                Image(systemName: "arrow.up")
                  .font(.headline.weight(.bold))
                  .foregroundStyle(Color.black)
              }
            }
            .frame(width: 48, height: 48)
            .background(HomeboardPalette.accent)
            .clipShape(Circle())
          }
          .buttonStyle(HomeboardAreaButtonStyle())
          .accessibilityLabel("Send group message")
          .accessibilityIdentifier("homeboard.chat.send")
          .disabled(
            updateDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              || appModel.isPostingBoardUpdate
          )
          .opacity(
            updateDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1
          )
        }
      }
      .padding(.horizontal, 14)
      .padding(.top, 10)
      .padding(.bottom, 8)
      .background(.ultraThinMaterial)
      .sharedCoachmarkTarget("updates-composer")
    }
    .toolbar(.hidden, for: .navigationBar)
    .sheet(isPresented: $showsSettings) {
      SharedSettingsSheet()
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .sheet(item: $reportTarget) { message in
      SharedReportMessageSheet(message: message)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .confirmationDialog(
      "Block \(blockTarget?.authorName ?? "this member")?",
      isPresented: Binding(
        get: { blockTarget != nil },
        set: { if !$0 { blockTarget = nil } }
      ),
      titleVisibility: .visible
    ) {
      if let message = blockTarget {
        Button("Block \(message.authorName ?? "member")", role: .destructive) {
          blockTarget = nil
          Task { await appModel.blockUser(from: message) }
        }
      }
      Button("Cancel", role: .cancel) { blockTarget = nil }
    } message: {
      Text("You will no longer see messages from \(blockTarget?.authorName ?? "this member"). They will not be told. You can unblock in Settings.")
    }
    .overlayPreferenceValue(SharedCoachmarkAnchorKey.self) { anchors in
      if !updatesGuideDismissed, updatesGuideStep == 0 {
        SharedCoachmarkOverlay(
          target: anchors["updates-decisions"],
          title: "Turn discussion into a decision",
          message: "Use this area when the group needs a clear answer, not another loose message. Start a decision and track who has responded.",
          targetLabel: "GROUP DECISIONS",
          actionLabel: "Next: Messages",
          stepLabel: "1 of 2",
          onClose: { updatesGuideDismissed = true },
          onDismiss: {
            withAnimation(.easeInOut(duration: 0.25)) {
              updatesGuideStep = 1
            }
          }
        )
      } else if !updatesGuideDismissed {
        SharedCoachmarkOverlay(
          target: anchors["updates-composer"],
          title: "Message the roommates",
          message: "Use the composer for discussion, listing links, and replies. Long-press any message to reply in context; keep money and application documents in Finance.",
          targetLabel: "MESSAGE THE GROUP",
          actionLabel: "Done",
          stepLabel: "2 of 2",
          onClose: { updatesGuideDismissed = true },
          onDismiss: { updatesGuideDismissed = true }
        )
      }
    }
  }

  private func submitUpdate() {
    let message = updateDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !message.isEmpty, !appModel.isPostingBoardUpdate else { return }

    updateDraft = ""
    updateFieldFocused = false

    if appModel.replyToBoardMessageId != nil {
      appModel.boardMessageDraft = message
      Task {
        await appModel.sendBoardMessage()
        if !appModel.boardMessageDraft.isEmpty, updateDraft.isEmpty {
          updateDraft = appModel.boardMessageDraft
          updateFieldFocused = true
        }
      }
      return
    }

    Task {
      let posted = await appModel.addBoardUpdate(message)
      if !posted {
        updateDraft = message
        updateFieldFocused = true
      }
    }
  }

  @ViewBuilder
  private func chatMessage(_ message: BoardMessage, scrollProxy: ScrollViewProxy) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      if let replyID = message.replyToMessageId {
        chatReplyQuote(replyID: replyID, replyingMessageID: message.id, scrollProxy: scrollProxy)
      }

      SharedTimelineRow(
        item: SharedTimelineItem(
          id: "message-\(message.id)",
          author: message.authorName?.isEmpty == false ? message.authorName! : "Member",
          content: message.content
        )
      )
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("homeboard.chat.user.\(message.id)")
    }
    .contextMenu {
      Button {
        appModel.beginChatReply(to: message)
        updateFieldFocused = true
      } label: {
        Label("Reply", systemImage: "arrowshape.turn.up.left")
      }

      if appModel.canModerateMessage(message) {
        Button {
          reportTarget = message
        } label: {
          Label("Report message", systemImage: "exclamationmark.bubble")
        }
        .accessibilityLabel("Report message from \(message.authorName ?? "member")")
        .accessibilityIdentifier("homeboard.chat.report")

        Button(role: .destructive) {
          blockTarget = message
        } label: {
          Label("Block \(message.authorName ?? "member")", systemImage: "person.crop.circle.badge.xmark")
        }
        .accessibilityLabel("Block \(message.authorName ?? "member")")
        .accessibilityIdentifier("homeboard.chat.block")
      }
    }
  }

  private func chatReplyQuote(
    replyID: String,
    replyingMessageID: String,
    scrollProxy: ScrollViewProxy
  ) -> some View {
    let original = visibleBoardMessages.first(where: { $0.id == replyID })
    return Button {
      guard original != nil else { return }
      withAnimation(.easeOut(duration: 0.25)) {
        scrollProxy.scrollTo("message-\(replyID)", anchor: .center)
      }
    } label: {
      HStack(alignment: .top, spacing: 9) {
        RoundedRectangle(cornerRadius: 2)
          .fill(HomeboardPalette.accent)
          .frame(width: 3)

        VStack(alignment: .leading, spacing: 2) {
          Text(original.map(replyAuthorName) ?? "Original message unavailable")
            .font(.caption.weight(.bold))
            .foregroundStyle(HomeboardPalette.accent)

          if let original {
            Text(replyPreviewText(original))
              .font(.caption)
              .foregroundStyle(HomeboardPalette.secondaryText)
              .lineLimit(2)
          }
        }

        Spacer(minLength: 4)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 9)
      .background(Color.white.opacity(0.05))
      .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
    .buttonStyle(HomeboardAreaButtonStyle())
    .disabled(original == nil)
    .accessibilityIdentifier("homeboard.chat.quote.\(replyingMessageID)")
    .accessibilityHint(original == nil ? "The original message is no longer available" : "Scrolls to the original message")
  }

  private func replyComposerChip(replyID: String) -> some View {
    let target = visibleBoardMessages.first(where: { $0.id == replyID })
    return HStack(spacing: 9) {
      Image(systemName: "arrowshape.turn.up.left.fill")
        .font(.caption.weight(.bold))
        .foregroundStyle(HomeboardPalette.accent)

      VStack(alignment: .leading, spacing: 2) {
        Text(target.map { "Replying to \(replyAuthorName($0))" } ?? "Original message unavailable")
          .font(.caption.weight(.bold))
          .foregroundStyle(HomeboardPalette.primaryText)
        if let target {
          Text(replyPreviewText(target))
            .font(.caption2)
            .foregroundStyle(HomeboardPalette.secondaryText)
            .lineLimit(1)
        }
      }

      Spacer(minLength: 4)

      Button {
        appModel.cancelChatReply()
      } label: {
        Image(systemName: "xmark")
          .font(.caption.weight(.bold))
          .foregroundStyle(HomeboardPalette.secondaryText)
          .frame(width: 28, height: 28)
      }
      .buttonStyle(HomeboardAreaButtonStyle())
      .accessibilityLabel("Cancel reply")
      .accessibilityIdentifier("homeboard.chat.reply-cancel")
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 9)
    .background(Color.white.opacity(0.07))
    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("homeboard.chat.reply-chip")
  }

  private func replyAuthorName(_ message: BoardMessage) -> String {
    return message.authorName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
      ? message.authorName!
      : "Member"
  }

  private func replyPreviewText(_ message: BoardMessage) -> String {
    return message.content
      .split(whereSeparator: { $0.isNewline })
      .first
      .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
      .flatMap { $0.isEmpty ? nil : $0 }
      ?? "Message"
  }
}

// MARK: - Group decisions

enum SharedDecisionDestination: Identifiable {
  case poll
  case vote(String, ListingPollType)

  var id: String {
    switch self {
    case .poll: return "poll"
    case .vote(let listingID, let type): return "vote-\(listingID)-\(type.rawValue)"
    }
  }
}

struct SharedOpenListingPoll: Identifiable {
  let listing: ListingPreview
  let type: ListingPollType
  let decision: ListingDecisionSummary
  var id: String { decision.id }
}

struct SharedDecisionHub: View {
  @Environment(AppModel.self) private var appModel
  @State private var destination: SharedDecisionDestination?
  @State private var showsAll = false

  private var polls: [SharedOpenListingPoll] {
    appModel.board.shortlist.flatMap { listing in
      ListingPollType.allCases.compactMap { type in
        listing.openDecision(for: type).map {
          SharedOpenListingPoll(listing: listing, type: type, decision: $0)
        }
      }
    }
  }

  private var pendingCount: Int { polls.filter { !$0.decision.isGroupResolved }.count }

  private var statusLine: String {
    if polls.isEmpty { return "None yet" }
    if pendingCount == 0 { return "All responded" }
    return "\(pendingCount) waiting"
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      SharedSectionTitle(title: "Group decisions", trailing: statusLine)

      actions

      if polls.isEmpty {
        Text("Turn a saved place into one clear question everyone answers.")
          .font(.subheadline)
          .foregroundStyle(HomeboardPalette.secondaryText)
      } else {
        ForEach(Array(polls.prefix(showsAll ? polls.count : 3))) { poll in
          Button {
            destination = .vote(poll.listing.id, poll.type)
          } label: {
            HStack(spacing: 12) {
              Image(systemName: "chart.bar.xaxis")
                .foregroundStyle(HomeboardPalette.accent)
              VStack(alignment: .leading, spacing: 4) {
                Text(poll.type.question)
                  .font(.subheadline.weight(.semibold))
                  .foregroundStyle(HomeboardPalette.primaryText)
                Text(poll.listing.title)
                  .font(.caption)
                  .foregroundStyle(HomeboardPalette.secondaryText)
                  .lineLimit(1)
                Text("Resolved \(poll.decision.groupResolvedCount)/\(poll.decision.groupRequiredCount)")
                  .font(.caption2.weight(.medium))
                  .foregroundStyle(HomeboardPalette.accent)
                Text(waitingLine(for: poll.decision))
                  .font(.caption2)
                  .foregroundStyle(HomeboardPalette.secondaryText)
                  .lineLimit(1)
              }
              Spacer(minLength: 0)
              Image(systemName: poll.decision.isGroupResolved ? "checkmark.circle.fill" : "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(poll.decision.isGroupResolved ? HomeboardPalette.success : HomeboardPalette.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
          }
          .buttonStyle(HomeboardAreaButtonStyle())
        }

        if polls.count > 3 {
          Button(showsAll ? "Show less" : "Show all \(polls.count) decisions") { showsAll.toggle() }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(HomeboardPalette.accent)
            .frame(maxWidth: .infinity, minHeight: 44)
            .buttonStyle(HomeboardAreaButtonStyle())
        }
      }
    }
    .padding(16)
    .sharedSurface(cornerRadius: 20)
    .sheet(item: $destination) { destination in
      Group {
        switch destination {
        case .poll: SharedListingPollSheet()
        case .vote(let listingID, let type): SharedListingPollSheet(initialListingID: listingID, initialType: type)
        }
      }
      .presentationDetents([.large])
      .presentationDragIndicator(.visible)
      .presentationBackground(HomeboardPalette.background)
    }
  }

  @ViewBuilder private var actions: some View {
    Button { destination = .poll } label: {
      Label("Start group decision", systemImage: "person.3.sequence.fill")
        .font(.subheadline.weight(.bold))
        .foregroundStyle(HomeboardPalette.buttonText)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(HomeboardPalette.accent, in: RoundedRectangle(cornerRadius: 14))
    }
    .buttonStyle(HomeboardAreaButtonStyle())
  }

  private func waitingLine(for decision: ListingDecisionSummary) -> String {
    if decision.isGroupResolved { return "Everyone responded" }
    let names = decision.remainingMemberNames ?? []
    if names.isEmpty { return "Waiting for the rest of the group" }
    return "Waiting on \(names.joined(separator: ", "))"
  }
}

struct SharedListingPollSheet: View {
  var initialListingID: String? = nil
  var initialType: ListingPollType = .requestViewing
  @Environment(AppModel.self) private var appModel
  @Environment(\.dismiss) private var dismiss
  @State private var listingID = ""
  @State private var type = ListingPollType.requestViewing
  @State private var choice: String?
  @State private var isSubmitting = false
  @State private var error: String?

  private var listing: ListingPreview? { appModel.board.shortlist.first { $0.id == listingID } }
  private var decision: ListingDecisionSummary? { listing?.openDecision(for: type) }
  private var groupMemberCount: Int {
    appModel.board.members.filter { !$0.userId.isEmpty && $0.status != "commute point" }.count
  }
  private var canUseGroupDecision: Bool { groupMemberCount >= 2 }

  var body: some View {
    NavigationStack {
      Form {
        if appModel.board.shortlist.isEmpty {
          Section {
            Text("Save a place to start a group decision.").font(.headline)
            Text("Browse Search or save a listing from Safari, then let everyone answer the same question.")
              .foregroundStyle(HomeboardPalette.secondaryText)
            Button("Go to Search") {
              appModel.openBoardTab(.board)
              dismiss()
            }
          }
          .listRowBackground(HomeboardPalette.surface)
        } else {
          Section("Saved place") {
            Picker("Listing", selection: $listingID) {
              Text("Choose a saved place").tag("")
              ForEach(appModel.board.shortlist) { listing in
                Text("\(listing.title) · \(listing.priceLine)").tag(listing.id)
              }
            }
            .pickerStyle(.menu)
            .disabled(initialListingID != nil)
          }
          .listRowBackground(HomeboardPalette.surface)
          if !canUseGroupDecision {
            Section {
              Label("Invite at least one other member", systemImage: "person.badge.plus")
                .font(.subheadline.weight(.semibold))
              Text("A group decision needs responses from at least two account-backed members, so one person cannot decide for everyone.")
                .font(.caption)
                .foregroundStyle(HomeboardPalette.secondaryText)
            }
            .listRowBackground(HomeboardPalette.surface)
          }
          Section("What should the group decide?") {
            Picker("Next step", selection: $type) {
              ForEach(ListingPollType.allCases) { type in Text(type.title).tag(type) }
            }
            .pickerStyle(.segmented)
            Text(type.question).font(.headline)
            if let decision {
              SharedPollResults(decision: decision)
            }
          }
          .listRowBackground(HomeboardPalette.surface)
          Section {
            SharedPollChoices(selected: choice) { choice = $0 }
              .disabled(!canUseGroupDecision)
          } header: {
            Text("Your response")
          } footer: {
            Text(decision == nil
              ? "Your response starts the decision in Group. It stays open until every required member responds."
              : "Your response counts toward Resolved \(decision?.groupResolvedCount ?? 0)/\(decision?.groupRequiredCount ?? max(2, groupMemberCount)). You can change it later; no one can close this alone.")
          }
          .listRowBackground(HomeboardPalette.surface)
          if let error {
            Text(error).foregroundStyle(HomeboardPalette.danger)
              .listRowBackground(HomeboardPalette.surface)
          }
          Section {
            Button {
              guard let choice, let listing, !isSubmitting else { return }
              isSubmitting = true
              error = nil
              Task {
                let posted = await appModel.voteOnListingDecision(id: listing.id, type: type.rawValue, choice: choice)
                isSubmitting = false
                if posted { dismiss() }
                else { error = appModel.boardError ?? "Couldn’t save your vote. Please try again." }
              }
            } label: {
              HStack {
                if isSubmitting { ProgressView() }
                Text(decision == nil ? "Start decision & respond" : "Update my response").fontWeight(.semibold)
              }
              .frame(maxWidth: .infinity, minHeight: 44)
            }
            .disabled(listing == nil || choice == nil || isSubmitting || !canUseGroupDecision)
          }
          .listRowBackground(HomeboardPalette.surface)
        }
      }
      .scrollContentBackground(.hidden)
      .background(HomeboardPalette.background)
      .foregroundStyle(HomeboardPalette.primaryText)
      .tint(HomeboardPalette.accent)
      .navigationTitle("Group decision")
      .navigationBarTitleDisplayMode(.inline)
      .toolbarBackground(HomeboardPalette.background, for: .navigationBar)
      .toolbarBackground(.visible, for: .navigationBar)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }.disabled(isSubmitting)
        }
      }
      .disabled(isSubmitting)
    }
    .onAppear {
      listingID = initialListingID ?? ""
      type = initialType
      choice = decision?.choice(for: appModel.account?.id)
    }
    .onChange(of: listingID) { _, _ in resetVote() }
    .onChange(of: type) { _, _ in resetVote() }
    .interactiveDismissDisabled(isSubmitting)
  }

  private func resetVote() {
    choice = decision?.choice(for: appModel.account?.id)
    error = nil
  }
}

struct SharedPollChoices: View {
  let selected: String?
  let onSelect: (String) -> Void

  var body: some View {
    HStack(spacing: 8) {
      ForEach([("yes", "Yes"), ("no", "No"), ("abstain", "Not sure")], id: \.0) { value, title in
        Button { onSelect(value) } label: {
          Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(selected == value ? HomeboardPalette.buttonText : HomeboardPalette.primaryText)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(selected == value ? HomeboardPalette.accent : Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(HomeboardAreaButtonStyle())
        .accessibilityAddTraits(selected == value ? [.isSelected] : [])
      }
    }
  }
}

struct SharedPollResults: View {
  let decision: ListingDecisionSummary

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 6) {
        Text("Resolved \(decision.groupResolvedCount)/\(decision.groupRequiredCount)")
          .font(.subheadline.weight(.bold))
        if decision.isGroupResolved {
          Image(systemName: "checkmark.circle.fill")
        }
      }
      .foregroundStyle(decision.isGroupResolved ? HomeboardPalette.success : HomeboardPalette.accent)

      Text("\(count("yes")) yes · \(count("no")) no · \(count("abstain")) not sure")
        .font(.caption.weight(.semibold))
        .foregroundStyle(HomeboardPalette.secondaryText)

      if !decision.isGroupResolved {
        Text(waitingLine)
          .font(.caption)
          .foregroundStyle(HomeboardPalette.secondaryText)
      }

      DisclosureGroup("See group responses") {
        ForEach(Array(decision.votes.enumerated()), id: \.offset) { _, vote in
          HStack {
            Text(vote.name)
            Spacer()
            Text(vote.choice == "abstain" ? "Not sure" : vote.choice.capitalized)
          }
          .font(.caption)
          .foregroundStyle(HomeboardPalette.secondaryText)
        }
      }
      .font(.caption)
      .tint(HomeboardPalette.accent)
    }
  }

  private func count(_ choice: String) -> Int {
    decision.votes.filter { $0.choice == choice }.count
  }

  private var waitingLine: String {
    let names = decision.remainingMemberNames ?? []
    if names.isEmpty { return "Waiting for the rest of the group" }
    return "Waiting on \(names.joined(separator: ", "))"
  }
}

// MARK: - Group components

struct SharedInviteCard: View {
  let board: MobileBoard
  let copied: Bool
  let onCopy: () -> Void
  let onInvite: () -> Void
  let onAddCommutePoint: () -> Void

  private var inviteURL: URL {
    HomeboardConfig.publicWebBaseURL.appending(path: "invite/\(board.inviteCode)")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 16) {
        VStack(alignment: .leading, spacing: 7) {
          Text("BRING IN YOUR ROOMMATES")
            .font(.caption2.weight(.bold))
            .tracking(1.5)
            .foregroundStyle(Color.black.opacity(0.56))

          Text(board.inviteCode.isEmpty ? "Invite a roommate" : "Invite link ready")
            .font(.title3.weight(.heavy))
            .foregroundStyle(Color.black)

          Text(inviteDescription)
            .font(.caption)
            .foregroundStyle(Color.black.opacity(0.64))
        }

        Spacer(minLength: 8)

        if board.inviteCode.isEmpty {
          Button(action: onInvite) {
            Image(systemName: "paperplane.fill")
              .font(.headline.weight(.bold))
              .foregroundStyle(Color.black)
              .frame(width: 44, height: 44)
              .background(Color.black.opacity(0.1))
              .clipShape(Circle())
          }
          .buttonStyle(HomeboardAreaButtonStyle())
          .accessibilityLabel("Invite roommate")
        } else {
          VStack(spacing: 9) {
            ShareLink(
              item: inviteURL,
              subject: Text("Join \(board.title) on Homeboard"),
              message: Text("Join our shared rental board on Homeboard.")
            ) {
              Image(systemName: "square.and.arrow.up")
                .font(.headline.weight(.bold))
                .foregroundStyle(Color.black)
                .frame(width: 42, height: 42)
                .background(Color.black.opacity(0.1))
                .clipShape(Circle())
            }

            .accessibilityIdentifier("homeboard.invite.share")
            .accessibilityValue(inviteURL.absoluteString)

            Button(action: onCopy) {
              Text(copied ? "Copied" : "Copy")
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.black.opacity(0.7))
            }
            .buttonStyle(HomeboardAreaButtonStyle())
          }
        }
      }

      HStack(spacing: 16) {
        Button(
          board.inviteCode.isEmpty
            ? "Create invite link"
            : "Replace active link",
          action: onInvite
        )
          .font(.caption.weight(.bold))
          .foregroundStyle(Color.black)
          .buttonStyle(HomeboardAreaButtonStyle())
          .accessibilityIdentifier("homeboard.invite.create")

        Button("Add commute point", action: onAddCommutePoint)
          .font(.caption.weight(.semibold))
          .foregroundStyle(Color.black.opacity(0.62))
          .buttonStyle(HomeboardAreaButtonStyle())
      }
    }
    .padding(18)
    .background(HomeboardPalette.accent)
    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
  }

  private var inviteDescription: String {
    guard !board.inviteCode.isEmpty else {
      return "Create a secure link, then send it through Messages or any app."
    }
    return "The first signed-in person to accept this expiring link joins the board."
  }
}

struct InviteSharedMemberSheet: View {
  @Environment(AppModel.self) private var appModel
  @Environment(\.dismiss) private var dismiss
  @State private var inviteError: String? = nil

  var body: some View {
    NavigationStack {
      VStack(alignment: .leading, spacing: 18) {
        SharedPageHeader(
          eyebrow: "Roommate invite",
          title: "Create a shareable link",
          subtitle: "The link works with Sign in with Apple, including Hide My Email. No email matching is required."
        )

        Label(
          "Creating a new link replaces any pending link. It expires in 14 days and can be revoked before it is accepted.",
          systemImage: "link.badge.plus"
        )
        .font(.caption)
        .foregroundStyle(HomeboardPalette.secondaryText)

        if let error = inviteError {
          Text(error)
            .font(.footnote)
            .foregroundStyle(HomeboardPalette.danger)
        }

        Button {
          Task {
            inviteError = nil
            appModel.boardError = nil
            await appModel.createInvite()
            if let err = appModel.boardError {
              inviteError = err
              appModel.boardError = nil
            } else {
              dismiss()
            }
          }
        } label: {
          HStack(spacing: 9) {
            if appModel.isBoardLoading {
              ProgressView().tint(.black)
            } else {
              Image(systemName: "paperplane.fill")
            }
            Text(appModel.isBoardLoading ? "Preparing link" : "Create invite link")
          }
          .font(.headline.weight(.bold))
          .foregroundStyle(Color.black)
          .frame(maxWidth: .infinity)
          .frame(height: 54)
          .background(HomeboardPalette.accent)
          .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        }
        .buttonStyle(HomeboardAreaButtonStyle())
        .disabled(appModel.isBoardLoading)

        Spacer()
      }
      .padding(18)
      .background(WorkspaceBackgroundView())
      .onAppear {
        inviteError = nil
      }
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Cancel") { dismiss() }
            .foregroundStyle(HomeboardPalette.accent)
        }
      }
      .toolbarBackground(HomeboardPalette.background, for: .navigationBar)
      .toolbarBackground(.visible, for: .navigationBar)
    }
  }
}

struct SharedMemberRow: View {
  let member: MemberPreferenceCard

  var body: some View {
    HStack(spacing: 13) {
      SharedAvatar(name: member.name, size: 48)

      VStack(alignment: .leading, spacing: 5) {
        HStack(spacing: 8) {
          Text(member.name)
            .font(.headline)
            .foregroundStyle(HomeboardPalette.primaryText)

          Text(member.status)
            .font(.caption2.weight(.bold))
            .foregroundStyle(HomeboardPalette.success)
            .lineLimit(1)
        }

        Text(member.budgetLine)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(HomeboardPalette.secondaryText)
          .lineLimit(1)

        Text(member.commuteLine)
          .font(.caption)
          .foregroundStyle(HomeboardPalette.tertiaryText)
          .lineLimit(1)
      }

      Spacer(minLength: 6)

      Image(systemName: "chevron.right")
        .font(.caption.weight(.bold))
        .foregroundStyle(HomeboardPalette.tertiaryText)
    }
    .padding(14)
    .sharedSurface(cornerRadius: 18)
  }
}

struct SharedCommutePointRow: View {
  let point: MemberPreferenceCard

  var body: some View {
    HStack(spacing: 13) {
      Image(systemName: "mappin.and.ellipse")
        .font(.headline.weight(.bold))
        .foregroundStyle(HomeboardPalette.accent)
        .frame(width: 46, height: 46)
        .background(HomeboardPalette.surfaceDeep.opacity(0.78))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

      VStack(alignment: .leading, spacing: 4) {
        Text(point.name)
          .font(.headline)
          .foregroundStyle(HomeboardPalette.primaryText)
        Text(point.commuteDestination ?? SharedListingText.commuteDestination(point.commuteLine))
          .font(.subheadline)
          .foregroundStyle(HomeboardPalette.secondaryText)
          .lineLimit(2)
        Text(point.commuteLine.components(separatedBy: " · ").dropFirst().joined(separator: " · "))
          .font(.caption)
          .foregroundStyle(HomeboardPalette.tertiaryText)
          .lineLimit(1)
      }

      Spacer(minLength: 6)
      Image(systemName: "chevron.right")
        .font(.caption.weight(.bold))
        .foregroundStyle(HomeboardPalette.tertiaryText)
    }
    .padding(14)
    .sharedSurface(cornerRadius: 18)
  }
}

struct SharedCommutePointExplanation: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      Label("Your main commute belongs to you", systemImage: "person.crop.circle.fill")
        .font(.subheadline.weight(.bold))
        .foregroundStyle(HomeboardPalette.primaryText)

      Text("It comes from your onboarding profile. Add a separate point for a child's school neighborhood, another regular destination, or a roommate stand-in before they join the board.")
        .font(.caption)
        .foregroundStyle(HomeboardPalette.secondaryText)
        .fixedSize(horizontal: false, vertical: true)

      Label(
        "Use a nearby neighborhood instead of an exact address whenever that feels safer.",
        systemImage: "hand.raised.fill"
      )
      .font(.caption.weight(.semibold))
      .foregroundStyle(HomeboardPalette.accent)
    }
    .padding(14)
    .sharedSurface(cornerRadius: 18)
  }
}

struct SharedCommutePointTutorialCard: View {
  let onDismiss: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 10) {
        Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
          .font(.headline.weight(.bold))
          .foregroundStyle(HomeboardPalette.buttonText)
          .frame(width: 38, height: 38)
          .background(HomeboardPalette.accent)
          .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

        VStack(alignment: .leading, spacing: 3) {
          Text("How commute points work")
            .font(.subheadline.weight(.bold))
            .foregroundStyle(HomeboardPalette.primaryText)
          Text("Your onboarding commute is yours. Extra points let every home account for school, another frequent stop, or a roommate stand-in too.")
            .font(.caption)
            .foregroundStyle(HomeboardPalette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
        }

        Spacer(minLength: 4)
        Button(action: onDismiss) {
          Image(systemName: "xmark")
            .font(.caption.weight(.bold))
            .foregroundStyle(HomeboardPalette.secondaryText)
            .frame(width: 36, height: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(HomeboardAreaButtonStyle())
        .accessibilityLabel("Dismiss commute point tutorial")
      }

      Text("A neighborhood is enough; exact addresses are optional.")
        .font(.caption.weight(.semibold))
        .foregroundStyle(HomeboardPalette.accent)
    }
    .padding(14)
    .sharedSurface(cornerRadius: 19)
  }
}

struct SharedMemberDetailSheet: View {
  let member: MemberPreferenceCard
  @Environment(AppModel.self) private var appModel
  @Environment(\.dismiss) private var dismiss
  @State private var budgetMin = ""
  @State private var idealBudget = ""
  @State private var budgetMax = ""
  @State private var stretchBudget = ""
  @State private var includesCommute = false
  @State private var commuteAddress = ""
  @State private var commuteAccess = "flexible"
  @State private var minimumCommuteMinutes = 5
  @State private var maximumCommuteMinutes = 45
  @State private var priority = "commute"
  @State private var neighborhoods = ""
  @State private var mustHaves = ""
  @State private var dealbreakers = ""
  @State private var petsRequired = false
  @State private var accessibilityNeeds = ""
  @State private var validationError: String?

  private var canEdit: Bool {
    member.userId.isEmpty || member.userId == appModel.account?.id
  }

  var body: some View {
    NavigationStack {
      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 18) {
          HStack(spacing: 14) {
            SharedAvatar(name: member.name, size: 62)
            VStack(alignment: .leading, spacing: 4) {
              Text(member.name)
                .font(.title2.weight(.bold))
                .foregroundStyle(HomeboardPalette.primaryText)
              Text(member.status.capitalized)
                .font(.subheadline)
                .foregroundStyle(HomeboardPalette.success)
            }
          }

          SharedDetailSection(title: "Budget", body: member.budgetLine)
          SharedDetailSection(title: "Commute", body: member.commuteLine)
          SharedTokenSection(title: "Priorities", tokens: member.priorities)
          SharedTokenSection(title: "Neighborhoods", tokens: member.neighborhoods)
          SharedTokenSection(title: "Dealbreakers", tokens: member.dealbreakers)

          if canEdit {
            VStack(alignment: .leading, spacing: 14) {
              SharedSectionTitle(
                title: "Your affordability",
                trailing: "Private to this board"
              )

              Text("Set the monthly share you can personally carry. Homeboard adds everyone’s limits together and suggests splits that use the same percentage of each person’s comfortable maximum.")
                .font(.subheadline)
                .foregroundStyle(HomeboardPalette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

              SharedField(title: "Ideal monthly share", prompt: "1500", text: $idealBudget, keyboard: .numberPad)

              HStack(spacing: 10) {
                SharedField(title: "Minimum share", prompt: "1200", text: $budgetMin, keyboard: .numberPad)
                SharedField(title: "Absolute max", prompt: "1750", text: $budgetMax, keyboard: .numberPad)
              }

              SharedField(title: "Rare exception ceiling", prompt: "Optional", text: $stretchBudget, keyboard: .numberPad)

              Toggle(isOn: $includesCommute) {
                VStack(alignment: .leading, spacing: 3) {
                  Text("Include my commute")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HomeboardPalette.primaryText)
                  Text("Off means your commute is not scored or routed.")
                    .font(.caption)
                    .foregroundStyle(HomeboardPalette.secondaryText)
                }
              }
              .tint(HomeboardPalette.accent)

              if includesCommute {
                SharedAddressAutocompleteField(
                  title: "Office neighborhood or address",
                  prompt: "Midtown East, New York, NY",
                  text: $commuteAddress,
                  city: appModel.board.city
                )
                Text("A nearby neighborhood is enough if you would rather not save your exact workplace.")
                  .font(.caption)
                  .foregroundStyle(HomeboardPalette.secondaryText)
                  .fixedSize(horizontal: false, vertical: true)
                Picker("Commute access", selection: $commuteAccess) {
                  Text("Car / ride").tag("car")
                  Text("Transit").tag("transit")
                  Text("Either").tag("flexible")
                }
                .pickerStyle(.segmented)
                HomeboardCommuteRangeControl(
                  minimumMinutes: $minimumCommuteMinutes,
                  maximumMinutes: $maximumCommuteMinutes
                )
              }

              Picker("Top priority", selection: $priority) {
                Text("Commute").tag("commute")
                Text("Neighborhood").tag("neighborhood")
                Text("Space").tag("space")
                Text("Privacy").tag("privacy")
              }
              .pickerStyle(.segmented)

              SharedField(
                title: "Preferred neighborhoods",
                prompt: "Astoria, Sunnyside",
                text: $neighborhoods
              )
              SharedField(
                title: "Must-haves",
                prompt: "laundry, elevator",
                text: $mustHaves
              )
              SharedField(
                title: "Hard limits",
                prompt: "private room, no walk-up",
                text: $dealbreakers
              )

              Toggle("This home must allow my pet", isOn: $petsRequired)
                .font(.subheadline)
                .foregroundStyle(HomeboardPalette.primaryText)
                .tint(HomeboardPalette.accent)

              SharedField(
                title: "Accessibility needs",
                prompt: "elevator, step-free entry (optional)",
                text: $accessibilityNeeds
              )

              if let validationError {
                Text(validationError)
                  .font(.caption.weight(.semibold))
                  .foregroundStyle(HomeboardPalette.danger)
              }

              Button("Save my limits") {
                save()
              }
              .font(.headline.weight(.bold))
              .foregroundStyle(Color.black)
              .frame(maxWidth: .infinity)
              .frame(height: 52)
              .background(HomeboardPalette.accent)
              .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
              .buttonStyle(HomeboardAreaButtonStyle())
              .disabled(appModel.isBoardLoading)
              .opacity(appModel.isBoardLoading ? 0.58 : 1)
            }
            .padding(16)
            .sharedSurface(cornerRadius: 20)
          }
        }
        .padding(18)
      }
      .background(WorkspaceBackgroundView())
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { dismiss() }
            .foregroundStyle(HomeboardPalette.accent)
        }
      }
      .toolbarBackground(HomeboardPalette.background, for: .navigationBar)
      .toolbarBackground(.visible, for: .navigationBar)
      .onAppear {
        budgetMin = member.budgetMin.map { String(Int($0)) } ?? ""
        idealBudget = member.idealBudget.map { String(Int($0)) } ?? ""
        budgetMax = member.budgetMax.map { String(Int($0)) } ?? ""
        stretchBudget = member.stretchBudget.map { String(Int($0)) } ?? ""
        commuteAddress = member.commuteDestination ?? ""
        commuteAccess = ["car", "transit", "flexible"].contains(member.commuteAccess ?? "")
          ? member.commuteAccess ?? "flexible"
          : "flexible"
        minimumCommuteMinutes = member.preferredCommuteMinutes ?? 5
        maximumCommuteMinutes = max(
          member.maxCommuteMinutes ?? 45,
          minimumCommuteMinutes + 5
        )
        includesCommute = !(member.commuteDestination ?? "").isEmpty
        priority = member.priorities.first ?? "commute"
        neighborhoods = member.neighborhoods.joined(separator: ", ")
        mustHaves = (member.mustHaves ?? []).joined(separator: ", ")
        dealbreakers = member.dealbreakers.joined(separator: ", ")
        petsRequired = member.petsRequired ?? false
        accessibilityNeeds = (member.accessibilityNeeds ?? []).joined(separator: ", ")
      }
    }
  }

  private func save() {
    let min = Double(budgetMin)
    let ideal = Double(idealBudget)
    let max = Double(budgetMax)
    let stretch = Double(stretchBudget)
    if ideal == nil || max == nil {
      validationError = "Add both your ideal share and absolute maximum."
      return
    }
    if let min, let max, min > max {
      validationError = "Your comfortable minimum cannot be higher than your maximum."
      return
    }
    if let stretch, let max, stretch < max {
      validationError = "Your exception ceiling cannot be lower than your absolute maximum."
      return
    }
    if let ideal, let min, ideal < min {
      validationError = "Your ideal share cannot be lower than your minimum contribution."
      return
    }
    if let ideal, let max, ideal > max {
      validationError = "Your ideal share cannot be higher than your absolute maximum."
      return
    }
    if includesCommute && commuteAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      validationError = "Add an office neighborhood or address to include your commute."
      return
    }
    var updated = member
    updated.budgetMin = min
    updated.idealBudget = ideal
    updated.budgetMax = max
    updated.stretchBudget = stretch
    updated.budgetLine = budgetSummary(ideal: ideal, max: max, stretch: stretch)
    updated.commuteDestination = includesCommute
      ? commuteAddress.trimmingCharacters(in: .whitespacesAndNewlines)
      : nil
    updated.commuteAccess = includesCommute ? commuteAccess : "skip"
    updated.preferredCommuteMinutes = includesCommute ? minimumCommuteMinutes : nil
    updated.maxCommuteMinutes = includesCommute ? maximumCommuteMinutes : nil
    updated.commuteLine = includesCommute
      ? "\(updated.commuteDestination ?? "") · ideal \(minimumCommuteMinutes)–\(maximumCommuteMinutes) min"
      : "Commute not included"
    updated.priorities = [priority]
    updated.neighborhoods = SharedListingText.csv(neighborhoods)
    updated.mustHaves = SharedListingText.csv(mustHaves)
    updated.dealbreakers = SharedListingText.csv(dealbreakers)
    updated.petsRequired = petsRequired
    updated.accessibilityNeeds = SharedListingText.csv(accessibilityNeeds)
    updated.status = "profile complete"
    appModel.updateManualMember(updated)
    if appModel.boardError == nil {
      dismiss()
    }
  }

  private func budgetSummary(ideal: Double?, max: Double?, stretch: Double?) -> String {
    guard let ideal, let max else { return "Budget still open" }
    let comfortable = "ideal $\(Int(ideal).formatted()) · hard max $\(Int(max).formatted())"
    if let stretch, stretch > max {
      return "\(comfortable) · stretch $\(Int(stretch).formatted())"
    }
    return comfortable
  }
}

struct AddSharedCommutePointSheet: View {
  @Environment(AppModel.self) private var appModel
  @Environment(\.dismiss) private var dismiss
  @State private var label = ""
  @State private var destination = ""
  @State private var access = "flexible"
  @State private var preferredMinutes = 5
  @State private var maximumMinutes = 45

  var body: some View {
    NavigationStack {
      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 18) {
          SharedPageHeader(
            eyebrow: "Additional route",
            title: "Add a commute point",
            subtitle: "Every listing will be routed and graded against this destination too."
          )

          SharedCommutePointExplanation()

          SharedField(
            title: "Label",
            prompt: "Kid's school or roommate stand-in",
            text: $label
          )
          SharedAddressAutocompleteField(
            title: "Neighborhood or address",
            prompt: "Midtown East, New York, NY",
            text: $destination,
            city: appModel.board.city
          )

          Text("A neighborhood is enough. You never need to enter an exact school, home, or office address if that feels too specific.")
            .font(.caption)
            .foregroundStyle(HomeboardPalette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)

          Picker("Travel mode", selection: $access) {
            Text("Car / ride").tag("car")
            Text("Transit").tag("transit")
            Text("Either").tag("flexible")
          }
          .pickerStyle(.segmented)

          HomeboardCommuteRangeControl(
            minimumMinutes: $preferredMinutes,
            maximumMinutes: $maximumMinutes
          )

          Button {
            appModel.addCommutePoint(
              label: label,
              destination: destination,
              access: access,
              preferredMinutes: preferredMinutes,
              maximumMinutes: maximumMinutes
            )
            if appModel.boardError == nil {
              dismiss()
            }
          } label: {
            Text("Add to every comparison")
              .font(.headline.weight(.bold))
              .foregroundStyle(Color.black)
              .frame(maxWidth: .infinity)
              .frame(height: 54)
              .background(HomeboardPalette.accent)
              .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
          }
          .buttonStyle(HomeboardAreaButtonStyle())
          .disabled(
            label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              || destination.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          )
          .opacity(
            label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              || destination.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              ? 0.55
              : 1
          )
        }
        .padding(18)
      }
      .background(WorkspaceBackgroundView())
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Cancel") { dismiss() }
            .foregroundStyle(HomeboardPalette.accent)
        }
      }
      .toolbarBackground(HomeboardPalette.background, for: .navigationBar)
      .toolbarBackground(.visible, for: .navigationBar)
    }
  }
}

struct SharedCommutePointDetailSheet: View {
  let point: MemberPreferenceCard
  @Environment(AppModel.self) private var appModel
  @Environment(\.dismiss) private var dismiss
  @State private var label = ""
  @State private var destination = ""
  @State private var access = "flexible"
  @State private var preferredMinutes = 5
  @State private var maximumMinutes = 45
  @State private var showsDeleteConfirmation = false

  private var canEdit: Bool {
    guard let userId = appModel.account?.id else { return false }
    return appModel.board.members.first(where: { $0.userId == userId })?.role == "owner"
  }

  var body: some View {
    NavigationStack {
      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 18) {
          SharedPageHeader(
            eyebrow: "Commute point",
            title: point.name,
            subtitle: "This is a destination used for routing, not another person's profile."
          )

          SharedCommutePointExplanation()
          SharedField(title: "Label", prompt: "Kid's school", text: $label)
            .disabled(!canEdit)
          SharedAddressAutocompleteField(
            title: "Neighborhood or address",
            prompt: "Midtown East, New York, NY",
            text: $destination,
            city: appModel.board.city
          )
          .disabled(!canEdit)

          Picker("Travel mode", selection: $access) {
            Text("Car / ride").tag("car")
            Text("Transit").tag("transit")
            Text("Either").tag("flexible")
          }
          .pickerStyle(.segmented)
          .disabled(!canEdit)

          HomeboardCommuteRangeControl(
            minimumMinutes: $preferredMinutes,
            maximumMinutes: $maximumMinutes
          )
          .disabled(!canEdit)

          if canEdit {
            Button("Save commute point") {
              var updated = point
              updated.name = label.trimmingCharacters(in: .whitespacesAndNewlines)
              updated.commuteDestination = destination.trimmingCharacters(in: .whitespacesAndNewlines)
              updated.commuteAccess = access
              updated.preferredCommuteMinutes = preferredMinutes
              updated.maxCommuteMinutes = maximumMinutes
              updated.commuteLine = "\(updated.commuteDestination ?? "") · ideal \(preferredMinutes)–\(maximumMinutes) min"
              updated.priorities = ["commute"]
              updated.status = "commute point"
              appModel.updateManualMember(updated)
              if appModel.boardError == nil { dismiss() }
            }
            .font(.headline.weight(.bold))
            .foregroundStyle(Color.black)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(HomeboardPalette.accent)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .buttonStyle(HomeboardAreaButtonStyle())
            .disabled(
              label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || destination.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            )

            Button("Remove commute point", role: .destructive) {
              showsDeleteConfirmation = true
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 44)
            .buttonStyle(HomeboardAreaButtonStyle())
          }
        }
        .padding(18)
      }
      .background(WorkspaceBackgroundView())
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { dismiss() }
            .foregroundStyle(HomeboardPalette.accent)
        }
      }
      .toolbarBackground(HomeboardPalette.background, for: .navigationBar)
      .toolbarBackground(.visible, for: .navigationBar)
      .onAppear {
        label = point.name
        destination = point.commuteDestination ?? SharedListingText.commuteDestination(point.commuteLine)
        access = ["car", "transit", "flexible"].contains(point.commuteAccess ?? "")
          ? point.commuteAccess ?? "flexible"
          : "flexible"
        preferredMinutes = point.preferredCommuteMinutes ?? 5
        maximumMinutes = max(point.maxCommuteMinutes ?? 45, preferredMinutes + 5)
      }
      .confirmationDialog(
        "Remove this commute point?",
        isPresented: $showsDeleteConfirmation,
        titleVisibility: .visible
      ) {
        Button("Remove commute point", role: .destructive) {
          appModel.removeManualMember(id: point.id)
          dismiss()
        }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text("Listings will no longer route or grade against this destination.")
      }
    }
  }
}

struct SharedJoinBoardSheet: View {
  @Environment(AppModel.self) private var appModel
  @Environment(\.dismiss) private var dismiss
  @State private var inviteCode = ""
  @State private var joinError: String? = nil
  @State private var isJoining = false

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      SharedPageHeader(
        eyebrow: "Invite link",
        title: "Join another search",
        subtitle: "Your account can belong to more than one shared board."
      )

      SharedField(title: "Link or token", prompt: "Paste the invitation", text: $inviteCode)

      Button {
        Task {
          isJoining = true
          joinError = nil
          appModel.boardError = nil
          await appModel.joinBoardFromWorkspace(code: inviteCode)
          if let err = appModel.boardError {
            joinError = err
            appModel.boardError = nil
          } else {
            dismiss()
          }
          isJoining = false
        }
      } label: {
        HStack(spacing: 9) {
          if isJoining {
            ProgressView().tint(.black)
          }
          Text(isJoining ? "Joining board…" : "Join board")
        }
        .font(.headline.weight(.bold))
        .foregroundStyle(Color.black)
        .frame(maxWidth: .infinity)
        .frame(height: 54)
        .background(HomeboardPalette.accent)
        .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
      }
      .buttonStyle(HomeboardAreaButtonStyle())
      .disabled(isJoining)

      if let error = joinError {
        Text(error)
          .font(.footnote)
          .foregroundStyle(HomeboardPalette.danger)
      }

      Spacer()
    }
    .padding(18)
    .background(WorkspaceBackgroundView())
    .onAppear {
      joinError = nil
    }
  }
}

