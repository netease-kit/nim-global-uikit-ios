import SwiftUI
import NEChatCoreKitOS

/// Viewing an avatar is independent of permission to change it.
/// Persistence stays in the shared editor wrapper and NETeamStore.
struct TeamAvatarPreviewView: View {
  @ObservedObject var store: NETeamStore
  let teamId: String
  let teamTypeRaw: Int
  let name: String
  let onSaved: (NETeamItem?) -> Void

  @Environment(\.dismiss) private var dismiss
  @Environment(\.neSkin) private var skin
  @EnvironmentObject private var appState: NEAppState
  @State private var avatarURL: URL?
  @State private var showsEditor = false
  @State private var isActive = false
  @State private var teamSnapshot: NETeamItem?
  @State private var teamGeneration = UUID()

  init(store: NETeamStore, teamId: String, teamTypeRaw: Int, name: String,
       initialAvatarURL: URL?, onSaved: @escaping (NETeamItem?) -> Void) {
    self.store = store
    self.teamId = teamId
    self.teamTypeRaw = teamTypeRaw
    self.name = name
    self.onSaved = onSaved
    _avatarURL = State(initialValue: initialAvatarURL)
  }

  private var team: NETeamItem? {
    store.teams.first { $0.id == teamId && $0.teamTypeRaw == teamTypeRaw } ?? teamSnapshot
  }

  private var roleRaw: Int? {
    appState.authStore.currentAccountId.flatMap {
      store.ownRole(in: teamId, typeRaw: teamTypeRaw, accountId: $0)
    }
  }

  private var mayEdit: Bool { NETeamAccess(team: team, roleRaw: roleRaw).canEditInfo }

  private var displayedAvatarURL: URL? {
    if let team { return team.avatarURL }
    return avatarURL
  }

  var body: some View {
    GeometryReader { geometry in
      VStack(spacing: 0) {
        HStack {
          Button { dismiss() } label: {
            NEIconView(skin.icons.close, size: 16, color: .white)
              .frame(width: 44, height: 44)
          }
          .accessibilityLabel(NEL10n.text("common_close"))
          .accessibilityIdentifier("group.avatar.close")
          Spacer()
          Text(NEL10n.text("team_avatar_preview_title"))
            .font(.system(size: 17, weight: .semibold))
            .foregroundColor(.white)
          Spacer()
          Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 20)
        Spacer(minLength: 24)
        VStack(spacing: 20) {
          NEAvatarView(url: displayedAvatarURL, name: team?.name ?? name, accountId: teamId, kind: .team,
            size: min(320, max(0, geometry.size.width - 32)))
            .accessibilityIdentifier("group.avatar.largeImage")
          if mayEdit {
            Button {
              guard mayEdit else { return }
              showsEditor = true
            } label: {
              HStack(spacing: 10) {
                NEIconView(skin.icons.edit, size: 20, color: .white)
                Text(NEL10n.text("team_avatar_change"))
                  .font(.system(size: 17))
              }
              .foregroundColor(.white)
              .padding(.horizontal, 20)
              .frame(height: 52)
              .background(Capsule().fill(Color.white.opacity(0.14)))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("group.avatar.change")
          }
        }
        Spacer(minLength: 24)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .background(Color.black.ignoresSafeArea())
    .preferredColorScheme(.dark)
    .task {
      isActive = true
      let generation = UUID()
      teamGeneration = generation
      if roleRaw == nil { store.refreshSendPermission(teamId: teamId, typeRaw: teamTypeRaw) }
      guard store.teams.first(where: { $0.id == teamId && $0.teamTypeRaw == teamTypeRaw }) == nil else { return }
      let accountId = NEAccountContext.accountId
      let value = await store.team(teamId, typeRaw: teamTypeRaw)
      guard !Task.isCancelled, isActive, teamGeneration == generation,
            NEAccountContext.accountId == accountId else { return }
      teamSnapshot = value
    }
    .onDisappear { isActive = false; teamGeneration = UUID() }
    .sheet(isPresented: $showsEditor) {
      TeamAvatarEditorView(store: store, teamId: teamId, teamTypeRaw: teamTypeRaw,
        initialAvatarURL: displayedAvatarURL) {
          let accountId = NEAccountContext.accountId
          Task { @MainActor in
            let updated = await store.team(teamId, typeRaw: teamTypeRaw)
            guard !Task.isCancelled, isActive, NEAccountContext.accountId == accountId else { return }
            if let updated { avatarURL = updated.avatarURL; teamSnapshot = updated }
            onSaved(updated)
          }
        }
      .preferredColorScheme(skin.isDark ? .dark : .light)
    }
  }
}
