import SwiftUI
import NEChatCoreKitOS
struct TeamMemberPickerView: View {
  @ObservedObject var contacts: NEContactStore
  @ObservedObject var teamStore: NETeamStore
  let teamId: String
  let teamTypeRaw: Int

  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin
  @Environment(\.dismiss) private var dismiss

  @State private var keyword = ""
  @State private var selected: [String] = []
  @State private var showsSelected = false
  @State private var existingIds: Set<String>?
  @State private var membershipFailed = false
  @State private var membershipGeneration = UUID()
  @State private var teamSnapshot: NETeamItem?
  @State private var isInviting = false
  @State private var isActive = false

  private var team: NETeamItem? {
    teamStore.teams.first { $0.id == teamId && $0.teamTypeRaw == teamTypeRaw } ?? teamSnapshot
  }

  private var access: NETeamAccess {
    let role = appState.authStore.currentAccountId.flatMap {
      teamStore.ownRole(in: teamId, typeRaw: teamTypeRaw, accountId: $0)
    }
    return NETeamAccess(team: team, roleRaw: role)
  }

  private var candidateAccountIds: [String] {
    Array(Set(contacts.items.map(\.accountId)))
      .filter { $0 != appState.authStore.currentAccountId }
      .sorted()
  }

  private var inviteLimit: Int {
    guard let team, team.memberLimit > 0 else { return 200 }
    return max(0, team.memberLimit - team.memberCount)
  }

  private var isResolvingMembership: Bool { existingIds == nil && !membershipFailed }

  @MainActor
  private func loadCandidates() async {
    let generation = UUID()
    membershipGeneration = generation
    let accountId = NEAccountContext.accountId
    existingIds = nil
    membershipFailed = false
    guard NENetworkMonitor.shared.isConnected else {
      membershipFailed = true
      return
    }
    let ids = candidateAccountIds
    let info: NETeamItem?
    if let current = teamStore.teams.first(where: { $0.id == teamId && $0.teamTypeRaw == teamTypeRaw }) {
      info = current
    } else {
      info = await teamStore.team(teamId, typeRaw: teamTypeRaw)
    }
    let result = await teamStore.existingMemberIds(in: teamId, typeRaw: teamTypeRaw, accountIds: ids)
    guard !Task.isCancelled, membershipGeneration == generation,
          NEAccountContext.accountId == accountId else { return }
    guard let info, let result else {
      membershipFailed = true
      return
    }
    teamSnapshot = info
    existingIds = result
    let eligibleIds = Set(ids).subtracting(result)
    selected.removeAll { !eligibleIds.contains($0) }
  }

  private func toggle(_ contact: NEContactItem) {
    guard let existingIds, !isInviting, !existingIds.contains(contact.accountId) else { return }
    if selected.contains(contact.accountId) {
      selected.removeAll { $0 == contact.accountId }
    } else if !access.canAddMember {
      return
    } else if selected.count >= inviteLimit {
      NEToast.show(NEL10n.format("team_member_limit", inviteLimit))
    } else {
      selected.append(contact.accountId)
    }
  }

  private func invite() {
    guard access.canAddMember, let existingIds, !isInviting else { return }
    let invitees = Set(selected).subtracting(existingIds)
    guard !invitees.isEmpty else { return }
    guard invitees.count <= inviteLimit else {
      NEToast.show(NEL10n.format("team_member_limit", inviteLimit))
      return
    }
    guard NENetworkMonitor.shared.isConnected else {
      NEToast.show(NEL10n.text("network_error"))
      return
    }
    let accountId = NEAccountContext.accountId
    isInviting = true
    teamStore.invite(teamId: teamId, typeRaw: teamTypeRaw, accountIds: invitees.sorted()) { ok in
      Task { @MainActor in
        isInviting = false
        guard isActive, NEAccountContext.accountId == accountId else { return }
        if ok {
          // Invitations can succeed before the member listener arrives. Keep
          // the shared snapshot authoritative while preserving the current
          // rows during the request (the store does not clear same-team data).
          teamStore.loadMembers(teamId: teamId, typeRaw: teamTypeRaw)
          dismiss()
        } else {
          NEToast.show(NEL10n.text("common_failed"))
          await loadCandidates()
        }
      }
    }
  }

  private var candidates: [NEContactItem] {
    guard let existingIds else { return [] }
    return contacts.items.filter {
      $0.accountId != appState.authStore.currentAccountId && !existingIds.contains($0.accountId)
    }
  }

  private var filtered: [NEContactItem] {
    keyword.isEmpty ? candidates : candidates.filter {
      $0.name.localizedCaseInsensitiveContains(keyword) || $0.accountId.contains(keyword)
    }
  }

  private var sections: [NEContactSection] { NEContactStore.makeSections(filtered).1 }

  private var selectedItems: [NESelectedItem] {
    selected.map { id in
      let contact = contacts.items.first { $0.accountId == id }
      return NESelectedItem(id: id, name: contact?.name ?? id, avatarURL: contact?.avatarURL)
    }
  }

  var body: some View {
    Group {
      if showsSelected {
        NESelectedItemsView(items: selectedItems, isEditable: !isInviting,
                            onBack: { showsSelected = false }, onDone: { showsSelected = false }) { id in
          guard !isInviting else { return }
          selected.removeAll { $0 == id }
        }
      } else { pickerContent }
    }
    .background(skin.colors.canvas)
    .navigationTitle(NEL10n.format("team_add_member_count", selected.count))
    .navigationBarTitleDisplayMode(.inline)
    .navigationBarHidden(showsSelected)
    .tint(skin.colors.accent)
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        if access.canAddMember, !showsSelected {
          Button(NEL10n.text("common_done")) { invite() }
            .disabled(selected.isEmpty || existingIds == nil || isInviting)
        }
      }
    }
    .onAppear {
      isActive = true
      contacts.reload()
      // Directly routed pickers also resolve exact membership before exposing Done.
      if appState.authStore.currentAccountId.flatMap({
        teamStore.ownRole(in: teamId, typeRaw: teamTypeRaw, accountId: $0)
      }) == nil {
        teamStore.refreshSendPermission(teamId: teamId, typeRaw: teamTypeRaw)
      }
    }
    .onDisappear { isActive = false; membershipGeneration = UUID() }
    .task(id: candidateAccountIds) { await loadCandidates() }
  }
  private var pickerContent: some View {
    VStack(spacing: 0) {
      NESearchBar(text: $keyword, placeholder: NEL10n.text("team_search_members"))
        .padding(.horizontal, skin.spacing.m)
        .padding(.vertical, 8)

      if !selected.isEmpty {
        NESelectionSummaryView(items: selectedItems) {
          NEKeyboard.dismiss()
          showsSelected = true
        }
        .disabled(isInviting)
        .padding(.bottom, skin.spacing.l)
        .accessibilityIdentifier("team.invite.selectedDetails")
      }

      if isResolvingMembership {
        NELoadingView(style: .skeleton(rows: 6))
          .accessibilityIdentifier("team.invite.members.loading")
      } else if membershipFailed {
        NEEmptyStateView(
          assetIcon: "tab_contacts",
          title: NEL10n.text("common_failed"),
          message: NEL10n.text(NENetworkMonitor.shared.isConnected ? "team_members_load_failed" : "network_error"),
          actionTitle: NEL10n.text("common_retry")
        ) {
          Task { await loadCandidates() }
        }
        .accessibilityIdentifier("team.invite.members.error")
      } else if filtered.isEmpty {
        NEEmptyStateView(assetIcon: "tab_contacts", title: NEL10n.text("no_results"), message: NEL10n.text("try_different_keyword"))
      } else {
        List {
          ForEach(sections) { section in
            Section {
              ForEach(section.items) { contact in
                Button {
                  toggle(contact)
                } label: {
                  HStack(spacing: skin.spacing.m) {
                    NEAvatarView(url: contact.avatarURL, name: contact.name, accountId: contact.accountId, size: 40)
                    Text(contact.name).font(Font(ne: skin.personListFont)).foregroundColor(skin.colors.textPrimary)
                    .lineLimit(1).truncationMode(.tail)
                    Spacer()
                    Image(systemName: selected.contains(contact.accountId) ? "checkmark.circle.fill" : "circle")
                      .font(.system(size: 22))
                      .foregroundColor(selected.contains(contact.accountId) ? skin.colors.accent : skin.colors.textPlaceholder)
                  }
                  .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(skin.colors.surface)
              }
            } header: {
              Text(section.letter).font(.system(size: 13, weight: .medium)).foregroundColor(skin.colors.textSecondary)
            }
          }
        }
        .listStyle(.plain)
      }

    }
  }

}
