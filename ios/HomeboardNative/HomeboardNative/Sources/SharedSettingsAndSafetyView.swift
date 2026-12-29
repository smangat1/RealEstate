import Foundation
import MapKit
import PhotosUI
import SafariServices
import SwiftUI
import UIKit


struct SharedSetupView: View {
  @Environment(AppModel.self) private var appModel
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  @State private var showsBriefEditor = false
  @State private var showsSafariSetup = false
  @State private var showsHelp = false
  @State private var showsMacPairing = false
  @State private var showsJoinBoard = false
  @State private var showsGroup = false
  @State private var showsRecentlyDeleted = false
  @State private var titleDraft = ""
  @State private var showsBoardExitConfirmation = false
  @AppStorage(PendingNativeDiagnostics.consentKey) private var shareDiagnostics = false
  @State private var showsAccountDeletionConfirmation = false
  @State private var showsBugReport = false
  @State private var showsBlockedUsers = false

  private var isCurrentUserOwner: Bool {
    guard let userId = appModel.account?.id else { return false }
    return appModel.board.members.first(where: { $0.userId == userId })?.role == "owner"
  }

  var body: some View {
    ZStack {
      WorkspaceBackgroundView()

      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 18) {
          SharedPageHeader(
            eyebrow: "Workspace",
            title: appModel.board.title,
            subtitle: "The essentials for this search. Everything else lives with the listing or person it belongs to."
          )

          SharedBriefCard(board: appModel.board)

          VStack(spacing: 0) {
            SharedSettingsRow(icon: "person.3.fill", title: "People and invitations", subtitle: "Members, preferences, invite links") {
              showsGroup = true
            }
            .accessibilityIdentifier("homeboard.settings.people")

            SharedDivider()

            SharedSettingsRow(icon: "slider.horizontal.3", title: "Edit search brief", subtitle: "Your city, timing, budget, commute, and priorities") {
              appModel.prepareSearchBriefEditing()
              showsBriefEditor = true
            }

            SharedDivider()

            SharedSettingsRow(icon: "safari.fill", title: "Safari capture", subtitle: "Enable once, then listing pills appear automatically") {
              showsSafariSetup = true
            }

            SharedDivider()

            SharedSettingsRow(
              icon: "trash.fill",
              title: "Recently Deleted",
              subtitle: appModel.recentlyDeletedListings.isEmpty
                ? "Deleted listings stay here for seven days"
                : "\(appModel.recentlyDeletedListings.count) recoverable for seven days"
            ) {
              showsRecentlyDeleted = true
            }

            SharedDivider()

            SharedSettingsRow(icon: "questionmark.circle.fill", title: "Help & tutorials", subtitle: "Save listings, learn each page, or replay the guides") {
              showsHelp = true
            }

            SharedDivider()

            SharedSettingsRow(icon: "laptopcomputer.and.iphone", title: "Connect a Mac", subtitle: "Scan the secure QR code shown by the Mac app") {
              showsMacPairing = true
            }

            SharedDivider()

            SharedSettingsRow(icon: "person.crop.circle.badge.plus", title: "Join another board", subtitle: "Open a shared link or paste its token") {
              showsJoinBoard = true
            }

            SharedDivider()

            SharedSettingsRow(icon: "person.crop.circle.badge.xmark", title: "Blocked users", subtitle: "Review people you no longer see") {
              showsBlockedUsers = true
            }
            .accessibilityIdentifier("homeboard.settings.blockedUsers")

            SharedDivider()

            Toggle(isOn: $shareDiagnostics) {
              VStack(alignment: .leading, spacing: 4) {
                Text("Share crash diagnostics")
                Text("Optional. Send crash and hang reports to Homeboard and its error monitoring service to help fix problems. Turn off to clear queued reports.")
                  .font(.caption).foregroundStyle(HomeboardPalette.secondaryText)
              }
            }
            .padding()
            .onChange(of: shareDiagnostics) { _, enabled in
              if !enabled { PendingNativeDiagnostics.resetConsent() }
            }

            SharedSettingsRow(icon: "ladybug.fill", title: "Saw a bug?", subtitle: "Send the details and keep the tracking ID") {
              showsBugReport = true
            }

            SharedDivider()

            SharedSettingsRow(icon: "hand.raised.fill", title: "Privacy policy", subtitle: "How Homeboard handles your data") {
              openURL(HomeboardConfig.backendBaseURL.appending(path: "privacy"))
            }

            SharedDivider()

            SharedSettingsRow(icon: "checkmark.shield.fill", title: "Community rules", subtitle: "Safety rules, reports, and account consequences") {
              openURL(HomeboardConfig.backendBaseURL.appending(path: "terms"))
            }

            SharedDivider()

            SharedSettingsRow(icon: "envelope.fill", title: "Contact support", subtitle: "support@joinhomeboard.com") {
              if let url = URL(string: "mailto:support@joinhomeboard.com") {
                openURL(url)
              }
            }

          }
          .sharedSurface(cornerRadius: 20)

          if !appModel.availableBoards.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
              SharedSectionTitle(title: "Your boards", trailing: "\(appModel.availableBoards.count)")

              ForEach(appModel.availableBoards.prefix(5)) { board in
                Button {
                  Task {
                    await appModel.openBoard(id: board.id)
                  }
                } label: {
                  HStack(spacing: 12) {
                    Image(systemName: appModel.board.id == board.id ? "checkmark.circle.fill" : "circle")
                      .foregroundStyle(appModel.board.id == board.id ? HomeboardPalette.success : HomeboardPalette.tertiaryText)

                    VStack(alignment: .leading, spacing: 3) {
                      Text(board.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HomeboardPalette.primaryText)
                      Text(board.city.isEmpty ? "City still open" : board.city)
                        .font(.caption)
                        .foregroundStyle(HomeboardPalette.secondaryText)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                      .font(.caption.weight(.bold))
                      .foregroundStyle(HomeboardPalette.tertiaryText)
                  }
                  .padding(.horizontal, 14)
                  .padding(.vertical, 13)
                  .sharedSurface(cornerRadius: 15)
                }
                .buttonStyle(HomeboardAreaButtonStyle())
              }
            }
          }

          Button(role: .destructive) {
            showsBoardExitConfirmation = true
          } label: {
            HStack {
              Text(isCurrentUserOwner ? "Delete this board" : "Leave this board")
              Spacer()
              Image(systemName: isCurrentUserOwner ? "trash" : "rectangle.portrait.and.arrow.right")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(HomeboardPalette.danger)
            .padding(.horizontal, 16)
            .frame(height: 52)
            .sharedSurface(cornerRadius: 16)
          }
          .buttonStyle(HomeboardAreaButtonStyle())

          VStack(alignment: .leading, spacing: 12) {
            SharedSectionTitle(title: "Board name", trailing: nil)

            HStack(spacing: 10) {
              TextField("Board name", text: $titleDraft)
                .font(.subheadline)
                .foregroundStyle(HomeboardPalette.primaryText)
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

              Button("Save") {
                appModel.renameCurrentBoard(titleDraft)
              }
              .font(.subheadline.weight(.bold))
              .foregroundStyle(Color.black)
              .frame(width: 72, height: 48)
              .background(HomeboardPalette.accent)
              .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
              .buttonStyle(HomeboardAreaButtonStyle())
            }
          }

          Button(role: .destructive) {
            dismiss()
            appModel.signOut()
          } label: {
            HStack {
              Text("Sign out")
              Spacer()
              Image(systemName: "rectangle.portrait.and.arrow.right")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(HomeboardPalette.danger)
            .padding(.horizontal, 16)
            .frame(height: 52)
            .sharedSurface(cornerRadius: 16)
          }
          .buttonStyle(HomeboardAreaButtonStyle())

          Button(role: .destructive) {
            showsAccountDeletionConfirmation = true
          } label: {
            HStack {
              Text("Delete account and data")
              Spacer()
              Image(systemName: "person.crop.circle.badge.xmark")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(HomeboardPalette.danger)
            .padding(.horizontal, 16)
            .frame(height: 52)
            .sharedSurface(cornerRadius: 16)
          }
          .buttonStyle(HomeboardAreaButtonStyle())
        }
        .padding(.horizontal, 16)
        .padding(.top, 30)
        .padding(.bottom, 38)
      }
      .scrollBounceBehavior(.basedOnSize, axes: .vertical)
    }
    .toolbar(.hidden, for: .navigationBar)
    .onAppear {
      titleDraft = appModel.board.title
    }
    .sheet(isPresented: $showsBriefEditor) {
      OnboardingView(
        purpose: .editSearchBrief,
        onComplete: { showsBriefEditor = false },
        onCancel: { showsBriefEditor = false }
      )
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .sheet(isPresented: $showsHelp) {
      SharedHelpTutorialsSheet(onReplayPageGuides: replayPageGuides)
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
    .sheet(isPresented: $showsRecentlyDeleted) {
      SharedRecentlyDeletedSheet()
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .sheet(isPresented: $showsMacPairing) {
      MacDevicePairingFlowView()
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .sheet(isPresented: $showsJoinBoard) {
      SharedJoinBoardSheet()
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .sheet(isPresented: $showsGroup) {
      SharedGroupView()
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .sheet(isPresented: $showsBlockedUsers) {
      SharedBlockedUsersSheet()
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HomeboardPalette.background)
    }
    .sheet(isPresented: $showsBugReport) {
      SharedBugReportSheet(
        currentScreen: appModel.boardTab.rawValue
      )
      .presentationDetents([.large])
      .presentationDragIndicator(.visible)
      .presentationBackground(HomeboardPalette.background)
    }
    .confirmationDialog(
      isCurrentUserOwner ? "Delete this board for everyone?" : "Leave this board?",
      isPresented: $showsBoardExitConfirmation,
      titleVisibility: .visible
    ) {
      Button(isCurrentUserOwner ? "Delete board" : "Leave board", role: .destructive) {
        if isCurrentUserOwner { appModel.deleteCurrentBoard() }
        else { appModel.leaveCurrentBoard() }
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text(isCurrentUserOwner ? "This permanently removes the shared workspace and all of its board data." : "The board stays available to the remaining members.")
    }
    .confirmationDialog(
      "Delete your Homeboard account?",
      isPresented: $showsAccountDeletionConfirmation,
      titleVisibility: .visible
    ) {
      Button("Delete account permanently", role: .destructive) { appModel.deleteAccount() }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("This removes your account, owned boards, memberships, saved listings, and shared profile data. This cannot be undone. If you used Sign in with Apple, confirm with Apple to disconnect Homeboard.")
    }
  }

  private func replayPageGuides() {
    UserDefaults.standard.set(false, forKey: "homeboard.guide.search.dismissed")
    UserDefaults.standard.set(false, forKey: "homeboard.guide.shortlist.dismissed")
    UserDefaults.standard.set(false, forKey: "homeboard.guide.updates.dismissed")
    UserDefaults.standard.set(false, forKey: "homeboard.guide.group-hub.dismissed")
    UserDefaults.standard.set(false, forKey: "homeboard.guide.finance.dismissed")
    appModel.boardFeedback = "Page guides restarted."
    UINotificationFeedbackGenerator().notificationOccurred(.success)
    showsHelp = false
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
      dismiss()
    }
  }
}

struct BoardSafetyMenu: View {
  @Environment(AppModel.self) private var appModel
  let kind: String
  let id: String
  let author: String?
  var hasPhoto: Bool = false
  @State private var reportKind: String?
  @State private var blocking = false
  @State private var outcome: String?

  var body: some View {
    if !id.isEmpty, author == nil || author != appModel.account?.id {
      Menu {
        Button("Report \(kind)", systemImage: "flag") { reportKind = kind }
        if hasPhoto && kind == "listing" {
          Button("Report photo", systemImage: "photo.badge.exclamationmark") { reportKind = "photo" }
        }
        if let author, !author.isEmpty {
          Button("Block contributor", systemImage: "person.crop.circle.badge.xmark", role: .destructive) { blocking = true }
        }
      } label: {
        Image(systemName: "flag").frame(width: 44, height: 44).contentShape(Rectangle())
      }
      .accessibilityLabel("Safety options for \(kind)")
      .sheet(isPresented: Binding(get: { reportKind != nil }, set: { if !$0 { reportKind = nil } })) {
        SharedReportMessageSheet(message: nil, kind: reportKind ?? kind, targetId: id)
      }
      .confirmationDialog("Block this contributor? Their messages and attributed content will be hidden. Shared balances will remain.", isPresented: $blocking, titleVisibility: .visible) {
        Button("Block contributor", role: .destructive) {
          guard let author else { return }
          Task {
            let name = appModel.board.members.first { $0.userId == author }?.name ?? "Member"
            if !(await appModel.blockMember(id: author, name: name)) {
              outcome = appModel.boardError ?? "Unable to block contributor."
            }
          }
        }
      }
      .alert("Block contributor", isPresented: Binding(get: { outcome != nil }, set: { if !$0 { outcome = nil } })) {
        Button("OK") { outcome = nil }
      } message: { Text(outcome ?? "") }
    }
  }
}

struct SharedReportMessageSheet: View {
  @Environment(AppModel.self) private var appModel
  @Environment(\.dismiss) private var dismiss
  let message: BoardMessage?
  var kind = "message"
  var targetId = ""
  @State private var reason: ContentReportReason = .harassment
  @State private var details = ""
  @State private var isSubmitting = false
  @State private var errorMessage: String?

  var body: some View {
    NavigationStack {
      ZStack {
        WorkspaceBackgroundView()
        ScrollView {
          VStack(alignment: .leading, spacing: 18) {
            Text("Why are you reporting this \(kind)?")
              .font(.title3.weight(.bold))
              .foregroundStyle(HomeboardPalette.primaryText)
              .fixedSize(horizontal: false, vertical: true)

            Picker("Reason", selection: $reason) {
              ForEach(ContentReportReason.allCases) { reason in
                Text(reason.title).tag(reason)
              }
            }
            .pickerStyle(.inline)
            .accessibilityLabel("Report reason")

            VStack(alignment: .leading, spacing: 8) {
              Text("Details (optional)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(HomeboardPalette.secondaryText)
              TextEditor(text: $details)
                .font(.body)
                .foregroundStyle(HomeboardPalette.primaryText)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 96)
                .padding(10)
                .background(Color.white.opacity(0.07))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityLabel("Optional report details")
                .onChange(of: details) { _, value in
                  if value.count > 500 { details = String(value.prefix(500)) }
                }
              Text("\(details.count)/500")
                .font(.caption2)
                .foregroundStyle(HomeboardPalette.tertiaryText)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }

            if let errorMessage {
              Text(errorMessage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(HomeboardPalette.danger)
                .fixedSize(horizontal: false, vertical: true)
            }

            Button {
              submit()
            } label: {
              Group {
                if isSubmitting { ProgressView().tint(HomeboardPalette.buttonText) }
                else { Text("Submit report") }
              }
              .font(.headline.weight(.bold))
              .foregroundStyle(HomeboardPalette.buttonText)
              .frame(maxWidth: .infinity)
              .frame(minHeight: 52)
              .background(HomeboardPalette.accentGradient)
              .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(HomeboardAreaButtonStyle())
            .disabled(isSubmitting)
            .accessibilityIdentifier("homeboard.chat.report.submit")

            Button("Cancel") { dismiss() }
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(HomeboardPalette.secondaryText)
              .frame(maxWidth: .infinity, minHeight: 44)
              .buttonStyle(HomeboardAreaButtonStyle())
          }
          .padding(20)
        }
      }
      .navigationTitle("Report \(kind)")
      .navigationBarTitleDisplayMode(.inline)
    }
  }

  private func submit() {
    guard !isSubmitting else { return }
    isSubmitting = true
    errorMessage = nil
    Task {
      let succeeded: Bool
      if let message {
        succeeded = await appModel.reportMessage(message, reason: reason, details: details)
      } else {
        succeeded = await appModel.reportSharedContent(kind: kind, id: targetId, reason: reason, details: details)
      }
      isSubmitting = false
      if succeeded { dismiss() }
      else { errorMessage = appModel.boardError ?? "The report could not be submitted. Please try again." }
    }
  }
}

struct SharedBlockedUsersSheet: View {
  @Environment(AppModel.self) private var appModel
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ZStack {
        WorkspaceBackgroundView()
        Group {
          if appModel.isBlockedUsersLoading {
            ProgressView("Loading blocked users…")
              .tint(HomeboardPalette.accent)
          } else if let error = appModel.blockedUsersError {
            VStack {
              Text(error)
              Button("Try again") { Task { await appModel.loadBlockedUsers() } }
            }.padding()
          } else if appModel.blockedUsers.isEmpty {
            SharedInlineEmpty(
              icon: "person.crop.circle.badge.checkmark",
              title: "No blocked users",
              message: "People you block from a conversation will appear here."
            )
            .padding(20)
          } else {
            ScrollView {
              VStack(spacing: 12) {
                ForEach(appModel.blockedUsers) { user in
                  HStack(spacing: 12) {
                    Image(systemName: "person.crop.circle")
                      .font(.title2)
                      .foregroundStyle(HomeboardPalette.secondaryText)
                    Text(user.displayName)
                      .font(.body.weight(.semibold))
                      .foregroundStyle(HomeboardPalette.primaryText)
                      .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    Button("Unblock") {
                      Task { await appModel.unblockUser(user) }
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(HomeboardPalette.accent)
                    .buttonStyle(HomeboardAreaButtonStyle())
                    .accessibilityLabel("Unblock \(user.displayName)")
                  }
                  .padding(16)
                  .sharedSurface(cornerRadius: 18)
                }

                if let error = appModel.blockedUsersError {
                  Text(error)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(HomeboardPalette.danger)
                    .fixedSize(horizontal: false, vertical: true)
                }
              }
              .padding(20)
            }
          }
        }
      }
      .navigationTitle("Blocked users")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { dismiss() }
        }
      }
      .task { await appModel.loadBlockedUsers() }
    }
  }
}

enum SharedSafariExtensionSetupStatus: Equatable {
  case checking
  case enabled
  case disabled
  case manual
}

struct SharedSafariExtensionSetupCard: View {
  private static let extensionIdentifier = "com.homeboard.native.safari"

  @Environment(\.scenePhase) private var scenePhase
  @State private var status: SharedSafariExtensionSetupStatus = .checking
  @State private var isOpeningSettings = false
  @State private var showsSettingsInstructions = false
  @State private var setupError: String?
  let compact: Bool

  init(compact: Bool = false) {
    self.compact = compact
  }

  private var supportsDirectSettings: Bool {
    if #available(iOS 26.2, *) { return true }
    return false
  }

  var body: some View {
    VStack(alignment: .leading, spacing: compact ? 10 : 14) {
      HStack(spacing: 12) {
        ZStack {
          Circle()
            .fill(status == .enabled ? HomeboardPalette.success.opacity(0.14) : HomeboardPalette.accent.opacity(0.12))
          Image(systemName: status == .enabled ? "checkmark" : "puzzlepiece.extension")
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(status == .enabled ? HomeboardPalette.success : HomeboardPalette.accent)
        }
        .frame(width: 40, height: 40)

        VStack(alignment: .leading, spacing: 3) {
          Text(status == .enabled ? "Safari extension is on" : "Enable Safari capture once")
            .font(.subheadline.weight(.bold))
            .foregroundStyle(HomeboardPalette.primaryText)
          Text(statusMessage)
            .font(.caption)
            .foregroundStyle(HomeboardPalette.secondaryText)
            .lineLimit(compact ? 2 : nil)
            .fixedSize(horizontal: false, vertical: true)
        }

        Spacer(minLength: 0)

        if status == .checking {
          ProgressView()
            .tint(HomeboardPalette.accent)
        }
      }

      if supportsDirectSettings {
        Button {
          showsSettingsInstructions = true
        } label: {
          HStack {
            Text(
              isOpeningSettings
                ? "Opening Settings…"
                : (status == .enabled ? "Review website access" : "Open Safari settings")
            )
            Spacer()
            Image(systemName: "arrow.up.forward.app.fill")
          }
          .font(.subheadline.weight(.bold))
          .foregroundStyle(HomeboardPalette.buttonText)
          .padding(.horizontal, 15)
          .frame(height: compact ? 44 : 48)
          .background(HomeboardPalette.accent)
          .clipShape(RoundedRectangle(cornerRadius: compact ? 14 : 15, style: .continuous))
        }
        .buttonStyle(HomeboardAreaButtonStyle())
        .disabled(isOpeningSettings || status == .checking)
      }

      settingsInstructions

      if !compact {
        SharedDivider()

        VStack(alignment: .leading, spacing: 7) {
          Label("Choose Allow under Website Access", systemImage: "lock.open.fill")
          Label("Open a listing; its pill appears", systemImage: "sparkles")
          Label("No pill? Use Page Menu → Save to Homeboard", systemImage: "hand.tap.fill")
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(HomeboardPalette.secondaryText)
      }

      if let setupError {
        Text(setupError)
          .font(.caption)
          .foregroundStyle(HomeboardPalette.danger)
      }
    }
    .padding(compact ? 13 : 16)
    .sharedSurface(cornerRadius: compact ? 18 : 20)
    .task {
      await refreshStatus()
    }
    .onChange(of: scenePhase) { _, nextPhase in
      guard nextPhase == .active else { return }
      Task { await refreshStatus() }
    }
    .alert("Enable Save to Homeboard", isPresented: $showsSettingsInstructions) {
      Button("Open Safari Settings") {
        Task { await openExtensionSettings() }
      }
      Button("Not now", role: .cancel) {}
    } message: {
      Text(
        "If Settings shows the Extensions list, tap Save to Homeboard. Turn on Allow Extension, then open Website Access and choose Allow."
      )
    }
  }

  @ViewBuilder
  private var settingsInstructions: some View {
    if compact {
      VStack(alignment: .leading, spacing: 6) {
        Label("Settings → Apps → Safari → Extensions → Save to Homeboard", systemImage: "gearshape.fill")
        Label("Turn on Allow Extension, then set Website Access to Allow", systemImage: "checkmark.circle.fill")
      }
      .font(.caption.weight(.semibold))
      .foregroundStyle(HomeboardPalette.secondaryText)
      .fixedSize(horizontal: false, vertical: true)
    } else {
      VStack(alignment: .leading, spacing: 7) {
        Text("In Settings")
          .font(.caption.weight(.bold))
          .foregroundStyle(HomeboardPalette.primaryText)
        Label("Open Apps → Safari → Extensions", systemImage: "1.circle.fill")
        Label("Tap Save to Homeboard", systemImage: "2.circle.fill")
        Label("Turn on Allow Extension", systemImage: "3.circle.fill")
        Label("Open Website Access and choose Allow", systemImage: "4.circle.fill")
      }
      .font(.caption.weight(.semibold))
      .foregroundStyle(HomeboardPalette.secondaryText)
    }
  }

  private var statusMessage: String {
    if compact {
      switch status {
      case .checking:
        return "Checking Safari…"
      case .enabled:
        return "Ready. Keep Website Access set to Allow."
      case .disabled:
        return "Turn it on and choose Allow."
      case .manual:
        return "Use the short Settings path below."
      }
    }

    switch status {
    case .checking:
      return "Checking Safari…"
    case .enabled:
      return "Set Website Access to Allow once. Homeboard will then recognize supported listing pages automatically."
    case .disabled:
      return "Homeboard is installed, but Safari still needs extension and website access approval."
    case .manual:
      return "This iOS version requires the short manual path below."
    }
  }

  @MainActor
  private func refreshStatus() async {
    setupError = nil
    guard #available(iOS 26.2, *) else {
      status = .manual
      return
    }

    status = .checking
    do {
      let extensionState = try await SFSafariExtensionManager.stateOfExtension(
        withIdentifier: Self.extensionIdentifier
      )
      status = extensionState.isEnabled ? .enabled : .disabled
    } catch {
      status = .disabled
      setupError = "Homeboard could not check Safari yet. You can still open Settings below."
    }
  }

  @MainActor
  private func openExtensionSettings() async {
    guard #available(iOS 26.2, *) else { return }
    isOpeningSettings = true
    setupError = nil
    defer { isOpeningSettings = false }
    do {
      try await SFSafariSettings.openExtensionsSettings(
        forIdentifiers: [Self.extensionIdentifier]
      )
    } catch {
      setupError = "Settings did not open. Open Settings → Apps → Safari → Extensions → Save to Homeboard."
    }
  }
}

struct SharedHelpTutorialsSheet: View {
  @Environment(\.dismiss) private var dismiss

  let onReplayPageGuides: () -> Void

  var body: some View {
    NavigationStack {
      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 20) {
          VStack(alignment: .leading, spacing: 7) {
            Text("Help & tutorials")
              .font(.title2.bold())
              .foregroundStyle(HomeboardPalette.primaryText)
            Text("A quick guide to the shared search workflow.")
              .font(.subheadline)
              .foregroundStyle(HomeboardPalette.secondaryText)
          }

          SharedSafariExtensionSetupCard()

          VStack(alignment: .leading, spacing: 12) {
            SharedSectionTitle(title: "Save a listing", trailing: nil)
            Label("Open the exact listing page in Safari.", systemImage: "safari")
            Label("Homeboard recognizes supported listing pages and shows the available pills.", systemImage: "sparkles")
            Label("Tap the listing or unit pill that you want to save.", systemImage: "capsule")
          }
          .font(.subheadline)
          .foregroundStyle(HomeboardPalette.secondaryText)
          .padding(16)
          .sharedSurface(cornerRadius: 18)

          VStack(alignment: .leading, spacing: 12) {
            SharedSectionTitle(title: "Pages at a glance", trailing: nil)
            Label("Search: find, filter, map, and compare homes.", systemImage: "map")
            Label("Shortlist: review the places your group saved.", systemImage: "rectangle.stack")
            Label("Group hub: see recent conversation and money status without opening another page.", systemImage: "rectangle.grid.1x2.fill")
            Label("Group chat: discuss homes, share updates, and answer group decisions.", systemImage: "bubble.left.and.bubble.right")
            Label("Finance: compare rent, bedrooms, space, and move-in cash; prepare application forms; track who paid and owes.", systemImage: "dollarsign.circle.fill")
          }
          .font(.subheadline)
          .foregroundStyle(HomeboardPalette.secondaryText)
          .padding(16)
          .sharedSurface(cornerRadius: 18)

          Button {
            onReplayPageGuides()
          } label: {
            Label("Replay page guides", systemImage: "arrow.counterclockwise")
              .font(.headline)
              .foregroundStyle(Color.black)
              .frame(maxWidth: .infinity, minHeight: 52)
              .background(HomeboardPalette.accent)
              .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
          }
          .buttonStyle(HomeboardAreaButtonStyle())
        }
        .padding(20)
      }
      .background(HomeboardPalette.background.ignoresSafeArea())
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { dismiss() }
            .foregroundStyle(HomeboardPalette.accent)
        }
      }
    }
  }
}

struct SharedBugReportSheet: View {
  @Environment(AppModel.self) private var appModel
  @Environment(\.dismiss) private var dismiss
  @State private var feedback = ""
  @State private var isSubmitting = false
  @State private var submission: MobileBugReportResponse?
  @State private var errorMessage: String?

  let currentScreen: String

  private var trimmedFeedback: String {
    feedback.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private var deviceKind: String {
    switch UIDevice.current.userInterfaceIdiom {
    case .phone: "iPhone"
    case .pad: "iPad"
    case .mac: "Mac"
    default: "Apple device"
    }
  }

  private func receivedAtLine(_ rawValue: String) -> String {
    guard let date = ISO8601DateFormatter().date(from: rawValue) else {
      return "Report received"
    }
    return "Received \(date.formatted(date: .abbreviated, time: .omitted))"
  }

  var body: some View {
    NavigationStack {
      Group {
        if let submission {
          VStack(spacing: 18) {
            Spacer(minLength: 24)

            Image(systemName: "checkmark.circle.fill")
              .font(.system(size: 58, weight: .semibold))
              .foregroundStyle(HomeboardPalette.success)

            VStack(spacing: 8) {
              Text("Bug report received")
                .font(.title2.bold())
                .foregroundStyle(HomeboardPalette.primaryText)
              Text("Keep the tracking ID below if you need to follow up.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(HomeboardPalette.secondaryText)
            }

            VStack(spacing: 4) {
              Text(receivedAtLine(submission.promisedBy))
              Text("Tracking ID \(submission.reportId.suffix(8).uppercased())")
            }
            .font(.caption.monospaced())
            .foregroundStyle(HomeboardPalette.tertiaryText)

            Button("Done") { dismiss() }
              .font(.headline)
              .foregroundStyle(Color.black)
              .frame(maxWidth: .infinity, minHeight: 52)
              .background(HomeboardPalette.accent)
              .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
              .buttonStyle(HomeboardAreaButtonStyle())

            Spacer()
          }
          .padding(20)
        } else {
          VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
              Text("Saw a bug?")
                .font(.title2.bold())
                .foregroundStyle(HomeboardPalette.primaryText)
              Text("Leave the details here and Homeboard will attach a tracking ID.")
                .font(.subheadline)
                .foregroundStyle(HomeboardPalette.secondaryText)
            }

            ZStack(alignment: .topLeading) {
              if feedback.isEmpty {
                Text("What happened? What did you expect instead?")
                  .font(.body)
                  .foregroundStyle(HomeboardPalette.tertiaryText)
                  .padding(.horizontal, 17)
                  .padding(.vertical, 20)
                  .allowsHitTesting(false)
              }

              TextEditor(text: $feedback)
                .font(.body)
                .foregroundStyle(HomeboardPalette.primaryText)
                .scrollContentBackground(.hidden)
                .padding(12)
            }
            .frame(minHeight: 210)
            .background(Color.white.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            Label(
              "Homeboard includes app and API build details, device, current screen, item counts, and a privacy-filtered share-extension trace. It does not send your email, listing addresses, page contents, comments, preferences, or access tokens.",
              systemImage: "hand.raised.fill"
            )
            .font(.caption)
            .foregroundStyle(HomeboardPalette.secondaryText)

            if let errorMessage {
              Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(HomeboardPalette.danger)
            }

            Button {
              submit()
            } label: {
              HStack(spacing: 9) {
                if isSubmitting {
                  ProgressView()
                    .tint(Color.black)
                } else {
                  Image(systemName: "paperplane.fill")
                }
                Text(isSubmitting ? "Sending…" : "Send bug report")
              }
              .font(.headline)
              .foregroundStyle(Color.black)
              .frame(maxWidth: .infinity, minHeight: 52)
              .background(HomeboardPalette.accent)
              .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(HomeboardAreaButtonStyle())
            .disabled(trimmedFeedback.count < 5 || isSubmitting)
            .opacity(trimmedFeedback.count < 5 || isSubmitting ? 0.5 : 1)

            Spacer(minLength: 0)
          }
          .padding(20)
        }
      }
      .background(HomeboardPalette.background.ignoresSafeArea())
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { dismiss() }
            .foregroundStyle(HomeboardPalette.accent)
        }
      }
    }
  }

  private func submit() {
    guard trimmedFeedback.count >= 5, !isSubmitting else { return }
    isSubmitting = true
    errorMessage = nil

    Task {
      do {
        submission = try await appModel.submitBugReport(
          description: trimmedFeedback,
          currentScreen: currentScreen,
          deviceKind: deviceKind
        )
        UINotificationFeedbackGenerator().notificationOccurred(.success)
      } catch {
        errorMessage = error.localizedDescription
        UINotificationFeedbackGenerator().notificationOccurred(.error)
      }
      isSubmitting = false
    }
  }
}

struct SharedSafariSaveGuideSheet: View {
  @Environment(\.dismiss) private var dismiss
  @State private var practiceComplete = false

  var body: some View {
    NavigationStack {
      ZStack {
        WorkspaceBackgroundView()

        VStack(alignment: .leading, spacing: 14) {
          SharedPageHeader(
            eyebrow: "Safari capture",
            title: "Enable once. Tap to save.",
            subtitle: "Open a listing and Homeboard appears."
          )

          SharedSafariExtensionSetupCard(compact: true)

          SharedSafariActionPreview { practiceComplete = true }

          Label("Scroll to tuck away · tap the tab to reopen", systemImage: "rectangle.compress.vertical")
            .font(.caption.weight(.semibold))
            .foregroundStyle(HomeboardPalette.secondaryText)

          Button("Got it") {
            dismiss()
          }
          .font(.headline)
          .foregroundStyle(Color.black)
          .frame(maxWidth: .infinity)
          .frame(height: 50)
          .background(
            LinearGradient(
              colors: [HomeboardPalette.accent, HomeboardPalette.accentStrong],
              startPoint: .leading,
              endPoint: .trailing
            )
          )
          .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
          .buttonStyle(HomeboardAreaButtonStyle())
          .disabled(!practiceComplete)
          .opacity(practiceComplete ? 1 : 0.4)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
      }
      .toolbar(.hidden, for: .navigationBar)
    }
    .interactiveDismissDisabled(!practiceComplete)
  }
}

struct SharedSettingsSheet: View {
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ZStack(alignment: .topTrailing) {
      SharedSetupView()

      Button {
        dismiss()
      } label: {
        Image(systemName: "xmark")
          .font(.caption.weight(.bold))
          .foregroundStyle(HomeboardPalette.primaryText)
          .frame(width: 34, height: 34)
          .background(HomeboardPalette.surfaceDeep.opacity(0.90))
          .clipShape(Circle())
          .overlay {
            Circle().stroke(HomeboardPalette.border, lineWidth: 1)
          }
      }
      .buttonStyle(HomeboardAreaButtonStyle())
      .padding(.top, 10)
      .padding(.trailing, 14)
    }
  }
}

struct SharedGroupMoneySheet: View {
  @Environment(AppModel.self) private var appModel
  @Environment(\.dismiss) private var dismiss
  @State private var ledger: BoardExpenseLedger?
  @State private var description = ""
  @State private var amount = ""
  @State private var category = "application_fee"
  @State private var isLoading = true
  @State private var isSaving = false

  private let categories = [
    ("application_fee", "Application fee"),
    ("deposit", "Deposit"),
    ("tour", "Tour"),
    ("moving", "Moving"),
    ("other", "Other"),
  ]

  private func money(_ cents: Int) -> String {
    (Double(cents) / 100).formatted(.currency(code: "USD"))
  }

  private var parsedAmountCents: Int? {
    guard let dollars = Double(amount.replacingOccurrences(of: ",", with: "")), dollars > 0 else {
      return nil
    }
    return Int((dollars * 100).rounded())
  }

  private var canAddExpense: Bool {
    !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && parsedAmountCents != nil
      && !isSaving
  }

  private func addExpense() {
    guard let amountCents = parsedAmountCents else { return }
    isSaving = true
    Task {
      ledger = await appModel.addBoardExpense(
        description: description,
        category: category,
        amountCents: amountCents
      )
      if ledger != nil {
        description = ""
        amount = ""
      }
      isSaving = false
    }
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          if isLoading {
            ProgressView("Loading group ledger…")
              .tint(HomeboardPalette.accent)
              .frame(maxWidth: .infinity)
              .padding(.vertical, 36)
          } else if let ledger {
            VStack(alignment: .leading, spacing: 10) {
              Text("GROUP TOTAL")
                .font(.system(size: 10, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(HomeboardPalette.tertiaryText)
              Text(money(ledger.totalCents))
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(HomeboardPalette.primaryText)
              Text("Split equally across current board members. Positive balances mean that person paid more than their share.")
                .font(.caption)
                .foregroundStyle(HomeboardPalette.secondaryText)
            }
            .padding(16)
            .sharedSurface(cornerRadius: 20)

            VStack(alignment: .leading, spacing: 10) {
              SharedSectionTitle(title: "Balances", trailing: nil)
              ForEach(ledger.balances) { balance in
                HStack {
                  Text(balance.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(HomeboardPalette.primaryText)
                  Spacer()
                  Text(balance.balanceCents >= 0 ? "+\(money(balance.balanceCents))" : "−\(money(-balance.balanceCents))")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(balance.balanceCents >= 0 ? HomeboardPalette.success : HomeboardPalette.accentSecondary)
                }
              }
            }
            .padding(16)
            .sharedSurface(cornerRadius: 20)

            VStack(alignment: .leading, spacing: 12) {
              SharedSectionTitle(title: "Add expense", trailing: "You paid")
              TextField("What was it for?", text: $description)
                .textFieldStyle(.roundedBorder)
              TextField("Amount", text: $amount)
                .keyboardType(.decimalPad)
                .textFieldStyle(.roundedBorder)
              Picker("Category", selection: $category) {
                ForEach(categories, id: \.0) { value, label in Text(label).tag(value) }
              }
              .pickerStyle(.menu)
              .tint(HomeboardPalette.accent)
              Button(action: addExpense) {
                HStack {
                  if isSaving {
                    ProgressView().tint(Color.black)
                  }
                  Text(isSaving ? "Adding…" : "Add to ledger")
                }
                .font(.headline)
                .foregroundStyle(Color.black)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(HomeboardPalette.accent)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
              }
              .buttonStyle(HomeboardAreaButtonStyle())
              .disabled(!canAddExpense)
            }
            .padding(16)
            .sharedSurface(cornerRadius: 20)

            VStack(alignment: .leading, spacing: 10) {
              SharedSectionTitle(title: "History", trailing: "\(ledger.expenses.count)")
              if ledger.expenses.isEmpty {
                Text("No shared expenses yet.")
                  .font(.subheadline)
                  .foregroundStyle(HomeboardPalette.secondaryText)
              } else {
                ForEach(ledger.expenses) { expense in
                  HStack {
                    VStack(alignment: .leading, spacing: 2) {
                      Text(expense.description)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(HomeboardPalette.primaryText)
                      Text("Paid by \(expense.paidByName)")
                        .font(.caption)
                        .foregroundStyle(HomeboardPalette.secondaryText)
                    }
                    Spacer()
                    Text(money(expense.amountCents))
                      .font(.subheadline.weight(.bold))
                      .foregroundStyle(HomeboardPalette.primaryText)
                  }
                }
              }
            }
            .padding(16)
            .sharedSurface(cornerRadius: 20)
          }
        }
        .padding(18)
      }
      .background(HomeboardPalette.background.ignoresSafeArea())
      .navigationTitle("Group money")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
      .task {
        ledger = await appModel.loadBoardExpenses()
        isLoading = false
      }
    }
  }
}

struct SharedRecentlyDeletedSheet: View {
  @Environment(AppModel.self) private var appModel
  @Environment(\.dismiss) private var dismiss
  @State private var restoringListingID: ListingPreview.ID?
  @State private var isClearing = false
  @State private var confirmsClear = false

  private var listings: [ListingPreview] {
    appModel.recentlyDeletedListings
  }

  var body: some View {
    NavigationStack {
      ZStack {
        WorkspaceBackgroundView()

        ScrollView(.vertical, showsIndicators: false) {
          VStack(alignment: .leading, spacing: 16) {
            SharedPageHeader(
              eyebrow: "Recovery",
              title: "Recently Deleted",
              subtitle: "Listings stay here for seven days, then Homeboard removes them automatically. Restoring puts a listing back for the whole group."
            )

            if listings.isEmpty {
              VStack(spacing: 12) {
                Image(systemName: "trash.slash.fill")
                  .font(.system(size: 28, weight: .semibold))
                  .foregroundStyle(HomeboardPalette.accent)
                Text("Nothing waiting to be deleted")
                  .font(.headline)
                  .foregroundStyle(HomeboardPalette.primaryText)
                Text("Use Clean listings in Cards to move saved places here.")
                  .font(.subheadline)
                  .foregroundStyle(HomeboardPalette.secondaryText)
                  .multilineTextAlignment(.center)
              }
              .frame(maxWidth: .infinity)
              .padding(.horizontal, 24)
              .padding(.vertical, 34)
              .sharedSurface(cornerRadius: 20)
            } else {
              LazyVStack(spacing: 12) {
                ForEach(listings) { listing in
                  HStack(spacing: 12) {
                    SharedListingArtwork(listing: listing, height: 82, cornerRadius: 14)
                      .frame(width: 96)

                    VStack(alignment: .leading, spacing: 4) {
                      Text(listing.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(HomeboardPalette.primaryText)
                        .lineLimit(2)
                      Text([listing.priceLine, SharedListingText.detailLine(listing)]
                        .filter { !$0.isEmpty }
                        .joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(HomeboardPalette.secondaryText)
                        .lineLimit(2)
                      Text(retentionLine(for: listing.deletedAt))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(HomeboardPalette.danger)
                    }

                    Spacer(minLength: 2)

                    Button {
                      restoringListingID = listing.id
                      Task {
                        _ = await appModel.restoreRecentlyDeletedListing(id: listing.id)
                        restoringListingID = nil
                      }
                    } label: {
                      if restoringListingID == listing.id {
                        ProgressView()
                          .tint(HomeboardPalette.buttonText)
                          .frame(width: 68, height: 36)
                      } else {
                        Text("Restore")
                          .font(.caption.weight(.bold))
                          .foregroundStyle(HomeboardPalette.buttonText)
                          .frame(width: 68, height: 36)
                      }
                    }
                    .background(HomeboardPalette.accent)
                    .clipShape(Capsule())
                    .buttonStyle(HomeboardAreaButtonStyle())
                    .disabled(restoringListingID != nil || isClearing)
                  }
                  .padding(12)
                  .sharedSurface(cornerRadius: 18)
                }
              }

              if appModel.canPermanentlyClearRecentlyDeleted {
                Button(role: .destructive) {
                  confirmsClear = true
                } label: {
                  HStack {
                    if isClearing {
                      ProgressView()
                        .tint(HomeboardPalette.danger)
                    } else {
                      Image(systemName: "trash.fill")
                    }
                    Text(isClearing ? "Clearing…" : "Clear Recently Deleted now")
                    Spacer()
                  }
                  .font(.subheadline.weight(.semibold))
                  .foregroundStyle(HomeboardPalette.danger)
                  .padding(.horizontal, 16)
                  .frame(height: 52)
                  .sharedSurface(cornerRadius: 16)
                }
                .buttonStyle(HomeboardAreaButtonStyle())
                .disabled(isClearing || restoringListingID != nil)
              } else {
                Label(
                  "Only the board owner can permanently clear these before seven days.",
                  systemImage: "lock.fill"
                )
                .font(.caption)
                .foregroundStyle(HomeboardPalette.secondaryText)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .sharedSurface(cornerRadius: 16)
              }
            }
          }
          .padding(.horizontal, 16)
          .padding(.top, 18)
          .padding(.bottom, 34)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .vertical)
      }
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { dismiss() }
            .font(.subheadline.weight(.bold))
            .foregroundStyle(HomeboardPalette.accent)
        }
      }
      .toolbarBackground(HomeboardPalette.background, for: .navigationBar)
    }
    .task {
      await appModel.purgeExpiredRecentlyDeletedListings()
    }
    .confirmationDialog(
      "Clear Recently Deleted?",
      isPresented: $confirmsClear,
      titleVisibility: .visible
    ) {
      Button("Clear permanently", role: .destructive) {
        isClearing = true
        Task {
          _ = await appModel.clearRecentlyDeletedListings()
          isClearing = false
        }
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("This permanently deletes every listing here, including its shared notes, votes, and decisions. It cannot be undone.")
    }
  }

  private func retentionLine(for value: String?) -> String {
    guard let value, let deletedAt = parsedDate(value) else {
      return "Deletes within seven days"
    }
    let remaining = max(0, (7 * 24 * 60 * 60) - Date().timeIntervalSince(deletedAt))
    let days = max(1, Int(ceil(remaining / (24 * 60 * 60))))
    return days == 1 ? "Deletes in 1 day" : "Deletes in \(days) days"
  }

  private func parsedDate(_ value: String) -> Date? {
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return fractional.date(from: value) ?? ISO8601DateFormatter().date(from: value)
  }
}

