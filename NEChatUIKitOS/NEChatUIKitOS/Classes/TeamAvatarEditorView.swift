import SwiftUI
import NEChatCoreKitOS
import UIKit

/// Existing-team persistence around the same draft editor used before creation.
@MainActor
struct TeamAvatarEditorView: View {
  @ObservedObject var store: NETeamStore
  let teamId: String
  let teamTypeRaw: Int
  let initialAvatarURL: URL?
  let onSaved: () -> Void

  @Environment(\.dismiss) private var dismiss
  @Environment(\.neSkin) private var skin
  @EnvironmentObject private var appState: NEAppState
  @State private var draft = NETeamAvatarDraft()
  @State private var isSaving = false
  @State private var loadState: LoadState
  @State private var teamSnapshot: NETeamItem?
  @State private var isActive = false
  @State private var teamGeneration = UUID()
  @State private var uploadTask: Task<Void, Never>?

  private var team: NETeamItem? {
    store.teams.first { $0.id == teamId && $0.teamTypeRaw == teamTypeRaw } ?? teamSnapshot
  }

  private var roleRaw: Int? {
    appState.authStore.currentAccountId.flatMap {
      store.ownRole(in: teamId, typeRaw: teamTypeRaw, accountId: $0)
    }
  }

  private var access: NETeamAccess { NETeamAccess(team: team, roleRaw: roleRaw) }

  // Pending exact-member refreshes hide Save without replacing the local editor draft.
  private var isEditDenied: Bool { team != nil && roleRaw != nil && !access.canEditInfo }

  private enum LoadState { case idle, loading, ready, failed }

  init(store: NETeamStore, teamId: String, teamTypeRaw: Int,
       initialAvatarURL: URL? = nil, onSaved: @escaping () -> Void) {
    _store = ObservedObject(wrappedValue: store)
    self.teamId = teamId
    self.teamTypeRaw = teamTypeRaw
    self.initialAvatarURL = initialAvatarURL
    self.onSaved = onSaved
    _loadState = State(initialValue: initialAvatarURL == nil ? .ready : .idle)
  }

  var body: some View {
    Group {
      if loadState == .ready {
        NETeamAvatarEditor(initialDraft: draft, onCancel: { dismiss() }, onDone: save,
          isSaving: isSaving, allowsSaving: access.canEditInfo)
      } else {
        VStack(spacing: skin.spacing.l) {
          HStack {
            Button(NEL10n.text("common_cancel")) { dismiss() }
              .foregroundColor(skin.colors.accent)
              .accessibilityIdentifier("teamAvatar.load.cancel")
            Spacer()
          }
          Spacer()
          if loadState == .idle || loadState == .loading {
            ProgressView().accessibilityIdentifier("teamAvatar.loading")
          } else {
            Text(NEL10n.text("common_failed"))
              .foregroundColor(skin.colors.textSecondary)
            Button(NEL10n.text("common_retry")) {
              Task { await loadCurrentAvatar() }
            }
            .foregroundColor(skin.colors.accent)
            .accessibilityIdentifier("teamAvatar.load.retry")
          }
          Spacer()
        }
        .font(Font(ne: skin.fonts.body))
        .padding(skin.spacing.xl)
        .background(skin.colors.surface)
      }
    }
    .interactiveDismissDisabled(isSaving)
    .task {
      isActive = true
      let generation = UUID()
      teamGeneration = generation
      if store.teams.first(where: { $0.id == teamId && $0.teamTypeRaw == teamTypeRaw }) == nil {
        let accountId = NEAccountContext.accountId
        let accountGeneration = NEAccountContext.generation
        let value = await store.team(teamId, typeRaw: teamTypeRaw)
        guard !Task.isCancelled, isActive, teamGeneration == generation,
              NEAccountContext.accountId == accountId, NEAccountContext.generation == accountGeneration else { return }
        teamSnapshot = value
      }
      if isEditDenied { dismiss(); return }
      await loadCurrentAvatar()
    }
    .onDisappear {
      isActive = false
      teamGeneration = UUID()
      uploadTask?.cancel()
      uploadTask = nil
    }
    .onChange(of: isEditDenied) { denied in
      if denied {
        uploadTask?.cancel()
        uploadTask = nil
        isSaving = false
        dismiss()
      }
    }
  }

  private func loadCurrentAvatar() async {
    // Do not reinitialize local edits when returning from the camera or album.
    guard loadState == .idle || loadState == .failed, let initialAvatarURL else { return }
    loadState = .loading
    let accountId = NEAccountContext.accountId
    let accountGeneration = NEAccountContext.generation
    let generation = teamGeneration
    do {
      let (fileURL, response) = try await URLSession.shared.download(from: initialAvatarURL)
      defer { try? FileManager.default.removeItem(at: fileURL) }
      guard !Task.isCancelled, isActive, teamGeneration == generation,
            NEAccountContext.accountId == accountId, NEAccountContext.generation == accountGeneration else { return }
      let statusOK = (response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? true
      guard statusOK else { loadState = .failed; return }
      guard let size = try fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize,
            Int64(size) <= NEChatMediaSelectionPolicy.maxFileBytes else { loadState = .failed; return }
      let data = try Data(contentsOf: fileURL, options: .mappedIfSafe)
      draft.selectPhoto(try NEAvatarImageSelection(imageData: data))
      loadState = .ready
    } catch {
      guard !Task.isCancelled, isActive, teamGeneration == generation,
            NEAccountContext.accountId == accountId, NEAccountContext.generation == accountGeneration else { return }
      loadState = .failed
    }
  }

  private func save(_ value: NETeamAvatarDraft) {
    guard access.canEditInfo, !isSaving, loadState == .ready else { return }
    draft = value
    guard let data = value.imageData() else {
      NEToast.show(NEL10n.text("team_avatar_prepare_failed"))
      return
    }
    let accountId = NEAccountContext.accountId
    let accountGeneration = NEAccountContext.generation
    isSaving = true
    let generation = teamGeneration
    uploadTask = store.updateAvatar(teamId: teamId, typeRaw: teamTypeRaw, imageData: data) { ok in
      Task { @MainActor in
        guard isActive, teamGeneration == generation, NEAccountContext.accountId == accountId,
          NEAccountContext.generation == accountGeneration else { return }
        uploadTask = nil
        isSaving = false
        if ok { onSaved(); dismiss() }
        else if isEditDenied { dismiss() }
        else { NEToast.show(NEL10n.text("common_failed")) }
      }
    }
  }
}
