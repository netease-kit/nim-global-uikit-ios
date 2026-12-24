
@MainActor private func teamMembersText(_ count: Int) -> String {
  count == 1 ? NEL10n.text("team_member_count_one") : NEL10n.format("team_members_count", count)
}
import SwiftUI
import UIKit
import NEChatCoreKitOS
struct TeamListView: View {
  @ObservedObject var store: NETeamStore
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin

  var body: some View {
    List(store.teams) { team in
      Button {
        guard let accountId = appState.authStore.currentAccountId else { return }
        appState.router.push(.chat(conversationId: "\(accountId)|2|\(team.id)", type: .team))
      } label: {
        HStack(spacing: skin.spacing.m) {
          NEAvatarView(url: team.avatarURL, name: team.name, accountId: team.id, kind: .team)
          VStack(alignment: .leading, spacing: 2) {
            Text(team.name).font(Font(ne: skin.fonts.body)).foregroundColor(skin.colors.textPrimary)
            Text(teamMembersText(team.memberCount)).font(Font(ne: skin.fonts.caption)).foregroundColor(skin.colors.textSecondary)
          }
          Spacer()
          NEIconView(skin.icons.chevron, size: 18, color: skin.colors.textPlaceholder)
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(skin.colors.textPlaceholder)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .listRowBackground(skin.colors.surface)
    }
    .listStyle(.plain)
    .background(skin.colors.canvas)
    .overlay {
      if store.teams.isEmpty {
        if store.isLoadingTeams {
          NELoadingView(style: .skeleton(rows: 6))
        } else if store.teamsLoadFailed {
          NEEmptyStateView(assetIcon: "tab_contacts", title: NEL10n.text("common_failed"),
                           message: NEL10n.text("team_groups_load_failed"), actionTitle: NEL10n.text("common_retry")) {
            store.load()
          }
        } else {
          NEEmptyStateView(assetIcon: "tab_contacts", title: NEL10n.text("team_no_groups"), message: NEL10n.text("team_search_hint"))
        }
      }
    }
    .navigationTitle(NEL10n.text("contacts_groups"))
    .navigationBarTitleDisplayMode(.inline)
    .tint(skin.colors.accent)
    .onAppear { store.load() }
    .refreshable { store.load() }
  }
}

struct TeamSearchView: View {
  @ObservedObject var store: NETeamStore
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin
  @State private var keyword = ""

  var body: some View {
    VStack(spacing: 0) {
      NESearchBar(text: $keyword, placeholder: NEL10n.text("team_search_group")) { text in
        store.search(keyword: text)
      }
      .padding(.horizontal, skin.spacing.xl)
      .padding(.vertical, 10)
      .onChange(of: keyword) { value in
        store.searchInputDidChange(value)
      }

      NESearchResultsContainer(isLoading: store.isSearching) {
        if !store.searchResults.isEmpty {
          List(store.searchResults) { team in
            HStack(spacing: skin.spacing.m) {
              Button { open(team) } label: {
                HStack(spacing: skin.spacing.m) {
                  NEAvatarView(url: team.avatarURL, name: team.name, accountId: team.id, kind: .team)
                  VStack(alignment: .leading, spacing: 2) {
                    Text(team.name).font(Font(ne: skin.personListFont)).foregroundColor(skin.colors.textPrimary)
                    Text(NEL10n.format("team_id_format", team.id))
                      .font(Font(ne: skin.fonts.caption)).foregroundColor(skin.colors.textSecondary)
                  }
                  .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              if !store.containsCurrentTeam(team) {
                Button(NEL10n.text("team_join_request_short")) { open(team) }
                  .font(Font(ne: skin.fonts.caption))
                  .foregroundColor(skin.colors.onAccent)
                  .padding(.horizontal, skin.spacing.s)
                  .padding(.vertical, skin.spacing.xs)
                  .background(Capsule().fill(skin.colors.accent))
                  .buttonStyle(.plain)
                  .accessibilityIdentifier("group.search.request.\(team.id)")
              }
            }
            .frame(minHeight: skin.size.rowHeight)
            .listRowInsets(EdgeInsets(top: 0, leading: skin.spacing.xl, bottom: 0, trailing: skin.spacing.xl))
            .listRowBackground(skin.colors.surface)
            .accessibilityIdentifier("group.search.result.\(team.id)")
            .disabled(store.searchResultsKeyword != keyword.trimmingCharacters(in: .whitespacesAndNewlines))
          }
          .listStyle(.plain)
        } else if store.searchFailed && store.searchResultsKeyword.isEmpty {
          NEEmptyStateView(assetIcon: "search", title: NEL10n.text("common_failed"),
            message: NEL10n.text("list_load_failed_message"), actionTitle: NEL10n.text("common_retry")) {
              store.search(keyword: keyword)
            }
        } else if !store.searchResultsKeyword.isEmpty {
          NEEmptyStateView(assetIcon: "tab_contacts", title: NEL10n.text("team_no_groups"), message: NEL10n.text("team_search_hint"))
        } else {
          Color.clear
        }
      }
      if store.searchFailed && !store.searchResultsKeyword.isEmpty {
        Button(NEL10n.text("common_retry")) { store.search(keyword: keyword) }
          .font(Font(ne: skin.fonts.body))
          .foregroundColor(skin.colors.accent)
          .padding(skin.spacing.m)
      }
    }
    .background(skin.colors.canvas)
    .navigationTitle(NEL10n.text("team_search_group"))
    .navigationBarTitleDisplayMode(.inline)
    .tint(skin.colors.accent)
    .onAppear {
      store.prepareForCurrentAccount()
      // Refresh B's joined-team snapshot before deciding whether a search
      // result should open chat or the join card.  The Store is retained across
      // logout/login, so relying on the previous page's list can misroute an
      // unjoined team into the unavailable-team flow.
      store.load()
      if keyword.isEmpty { store.search(keyword: "") }
    }
    .onDisappear { store.cancelSearch() }
    .onChange(of: appState.authStore.currentAccountId) { _ in
      keyword = ""
      store.prepareForCurrentAccount()
      store.load()
      store.search(keyword: "")
    }
  }

  private func open(_ team: NETeamItem) {
    guard !store.isSearching,
          store.searchResultsKeyword == keyword.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
    NEKeyboard.dismiss()
    store.prepareForCurrentAccount()
    if store.containsCurrentTeam(team) {
      guard let accountId = appState.authStore.currentAccountId else { return }
      appState.router.push(.chat(conversationId: "\(accountId)|2|\(team.id)", type: .team))
    } else {
      appState.router.push(.teamCard(teamId: team.id, teamTypeRaw: team.teamTypeRaw))
    }
  }
}

/// An explicit search-result preview. Unknown identity on the member profile never
/// becomes a join page; only the teamCard route constructs this presentation.
struct TeamJoinProfileView: View {
  @ObservedObject var store: NETeamStore
  let teamId: String
  let teamTypeRaw: Int
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin
  @ObservedObject private var profiles = NEProfileResolver.shared
  @State private var snapshot: NETeamItem?
  @State private var pageIsActive = false
  @State private var requestGeneration = UUID()
  @State private var isLoading = true
  @State private var isApplying = false

  private var team: NETeamItem? {
    store.teams.first { $0.id == teamId && $0.teamTypeRaw == teamTypeRaw }
      ?? snapshot ?? store.searchResults.first { $0.id == teamId && $0.teamTypeRaw == teamTypeRaw }
  }

  private var isJoined: Bool {
    store.containsCurrentTeam(id: teamId, typeRaw: teamTypeRaw)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: skin.spacing.xl) {
        if let team {
          HStack(spacing: skin.spacing.m) {
            NEAvatarView(url: team.avatarURL, name: team.name, accountId: team.id, kind: .team, size: skin.size.avatarLarge)
            VStack(alignment: .leading, spacing: skin.spacing.xs) {
              Text(team.name).font(.system(size: 24, weight: .semibold)).foregroundColor(skin.colors.textPrimary)
              Text(NEL10n.format("team_id_format", team.id))
                .font(Font(ne: skin.fonts.body)).foregroundColor(skin.colors.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          }
          .padding(.horizontal, skin.spacing.xl)
          if !team.intro.isEmpty {
            Text(team.intro).font(Font(ne: skin.fonts.body)).foregroundColor(skin.colors.textPrimary)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.horizontal, skin.spacing.xl)
          }
          if !team.ownerAccountId.isEmpty {
            HStack(spacing: skin.spacing.m) {
              NEAvatarView(url: profiles.avatarURL(accountId: team.ownerAccountId),
                           name: profiles.displayName(accountId: team.ownerAccountId), accountId: team.ownerAccountId)
              Text(profiles.displayName(accountId: team.ownerAccountId))
                .font(Font(ne: skin.personListFont)).foregroundColor(skin.colors.textPrimary)
              Spacer(minLength: skin.spacing.s)
              TeamRoleBadge(role: 1)
            }
            .padding(.horizontal, skin.spacing.m)
            .frame(minHeight: skin.size.rowHeight)
            .background(RoundedRectangle(cornerRadius: skin.radius.card).fill(skin.colors.surface))
            .padding(.horizontal, skin.spacing.m)
            .accessibilityIdentifier("group.card.owner")
          }
        } else if isLoading {
          NELoadingView(style: .skeleton(rows: 3))
        } else {
          NEEmptyStateView(assetIcon: "tab_contacts", title: NEL10n.text("common_failed"),
                           message: NEL10n.text("team_groups_load_failed"), actionTitle: NEL10n.text("common_retry")) {
            Task { await load() }
          }
        }
      }
      .padding(.top, 24)
      .padding(.bottom, skin.spacing.xl)
    }
    .background { NEProfileBackdropView(background: skin.colors.surfaceAlt) }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      Button { applyOrOpen() } label: {
        HStack {
          if isApplying { ProgressView().tint(skin.colors.onAccent) }
          Text(NEL10n.text(isJoined ? "friend_message" : "team_join_request"))
            .font(Font(ne: skin.fonts.body))
        }
        .foregroundColor(skin.colors.onAccent)
        .frame(maxWidth: .infinity, minHeight: 40)
        .background(Capsule().fill(skin.colors.accent))
      }
      .buttonStyle(.plain)
      .disabled(team == nil || isApplying)
      .padding(.horizontal, skin.spacing.xl)
      .padding(.vertical, skin.spacing.xl)
      .accessibilityIdentifier("group.card.join")
    }
    .navigationTitle("")
    .navigationBarTitleDisplayMode(.inline)
    .tint(skin.colors.accent)
    .accessibilityIdentifier("group.card")
    .task { pageIsActive = true; await load() }
    .onDisappear { pageIsActive = false; requestGeneration = UUID(); isApplying = false }
  }

  @MainActor private func load() async {
    let generation = UUID()
    requestGeneration = generation
    let accountId = NEAccountContext.accountId
    let accountGeneration = NEAccountContext.generation
    isLoading = true
    if let initial = team { snapshot = initial }
    let current = await store.team(teamId, typeRaw: teamTypeRaw)
    guard !Task.isCancelled, pageIsActive, requestGeneration == generation,
          NEAccountContext.accountId == accountId,
          NEAccountContext.generation == accountGeneration else { return }
    if let current { snapshot = current }
    isLoading = false
    if let owner = team?.ownerAccountId, !owner.isEmpty { await profiles.resolveUsers([owner]) }
  }

  private func applyOrOpen() {
    guard !isApplying, let accountId = appState.authStore.currentAccountId, team != nil else { return }
    if isJoined {
      appState.router.push(.chat(conversationId: "\(accountId)|2|\(teamId)", type: .team))
      return
    }
    guard NENetworkMonitor.shared.isConnected else { NEToast.show(NEL10n.text("network_error")); return }
    let generation = requestGeneration
    let accountGeneration = NEAccountContext.generation
    isApplying = true
    store.applyJoinWithOutcome(teamId: teamId, typeRaw: teamTypeRaw) { outcome in
      guard pageIsActive, requestGeneration == generation,
            appState.authStore.currentAccountId == accountId,
            NEAccountContext.generation == accountGeneration else { return }
      isApplying = false
      switch outcome {
      case .joined:
        appState.router.push(.chat(conversationId: "\(accountId)|2|\(teamId)", type: .team))
      case .pendingApproval:
        NEToast.show(NEL10n.text("team_apply_sent"))
      case .failed:
        NEToast.show(NEL10n.text("team_apply_failed"))
      }
    }
  }
}

struct TeamProfileView: View {
  @ObservedObject var store: NETeamStore
  @ObservedObject var conversationStore: NEConversationStore
  let teamId: String
  let teamTypeRaw: Int

  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin
  @ObservedObject private var profiles = NEProfileResolver.shared
  @State private var teamSnapshot: NETeamItem?
  @State private var editingName = true

  private var team: NETeamItem? {
    store.teams.first { $0.id == teamId && $0.teamTypeRaw == teamTypeRaw } ?? teamSnapshot
  }

  private var teamMembers: [NETeamMemberItem] {
    store.members(in: teamId, typeRaw: teamTypeRaw)
  }
  @State private var showsEdit = false
  @State private var isIntroExpanded = false

  private var myRole: Int {
    guard let accountId = appState.authStore.currentAccountId else { return -1 }
    return store.ownRole(in: teamId, typeRaw: teamTypeRaw, accountId: accountId) ?? -1
  }
  @State private var editName = ""
  @State private var editIntro = ""
  @State private var showsAvatarPreview = false
  @State private var isUpdatingPermission = false
  @State private var pageIsActive = false

  @State private var pendingPermission: NETeamPermissionRequest?

  private var permissionOwner: NETeamPermissionOwner {
    NETeamPermissionOwner(teamId: teamId, teamTypeRaw: teamTypeRaw,
      accountId: appState.authStore.currentAccountId, sessionGeneration: NEAccountContext.generation)
  }
  @State private var showsLeaveConfirm = false
  @State private var showsDismissConfirm = false
  @State private var showsNicknameEdit = false
  @State private var nicknameDraft = ""

  private var conversation: NEConversationItem? {
    conversationStore.items.first { $0.targetId == teamId && $0.type == .team }
  }

  private var access: NETeamAccess { NETeamAccess(team: team, roleRaw: myRole) }
  private var canManage: Bool { access.canManage }
  private var canInvite: Bool { access.canAddMember }
  private var canEditInfo: Bool { access.canEditInfo }

  private var teamConversationId: String {
    "\(appState.authStore.currentAccountId ?? NEAccountContext.accountId ?? "")|2|\(teamId)"
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 16) {
        profileHeaderSection
        if let profileIntroSection { profileIntroSection }
        profileMembersSection
        profileSettingsSection
        if let profileMySettingsSection { profileMySettingsSection }
        if canManage { profilePermissionsSection }
        if access.isMember { profileExitSection }
      }
      .padding(.horizontal, 12)
      .padding(.top, 24)
      .padding(.bottom, 40)
    }
    .background {
      NEProfileBackdropView(background: skin.colors.surfaceAlt, artworkAsset: "team_profile_backdrop", artworkHeight: 364)
    }
    .navigationTitle(NEL10n.text("team_info"))
    .navigationBarTitleDisplayMode(.inline)
    .tint(skin.colors.accent)
    .toolbar {
      ToolbarItem(placement: .navigationBarTrailing) {
        Group {
          if access.showsMore {
            Menu {
              if canEditInfo {
                Button(NEL10n.text("team_edit_name")) {
                  guard canEditInfo else { return }
                  editName = team?.name ?? ""
                  editingName = true
                  showsEdit = true
                }
                .accessibilityIdentifier("group.profile.menu.editName")
                if team?.isDiscussion == false {
                  Button(NEL10n.text("team_edit_description")) {
                    guard canEditInfo else { return }
                    editIntro = team?.intro ?? ""
                    editingName = false
                    showsEdit = true
                  }
                  .accessibilityIdentifier("group.profile.menu.editDescription")
                }
              }
            } label: {
              NEIconView(skin.icons.more, size: 24, color: skin.colors.textPrimary)
                .modifier(NEGlassCircleControl(placement: .nativeToolbar))
            }
            .accessibilityLabel(NEL10n.text("chat_more_actions"))
            .accessibilityIdentifier("group.profile.menu")
          }
        }
      }
    }
    .task {
      pageIsActive = true
      let accountId = NEAccountContext.accountId
      let sessionGeneration = NEAccountContext.generation
      let snapshot: NETeamItem?
      if let cached = store.teams.first(where: { $0.id == teamId && $0.teamTypeRaw == teamTypeRaw }) {
        snapshot = cached
      } else {
        snapshot = await store.team(teamId, typeRaw: teamTypeRaw)
      }
      guard !Task.isCancelled, pageIsActive, NEAccountContext.accountId == accountId,
            NEAccountContext.generation == sessionGeneration else { return }
      teamSnapshot = snapshot
      store.loadMembersIfNeeded(teamId: teamId, typeRaw: teamTypeRaw)
    }
    .onDisappear { pageIsActive = false; pendingPermission = nil }
    .onChange(of: permissionOwner) { _ in pendingPermission = nil }
    .onChange(of: access) { current in
      if !current.canManage { pendingPermission = nil }
      if store.invalidReason(in: teamId, typeRaw: teamTypeRaw) != nil {
        showsAvatarPreview = false
      }
      if team != nil {
        if !current.canEditInfo { showsEdit = false }
        if !current.canEditNickname { showsNicknameEdit = false }
      }
      if !current.canDismiss { showsDismissConfirm = false }
      if !current.isMember || current.canDismiss { showsLeaveConfirm = false }
    }
    .background { permissionSheet }
    .fullScreenCover(isPresented: $showsNicknameEdit) {
      NEFieldEditView(title: NEL10n.text("team_edit_nickname"), text: $nicknameDraft,
                      characterLimit: 30, showsCharacterCount: true, onCancel: { showsNicknameEdit = false }) {
        guard access.canEditNickname else { return }
        guard let accountId = appState.authStore.currentAccountId else { return }
        store.updateMyNick(teamId: teamId, typeRaw: teamTypeRaw, accountId: accountId, nick: String(nicknameDraft.prefix(30))) { ok in
          if ok {
            // The SDK member callback updates the shared page in place.
            showsNicknameEdit = false
          } else {
            NEToast.show(NEL10n.text("common_failed"))
          }
        }
      }
    }
    .fullScreenCover(isPresented: $showsAvatarPreview) {
      TeamAvatarPreviewView(store: store, teamId: teamId, teamTypeRaw: teamTypeRaw,
                            name: team?.name ?? teamId, initialAvatarURL: team?.avatarURL,
                            onSaved: { updated in
                              if let updated { teamSnapshot = updated }
                            })
    }
    .neConfirmDialog(
      isPresented: $showsDismissConfirm,
      title: NEL10n.text("team_disband_group"),
      message: NEL10n.text("team_disband_hint"),
      confirmTitle: NEL10n.text("common_delete"),
      cancelTitle: NEL10n.text("common_cancel"),
      destructive: true
    ) {
      guard access.canDismiss else { return }
      appState.teamStore.dismiss(teamId: teamId, typeRaw: teamTypeRaw) { ok in
        if ok {
          conversationStore.reload()
          appState.router.popToRoot()
        }
      }
    }
    .fullScreenCover(isPresented: $showsEdit) {
      if editingName {
        NEFieldEditView(title: NEL10n.text("team_edit_name"), text: $editName,
                        characterLimit: 30, showsCharacterCount: true, onCancel: { showsEdit = false },
                        canSubmit: { canEditInfo && !editName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
          saveProfileInfo(name: editName, intro: nil)
        }
      } else {
        NEFieldEditView(title: NEL10n.text("team_edit_description"), text: $editIntro,
                        characterLimit: 100, multiline: true, showsCharacterCount: true,
                        onCancel: { showsEdit = false }) {
          saveProfileInfo(name: nil, intro: editIntro)
        }
      }
    }
  }

  private func saveProfileInfo(name: String?, intro: String?) {
    guard canEditInfo else { return }
    store.updateInfo(
      teamId: teamId,
      typeRaw: teamTypeRaw,
      name: name.map { String($0.prefix(30)) },
      intro: intro.map { String($0.prefix(100)) }
    ) { ok in
      Task { @MainActor in
        if ok {
          teamSnapshot = await store.team(teamId, typeRaw: teamTypeRaw)
          showsEdit = false
        } else {
          NEToast.show(NEL10n.text("common_failed"))
        }
      }
    }
  }
  private var profileHeaderSection: AnyView {
    AnyView(
      HStack(alignment: .center, spacing: 12) {
        Button {
          showsAvatarPreview = true
        } label: {
          ZStack {
            NEAvatarView(
              url: team?.avatarURL,
              name: team?.name ?? teamId,
              accountId: teamId,
              kind: .team,
              size: 80
            )
            Circle().fill(Color.clear)
          }
          .frame(width: 80, height: 80)
        }
        .buttonStyle(.plain)
        .contentShape(Circle())
        .simultaneousGesture(TapGesture().onEnded { showsAvatarPreview = true })
        .accessibilityLabel(NEL10n.text("team_avatar_preview_title"))
        .accessibilityIdentifier("group.avatar.preview")
        VStack(alignment: .leading, spacing: 6) {
          Text(team?.name ?? teamId)
            .font(.system(size: 24, weight: .semibold))
            .foregroundColor(skin.colors.textPrimary)
          Button {
            UIPasteboard.general.string = teamId
            NEToast.show(NEL10n.text("common_copied"))
          } label: {
            Text(NEL10n.format("team_id_format", teamId))
              .font(Font(ne: skin.fonts.caption))
              .foregroundColor(skin.colors.textSecondary)
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier("group.id.copy")
        }
        Spacer(minLength: 0)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 8)
    )
  }

  private var profileIntroSection: AnyView? {
    guard let intro = team?.intro, !intro.isEmpty else { return nil }
    return AnyView(
      VStack(alignment: .leading, spacing: 4) {
        Text(intro)
          .font(Font(ne: skin.fonts.body))
          .foregroundColor(skin.colors.textSecondary)
          .lineLimit(isIntroExpanded ? nil : 3)
          .frame(maxWidth: .infinity, alignment: .leading)
        Button(NEL10n.text(isIntroExpanded ? "team_intro_less" : "team_intro_more")) {
          isIntroExpanded.toggle()
        }
        .font(Font(ne: skin.fonts.body))
        .foregroundColor(skin.colors.accent)
        .frame(maxWidth: .infinity, alignment: .trailing)
      }
      .padding(.horizontal, 8)
    )
  }

  private var profileMembersSection: AnyView {
    AnyView(
      VStack(alignment: .leading, spacing: skin.spacing.s) {
        Button {
          appState.router.push(.teamMembers(teamId: teamId, teamTypeRaw: teamTypeRaw))
        } label: {
          HStack {
            Text(NEL10n.text("team_members"))
              .font(.system(size: 17, weight: .semibold))
              .foregroundColor(skin.colors.textPrimary)
            Spacer()
            Text(teamMembersText(team?.memberCount ?? teamMembers.count))
              .font(.system(size: 15))
              .foregroundColor(skin.colors.textSecondary)
            NEIconView(skin.icons.chevron, size: 14, color: skin.colors.textPlaceholder)
          }
          .frame(minHeight: 46)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) {
          Rectangle().fill(skin.colors.separator).frame(height: 0.5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("group.members")
        .accessibilityLabel("\(NEL10n.text("team_members")) (\(team?.memberCount ?? teamMembers.count))")
        .accessibilityAddTraits(.isButton)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 5), spacing: 0) {
          if canInvite {
            Button {
              guard canInvite else {
                NEToast.show(NEL10n.text("common_no_permission"))
                return
              }
              appState.router.push(.teamMemberPicker(teamId: teamId, teamTypeRaw: teamTypeRaw))
            } label: {
              VStack(spacing: 4) {
                ZStack {
                  Circle().fill(skin.colors.surfaceAlt).frame(width: 44, height: 44)
                  NEIconView(skin.icons.plus, size: 18, color: skin.colors.textSecondary)
                }
                Text(NEL10n.text("team_add"))
                  .font(Font(ne: skin.fonts.body))
                  .foregroundColor(skin.colors.textSecondary)
                  .frame(minHeight: 23)
              }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("group.members.add")
          }
          ForEach(teamMembers.prefix(canInvite ? 4 : 5)) { member in
            VStack(spacing: 4) {
              NEAvatarView(url: avatarURL(for: member.accountId), name: profiles.displayName(accountId: member.accountId, teamNick: member.teamNick), accountId: member.accountId, size: 44)
              Text(profiles.displayName(accountId: member.accountId, teamNick: member.teamNick))
                .font(Font(ne: skin.fonts.body))
                .foregroundColor(skin.colors.textSecondary)
                .lineLimit(1)
                .frame(width: 56)
                .frame(minHeight: 23)
            }
          }
        }
        .padding(.vertical, 4)
        if store.ownRoleLoadFailed(in: teamId, typeRaw: teamTypeRaw) {
          HStack {
            Text(NEL10n.text("common_failed"))
              .foregroundColor(skin.colors.textSecondary)
            Spacer()
            Button(NEL10n.text("common_retry")) {
              store.refreshSendPermission(teamId: teamId, typeRaw: teamTypeRaw, invalidatingKnownRole: false)
            }
            .foregroundColor(skin.colors.accent)
            .accessibilityIdentifier("group.role.retry")
          }
        } else if store.membersLoadFailed {
          Button(NEL10n.text("common_retry")) { store.loadMembers(teamId: teamId, typeRaw: teamTypeRaw) }
            .foregroundColor(skin.colors.accent)
        } else if (myRole < 0 && store.invalidReason(in: teamId, typeRaw: teamTypeRaw) == nil)
                    || (store.isLoadingMembers && teamMembers.isEmpty) {
          ProgressView().frame(maxWidth: .infinity)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .modifier(NEProfileSectionCard())
    )
  }

  private var profileSettingsSection: AnyView {
    AnyView(
      VStack(spacing: 0) {
        sectionHeading(NEL10n.text("tab_settings"))
        settingRow(NEL10n.text("team_mark")) {
          appState.router.push(.pinned(conversationId: teamConversationId, conversationTypeRaw: 2))
        }
        settingRow(NEL10n.text("team_history")) {
          appState.router.push(.chatSearch(conversationId: teamConversationId, type: .team))
        }
        toggleRow(NEL10n.text("team_notifications"), isOn: Binding(
          get: { !conversationStore.isMuted(conversationId: teamConversationId) },
          set: { value in
            conversationStore.setMuted(conversationId: teamConversationId, targetId: teamId,
                                       type: .team, muted: !value, teamTypeRaw: teamTypeRaw)
          }
        ))
        toggleRow(NEL10n.text("team_pin_chat"), isOn: Binding(
          get: { conversation?.isPinned ?? false },
          set: { value in
            Task { @MainActor in
              let item: NEConversationItem?
              if let conversation { item = conversation }
              else { item = await conversationStore.ensureConversation(conversationId: teamConversationId) }
              guard let item else { NEToast.show(NEL10n.text("common_failed")); return }
              conversationStore.setPinned(item, pinned: value)
            }
          }
        ))
      }
      .modifier(NEProfileSectionCard())
    )
  }

  private var profileMySettingsSection: AnyView? {
    guard access.canEditNickname || access.canMuteAll else { return nil }
    return AnyView(
      VStack(spacing: 0) {
        sectionHeading(NEL10n.text("team_my_setting"))
        if access.canEditNickname {
          settingRow(NEL10n.text("team_my_nickname")) {
            guard access.canEditNickname else { return }
            if let accountId = appState.authStore.currentAccountId {
              nicknameDraft = teamMembers.first(where: { $0.accountId == accountId })?.teamNick ?? ""
            } else {
              nicknameDraft = ""
            }
            showsNicknameEdit = true
          }
          .accessibilityIdentifier("group.nickname")
        }
        if access.canMuteAll {
          toggleRow(NEL10n.text("team_group_mute"), isOn: Binding(
            get: { team?.chatBannedModeRaw == 1 },
            set: { value in
              guard access.canMuteAll else { return }
              let accountId = NEAccountContext.accountId
              let sessionGeneration = NEAccountContext.generation
              appState.teamStore.setMuteAll(teamId: teamId, typeRaw: teamTypeRaw, banned: value) { ok in
                Task { @MainActor in
                  guard pageIsActive, NEAccountContext.accountId == accountId,
                        NEAccountContext.generation == sessionGeneration else { return }
                  if !ok { NEToast.show(NEL10n.text("common_failed")) }
                  if ok {
                    teamSnapshot = appState.teamStore.applyLocalTeamUpdate(
                      teamId: teamId, typeRaw: teamTypeRaw, chatBannedModeRaw: value ? 1 : 0)
                  }
                }
              }
            }
          ))
        }
      }
      .modifier(NEProfileSectionCard())
    )
  }

  private var profilePermissionsSection: AnyView {
    AnyView(
      VStack(spacing: 0) {
        sectionHeading(NEL10n.text("team_permission"))
        if access.canManageAdmins {
          settingRow(NEL10n.text("team_admins")) {
            guard access.canManageAdmins else { return }
            appState.router.push(.teamAdmins(teamId: teamId, teamTypeRaw: teamTypeRaw))
          }
          .accessibilityIdentifier("group.permission.admins")
        }
        NETeamPermissionMenu(title: NEL10n.text("team_invite_permission"),
          value: team?.inviteModeRaw == 1 ? NEL10n.text("team_everyone") : NEL10n.text("team_owner"),
          identifier: "group.permission.invite") { openPermission(.invite) }
        NETeamPermissionMenu(title: NEL10n.text("team_edit_permission"),
          value: team?.updateInfoModeRaw == 1 ? NEL10n.text("team_everyone") : NEL10n.text("team_owner"),
          identifier: "group.permission.edit") { openPermission(.editInfo) }
        toggleRow(NEL10n.text("team_require_consent"), isOn: Binding(
          get: { team?.agreeModeRaw == 0 },
          set: { value in
            guard canManage else {
              NEToast.show(NEL10n.text("common_no_permission"))
              return
            }
            updatePermission(agreeMode: value ? 0 : 1)
          }
        ))
        .accessibilityIdentifier("group.permission.consent")
        toggleRow(NEL10n.text("team_join_need_approval"), isOn: Binding(
          get: { team?.joinModeRaw == 1 },
          set: { value in
            guard canManage else { return }
            updatePermission(joinMode: value ? 1 : 0)
          }
        ))
        .accessibilityIdentifier("group.permission.approval")
      }
      .disabled(isUpdatingPermission)
      .modifier(NEProfileSectionCard())
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("group.permissions")
    )
  }

  private var profileExitSection: AnyView {
    AnyView(
      Button {
        if access.canDismiss { showsDismissConfirm = true }
        else { showsLeaveConfirm = true }
      } label: {
        Text(NEL10n.text(access.canDismiss ? "team_disband_group" : "team_leave_group"))
          .font(Font(ne: skin.fonts.body))
          .foregroundColor(skin.colors.dangerInk)
          .multilineTextAlignment(.center)
          .frame(maxWidth: .infinity, minHeight: 56, alignment: .center)
          .contentShape(Rectangle())
          .accessibilityIdentifier("group.profile.exit.label")
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("group.profile.exit")
      .modifier(NEProfileSectionCard())
      .alert(NEL10n.text("team_leave_group"), isPresented: $showsLeaveConfirm) {
        Button(NEL10n.text("common_cancel"), role: .cancel) {}
        Button(NEL10n.text("team_leave_group"), role: .destructive) {
          guard access.isMember, !access.canDismiss else { return }
          appState.teamStore.leave(teamId: teamId, typeRaw: teamTypeRaw) { ok in
            Task { @MainActor in
              if ok {
                conversationStore.reload()
                appState.router.popToRoot()
              }
            }
          }
        }
      }
    )
  }

  private func sectionHeading(_ title: String) -> some View {
    Text(title)
      .font(.system(size: 17, weight: .semibold))
      .foregroundColor(skin.colors.textPrimary)
      .frame(maxWidth: .infinity, alignment: .leading)
      .frame(minHeight: 46)
      .overlay(alignment: .bottom) {
        Rectangle().fill(skin.colors.separator).frame(height: 0.5)
      }
      .padding(.bottom, 8)
  }

  private var permissionSheet: AnyView {
    let request = pendingPermission
    let selectedValue = request?.kind == .invite ? team?.inviteModeRaw ?? 0 : team?.updateInfoModeRaw ?? 0
    return AnyView(NETeamPermissionSheet(request: request, selectedValue: selectedValue,
      isEnabled: pageIsActive && canManage && !isUpdatingPermission
        && request?.owner == permissionOwner && permissionOwner.accountId == NEAccountContext.accountId,
      onSelect: selectPermission, onCancel: cancelPermission))
  }

  private func openPermission(_ permission: NETeamPermissionKind) {
    guard pageIsActive, canManage, !isUpdatingPermission, team != nil,
          pendingPermission == nil, permissionOwner.accountId == NEAccountContext.accountId else { return }
    pendingPermission = NETeamPermissionRequest(kind: permission, owner: permissionOwner)
  }

  private func cancelPermission(_ request: NETeamPermissionRequest) {
    guard pendingPermission?.id == request.id else { return }
    pendingPermission = nil
  }

  private func selectPermission(_ request: NETeamPermissionRequest, value: Int) {
    guard pendingPermission?.id == request.id else { return }
    pendingPermission = nil
    guard request.owner == permissionOwner, permissionOwner.accountId == NEAccountContext.accountId,
          pageIsActive, canManage, !isUpdatingPermission else { return }
    choosePermission(request.kind, value: value)
  }

  private func choosePermission(_ permission: NETeamPermissionKind, value: Int) {
    guard canManage, !isUpdatingPermission, let team else { return }
    if permission == .invite {
      guard value != team.inviteModeRaw else { return }
      updatePermission(inviteMode: value)
    } else {
      guard value != team.updateInfoModeRaw else { return }
      updatePermission(updateInfoMode: value)
    }
  }

  private func updatePermission(inviteMode: Int? = nil, updateInfoMode: Int? = nil, agreeMode: Int? = nil, joinMode: Int? = nil) {
    guard team != nil, canManage, !isUpdatingPermission else { return }
    let accountId = NEAccountContext.accountId
    let sessionGeneration = NEAccountContext.generation
    isUpdatingPermission = true
    appState.teamStore.updateModes(
      teamId: teamId,
      typeRaw: teamTypeRaw,
      inviteModeRaw: inviteMode,
      agreeModeRaw: agreeMode,
      joinModeRaw: joinMode,
      updateInfoModeRaw: updateInfoMode
    ) { ok in
      Task { @MainActor in
        isUpdatingPermission = false
        guard pageIsActive, NEAccountContext.accountId == accountId,
              NEAccountContext.generation == sessionGeneration else { return }
        if ok {
          if let snapshot = store.applyLocalTeamUpdate(teamId: teamId, typeRaw: teamTypeRaw,
              inviteModeRaw: inviteMode, agreeModeRaw: agreeMode,
              joinModeRaw: joinMode, updateInfoModeRaw: updateInfoMode) {
            teamSnapshot = snapshot
          } else {
            NEToast.show(NEL10n.text("common_failed"))
          }
        } else { NEToast.show(NEL10n.text("common_failed")) }
      }
    }
  }

  private func avatarURL(for accountId: String) -> URL? {
    profiles.avatarURL(accountId: accountId)
  }

  private func settingRow(_ title: String, action: @escaping () -> Void) -> some View {
    HStack(spacing: 14) {
      Text(title).font(.system(size: 16)).foregroundColor(skin.colors.textPrimary)
      Spacer()
      NEIconView(skin.icons.chevron, size: 14, color: skin.colors.textPlaceholder)
    }
    .frame(minHeight: 56)
    .contentShape(Rectangle())
    .onTapGesture(perform: action)
  }

  private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
    HStack(spacing: 14) {
      Text(title).font(.system(size: 16)).foregroundColor(skin.colors.textPrimary)
      Spacer()
      Toggle("", isOn: isOn).labelsHidden().tint(skin.colors.accent)
    }
    .frame(minHeight: 56)
  }

}

struct TeamSettingView: View {
  @ObservedObject var teamStore: NETeamStore
  @ObservedObject var conversationStore: NEConversationStore
  let teamId: String
  let teamTypeRaw: Int

  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin
  @ObservedObject private var profiles = NEProfileResolver.shared
  @Environment(\.dismiss) private var dismiss

  @State private var teamSnapshot: NETeamItem?
  private var team: NETeamItem? {
    teamStore.teams.first { $0.id == teamId && $0.teamTypeRaw == teamTypeRaw } ?? teamSnapshot
  }
  private var access: NETeamAccess { NETeamAccess(team: team, roleRaw: myRole) }
  @State private var editing: EditField?

  private var myRole: Int {
    guard let accountId = appState.authStore.currentAccountId else { return -1 }
    return teamStore.ownRole(in: teamId, typeRaw: teamTypeRaw, accountId: accountId) ?? -1
  }
  @State private var editText = ""
  @State private var showsLeaveConfirm = false
  @State private var showsDismissConfirm = false
  @State private var showsAvatarPreview = false
  @State private var showsAvatarPicker = false
  @State private var showsAvatarSource = false
  @State private var avatarUploadTask: Task<Void, Never>?
  @State private var avatarGeneration = UUID()
  @State private var pageIsActive = false

  private var isOwner: Bool { access.canDismiss }

  private enum EditField: String, Identifiable {
    case name, intro, nick, announcement
    var id: String { rawValue }
    @MainActor var title: String {
      switch self {
      case .name: return NEL10n.text("team_edit_name")
      case .intro: return NEL10n.text("team_edit_description")
      case .announcement: return NEL10n.text("team_announcement")
      case .nick: return NEL10n.text("team_edit_nickname")
      }
    }
  }

  private var conversation: NEConversationItem? {
    conversationStore.items.first { $0.targetId == teamId && $0.type == .team }
  }

  private var teamConversationId: String {
    "\(appState.authStore.currentAccountId ?? NEAccountContext.accountId ?? "")|2|\(teamId)"
  }

  var body: some View {
    Form {
      Section {
        if let team {
          HStack {
            let avatar = NEAvatarView(url: team.avatarURL, name: team.name, accountId: teamId, kind: .team)
            Button {
              showsAvatarPreview = true
            } label: {
              ZStack {
                avatar
                Circle().fill(Color.clear)
              }
              .frame(width: 40, height: 40)
            }
              .buttonStyle(.plain)
              .contentShape(Circle())
              .simultaneousGesture(TapGesture().onEnded { showsAvatarPreview = true })
              .accessibilityLabel(NEL10n.text("team_avatar_preview_title"))
              .accessibilityIdentifier("group.settings.avatar.preview")
            VStack(alignment: .leading, spacing: 2) {
              Text(team.name).font(Font(ne: skin.fonts.body))
              Text(teamMembersText(team.memberCount)).font(Font(ne: skin.fonts.caption)).foregroundColor(skin.colors.textSecondary)
            }
          }
          Button(NEL10n.format("team_id_format", teamId)) {
            UIPasteboard.general.string = teamId
            NEToast.show(NEL10n.text("common_copied"))
          }
          if !teamStore.members(in: teamId, typeRaw: teamTypeRaw).isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
              NEMemberStackView(members: teamStore.members(in: teamId, typeRaw: teamTypeRaw).map {
                NEContactItem(id: $0.accountId, accountId: $0.accountId, name: profiles.displayName(accountId: $0.accountId, teamNick: $0.teamNick), avatarURL: profiles.avatarURL(accountId: $0.accountId), isOnline: false)
              }, maxVisible: 6, avatarSize: 32)
            }
          }
          Button(NEL10n.format("team_members_title", team.memberCount)) {
            appState.router.push(.teamMembers(teamId: teamId, teamTypeRaw: teamTypeRaw))
          }
          if access.canAddMember {
            Button(NEL10n.text("team_invite")) {
              guard access.canAddMember else { return }
              appState.router.push(.teamMemberPicker(teamId: teamId, teamTypeRaw: teamTypeRaw))
            }
          }
          Button(NEL10n.text("team_pinned")) {
            if let accountId = appState.authStore.currentAccountId {
              appState.router.push(.pinned(conversationId: "\(accountId)|2|\(teamId)", conversationTypeRaw: 2))
            }
          }
          Button(NEL10n.text("team_chat_history")) {
            if let accountId = appState.authStore.currentAccountId {
              appState.router.push(.chatSearch(conversationId: "\(accountId)|2|\(teamId)", type: .team))
            }
          }
          if access.canManageAdmins {
            Button(NEL10n.text("team_admins")) {
              appState.router.push(.teamAdmins(teamId: teamId, teamTypeRaw: teamTypeRaw))
            }
          }
          Button(NEL10n.text("team_profile")) {
            appState.router.push(.teamProfile(teamId: teamId, teamTypeRaw: teamTypeRaw))
          }
          if access.canEditInfo {
            Button(NEL10n.text("team_name")) { beginEdit(.name, value: team.name) }
            if !team.isDiscussion {
              Button(NEL10n.text("team_description")) { beginEdit(.intro, value: team.intro) }
              Button(NEL10n.text("team_announcement")) { beginEdit(.announcement, value: team.announcement) }
            }
          }
        }
      }

      Section {
        Toggle(NEL10n.text("settings_mute_notifications"), isOn: Binding(
          get: { conversationStore.isMuted(conversationId: teamConversationId) },
          set: { value in
            conversationStore.setMuted(conversationId: teamConversationId, targetId: teamId,
                                       type: .team, muted: value, teamTypeRaw: teamTypeRaw)
          }
        ))
        Toggle(NEL10n.text("team_pin_top"), isOn: Binding(
          get: { conversation?.isPinned ?? false },
          set: { value in
            Task { @MainActor in
              let item: NEConversationItem?
              if let conversation { item = conversation }
              else { item = await conversationStore.ensureConversation(conversationId: teamConversationId) }
              guard let item else { NEToast.show(NEL10n.text("common_failed")); return }
              conversationStore.setPinned(item, pinned: value)
            }
          }
        ))
        if access.canEditNickname {
          Button(NEL10n.text("team_my_nickname")) {
            let ownNick = teamStore.members(in: teamId, typeRaw: teamTypeRaw)
              .first { $0.accountId == appState.authStore.currentAccountId }?.teamNick ?? ""
            beginEdit(.nick, value: ownNick)
          }
        }
      }

      if access.canMuteAll {
        Section {
          Toggle(NEL10n.text("team_mute_all"), isOn: Binding(
            get: { team?.chatBannedModeRaw == 1 },
            set: { value in
              guard access.canMuteAll else { return }
              let accountId = NEAccountContext.accountId
              let sessionGeneration = NEAccountContext.generation
              teamStore.setMuteAll(teamId: teamId, typeRaw: teamTypeRaw, banned: value) { ok in
                Task { @MainActor in
                  guard pageIsActive, NEAccountContext.accountId == accountId,
                        NEAccountContext.generation == sessionGeneration else { return }
                  if !ok { NEToast.show(NEL10n.text("common_failed")) }
                  if ok {
                    teamSnapshot = teamStore.applyLocalTeamUpdate(
                      teamId: teamId, typeRaw: teamTypeRaw, chatBannedModeRaw: value ? 1 : 0)
                  }
                }
              }
            }
          ))
        }
      }

      if access.isMember {
        Section {
          if isOwner {
            Button(NEL10n.text("team_dismiss"), role: .destructive) {
              showsDismissConfirm = true
            }
          }
          if !isOwner {
            Button(NEL10n.text("team_leave"), role: .destructive) { showsLeaveConfirm = true }
          }
        }
      }
    }
    .onChange(of: access) { current in
      if team != nil {
        if let field = editing, !(field == .nick ? current.canEditNickname : current.canEditInfo) {
          editing = nil
        }
        if !current.canEditInfo {
          showsAvatarPreview = false
          showsAvatarSource = false
          showsAvatarPicker = false
          avatarGeneration = UUID()
          avatarUploadTask?.cancel()
          avatarUploadTask = nil
        }
      }
      if !current.canDismiss { showsDismissConfirm = false }
      if !current.isMember || current.canDismiss { showsLeaveConfirm = false }
    }
    .navigationTitle(NEL10n.text("team_settings"))
    .navigationBarTitleDisplayMode(.inline)
    .tint(skin.colors.accent)
    .task {
      pageIsActive = true
      let accountId = NEAccountContext.accountId
      let sessionGeneration = NEAccountContext.generation
      if let cached = teamStore.teams.first(where: { $0.id == teamId && $0.teamTypeRaw == teamTypeRaw }) {
        teamSnapshot = cached
      } else {
        teamSnapshot = await teamStore.team(teamId, typeRaw: teamTypeRaw)
      }
      guard !Task.isCancelled, pageIsActive,
            NEAccountContext.accountId == accountId,
            NEAccountContext.generation == sessionGeneration else { return }
      teamStore.loadMembersIfNeeded(teamId: teamId, typeRaw: teamTypeRaw)
      if ProcessInfo.processInfo.arguments.contains("-NETestAvatarSheet") {
        showsAvatarSource = true
      }
      if ProcessInfo.processInfo.arguments.contains("-NETestAvatar") {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256))
        let image = renderer.image { context in
          UIColor.systemTeal.setFill()
          context.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
        }
        if let data = image.jpegData(compressionQuality: 0.9) {
          saveAvatar(data)
        }
      }
    }
    .fullScreenCover(item: $editing) { field in
      editSheet(field)
    }
    .fullScreenCover(isPresented: $showsAvatarPreview) {
      TeamAvatarPreviewView(
        store: teamStore,
        teamId: teamId,
        teamTypeRaw: teamTypeRaw,
        name: team?.name ?? teamId,
        initialAvatarURL: team?.avatarURL,
        onSaved: { updated in
          if let updated { teamSnapshot = updated }
        }
      )
    }
    .sheet(isPresented: $showsAvatarSource) {
      NavigationView {
        VStack(spacing: skin.spacing.l) {
          LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: skin.spacing.m), count: 3), spacing: skin.spacing.m) {
            ForEach(1...5, id: \.self) { index in
              Button {
                if access.canEditInfo, let image = presetImage(index),
                   let data = image.jpegData(compressionQuality: 0.9) {
                  saveAvatar(data)
                }
                showsAvatarSource = false
              } label: {
                Group {
                  if let image = presetImage(index) {
                    Image(uiImage: image).resizable().scaledToFill()
                  } else {
                    skin.colors.inputBackground
                  }
                }
                .frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 16))
              }
              .buttonStyle(.plain)
            }
          }
          Button(NEL10n.text("team_choose_photo")) {
            guard access.canEditInfo else { return }
            showsAvatarSource = false
            showsAvatarPicker = true
          }
          .font(Font(ne: skin.fonts.headline))
          .foregroundColor(skin.colors.accent)
          Spacer()
        }
        .padding(skin.spacing.l)
        .navigationTitle(NEL10n.text("team_avatar"))
        .navigationBarTitleDisplayMode(.inline)
        .tint(skin.colors.accent)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button(NEL10n.text("common_cancel")) { showsAvatarSource = false }
          }
        }
      }
    }
    .sheet(isPresented: $showsAvatarPicker) {
      NEPhotoPicker(onAvatarPick: { selection in
        guard access.canEditInfo else { return }
        guard let data = try? selection.imageData(compressionQuality: 0.8) else {
          NEToast.show(NEL10n.text("team_avatar_prepare_failed"))
          return
        }
        showsAvatarPicker = false
        saveAvatar(data)
      })
    }
    .onDisappear {
      pageIsActive = false
      avatarGeneration = UUID()
      avatarUploadTask?.cancel()
      avatarUploadTask = nil
    }
    .neConfirmDialog(
      isPresented: $showsLeaveConfirm,
      title: NEL10n.text("team_leave"),
      message: NEL10n.text("team_leave_hint"),
      confirmTitle: NEL10n.text("team_leave_action"),
      cancelTitle: NEL10n.text("common_cancel"),
      destructive: true
    ) {
      guard access.isMember, !access.canDismiss else { return }
      teamStore.leave(teamId: teamId, typeRaw: teamTypeRaw) { ok in
        guard ok else { return }
        conversationStore.reload()
        appState.router.popToRoot()
      }
    }
    .neConfirmDialog(
      isPresented: $showsDismissConfirm,
      title: NEL10n.text("team_dismiss"),
      message: NEL10n.text("team_disband_hint"),
      confirmTitle: NEL10n.text("common_delete"),
      cancelTitle: NEL10n.text("common_cancel"),
      destructive: true
    ) {
      guard access.canDismiss else { return }
      teamStore.dismiss(teamId: teamId, typeRaw: teamTypeRaw) { ok in
        guard ok else { return }
        conversationStore.reload()
        appState.router.popToRoot()
      }
    }
  }

  private func presetImage(_ index: Int) -> UIImage? {
    guard let path = Bundle.main.path(forResource: "team-preset-\(index)", ofType: "png") else {
      return nil
    }
    return UIImage(contentsOfFile: path)
  }

  private func beginEdit(_ field: EditField, value: String) {
    guard field == .nick ? access.canEditNickname : access.canEditInfo else {
      NEToast.show(NEL10n.text("common_no_permission"))
      return
    }
    editText = value
    editing = field
  }

  private func editSheet(_ field: EditField) -> some View {
    NEFieldEditView(
      title: field.title,
      text: $editText,
      characterLimit: field == .name || field == .nick ? 30 : (field == .intro ? 100 : nil),
      multiline: field == .intro || field == .announcement,
      showsCharacterCount: field != .announcement,
      onCancel: { editing = nil },
      canSubmit: { field == .nick ? access.canEditNickname : access.canEditInfo },
      onDone: { save(field) }
    )
  }

  private func saveAvatar(_ data: Data) {
    guard access.canEditInfo else { return }
    avatarUploadTask?.cancel()
    let generation = UUID()
    avatarGeneration = generation
    let accountId = NEAccountContext.accountId
    let accountGeneration = NEAccountContext.generation
    avatarUploadTask = teamStore.updateAvatar(teamId: teamId, typeRaw: teamTypeRaw, imageData: data) { ok in
      Task { @MainActor in
        guard avatarGeneration == generation, NEAccountContext.accountId == accountId,
          NEAccountContext.generation == accountGeneration else { return }
        avatarUploadTask = nil
        guard ok else { NEToast.show(NEL10n.text("common_failed")); return }
        let snapshot = await teamStore.team(teamId, typeRaw: teamTypeRaw)
        guard avatarGeneration == generation, NEAccountContext.accountId == accountId,
          NEAccountContext.generation == accountGeneration else { return }
        teamSnapshot = snapshot
      }
    }
  }

  private func save(_ field: EditField) {
    guard field == .nick ? access.canEditNickname : access.canEditInfo else { return }
    switch field {
    case .name:
      teamStore.updateInfo(teamId: teamId, typeRaw: teamTypeRaw, name: String(editText.prefix(30)), intro: nil) { _ in }
    case .intro:
      teamStore.updateInfo(teamId: teamId, typeRaw: teamTypeRaw, name: nil, intro: String(editText.prefix(100))) { _ in }
    case .announcement:
      teamStore.updateInfo(teamId: teamId, typeRaw: teamTypeRaw, name: nil, intro: nil, announcement: editText) { _ in }
    case .nick:
      if let accountId = appState.authStore.currentAccountId {
        teamStore.updateMyNick(teamId: teamId, typeRaw: teamTypeRaw, accountId: accountId, nick: String(editText.prefix(30))) { _ in }
      }
    }
    editing = nil
  }
}

struct TeamMemberListView: View {
  @ObservedObject var store: NETeamStore
  let teamId: String
  let teamTypeRaw: Int

  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin
  @ObservedObject private var profiles = NEProfileResolver.shared
  @State private var keyword = ""
  @State private var pendingKick: String?
  @State private var kickInFlight = false
  @State private var pageIsActive = false

  private var myRole: Int {
    guard let accountId = appState.authStore.currentAccountId else { return -1 }
    return store.ownRole(in: teamId, typeRaw: teamTypeRaw, accountId: accountId) ?? -1
  }

  @State private var teamSnapshot: NETeamItem?
  @State private var teamGeneration = UUID()
  private var team: NETeamItem? {
    store.teams.first { $0.id == teamId && $0.teamTypeRaw == teamTypeRaw } ?? teamSnapshot
  }
  private var access: NETeamAccess {
    NETeamAccess(team: team, roleRaw: myRole)
  }
  private var canManage: Bool { access.canManage }
  private var canInvite: Bool { access.canAddMember }

  private var isDiscussion: Bool {
    access.isDiscussion
  }

  private var filtered: [NETeamMemberItem] {
    guard !keyword.isEmpty else { return store.members(in: teamId, typeRaw: teamTypeRaw) }
    return store.members(in: teamId, typeRaw: teamTypeRaw).filter {
      profiles.displayName(accountId: $0.accountId, teamNick: $0.teamNick).localizedCaseInsensitiveContains(keyword) || $0.accountId.contains(keyword)
    }
  }

  var body: some View {
    TeamMemberListContent(keyword: $keyword, store: store, teamId: teamId,
      teamTypeRaw: teamTypeRaw, members: filtered) { row($0) }
    .background(skin.colors.canvas)
    .navigationTitle(NEL10n.text("team_members"))
    .navigationBarTitleDisplayMode(.inline)
    .tint(skin.colors.accent)
    .toolbar {
      ToolbarItem(placement: .navigationBarTrailing) {
        if canInvite {
          Button {
            guard canInvite else { return }
            appState.router.push(.teamMemberPicker(teamId: teamId, teamTypeRaw: teamTypeRaw))
          } label: {
            NEIconView(skin.icons.addPerson, size: 24, color: skin.colors.textPrimary)
              .modifier(NEGlassCircleControl(placement: .nativeToolbar))
          }
          .accessibilityLabel(NEL10n.text("invite_new_members"))
          .accessibilityIdentifier("group.members.add")
        }
      }
    }
    .overlay {
      TeamMemberLoadingOverlay(store: store, teamId: teamId, teamTypeRaw: teamTypeRaw) {
        store.loadMembers(teamId: teamId, typeRaw: teamTypeRaw)
      }
    }
    .onChange(of: access) { current in
      if !current.canManage { pendingKick = nil; kickInFlight = false; teamGeneration = UUID() }
    }
    .onChange(of: store.members(in: teamId, typeRaw: teamTypeRaw)) { _ in
      if let pendingKick, !canRemove(accountId: pendingKick) { self.pendingKick = nil }
      if kickInFlight, pendingKick == nil, store.invalidReason(in: teamId, typeRaw: teamTypeRaw) != nil { kickInFlight = false }
    }
    .onChange(of: appState.authStore.currentAccountId) { _ in
      pendingKick = nil
      kickInFlight = false
      teamGeneration = UUID()
    }
    .onChange(of: store.invalidReason(in: teamId, typeRaw: teamTypeRaw)) { reason in
      if reason != nil { pendingKick = nil; kickInFlight = false; teamGeneration = UUID() }
    }
    .task {
      pageIsActive = true
      let generation = UUID()
      teamGeneration = generation
      let accountId = NEAccountContext.accountId
      let sessionGeneration = NEAccountContext.generation
      if team == nil {
        let snapshot = await store.team(teamId, typeRaw: teamTypeRaw)
        guard !Task.isCancelled, pageIsActive, teamGeneration == generation,
              NEAccountContext.accountId == accountId, NEAccountContext.generation == sessionGeneration else { return }
        teamSnapshot = snapshot
      }
      guard !Task.isCancelled, pageIsActive, teamGeneration == generation,
            NEAccountContext.accountId == accountId, NEAccountContext.generation == sessionGeneration else { return }
      store.loadMembersIfNeeded(teamId: teamId, typeRaw: teamTypeRaw)
    }
    .onDisappear { pageIsActive = false; teamGeneration = UUID(); pendingKick = nil; kickInFlight = false }
    .background {
      NEBottomSheetPresenter(
        isPresented: Binding(get: { pendingKick != nil }, set: { if !$0 { pendingKick = nil } }),
        preferredHeight: 222,
        cornerRadius: 20,
        backgroundColor: UIColor(skin.colors.surface),
        onDismiss: {}
      ) {
        if let pendingKick {
          let member = store.members(in: teamId, typeRaw: teamTypeRaw).first { $0.accountId == pendingKick }
          let name = profiles.displayName(accountId: pendingKick, teamNick: member?.teamNick)
          NETeamRemovalConfirmation(
            title: NEL10n.format("team_remove_member_confirm_named", name),
            isBusy: false,
            onRemove: { confirmKick(accountId: pendingKick) },
            onCancel: { if self.pendingKick == pendingKick { self.pendingKick = nil } }
          )
        }
      }
    }
  }

  private func row(_ member: NETeamMemberItem) -> some View {
    HStack(spacing: skin.spacing.m) {
      NEAvatarView(
        url: profiles.avatarURL(accountId: member.accountId),
        name: profiles.displayName(accountId: member.accountId, teamNick: member.teamNick),
        accountId: member.accountId,
        isOnline: isOnline(member.accountId),
        showOnlineDot: isOnline(member.accountId)
      )
      Text(profiles.displayName(accountId: member.accountId, teamNick: member.teamNick))
        .font(Font(ne: skin.profileRowFont)).foregroundColor(skin.colors.textPrimary)
        .lineLimit(1)
        .truncationMode(.tail)
      Spacer()
      if !isDiscussion, member.roleRaw == 1 || member.roleRaw == 2 {
        TeamRoleBadge(role: member.roleRaw)
      }
    }
    .frame(minHeight: skin.size.rowHeight)
    .listRowInsets(EdgeInsets(top: 2, leading: skin.spacing.xl, bottom: 2, trailing: skin.spacing.xl))
    .listRowBackground(skin.colors.surface)
    .listRowSeparator(.hidden)
    .contentShape(Rectangle())
    .onTapGesture {
      if member.accountId == appState.authStore.currentAccountId {
        appState.router.push(.personalProfile)
      } else {
        appState.router.push(.contact(accountId: member.accountId))
      }
    }
    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
      if canRemove(accountId: member.accountId), !kickInFlight {
        Button(role: .destructive) {
          guard !kickInFlight, canRemove(accountId: member.accountId) else { return }
          pendingKick = member.accountId
        } label: {
          Image("conversation_swipe_delete", bundle: NEAssets.bundle).renderingMode(.template)
        }
        .tint(skin.colors.danger)
        .accessibilityLabel(NEL10n.text("team_remove_member"))
        .accessibilityIdentifier("group.member.remove.\(member.accountId)")
      }
    }
  }

  private func confirmKick(accountId: String) {
    guard pageIsActive, pendingKick == accountId, !kickInFlight,
          let currentAccount = NEAccountContext.accountId,
          currentAccount == appState.authStore.currentAccountId,
          canRemove(accountId: accountId) else {
      pendingKick = nil
      return
    }
    let generation = teamGeneration
    let sessionGeneration = NEAccountContext.generation
    pendingKick = nil
    kickInFlight = true
    store.kick(teamId: teamId, typeRaw: teamTypeRaw, accountId: accountId) { ok in
      Task { @MainActor in
        guard pageIsActive, teamGeneration == generation,
              NEAccountContext.accountId == currentAccount,
              NEAccountContext.generation == sessionGeneration,
              appState.authStore.currentAccountId == currentAccount else { return }
        kickInFlight = false
        if !ok { NEToast.show(NEL10n.text("team_remove_failed")) }
      }
    }
  }

  private func canRemove(accountId: String) -> Bool {
    guard access.canManage, !access.isDiscussion,
          store.invalidReason(in: teamId, typeRaw: teamTypeRaw) == nil,
          accountId != appState.authStore.currentAccountId,
          let member = store.members(in: teamId, typeRaw: teamTypeRaw).first(where: { $0.accountId == accountId }) else { return false }
    return member.roleRaw == 0 || (myRole == 1 && member.roleRaw == 2)
  }

  private func isOnline(_ accountId: String) -> Bool {
    appState.contactStore.items.first { $0.accountId == accountId }?.isOnline ?? false
  }


}

/// Rendering boundaries keep the native member page's value type bounded;
/// mutation, navigation, and lifecycle state remain owned by the parent page.
private struct TeamMemberListContent<Row: View>: View {
  @Binding var keyword: String
  @ObservedObject var store: NETeamStore
  let teamId: String
  let teamTypeRaw: Int
  let members: [NETeamMemberItem]
  let row: (NETeamMemberItem) -> Row
  @Environment(\.neSkin) private var skin

  var body: some View {
    VStack(spacing: 0) {
      NESearchBar(text: $keyword, placeholder: NEL10n.text("common_search"))
        .padding(.horizontal, skin.spacing.xl)
        .padding(.vertical, 10)
      List {
        ForEach(members) { member in row(member) }
        TeamMemberPaginationFooter(store: store, teamId: teamId, teamTypeRaw: teamTypeRaw)
      }
      .listStyle(.plain)
    }
  }
}

private struct TeamMemberLoadingOverlay: View {
  @ObservedObject var store: NETeamStore
  let teamId: String
  let teamTypeRaw: Int
  let onRetry: () -> Void

  var body: some View {
    if store.members(in: teamId, typeRaw: teamTypeRaw).isEmpty {
      if store.isLoadingMembers {
        NELoadingView(style: .skeleton(rows: 6))
      } else if store.membersLoadFailed {
        NEEmptyStateView(assetIcon: "tab_contacts", title: NEL10n.text("common_failed"),
          message: NEL10n.text("team_members_load_failed"), actionTitle: NEL10n.text("common_retry")) {
          onRetry()
        }
      }
    }
  }
}

struct TeamAdminListView: View {
  @ObservedObject var store: NETeamStore
  let teamId: String
  let teamTypeRaw: Int

  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin
  @ObservedObject private var profiles = NEProfileResolver.shared
  @State private var keyword = ""
  @State private var pendingRemoveAdminAccountId: String?
  @State private var isRemovingAdmin = false
  @State private var removalOperation = UUID()
  @State private var pageIsActive = false

  private var myRole: Int {
    guard let accountId = appState.authStore.currentAccountId else { return -1 }
    return store.ownRole(in: teamId, typeRaw: teamTypeRaw, accountId: accountId) ?? -1
  }

  @State private var teamSnapshot: NETeamItem?
  @State private var teamGeneration = UUID()
  private var team: NETeamItem? {
    store.teams.first { $0.id == teamId && $0.teamTypeRaw == teamTypeRaw } ?? teamSnapshot
  }
  private var access: NETeamAccess {
    NETeamAccess(team: team, roleRaw: myRole)
  }

  private var admins: [NETeamMemberItem] {
    let all = store.members(in: teamId, typeRaw: teamTypeRaw).filter { $0.roleRaw == 1 || $0.roleRaw == 2 }
    let filtered = keyword.isEmpty ? all : all.filter {
      profiles.displayName(accountId: $0.accountId, teamNick: $0.teamNick).localizedCaseInsensitiveContains(keyword)
        || $0.accountId.localizedCaseInsensitiveContains(keyword)
    }
    return NETeamStore.sortedMembers(filtered)
  }

  var body: some View {
    VStack(spacing: 0) {
      NESearchBar(text: $keyword, placeholder: NEL10n.text("common_search"))
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
      TeamAdminAdaptiveList(showsAdd: access.canManageAdmins, isBusy: isRemovingAdmin, onAdd: {
        guard access.canManageAdmins, !isRemovingAdmin else { return }
        appState.router.push(.teamAdminPicker(teamId: teamId, teamTypeRaw: teamTypeRaw))
      }) {
        VStack(spacing: 4) {
          if admins.isEmpty, !store.isLoadingMembers, !store.membersHasMore, !store.membersLoadFailed {
            NEEmptyStateView(assetIcon: "tab_contacts", title: NEL10n.text("team_no_admins"), message: NEL10n.text("team_admins_empty"))
              .frame(maxWidth: .infinity)
              .padding(.top, 72)
          }
          ForEach(admins) { member in
            TeamAdminPersonRow(member: member,
              name: profiles.displayName(accountId: member.accountId, teamNick: member.teamNick),
              avatarURL: profiles.avatarURL(accountId: member.accountId),
              query: keyword, canRemove: access.canManageAdmins && !isRemovingAdmin,
              onRemove: { pendingRemoveAdminAccountId = member.accountId })
          }
          TeamMemberPaginationFooter(store: store, teamId: teamId, teamTypeRaw: teamTypeRaw)
        }
        .padding(.top, 12)
      }
    }
    .background(skin.colors.canvas)
    .navigationTitle(NEL10n.text("team_admins"))
    .navigationBarTitleDisplayMode(.inline)
    .tint(skin.colors.accent)
    .onChange(of: access) { current in
      if !current.canManageAdmins {
        pendingRemoveAdminAccountId = nil
        isRemovingAdmin = false
        removalOperation = UUID()
      }
    }
    .onChange(of: appState.authStore.currentAccountId) { _ in
      pendingRemoveAdminAccountId = nil
      isRemovingAdmin = false
      removalOperation = UUID()
      teamGeneration = UUID()
    }
    .onChange(of: store.members(in: teamId, typeRaw: teamTypeRaw)) { members in
      guard let pending = pendingRemoveAdminAccountId else { return }
      if !members.contains(where: { $0.accountId == pending && $0.roleRaw == 2 }) {
        pendingRemoveAdminAccountId = nil
      }
    }
    .onChange(of: store.invalidReason(in: teamId, typeRaw: teamTypeRaw)) { reason in
      if reason != nil {
        pendingRemoveAdminAccountId = nil
        isRemovingAdmin = false
        removalOperation = UUID()
      }
    }
    .task {
      pageIsActive = true
      let generation = UUID()
      teamGeneration = generation
      let accountId = NEAccountContext.accountId
      let session = NEAccountContext.generation
      if team == nil {
        let snapshot = await store.team(teamId, typeRaw: teamTypeRaw)
        guard !Task.isCancelled, pageIsActive, teamGeneration == generation,
              NEAccountContext.accountId == accountId, NEAccountContext.generation == session else { return }
        teamSnapshot = snapshot
      }
      guard !Task.isCancelled, pageIsActive, teamGeneration == generation,
            NEAccountContext.accountId == accountId, NEAccountContext.generation == session else { return }
      store.loadMembersIfNeeded(teamId: teamId, typeRaw: teamTypeRaw)
    }
    .onDisappear {
      pageIsActive = false
      teamGeneration = UUID()
      removalOperation = UUID()
      pendingRemoveAdminAccountId = nil
      isRemovingAdmin = false
    }
    .background {
      NEBottomSheetPresenter(
        isPresented: Binding(get: { pendingRemoveAdminAccountId != nil }, set: { if !$0 { pendingRemoveAdminAccountId = nil } }),
        preferredHeight: 222,
        cornerRadius: 20,
        backgroundColor: UIColor(skin.colors.surface),
        onDismiss: {}
      ) {
        if let accountId = pendingRemoveAdminAccountId,
           let member = store.members(in: teamId, typeRaw: teamTypeRaw).first(where: { $0.accountId == accountId }) {
          NETeamRemovalConfirmation(
            title: NEL10n.format("team_remove_admin_confirm", profiles.displayName(accountId: member.accountId, teamNick: member.teamNick)),
            isBusy: isRemovingAdmin,
            onRemove: { removeAdmin(accountId: accountId) },
            onCancel: { if pendingRemoveAdminAccountId == accountId { pendingRemoveAdminAccountId = nil } }
          )
        }
      }
    }
  }

  private func removeAdmin(accountId: String) {
    guard pageIsActive, pendingRemoveAdminAccountId == accountId, access.canManageAdmins, !isRemovingAdmin,
          store.invalidReason(in: teamId, typeRaw: teamTypeRaw) == nil,
          store.members(in: teamId, typeRaw: teamTypeRaw).first(where: { $0.accountId == accountId })?.roleRaw == 2,
          let account = NEAccountContext.accountId, account == appState.authStore.currentAccountId else { return }
    isRemovingAdmin = true
    pendingRemoveAdminAccountId = nil
    let session = NEAccountContext.generation, page = teamGeneration, operation = UUID()
    removalOperation = operation
    store.setRoles(teamId: teamId, typeRaw: teamTypeRaw, accountIds: [accountId], roleRaw: 0) { ok in
      Task { @MainActor in
        guard pageIsActive, teamGeneration == page, removalOperation == operation,
              session == NEAccountContext.generation, account == NEAccountContext.accountId,
              account == appState.authStore.currentAccountId else { return }
        isRemovingAdmin = false
        if !ok { NEToast.show(NEL10n.text("team_role_failed")) }
      }
    }
  }
}

struct TeamAdminPersonRow: View {
  let member: NETeamMemberItem
  let name: String
  let avatarURL: URL?
  let query: String
  let canRemove: Bool
  let onRemove: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    HStack(spacing: 12) {
      NEAvatarView(url: avatarURL, name: name, accountId: member.accountId, size: 40)
      NEKeywordWindowText(name, query: query, font: skin.profileRowFont,
        foreground: skin.colors.textPrimary, highlight: skin.colors.accent,
        lineLimit: 1, emphasized: false)
      Spacer(minLength: 8)
      if member.roleRaw == 1 {
        TeamRoleBadge(role: 1)
      } else if canRemove {
        Button(NEL10n.text("common_remove"), action: onRemove)
          .font(.system(size: 13))
          .foregroundColor(skin.colors.textPrimary)
          .buttonStyle(.plain)
          .frame(minWidth: 44, minHeight: 44)
          .accessibilityIdentifier("group.admins.remove.\(member.accountId)")
      }
    }
    .padding(.horizontal, 12)
    .frame(minHeight: 64)
    .background(skin.colors.surface)
  }
}

/// The Add row is fixed below the search bar; only the administrator list scrolls.
struct TeamAdminAdaptiveList<Content: View>: View {
  let showsAdd: Bool
  let isBusy: Bool
  let onAdd: () -> Void
  let content: Content

  init(showsAdd: Bool, isBusy: Bool, onAdd: @escaping () -> Void, @ViewBuilder content: () -> Content) {
    self.showsAdd = showsAdd; self.isBusy = isBusy; self.onAdd = onAdd; self.content = content()
  }

  var body: some View {
    VStack(spacing: 0) {
      if showsAdd {
        TeamAdminAddRow(action: onAdd)
          .disabled(isBusy)
      }
      ScrollView {
        content
          .frame(maxWidth: .infinity)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }
}

struct TeamAdminAddRow: View {
  let action: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    Button(action: action) {
      HStack(spacing: 12) {
        ZStack {
          Circle().fill(skin.colors.inputBackground)
          NEIconView(skin.icons.plus, size: 18, color: skin.colors.textSecondary)
        }
        .frame(width: 40, height: 40)
        Text(NEL10n.text("team_add_admins"))
          .font(Font(ne: skin.profileRowFont))
          .foregroundColor(skin.colors.textPrimary)
        Spacer()
      }
      .frame(minHeight: 64)
      .padding(.horizontal, 12)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("group.admins.add")
  }
}

/// Dedicated pushed picker for administrators. Existing owner/admin rows stay
/// visible but disabled; only ordinary members can be added in this flow.
struct TeamAdminPickerView: View {
  @ObservedObject var store: NETeamStore
  let teamId: String
  let teamTypeRaw: Int
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin
  @ObservedObject private var profiles = NEProfileResolver.shared
  @State private var keyword = ""
  @State private var selected: Set<String> = []
  @State private var isUpdating = false
  @State private var pageIsActive = false
  @State private var generation = UUID()
  @State private var operation = UUID()
  @State private var currentLetter: String?
  @State private var teamSnapshot: NETeamItem?

  private var role: Int {
    guard let account = appState.authStore.currentAccountId else { return -1 }
    return store.ownRole(in: teamId, typeRaw: teamTypeRaw, accountId: account) ?? -1
  }
  private var access: NETeamAccess {
    NETeamAccess(team: store.teams.first { $0.id == teamId && $0.teamTypeRaw == teamTypeRaw } ?? teamSnapshot, roleRaw: role)
  }
  private var allMembers: [NETeamMemberItem] {
    store.members(in: teamId, typeRaw: teamTypeRaw).filter { $0.roleRaw != 1 }
  }
  private var filteredMembers: [NETeamMemberItem] {
    guard !keyword.isEmpty else { return allMembers }
    return allMembers.filter {
      profiles.displayName(accountId: $0.accountId, teamNick: $0.teamNick).localizedCaseInsensitiveContains(keyword)
        || $0.teamNick.localizedCaseInsensitiveContains(keyword)
        || $0.accountId.localizedCaseInsensitiveContains(keyword)
    }
  }
  private var sections: [TeamAdminPickerSection] {
    let members = filteredMembers.map {
      NETeamMemberItem(id: $0.id, accountId: $0.accountId,
        name: profiles.displayName(accountId: $0.accountId, teamNick: $0.teamNick),
        roleRaw: $0.roleRaw, joinTime: $0.joinTime, teamNick: $0.teamNick)
    }
    let grouped = Dictionary(grouping: members) { NESortKey.contactLetter(for: $0.name) }
    return grouped.keys.sorted {
      if $0 == "#" { return false }
      if $1 == "#" { return true }
      return $0 < $1
    }.map { letter in
      let ordered = (grouped[letter] ?? []).sorted { left, right in
        let comparison = left.name.localizedCaseInsensitiveCompare(right.name)
        return comparison == .orderedSame ? left.accountId < right.accountId : comparison == .orderedAscending
      }
      return TeamAdminPickerSection(letter: letter, members: ordered)
    }
  }

  private var pickerContent: some View {
    VStack(spacing: 0) {
      NESearchBar(text: $keyword, placeholder: NEL10n.text("common_search"))
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
      ZStack(alignment: .trailing) {
        ScrollViewReader { proxy in
          List {
            ForEach(sections) { section in
              Section {
                ForEach(section.members) { member in pickerRow(member) }
              } header: {
                Text(section.letter).font(Font(ne: skin.fonts.caption))
                  .foregroundColor(skin.colors.textSecondary)
                  .frame(height: 32)
                  .textCase(nil)
                  .id("admin-letter-\(section.letter)")
              }
            }
            TeamMemberPaginationFooter(store: store, teamId: teamId, teamTypeRaw: teamTypeRaw)
          }
          .listStyle(.plain)
          .onChange(of: currentLetter) { letter in
            guard let letter else { return }
            withAnimation(.none) { proxy.scrollTo("admin-letter-\(letter)", anchor: .top) }
          }
        }
        if sections.count > 1 {
          NEIndexBar(letters: sections.map(\.letter), current: $currentLetter) { currentLetter = $0 }
            .padding(.trailing, skin.spacing.xs)
        }
      }
    }
    .background(skin.colors.canvas)
    .navigationTitle(NEL10n.text("common_select"))
    .navigationBarTitleDisplayMode(.inline)
    .tint(skin.colors.accent)
  }

  @ViewBuilder
  private var contentWithToolbar: some View {
    // The button already owns its design's glass capsule. A native toolbar on
    // iOS 26+ otherwise draws another glass background around the same action.
    // Keep this availability branch in ViewBuilder for the iOS 15 deployment.
    if #available(iOS 26.0, *) {
      pickerContent.toolbar { doneToolbarItem.sharedBackgroundVisibility(.hidden) }
    } else {
      pickerContent.toolbar { doneToolbarItem }
    }
  }

  private var doneToolbarItem: some ToolbarContent {
    ToolbarItem(placement: .confirmationAction) {
      Button(NEL10n.text("common_done")) { submit() }
        .font(Font(ne: skin.pickerTitleFont))
        .foregroundColor(skin.colors.accent)
        .frame(width: 72, height: 44)
        .modifier(NEGlassSurface(in: Capsule(), isInteractive: true))
        .disabled(selected.isEmpty || isUpdating || !access.canManageAdmins)
        .accessibilityIdentifier("group.adminPicker.done")
    }
  }

  var body: some View {
    contentWithToolbar
    .task {
      pageIsActive = true
      let page = UUID(), session = NEAccountContext.generation, account = NEAccountContext.accountId
      generation = page
      if store.teams.first(where: { $0.id == teamId && $0.teamTypeRaw == teamTypeRaw }) == nil {
        let snapshot = await store.team(teamId, typeRaw: teamTypeRaw)
        guard !Task.isCancelled, pageIsActive, generation == page,
              session == NEAccountContext.generation, account == NEAccountContext.accountId else { return }
        teamSnapshot = snapshot
      }
      guard !Task.isCancelled, pageIsActive, generation == page,
            session == NEAccountContext.generation, account == NEAccountContext.accountId else { return }
      store.loadMembersIfNeeded(teamId: teamId, typeRaw: teamTypeRaw)
    }
    .onDisappear { pageIsActive = false; generation = UUID(); operation = UUID(); isUpdating = false }
    .onChange(of: allMembers) { members in
      let ordinary = Set(members.filter { $0.roleRaw == 0 && $0.accountId != appState.authStore.currentAccountId }.map(\.accountId))
      selected = selected.intersection(ordinary)
    }
    .onChange(of: access) { current in
      if !current.canManageAdmins {
        selected.removeAll()
        isUpdating = false
        operation = UUID()
      }
    }
    .onChange(of: appState.authStore.currentAccountId) { _ in
      selected.removeAll()
      isUpdating = false
      generation = UUID()
      operation = UUID()
      teamSnapshot = nil
    }
    .onChange(of: store.invalidReason(in: teamId, typeRaw: teamTypeRaw)) { reason in
      if reason != nil {
        selected.removeAll()
        isUpdating = false
        operation = UUID()
      }
    }
  }

  @ViewBuilder
  private func pickerRow(_ member: NETeamMemberItem) -> some View {
    let existing = member.roleRaw == 2
    let selectable = member.roleRaw == 0 && member.accountId != appState.authStore.currentAccountId
    let checked = existing || selected.contains(member.accountId)
    return TeamAdminPickerPersonRow(accountId: member.accountId,
      name: profiles.displayName(accountId: member.accountId, teamNick: member.teamNick),
      avatarURL: profiles.avatarURL(accountId: member.accountId),
      query: keyword, checked: checked, isExisting: existing, isEnabled: selectable && !isUpdating) {
      guard selectable, !isUpdating, access.canManageAdmins else { return }
      if checked { selected.remove(member.accountId) } else { selected.insert(member.accountId) }
    }
  }

  private func submit() {
    guard pageIsActive, !selected.isEmpty, !isUpdating, access.canManageAdmins,
          store.invalidReason(in: teamId, typeRaw: teamTypeRaw) == nil,
          let account = appState.authStore.currentAccountId, account == NEAccountContext.accountId else { return }
    let ids = selected.sorted().filter { id in
      id != account && store.members(in: teamId, typeRaw: teamTypeRaw).first { $0.accountId == id }?.roleRaw == 0
    }
    guard !ids.isEmpty else { appState.router.pop(); return }
    isUpdating = true
    let startedGeneration = generation
    let startedOperation = UUID()
    operation = startedOperation
    let session = NEAccountContext.generation
    store.setRoles(teamId: teamId, typeRaw: teamTypeRaw, accountIds: ids, roleRaw: 2) { ok in
      Task { @MainActor in
        guard pageIsActive, generation == startedGeneration, operation == startedOperation,
              session == NEAccountContext.generation, NEAccountContext.accountId == account,
              appState.authStore.currentAccountId == account else { return }
        isUpdating = false
        // The role mutation is already applied to the shared member snapshot.
        if ok { appState.router.pop() }
        else { NEToast.show(NEL10n.text("team_role_failed")) }
      }
    }
  }
}

private struct TeamAdminPickerSection: Identifiable {
  let letter: String
  let members: [NETeamMemberItem]
  var id: String { letter }
}

struct TeamAdminPickerPersonRow: View {
  let accountId: String
  let name: String
  let avatarURL: URL?
  let query: String
  let checked: Bool
  let isExisting: Bool
  let isEnabled: Bool
  let onToggle: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    Button(action: onToggle) {
      HStack(spacing: 12) {
        Image(systemName: checked ? "checkmark.circle.fill" : "circle")
          .font(.system(size: 20))
          .foregroundColor(checked ? skin.colors.accent : skin.colors.textPlaceholder)
          .opacity(isExisting ? skin.colors.disabledOpacity : 1)
          .frame(width: 20, height: 20)
        NEAvatarView(url: avatarURL, name: name, accountId: accountId, size: 40)
        NEKeywordWindowText(name, query: query, font: skin.profileRowFont,
          foreground: skin.colors.textPrimary, highlight: skin.colors.accent, lineLimit: 1, emphasized: false)
        Spacer(minLength: 0)
      }
      .frame(minHeight: 64)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!isEnabled)
    .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
    .listRowBackground(skin.colors.surface)
    .accessibilityIdentifier("group.adminPicker.member.\(accountId)")
    .accessibilityAddTraits(checked ? .isSelected : [])
  }
}


private struct TeamRoleBadge: View {
  let role: Int
  @Environment(\.neSkin) private var skin

  var body: some View {
    Text(NEL10n.text(role == 1 ? "team_role_owner_badge" : "role_admin"))
      .font(Font(ne: skin.fonts.caption))
      .foregroundColor(role == 1 ? skin.colors.accent : skin.colors.textPrimary)
      .padding(.horizontal, skin.spacing.s)
      .padding(.vertical, skin.spacing.xs)
      .overlay(Capsule().stroke(skin.teamRoleBadgeBorder, lineWidth: skin.size.hairline))
  }
}

/// Container-owned confirmation content used by member and administrator removal.
/// The presenter supplies the bottom-sheet geometry; this view only owns actions.
struct NETeamRemovalConfirmation: View {
  let title: String
  let isBusy: Bool
  let onRemove: () -> Void
  let onCancel: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    ScrollView {
    VStack(spacing: 0) {
      Text(title)
        .font(.system(size: 17, weight: .medium))
        .foregroundColor(skin.colors.textPrimary)
        .multilineTextAlignment(.center)
        .lineLimit(2)
        .frame(maxWidth: .infinity, minHeight: 66)
        .padding(.horizontal, 20)
      VStack(spacing: 16) {
        Button(action: onRemove) {
          Group {
            if isBusy { ProgressView().tint(skin.colors.dangerInk) }
            else { Text(NEL10n.text("common_remove")).foregroundColor(skin.colors.dangerInk) }
          }
          .frame(maxWidth: .infinity, minHeight: 40)
          .background(Capsule().fill(skin.colors.inputBackground))
        }
        .disabled(isBusy)
        Button(action: onCancel) {
          Text(NEL10n.text("common_cancel"))
            .foregroundColor(skin.colors.textPrimary)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(Capsule().fill(skin.colors.inputBackground))
        }
        .disabled(isBusy)
      }
      .font(.system(size: 17, weight: .medium))
      .buttonStyle(.plain)
      .padding(.horizontal, 20)
      .padding(.bottom, 40)
    }
    .padding(.top, 20)
    }
    .background(skin.colors.surface)
    .ignoresSafeArea(.container, edges: .bottom)
    .accessibilityIdentifier("group.removalConfirmation")
  }
}




/// Filters such as Admins may be empty before the first matching member appears.
/// Keep paging outside the filtered rows so later pages remain reachable.
private struct TeamMemberPaginationFooter: View {
  @ObservedObject var store: NETeamStore
  let teamId: String
  let teamTypeRaw: Int
  @Environment(\.neSkin) private var skin

  var body: some View {
    if store.membersTeamId == teamId, store.membersTeamTypeRaw == teamTypeRaw {
      if store.membersLoadFailed {
        Button(NEL10n.text("common_retry")) { store.retryMembers(teamId: teamId, typeRaw: teamTypeRaw) }
          .foregroundColor(skin.colors.accent)
          .accessibilityIdentifier("group.members.retry")
      } else if store.membersHasMore {
        Button {
          store.loadMoreMembers(teamId: teamId, typeRaw: teamTypeRaw)
        } label: {
          HStack {
            Spacer()
            if store.isLoadingMembers { ProgressView() }
            else { Text(NEL10n.text("common_load_more")) }
            Spacer()
          }
        }
        .foregroundColor(skin.colors.accent)
        .disabled(store.isLoadingMembers)
        .id(store.membersPagingKey)
        .onAppear { store.loadMoreMembers(teamId: teamId, typeRaw: teamTypeRaw) }
        .accessibilityIdentifier("group.members.loadMore")
      } else if store.isLoadingMembers {
        HStack { Spacer(); ProgressView(); Spacer() }
      }
    }
  }
}

/// Permission rows delegate presentation to their page's single pending request.
/// The shared presenter owns bottom-sheet geometry; no row/source rectangle is used.
struct NETeamPermissionMenu: View {
  let title: String
  let value: String
  let identifier: String
  let onOpen: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    Button(action: onOpen) {
      HStack {
        Text(title).font(.system(size: 16)).foregroundColor(skin.colors.textPrimary)
        Spacer()
        Text(value).font(.system(size: 15)).foregroundColor(skin.colors.textSecondary)
        NEIconView(skin.icons.chevron, size: 14, color: skin.colors.textPlaceholder)
      }
      .frame(minHeight: 56)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(identifier)
  }
}

enum NETeamPermissionKind: Equatable {
  case invite, editInfo

  @MainActor
  var title: String {
    NEL10n.text(self == .invite ? "team_invite_permission" : "team_edit_permission")
  }

  var identifier: String {
    self == .invite ? "group.permission.invite" : "group.permission.edit"
  }
}

struct NETeamPermissionOwner: Equatable {
  let teamId: String
  let teamTypeRaw: Int
  let accountId: String?
  let sessionGeneration: UUID
}

struct NETeamPermissionRequest: Equatable {
  let id = UUID()
  let kind: NETeamPermissionKind
  let owner: NETeamPermissionOwner
}

/// One instance is attached to the page, keeping the two permission rows mutually exclusive.
/// All callbacks retain their request identity so an old dismiss cannot clear a newer choice.
struct NETeamPermissionSheet: View {
  let request: NETeamPermissionRequest?
  let selectedValue: Int
  let isEnabled: Bool
  let onSelect: (NETeamPermissionRequest, Int) -> Void
  let onCancel: (NETeamPermissionRequest) -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    NEBottomSheetPresenter(
      isPresented: Binding(get: { request != nil && isEnabled }, set: { presented in
        if !presented, let request { onCancel(request) }
      }),
      preferredHeight: 278,
      cornerRadius: 20,
      backgroundColor: UIColor(skin.colors.surface)
    ) {
      if let request {
        NETeamPermissionOptions(title: request.kind.title, selectedValue: selectedValue,
          identifier: request.kind.identifier,
          onSelect: { onSelect(request, $0) }, onCancel: { onCancel(request) })
          .disabled(!isEnabled)
      }
    }
  }
}

/// Current-skin action content, reusing the group's removal sheet typography and capsule rows.
struct NETeamPermissionOptions: View {
  let title: String
  let selectedValue: Int
  let identifier: String
  let onSelect: (Int) -> Void
  let onCancel: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    ScrollView {
      VStack(spacing: 0) {
        Text(title)
          .font(.system(size: 17, weight: .medium))
          .foregroundColor(skin.colors.textPrimary)
          .multilineTextAlignment(.center)
          .lineLimit(2)
          .frame(maxWidth: .infinity, minHeight: 66)
          .padding(.horizontal, 20)
        VStack(spacing: 16) {
          option(NEL10n.text("team_owner"), value: 0, suffix: ".owner")
          option(NEL10n.text("team_everyone"), value: 1, suffix: ".everyone")
          Button(action: onCancel) {
            Text(NEL10n.text("common_cancel"))
              .foregroundColor(skin.colors.textPrimary)
              .frame(maxWidth: .infinity, minHeight: 40)
              .background(Capsule().fill(skin.colors.inputBackground))
          }
          .accessibilityIdentifier(identifier + ".cancel")
        }
        .font(.system(size: 17, weight: .medium))
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .padding(.bottom, 40)
      }
      .padding(.top, 20)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(skin.colors.surface)
    .ignoresSafeArea(.container, edges: .bottom)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(identifier + ".sheet")
  }

  private func option(_ title: String, value: Int, suffix: String) -> some View {
    Button { onSelect(value) } label: {
      Text(title)
        .foregroundColor(skin.colors.textPrimary)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity, minHeight: 40)
        .overlay(alignment: .trailing) {
          if selectedValue == value {
            NEIconView(skin.icons.check, size: 16, color: skin.colors.accent)
              .padding(.trailing, 16)
              .accessibilityHidden(true)
          }
        }
        .background(Capsule().fill(skin.colors.inputBackground))
    }
    .accessibilityIdentifier(identifier + suffix)
    .accessibilityAddTraits(selectedValue == value ? .isSelected : [])
  }
}
