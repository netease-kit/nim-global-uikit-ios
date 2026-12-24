import SwiftUI
import UIKit
import NEChatCoreKitOS

/// Selecting a visible candidate inserts it into the shared composer document.
/// Sending the message remains the composer's separate action.
struct ChatMentionPicker: View {
  @ObservedObject var teamStore: NETeamStore
  @ObservedObject private var profiles = NEProfileResolver.shared
  let teamId: String
  let teamTypeRaw: Int
  let currentAccountId: String
  let onSelect: (String, String) -> Void
  @Environment(\.neSkin) private var skin
  @State private var keyword = ""
  @State private var hasSelected = false
  @State private var teamInfo: NETeamItem?
  @State private var teamInfoRequest = UUID()
  @State private var isActive = false

  private var scope: String { "\(teamId)|\(teamTypeRaw)" }
  private var currentMembers: [NETeamMemberItem] {
    guard teamStore.membersTeamId == teamId, teamStore.membersTeamTypeRaw == teamTypeRaw else { return [] }
    return teamStore.members.filter { !$0.accountId.isEmpty && $0.accountId != currentAccountId }
  }

  private var filteredMembers: [NETeamMemberItem] {
    let query = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
    return currentMembers.filter { member in
      query.isEmpty || [candidateName(member), mentionName(member), member.accountId]
        .contains { $0.localizedCaseInsensitiveContains(query) }
    }.sorted { candidateName($0).localizedCaseInsensitiveCompare(candidateName($1)) == .orderedAscending }
  }

  private var sections: [(letter: String, members: [NETeamMemberItem])] {
    let grouped = Dictionary(grouping: filteredMembers) { NESortKey.firstLetter(for: candidateName($0)) }
    return grouped.keys.sorted {
      if $0 == "#" { return false }
      if $1 == "#" { return true }
      return $0 < $1
    }.map { ($0, grouped[$0] ?? []) }
  }

  private var canMentionAll: Bool {
    guard let teamInfo = teamStore.teams.first(where: { $0.id == teamId && $0.teamTypeRaw == teamTypeRaw }) ?? self.teamInfo,
          let role = teamStore.ownRole(in: teamId, typeRaw: teamTypeRaw, accountId: currentAccountId) else { return false }
    guard let data = teamInfo.serverExtension.data(using: .utf8),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          json["yxAllowAt"] as? String == "manager" else { return true }
    return role == 1 || role == 2
  }

  private var showsAll: Bool { canMentionAll && keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  private func candidateName(_ member: NETeamMemberItem) -> String {
    profiles.displayName(accountId: member.accountId, teamNick: member.teamNick)
  }

  private func mentionName(_ member: NETeamMemberItem) -> String {
    // A local friend remark must not become another person's visible @ text.
    profiles.displayName(accountId: member.accountId, teamNick: member.teamNick, showAlias: false)
  }

  var body: some View {
    GeometryReader { geometry in
      VStack(spacing: 0) {
        NESearchBar(text: $keyword, placeholder: NEL10n.text("common_search"), background: skin.colors.bubbleIn)
          .accessibilityIdentifier("chat.mention.search")
          .padding(.horizontal, skin.spacing.xl)
          .frame(height: 60)
        ScrollView {
          LazyVStack(spacing: 0) {
            if showsAll {
              ChatMentionAllCandidateRow { select(NEMentionDocument.allAccountId) }
              .accessibilityIdentifier("chat.mention.all")
              .padding(.bottom, skin.spacing.l)
            }
            ForEach(sections, id: \.letter) { section in
              VStack(spacing: 0) {
                HStack {
                  Text(section.letter)
                    .font(Font(ne: skin.fonts.caption.withSize(12)))
                    .foregroundColor(skin.colors.textSecondary)
                  Spacer()
                }
                .frame(minHeight: 32)
                .padding(.horizontal, skin.spacing.xl)
                .overlay(alignment: .bottom) {
                  Rectangle().fill(skin.colors.separator).frame(height: 1)
                    .padding(.horizontal, skin.spacing.xl)
                }
                ForEach(section.members) { member in
                  ChatMentionCandidateRow(name: candidateName(member), action: { select(member.accountId) }) {
                    NEAvatarView(url: profiles.avatarURL(accountId: member.accountId),
                      name: candidateName(member), accountId: member.accountId, size: skin.size.avatar)
                  }
                  .accessibilityIdentifier("chat.mention.member.\(member.accountId)")
                }
              }
              .padding(.bottom, skin.spacing.l)
            }
            if teamStore.membersLoadFailed {
              Button(NEL10n.text("common_retry")) { loadMembers() }
                .foregroundColor(skin.colors.accent)
                .frame(minHeight: 44)
                .accessibilityIdentifier("chat.mention.retry")
            } else if teamStore.isLoadingMembers {
              ProgressView().frame(minHeight: 44)
            } else if filteredMembers.isEmpty && !showsAll {
              Text(NEL10n.text("no_results"))
                .font(Font(ne: skin.fonts.body)).foregroundColor(skin.colors.textSecondary)
                .frame(minHeight: 44)
            }
          }
          .padding(.top, skin.spacing.l)
          .padding(.bottom, geometry.safeAreaInsets.bottom + skin.spacing.s)
        }
        .neDismissKeyboardOnScroll()
      }
      .padding(.top, skin.spacing.m)
      .background(skin.colors.surface)
      .ignoresSafeArea(edges: .bottom)
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("chat.mention.sheet")
    .onAppear {
      isActive = true
      hasSelected = false
      loadMembers()
    }
    .onDisappear { isActive = false; teamInfoRequest = UUID() }
    .onReceive(teamStore.$teams) { teams in
      if let current = teams.first(where: { $0.id == teamId && $0.teamTypeRaw == teamTypeRaw }) { teamInfo = current }
    }
    .onChange(of: scope) { _ in
      hasSelected = false
      teamInfo = nil
      loadMembers()
    }
    .onChange(of: teamStore.isLoadingMembers) { _ in loadNextPageIfNeeded() }
    .onChange(of: teamStore.membersHasMore) { _ in loadNextPageIfNeeded() }
  }

  private func select(_ accountId: String) {
    guard isActive, !hasSelected, NEAccountContext.accountId == currentAccountId,
          teamStore.invalidReason(in: teamId, typeRaw: teamTypeRaw) == nil,
          teamStore.membersTeamId == teamId, teamStore.membersTeamTypeRaw == teamTypeRaw else { return }
    if accountId == NEMentionDocument.allAccountId {
      guard showsAll else { return }
      hasSelected = true
      onSelect(accountId, NEL10n.text("chat_mention_all"))
    } else if let member = filteredMembers.first(where: { $0.accountId == accountId }) {
      hasSelected = true
      onSelect(accountId, mentionName(member))
    }
  }

  private func loadMembers() {
    let request = UUID()
    teamInfoRequest = request
    teamStore.loadMembers(teamId: teamId, typeRaw: teamTypeRaw)
    Task { @MainActor in
      let info = await teamStore.team(teamId, typeRaw: teamTypeRaw)
      guard isActive, teamInfoRequest == request else { return }
      teamInfo = info
    }
  }

  private func loadNextPageIfNeeded() {
    guard isActive, !teamStore.isLoadingMembers, !teamStore.membersLoadFailed,
          teamStore.membersHasMore, teamStore.membersTeamId == teamId,
          teamStore.membersTeamTypeRaw == teamTypeRaw else { return }
    teamStore.loadMoreMembers(teamId: teamId, typeRaw: teamTypeRaw)
  }
}

/// The All candidate uses its own picker copy; the inserted @ text still uses chat_mention_all.
struct ChatMentionAllCandidateRow: View {
  let action: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    ChatMentionCandidateRow(name: NEL10n.text("chat_mention_all_candidate"), showsSeparator: false, action: action) {
      NEIconView(.init(asset: "mention_all_members"), size: 24, color: skin.colors.onAccent)
        .frame(width: skin.size.avatar, height: skin.size.avatar)
        .background(Circle().fill(skin.mentionIncomingText))
    }
  }
}

private struct ChatMentionCandidateRow<Avatar: View>: View {
  let name: String
  var showsSeparator = true
  let action: () -> Void
  @ViewBuilder let avatar: () -> Avatar
  @Environment(\.neSkin) private var skin

  private var memberFont: UIFont {
    skin.mentionPickerCandidateFont
  }

  var body: some View {
    Button(action: action) {
      HStack(spacing: skin.spacing.m) {
        avatar()
        Text(name).font(Font(ne: memberFont)).foregroundColor(skin.colors.textPrimary).lineLimit(1)
        Spacer(minLength: skin.spacing.s)
      }
      .frame(minHeight: skin.size.rowHeight)
      .padding(.horizontal, skin.spacing.xl)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .overlay(alignment: .bottom) {
      if showsSeparator {
        Rectangle().fill(skin.colors.separator).frame(height: 1)
          .padding(.leading, skin.spacing.xl + skin.size.avatar + skin.spacing.m)
          .padding(.trailing, skin.spacing.xl)
      }
    }
  }
}
