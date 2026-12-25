import SwiftUI
import UIKit
import NEChatCoreKitOS
/// Each forwarding category owns its native List for the lifetime of the picker.
/// Business data, search and selected targets remain owned by ContactPickerView.
struct NEForwardPickerLists<Content: View>: View {
  @Binding private var selection: Int
  private let content: (Int) -> Content

  init(selection: Binding<Int>, @ViewBuilder content: @escaping (Int) -> Content) {
    _selection = selection
    self.content = content
  }

  var body: some View {
    ZStack {
      ForEach(0..<3, id: \.self) { tab in
        List { content(tab) }
          .listStyle(.plain)
          .id(tab)
          .opacity(selection == tab ? 1 : 0)
          .allowsHitTesting(selection == tab)
          .accessibilityHidden(selection != tab)
          .accessibilityIdentifier("picker.list.\(tab)")
      }
    }
  }
}

struct ContactPickerView: View {
  let mode: NEPickerMode
  @ObservedObject var contacts: NEContactStore
  @ObservedObject var teams: NETeamStore
  var excludedAccountIds: Set<String> = []
  var selectionLimit: Int? = nil
  var resultHandler: (([String]) -> Void)? = nil

  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin
  @Environment(\.dismiss) private var dismiss

  @State private var keyword = ""
  @State private var selected: [String] = []
  @State private var showsSelectedDetails = false
  @State private var recentForwardIds: [String] = []
  @State private var forwardTab = 0
  @State private var showsCreateSheet = false
  @State private var creationIsDiscussion: Bool?
  @State private var isCreatingGroup = false
  @State private var groupPreparationTask: Task<Void, Never>?
  @State private var groupPreparationId = UUID()
  @State private var isSendingForward = false
  @State private var forwardComment = ""
  @State private var forwardFailed = false
  @StateObject private var standaloneForwardProgress = NEForwardDeliveryProgress()

  private var limit: Int {
    if let selectionLimit { return mode == .single ? 1 : max(1, selectionLimit) }
    return mode == .multiple ? 200 : (mode == .forward ? 9 : 10)
  }

  private var filteredContacts: [NEContactItem] {
    let myAccount = appState.authStore.currentAccountId
    let base = contacts.items.filter {
      $0.accountId != myAccount && !excludedAccountIds.contains($0.accountId)
    }
    return keyword.isEmpty ? base : base.filter { $0.name.localizedCaseInsensitiveContains(keyword) || $0.accountId.localizedCaseInsensitiveContains(keyword) }
  }

  private var filteredTeams: [NETeamItem] {
    keyword.isEmpty ? teams.teams : teams.teams.filter { $0.name.localizedCaseInsensitiveContains(keyword) || $0.id.localizedCaseInsensitiveContains(keyword) }
  }

  private var recentConversations: [NEConversationItem] {
    let items = appState.conversationStore.items
    guard !keyword.isEmpty else { return items }
    return items.filter { $0.title.localizedCaseInsensitiveContains(keyword) }
  }

  private func selectionId(_ targetId: String, type: NEConversationType) -> String {
    guard mode == .forward else { return targetId }
    return "\(appState.authStore.currentAccountId ?? "")|\(type == .team ? 2 : 1)|\(targetId)"
  }

  var body: some View {
    // Keep every forwarding tab mounted while the selected-details overlay is
    // shown. SwiftUI must retain each List's native scroll identity; replacing
    // the picker with the detail page would otherwise reset all three offsets.
    ZStack {
      pickerContent
        .opacity(showsSelectedDetails ? 0 : 1)
        .allowsHitTesting(!showsSelectedDetails)
        .accessibilityHidden(showsSelectedDetails)
      if showsSelectedDetails {
        selectedDetails
          .transition(.identity)
          .zIndex(1)
      }
    }
    .background(skin.colors.canvas)
    .navigationTitle(title)
    .navigationBarTitleDisplayMode(.inline)
    .navigationBarHidden(showsSelectedDetails)
    .tint(skin.colors.accent)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Group {
          if resultHandler != nil && !showsSelectedDetails {
            Button(NEL10n.text("common_cancel")) {
              dismiss()
            }
            .foregroundColor(skin.colors.accent)
            .disabled(isCreatingGroup || isSendingForward)
            .accessibilityIdentifier("picker.cancel")
          }
        }
      }
    }
    .interactiveDismissDisabled(isCreatingGroup || isSendingForward)
    .onAppear {
      contacts.reload()
      if resultHandler == nil { teams.load() }
      if mode == .forward, let accountId = appState.authStore.currentAccountId {
        recentForwardIds = appState.recentForwardStore.conversationIds(for: accountId)
      }
    }
    .sheet(isPresented: $showsCreateSheet) {
      CreateGroupSheet(
        isDiscussion: creationIsDiscussion ?? false,
        members: selectedItems,
        defaultName: generatedGroupName,
        isSaving: isCreatingGroup
      ) { name, avatarImageData in
        createGroup(named: name, avatarImageData: avatarImageData)
      }
    }
    .onDisappear {
      cancelGroupPreparation()
      guard resultHandler == nil else { return }
      appState.pendingCreateDiscussion = false
    }
    .onChange(of: selected) { _ in cancelGroupPreparation() }
  }

  private var pickerContent: some View {
    VStack(spacing: 0) {
      NESearchBar(text: $keyword, placeholder: NEL10n.text("common_search"))
        .padding(mode == .forward ? 20 : skin.spacing.m)
      if !selected.isEmpty {
        NESelectionSummaryView(items: selectedItems) {
          NEKeyboard.dismiss()
          showsSelectedDetails = true
        }
        .disabled(hasSubmittedForward)
        .padding(.bottom, skin.spacing.l)
        .accessibilityIdentifier("picker.selectedDetails")
      }
      if mode == .forward { forwardTabs }

      if mode == .forward {
        forwardingLists
      } else {
        List { contactSections }
        .listStyle(.plain)
        .disabled(hasSubmittedForward)
      }

      pickerFooter
    }
  }

  private func rawAvatarAccountId(for id: String) -> String {
    mode == .forward ? (id.split(separator: "|").last.map(String.init) ?? id) : id
  }

  private var selectedItems: [NESelectedItem] {
    selected.map { id in target(for: id) ?? NESelectedItem(id: id, name: name(for: id), avatarURL: nil, avatarAccountId: rawAvatarAccountId(for: id)) }
  }

  /// The current user's display name is shown first, followed by each selected
  /// user's nickname (not the local friend remark), in selection order.
  private var generatedGroupName: String {
    guard mode == .multiple, resultHandler == nil else { return "" }
    let accountId = appState.authStore.currentAccountId ?? ""
    let profiles = NEProfileResolver.shared
    let ownName = profiles.displayName(accountId: accountId)
    let names = [ownName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? accountId : ownName]
      + selected.map { id in
        let nickname = profiles.profile(accountId: id)?.name ?? ""
        return nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? id : nickname
      }
    return NETeamStore.creationName("", isDiscussion: creationIsDiscussion ?? false, memberNames: names)
  }

  private var pickerFooter: some View {
    VStack(spacing: skin.spacing.s) {
      if mode == .forward, !selected.isEmpty {
        ZStack(alignment: .topLeading) {
          NETextEditor(text: $forwardComment, isEditable: !hasSubmittedForward, font: skin.fonts.messageQuote.withSize(15), lineHeight: 22.5)
            .accessibilityLabel(NEL10n.text("forward_comment_placeholder"))
            .accessibilityIdentifier("picker.comment")
          if forwardComment.isEmpty {
            Text(NEL10n.text("forward_comment_placeholder"))
              .font(Font(ne: skin.fonts.messageQuote.withSize(15)))
              .foregroundColor(skin.colors.textPlaceholder)
              .padding(.top, skin.spacing.s)
              .allowsHitTesting(false)
              .accessibilityHidden(true)
          }
        }
        .frame(height: forwardComment.isEmpty ? 40 : 72)
        Rectangle().fill(skin.colors.separator).frame(height: skin.size.hairline)
      }
      if mode == .forward, forwardFailed {
        Text(NEL10n.text("forward_retry_remaining"))
          .font(Font(ne: skin.fonts.caption))
          .foregroundColor(skin.colors.textSecondary)
      }
      HStack {
        if mode != .forward && !isCreatingTeam {
          Text(NEL10n.format("selected_count", selected.count))
            .font(Font(ne: skin.fonts.caption))
            .foregroundColor(skin.colors.textSecondary)
          Spacer()
        }
        Button(action: confirm) {
          HStack(spacing: skin.spacing.s) {
            if mode == .forward, isSendingForward { ProgressView().tint(skin.colors.onAccent) }
            Text(mode == .forward ? NEL10n.text("chat_send") :
              NEL10n.text(isCreatingTeam ? "create_group_chat" : (mode == .single ? "common_select" : "common_confirm")))
          }
        }
        .font(Font(ne: skin.fonts.headline))
        .foregroundColor(skin.colors.onAccent)
        .padding(.horizontal, skin.spacing.xl)
        .frame(maxWidth: mode == .forward || isCreatingTeam ? .infinity : nil)
        .frame(height: mode == .forward || isCreatingTeam ? 40 : 44)
        .background(Capsule().fill(skin.colors.accent))
        .disabled(selected.isEmpty || isSendingForward || isCreatingGroup || groupPreparationTask != nil)
        .opacity(selected.isEmpty || isSendingForward || isCreatingGroup || groupPreparationTask != nil ? skin.colors.disabledOpacity : 1)
        .accessibilityIdentifier("picker.confirm")
      }
    }
    .padding(.horizontal, mode == .forward || isCreatingTeam ? skin.spacing.xl : skin.spacing.m)
    .padding(.vertical, skin.spacing.s)
    .background(skin.colors.surface)
  }

  private var isCreatingTeam: Bool { mode == .multiple && resultHandler == nil }

  private var title: String {
    if isCreatingTeam { return NEL10n.format("picker_selected_member_count", selected.count) }
    if resultHandler != nil { return NEL10n.text("select_contact") }
    switch mode {
    case .single: return NEL10n.text("select_contact")
    case .multiple: return NEL10n.text("contacts_create_group")
    case .forward: return NEL10n.text("select_contact")
    }
  }

  private func name(for id: String) -> String {
    if let conversation = appState.conversationStore.items.first(where: { $0.id == id }) {
      return conversation.title
    }
    if let contact = contacts.items.first(where: { selectionId($0.accountId, type: .p2p) == id }) {
      return contact.name
    }
    return teams.teams.first { selectionId($0.id, type: .team) == id }?.name ?? id
  }

  @ViewBuilder
  private func selectionRow(id: String, name: String, avatarURL: URL?, kind: NEAvatarView.Kind, avatarAccountId: String) -> some View {
    Button {
      toggleSelection(id)
    } label: {
      HStack(spacing: mode == .forward ? 12 : skin.spacing.m) {
        selectionIndicator(id: id)
        NEAvatarView(url: avatarURL, name: name, accountId: avatarAccountId, kind: kind)
        Text(name).font(Font(ne: skin.personListFont)).foregroundColor(skin.colors.textPrimary)
          .lineLimit(1).truncationMode(.tail)
        Spacer()
      }
      .frame(minHeight: mode == .forward ? 64 : nil)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("picker.target.\(id)")
    .accessibilityAddTraits(selected.contains(id) ? .isSelected : [])
    .listRowBackground(skin.colors.surface)
    .listRowInsets(mode == .forward ? EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20) : nil)
  }

  private func selectionIndicator(id: String) -> some View {
    Image(systemName: selected.contains(id) ? "checkmark.circle.fill" : "circle")
      .font(.system(size: mode == .forward ? 20 : 17, weight: mode == .forward ? .light : .regular))
      .foregroundColor(selected.contains(id) ? skin.colors.accent : skin.colors.textPlaceholder)
      .frame(width: 20, height: 20)
  }

  private var forwardingLists: some View {
    NEForwardPickerLists(selection: $forwardTab) { tab in
      if tab == 1 {
        contactSections
      } else {
        ForEach(forwardTargets(for: tab)) { item in
          selectionRow(id: item.id, name: item.name, avatarURL: item.avatarURL,
                       kind: item.kind, avatarAccountId: item.avatarAccountId)
        }
      }
    }
    .disabled(hasSubmittedForward)
  }

  private var contactSections: some View {
    ForEach(NEContactStore.makeSections(filteredContacts).1) { section in
      Section {
        ForEach(section.items) { contact in
          selectionRow(id: selectionId(contact.accountId, type: .p2p), name: contact.name,
                       avatarURL: contact.avatarURL, kind: .person, avatarAccountId: contact.accountId)
        }
      } header: {
        Text(section.letter).font(Font(ne: skin.fonts.tiny))
          .foregroundColor(skin.colors.textSecondary)
      }
    }
  }

  private var forwardTabs: some View {
    HStack(spacing: 0) {
      ForEach(Array(["forward_recent_chats", "contact_tab_friends", "contact_tab_groups"].enumerated()), id: \.offset) { index, key in
        Button { forwardTab = index } label: {
          VStack(spacing: 0) {
            Text(NEL10n.text(key))
              .font(.system(size: 15))
              .foregroundColor(index == forwardTab ? skin.colors.textPrimary : skin.colors.textSecondary)
              .frame(maxWidth: .infinity, minHeight: 46)
            Rectangle().fill(index == forwardTab ? skin.colors.textPrimary : skin.colors.separator).frame(height: 1)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("picker.tab.\(index)")
        .accessibilityAddTraits(index == forwardTab ? .isSelected : [])
      }
    }
    .padding(.horizontal, 20)
    .padding(.bottom, 16)
    .disabled(hasSubmittedForward)
  }

  private func forwardTargets(for tab: Int) -> [Target] {
    switch tab {
    case 1:
      return filteredContacts.map { Target(id: selectionId($0.accountId, type: .p2p), name: $0.name, avatarURL: $0.avatarURL, kind: .person, avatarAccountId: $0.accountId) }
    case 2:
      return filteredTeams.map { Target(id: selectionId($0.id, type: .team), name: $0.name, avatarURL: $0.avatarURL, kind: .team, avatarAccountId: $0.id) }
    default:
      // Fold the latest confirmed targets into Recent Chats without duplicate horizontal UI.
      let confirmed = recentForwardTargets
      let ids = Set(confirmed.map(\.id))
      return confirmed + recentConversations.filter { !ids.contains($0.id) }.map {
        Target(id: $0.id, name: $0.title, avatarURL: $0.avatarURL, kind: $0.type == .team ? .team : .person, avatarAccountId: $0.targetId)
      }
    }
  }

  private func toggleSelection(_ id: String) {
    guard !hasSubmittedForward else { return }
    if mode == .single {
      selected = [id]
      confirm()
    } else if selected.contains(id) {
      selected.removeAll { $0 == id }
    } else if selected.count < limit {
      selected.append(id)
    } else {
      NEToast.show(NEL10n.format("team_member_limit", limit))
    }
  }

  private typealias Target = NESelectedItem

  private func target(for id: String) -> Target? {
    if let conversation = appState.conversationStore.items.first(where: { $0.id == id }) {
      return Target(id: id, name: conversation.title, avatarURL: conversation.avatarURL,
                    kind: conversation.type == .team ? .team : .person, avatarAccountId: conversation.targetId)
    }
    if let contact = contacts.items.first(where: { selectionId($0.accountId, type: .p2p) == id }) {
      return Target(id: id, name: contact.name, avatarURL: contact.avatarURL, kind: .person, avatarAccountId: contact.accountId)
    }
    if let team = teams.teams.first(where: { selectionId($0.id, type: .team) == id }) {
      return Target(id: id, name: team.name, avatarURL: team.avatarURL, kind: .team, avatarAccountId: team.id)
    }
    return nil
  }

  private var recentForwardTargets: [Target] {
    recentForwardIds.compactMap { target(for: $0) }.filter {
      keyword.isEmpty || $0.name.localizedCaseInsensitiveContains(keyword) || $0.id.localizedCaseInsensitiveContains(keyword)
    }
  }


  private var selectedDetails: some View {
    NESelectedItemsView(items: selectedItems, isEditable: !hasSubmittedForward,
      onBack: { showsSelectedDetails = false }, onDone: { showsSelectedDetails = false }) { id in
        guard !hasSubmittedForward else { return }
        selected.removeAll { $0 == id }
      }
  }

  private func confirm() {
    guard !selected.isEmpty, !isSendingForward, !isCreatingGroup, groupPreparationTask == nil else { return }
    // Generic integration returns selected account IDs and has no business side effects.
    if let resultHandler {
      resultHandler(selected)
      dismiss()
      return
    }
    appState.pickerSelection = selected
    guard let myAccount = appState.authStore.currentAccountId else {
      appState.router.pop()
      return
    }
    let needsNetwork = mode == .multiple
      || appState.pendingCollectionForward != nil
      || appState.pendingForwardText != nil
      || appState.forwardTask != nil
      || appState.mergeForwardTask != nil
    if needsNetwork, !NENetworkMonitor.shared.isConnected {
      NEToast.show(NEL10n.text("network_error"))
      return
    }
    if mode == .forward, hasForwardPayload {
      sendForward(account: myAccount)
      return
    }
    if mode == .single, let target = selected.first {
      appState.router.pop()
      appState.router.push(.chat(conversationId: "\(myAccount)|1|\(target)", type: .p2p))
      return
    }
    if mode == .multiple, !selected.isEmpty {
      if creationIsDiscussion == nil { creationIsDiscussion = appState.pendingCreateDiscussion }
      prepareGroup(accountId: myAccount)
      return
    }
    appState.router.pop()
  }

  private func prepareGroup(accountId: String) {
    let memberIds = selected
    let accountGeneration = NEAccountContext.generation
    let requestId = UUID()
    groupPreparationId = requestId
    groupPreparationTask = Task { @MainActor in
      await NEProfileResolver.shared.resolveUsers([accountId] + memberIds)
      guard groupPreparationId == requestId else { return }
      groupPreparationTask = nil
      guard !Task.isCancelled, selected == memberIds,
            appState.authStore.currentAccountId == accountId,
            NEAccountContext.accountId == accountId,
            NEAccountContext.generation == accountGeneration else { return }
      showsCreateSheet = true
    }
  }

  private func cancelGroupPreparation() {
    groupPreparationId = UUID()
    groupPreparationTask?.cancel()
    groupPreparationTask = nil
  }

  private var forwardProgress: NEForwardDeliveryProgress {
    appState.forwardTask?.deliveryProgress ?? appState.mergeForwardTask?.deliveryProgress ?? standaloneForwardProgress
  }

  private var hasSubmittedForward: Bool { forwardProgress.hasStarted }

  private var hasForwardPayload: Bool {
    appState.pendingCollectionForward != nil || appState.pendingForwardText != nil
      || appState.forwardTask != nil || appState.mergeForwardTask != nil
  }

  private func sendForward(account: String) {
    guard !isSendingForward, account == appState.authStore.currentAccountId,
          let pickerSessionId = appState.forwardPickerSessionId else { return }
    guard NENetworkMonitor.shared.isConnected else {
      NEToast.show(NEL10n.text("network_error")); return
    }
    guard hasForwardPayload else { return }
    NEKeyboard.dismiss()
    let sourceTask = appState.forwardTask
    let mergeTask = appState.mergeForwardTask
    let collection = appState.pendingCollectionForward
    let forwardedText = appState.pendingForwardText
    isSendingForward = true
    forwardFailed = false
    let finish: (Bool) -> Void = { success in
      Task { @MainActor in
        isSendingForward = false
        guard account == appState.authStore.currentAccountId,
              appState.forwardPickerSessionId == pickerSessionId,
              appState.router.path.last == .picker(mode: .forward) else { return }
        let ownsTask: Bool
        if let sourceTask { ownsTask = appState.forwardTask === sourceTask }
        else if let mergeTask { ownsTask = appState.mergeForwardTask === mergeTask }
        else if let collection { ownsTask = appState.pendingCollectionForward?.id == collection.id }
        else { ownsTask = appState.pendingForwardText == forwardedText }
        guard ownsTask else { return }
        if success {
          appState.recentForwardStore.record(selected, for: account)
          if let sourceTask { sourceTask.didForwardSuccessfully() }
          else if let mergeTask { mergeTask.didForwardSuccessfully() }
        } else {
          // A muted or blocked target can reject the SDK send. The delivery
          // result belongs in that conversation as a failed local message;
          // the picker itself must still finish the confirmation attempt.
          forwardFailed = true
        }
        guard appState.forwardPickerSessionId == pickerSessionId,
              appState.router.path.last == .picker(mode: .forward) else { return }
        // The route observer clears this session's payload on the actual pop.
        appState.router.pop()
      }
    }
    if let task = appState.forwardTask {
      task.source.forward(task.items, to: selected, comment: forwardComment,
        progress: task.deliveryProgress, completion: finish)
    } else if let task = appState.mergeForwardTask {
      task.source.mergeForward(task.items, to: selected, comment: forwardComment,
        progress: task.deliveryProgress, completion: finish)
    } else if let item = appState.pendingCollectionForward {
      appState.collectionStore.forward(item, to: selected, comment: forwardComment,
        progress: standaloneForwardProgress, completion: finish)
    } else if let text = appState.pendingForwardText {
      NEChatSender.forwardText(text, to: selected, comment: forwardComment,
        progress: standaloneForwardProgress, completion: finish)
    }
  }

  private func createGroup(named rawName: String, avatarImageData: Data) {
    guard !isCreatingGroup, let myAccount = appState.authStore.currentAccountId,
          let isDiscussion = creationIsDiscussion else { return }
    let name = NETeamStore.creationName(rawName, isDiscussion: isDiscussion, memberNames: [generatedGroupName])
    let accountGeneration = NEAccountContext.generation
    let creationId = groupPreparationId
    guard NENetworkMonitor.shared.isConnected else {
      NEToast.show(NEL10n.text("network_error"))
      return
    }
    isCreatingGroup = true
    appState.teamStore.createTeam(
      name: String(name.prefix(30)),
      inviteeAccountIds: selected,
      isDiscussion: isDiscussion,
      avatarImageData: avatarImageData
    ) { result in
      Task { @MainActor in
        guard appState.authStore.currentAccountId == myAccount,
              NEAccountContext.accountId == myAccount,
              NEAccountContext.generation == accountGeneration,
              groupPreparationId == creationId,
              appState.router.path.last == .picker(mode: .multiple) else { return }
        isCreatingGroup = false
        guard case .success(let created) = result else {
          if case .failure(let error) = result {
            if let creationError = error as? NETeamCreationError, case .avatarUploadFailed = creationError {
              NEToast.show(NEL10n.text("team_avatar_upload_failed"))
            } else {
              NEToast.show(NEL10n.format("team_create_failed_code", (error as NSError).code))
            }
          }
          return
        }
        appState.pendingCreateDiscussion = false
        showsCreateSheet = false
        appState.conversationStore.reload()
        appState.router.replaceTop(.chat(conversationId: "\(myAccount)|2|\(created.teamId)", type: .team))
        if !created.failedInviteeAccountIds.isEmpty {
          NEToast.show(NEL10n.format("team_invite_partial_failed", created.failedInviteeAccountIds.count))
        } else if !created.localConversationCreated {
          NEToast.show(NEL10n.text("team_created_local_notice_failed"))
        }
      }
    }
  }

}

@MainActor
struct CreateGroupSheet: View {
  let isDiscussion: Bool
  let members: [NESelectedItem]
  let defaultName: String
  let isSaving: Bool
  let onCreate: (String, Data) -> Void

  @Environment(\.dismiss) private var dismiss
  @Environment(\.neSkin) private var skin
  @State private var name: String
  @State private var avatarDraft = NETeamAvatarDraft()
  @State private var hasCustomAvatar = false
  @State private var showsAvatarEditor = false

  init(isDiscussion: Bool, members: [NESelectedItem], defaultName: String = "",
       isSaving: Bool, onCreate: @escaping (String, Data) -> Void) {
    self.isDiscussion = isDiscussion
    self.members = members
    self.defaultName = defaultName
    self.isSaving = isSaving
    self.onCreate = onCreate
    _name = State(initialValue: String(defaultName.prefix(30)))
  }

  var body: some View {
    NavigationView {
      ScrollView {
        VStack(spacing: 20) {
          VStack(alignment: .leading, spacing: 12) {
            Text(NEL10n.text("team_name"))
              .font(.system(size: 17, weight: .semibold))
              .foregroundColor(skin.colors.textPrimary)
              .frame(height: 35, alignment: .leading)
            HStack(spacing: 8) {
              Button { showsAvatarEditor = true } label: {
                ZStack {
                  if hasCustomAvatar, let image = avatarDraft.image() {
                    NEAnimatedImage(image: image, contentMode: .scaleAspectFill)
                      .frame(width: 40, height: 40).clipShape(Circle())
                      .accessibilityIdentifier("group.create.avatarPreview")
                  } else {
                    Circle().fill(skin.colors.surfaceAlt)
                    NEIconView(skin.icons.inputCamera, size: 24, color: skin.colors.textPrimary)
                  }
                }
                .frame(width: 40, height: 40)
                .contentShape(Circle())
              }
              .buttonStyle(.plain)
              .accessibilityLabel(NEL10n.text("team_avatar"))
              .accessibilityIdentifier("group.create.avatar")
              TextField(NEL10n.text("group_name_optional"), text: $name)
                .font(Font(ne: skin.fonts.body))
                .foregroundColor(skin.colors.textPrimary)
                .neClearable(text: $name)
                .padding(.horizontal, 16)
                .frame(height: 40)
                .background(Capsule().fill(skin.colors.surfaceAlt))
                .accessibilityIdentifier("group.create.name")
                .onChange(of: name) { value in
                  if value.count > 30 { name = String(value.prefix(30)) }
                }
            }
          }
          .modifier(NEProfileSectionCard())

          NECreateGroupMembersCard(members: members)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
      }
      .background(skin.colors.canvas)
      .disabled(isSaving)
      .navigationTitle(NEL10n.text(isDiscussion ? "new_discussion" : "create_group_chat"))
      .navigationBarTitleDisplayMode(.inline)
      .tint(skin.colors.accent)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(NEL10n.text("common_cancel")) { dismiss() }
            .foregroundColor(skin.colors.accent)
            .disabled(isSaving)
            .accessibilityIdentifier("group.create.cancel")
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(NEL10n.text("common_done")) {
            guard let data = avatarDraft.imageData() else {
              NEToast.show(NEL10n.text("team_avatar_prepare_failed"))
              return
            }
            onCreate(name, data)
          }
          .foregroundColor(skin.colors.accent)
          .disabled(isSaving)
          .accessibilityIdentifier("group.create.done")
        }
      }
    }
    .interactiveDismissDisabled(isSaving)
    .background {
      NEBottomSheetPresenter(isPresented: $showsAvatarEditor, backgroundColor: UIColor(skin.colors.surface)) {
        NETeamAvatarEditor(initialDraft: avatarDraft, onCancel: {
          showsAvatarEditor = false
        }, onDone: { draft in
          avatarDraft = draft
          hasCustomAvatar = true
          showsAvatarEditor = false
        })
      }
    }
  }
}

/// The creation page projects the parent's ordered selection; it does not own a second selection store.
struct NECreateGroupMembersCard: View {
  let members: [NESelectedItem]
  @Environment(\.neSkin) private var skin

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 4) {
        Text(NEL10n.text("team_members"))
          .font(.system(size: 17, weight: .semibold))
          .foregroundColor(skin.colors.textPrimary)
        Text(String(members.count))
          .font(Font(ne: skin.fonts.body))
          .foregroundColor(skin.colors.textSecondary)
      }
      .frame(height: 35)
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 12) {
        ForEach(members) { member in
          VStack(spacing: 4) {
            NEAvatarView(url: member.avatarURL, name: member.name, accountId: member.avatarAccountId,
                         kind: member.kind, size: 44)
            Text(member.name)
              .font(Font(ne: skin.fonts.body))
              .foregroundColor(skin.colors.textPrimary)
              .lineLimit(1).truncationMode(.tail)
          }
          .frame(maxWidth: .infinity)
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier("group.create.member.\(member.id)")
        }
      }
    }
    .modifier(NEProfileSectionCard())
  }
}

/// Both entry points share the same page, history and rows; only data scope and
/// the existing contact destination differ.
enum NEGlobalSearchScope {
  case all
  case friends

  var includesTeams: Bool { self == .all }

  func contactDestination(_ contactId: String, currentAccountId: String) -> NERoute {
    self == .friends ? .contact(accountId: contactId)
      : .chat(conversationId: "\(currentAccountId)|1|\(contactId)", type: .p2p)
  }
}

struct GlobalSearchView: View {
  @ObservedObject var contacts: NEContactStore
  @ObservedObject var teams: NETeamStore
  var scope: NEGlobalSearchScope = .all
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin

  private let historyStore = NEGlobalSearchHistoryStore()
  @State private var history: [String] = []
  @State private var keyword = ""
  @State private var searchTask: Task<Void, Never>?
  @State private var pendingJoin: NETeamItem?
  @State private var showsInvalidTeam = false

  private var matchedContacts: [NEContactItem] {
    contacts.items.filter { NEKeywordHighlighter.contains($0.name, query: keyword)
      || NEKeywordHighlighter.contains($0.accountId, query: keyword) }
  }

  private var matchedTeams: [NETeamItem] {
    guard scope.includesTeams else { return [] }
    return teams.teams.filter { NEKeywordHighlighter.contains($0.name, query: keyword)
      || NEKeywordHighlighter.contains($0.id, query: keyword) }
  }

  var body: some View {
    VStack(spacing: 0) {
      NEGlobalSearchHeader(keyword: $keyword, onBack: { appState.router.pop() })
        .padding(.bottom, 12)
        .onChange(of: keyword) { _ in
          searchTask?.cancel()
          searchTask = Task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { reloadSources() }
          }
        }

      NESearchResultsContainer(isLoading: isLoadingSearchResults) {
        if keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          if history.isEmpty {
            NEEmptyStateView(assetIcon: "search", title: NEL10n.text("common_search"), message: NEL10n.text("find_contacts_hint"))
          } else {
            NEGlobalSearchHistoryList(keywords: history, onSelect: { keyword = $0 }, onRemove: { value in
              history = historyStore.removeKeyword(value, for: appState.authStore.currentAccountId ?? "")
            })
          }
        } else if matchedContacts.isEmpty && matchedTeams.isEmpty {
          NEEmptyStateView(assetIcon: "search", title: NEL10n.text("no_results"), message: NEL10n.text("try_different_keyword"))
        } else {
          List {
            if !matchedContacts.isEmpty {
              NEGlobalSearchResultHeader(title: NEL10n.text("global_search_friends_title"))
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(skin.colors.surface)
              ForEach(matchedContacts) { item in
                Button {
                  guard let accountId = appState.authStore.currentAccountId else { return }
                  recordSelectedKeyword(for: accountId)
                  appState.router.push(scope.contactDestination(item.accountId, currentAccountId: accountId))
                } label: {
                  NEContactSearchResultLabel(name: item.name, avatarURL: item.avatarURL, accountId: item.accountId,
                    detail: matchingID(item.accountId, name: item.name), query: keyword)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: NEContactSearchMetrics.resultHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("search.result.friend.\(item.accountId)")
                .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                .listRowBackground(skin.colors.surface)
              }
            }
            teamSection(matchedTeams.filter(\.isDiscussion), title: NEL10n.text("global_search_discussions_title"),
                        separated: !matchedContacts.isEmpty)
            teamSection(matchedTeams.filter { !$0.isDiscussion }, title: NEL10n.text("global_search_advanced_groups_title"),
                        separated: !matchedContacts.isEmpty || matchedTeams.contains(where: \.isDiscussion))
          }
          .listStyle(.plain)
          .environment(\.defaultMinListRowHeight, 0)
        }
      }
    }
    .background(skin.colors.canvas)
    .navigationTitle("")
    .navigationBarTitleDisplayMode(.inline)
    .tint(skin.colors.accent)
    .onAppear {
      history = historyStore.keywords(for: appState.authStore.currentAccountId ?? "")
      reloadSources()
    }
    .onChange(of: appState.authStore.currentAccountId) { accountId in
      searchTask?.cancel()
      keyword = ""
      history = historyStore.keywords(for: accountId ?? "")
      pendingJoin = nil
      showsInvalidTeam = false
      reloadSources()
    }
    .onDisappear { searchTask?.cancel() }
    .alert(NEL10n.text("team_unavailable"), isPresented: $showsInvalidTeam) {
      Button(NEL10n.text("common_confirm"), role: .cancel) {}
    }
    .alert(item: $pendingJoin) { team in
      Alert(
        title: Text(NEL10n.text("team_apply_join")),
        message: Text(NEL10n.text("team_apply_join_hint")),
        primaryButton: .default(Text(NEL10n.text("common_confirm"))) {
          teams.applyJoin(teamId: team.id, typeRaw: team.teamTypeRaw) { ok in
            NEToast.show(NEL10n.text(ok ? "team_apply_sent" : "team_apply_failed"))
          }
        },
        secondaryButton: .cancel(Text(NEL10n.text("common_cancel")))
      )
    }
  }

  @ViewBuilder
  private func teamSection(_ values: [NETeamItem], title: String, separated: Bool) -> some View {
    if !values.isEmpty {
      NEGlobalSearchResultHeader(title: title, separated: separated)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(skin.colors.surface)
      ForEach(values) { team in
        Button { openTeam(team) } label: {
          NEContactSearchResultLabel(name: team.name, avatarURL: team.avatarURL, accountId: team.id, kind: .team,
            detail: matchingID(team.id, name: team.name), query: keyword)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: NEContactSearchMetrics.resultHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("search.result.team.\(team.id)")
        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
        .listRowBackground(skin.colors.surface)
      }
    }
  }

  private var isLoadingSearchResults: Bool {
    !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && matchedContacts.isEmpty && matchedTeams.isEmpty
      && (contacts.isLoading || (scope.includesTeams && teams.isLoadingTeams))
  }

  private func reloadSources() {
    // Keep the original deferred source refresh: Contacts can stop its live
    // listeners while this page is visible. Progress never replaces results.
    contacts.reload()
    if scope.includesTeams { teams.load() }
  }

  private func matchingID(_ id: String, name: String) -> String? {
    guard !NEKeywordHighlighter.contains(name, query: keyword),
          NEKeywordHighlighter.contains(id, query: keyword) else { return nil }
    return NEL10n.format("contact_search_id_format", id)
  }

  private func recordSelectedKeyword(for accountId: String) {
    history = historyStore.recordSelectedKeyword(keyword, for: accountId)
  }

  private func openTeam(_ team: NETeamItem) {
    if let accountId = appState.authStore.currentAccountId { recordSelectedKeyword(for: accountId) }
    guard teams.teams.contains(where: { $0.id == team.id }) else { pendingJoin = team; return }
    guard NENetworkMonitor.shared.isConnected else {
      NEToast.show(NEL10n.text("network_error")); return
    }
    let account = appState.authStore.currentAccountId
    Task {
      guard let valid = await teams.validTeam(team.id, typeRaw: team.teamTypeRaw) else {
        NEToast.show(NEL10n.text("common_failed")); return
      }
      guard !Task.isCancelled, account == appState.authStore.currentAccountId else { return }
      guard valid else {
        teams.load()
        showsInvalidTeam = true
        return
      }
      guard let account else { return }
      appState.router.push(.chat(conversationId: "\(account)|2|\(team.id)", type: .team))
    }
  }

}

/// The search screen shares the chat's circular back chrome and the standard search field.
struct NEGlobalSearchHeader: View {
  @Binding var keyword: String
  let onBack: () -> Void
  var autoFocus = false
  @Environment(\.neSkin) private var skin

  var body: some View {
    HStack(spacing: 12) {
      Button(action: onBack) {
        NEIconView(skin.icons.back, size: 24, color: skin.colors.textPrimary)
          .frame(width: 44, height: 44)
          .modifier(NEGlassCircleControl())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(NEL10n.text("common_back"))
      .accessibilityIdentifier("search.back")
      NESearchBar(text: $keyword, placeholder: NEL10n.text("common_search"), autoFocus: autoFocus)
    }
    .padding(.horizontal, 20)
    .frame(height: 60)
  }
}

/// Stateless history rendering; the page owns account-specific persistence and query state.
struct NEGlobalSearchHistoryList: View {
  let keywords: [String]
  let onSelect: (String) -> Void
  let onRemove: (String) -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    ScrollView {
      LazyVStack(spacing: 0) {
        Text(NEL10n.text("recent"))
          .font(.system(size: 12))
          .foregroundColor(skin.colors.textTitle)
          .frame(maxWidth: .infinity, alignment: .leading)
          .frame(height: 33)
          .overlay(alignment: .bottom) {
            Rectangle().fill(skin.colors.separator).frame(height: 0.5)
          }
        ForEach(keywords, id: \.self) { value in
          NEGlobalSearchHistoryRow(keyword: value, onSelect: { onSelect(value) }, onRemove: { onRemove(value) })
        }
      }
      .padding(.horizontal, 20)
    }
  }
}

/// Separate query and remove buttons keep a row tap from also deleting its keyword.
struct NEGlobalSearchHistoryRow: View {
  let keyword: String
  let onSelect: () -> Void
  let onRemove: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    HStack(spacing: 0) {
      Button { onSelect() } label: {
        HStack(spacing: 12) {
          NEIconView(.init(asset: "history_clock"), size: 22.5, color: skin.colors.textPrimary)
            .frame(width: 40, height: 40)
            .background(Circle().fill(skin.colors.surfaceAlt))
          Text(keyword)
            .font(Font(ne: skin.fonts.body))
            .foregroundColor(skin.colors.textPrimary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("search.history.\(keyword)")
      Button { onRemove() } label: {
        NEIconView(.init(asset: "history_remove"), size: 16, color: skin.searchHistoryRemoveInk)
          .frame(width: 44, height: 44, alignment: .trailing)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(NEL10n.text("common_delete"))
      .accessibilityValue(keyword)
      .accessibilityIdentifier("search.history.remove.\(keyword)")
    }
    .frame(height: 64)
  }
}


/// Search rows share the same single-line identity treatment across people and groups.
enum NEContactSearchMetrics {
  static let resultHeight: CGFloat = 64
  static let peopleResultHeight: CGFloat = 68
  static let sectionHeaderHeight: CGFloat = 33
  static let sectionSpacing: CGFloat = 12
}

struct NEContactSearchResultLabel: View {
  enum Style { case standard, verification }

  let name: String
  let avatarURL: URL?
  let accountId: String
  var kind: NEAvatarView.Kind = .person
  var detail: String? = nil
  var query: String = ""
  var style: Style = .standard
  var verificationUnreadCount: Int = 0
  @Environment(\.neSkin) private var skin

  var body: some View {
    HStack(spacing: 12) {
      NEAvatarView(url: avatarURL, name: name, accountId: accountId, kind: kind, size: 40)
        .modifier(VerificationUnreadAvatarBadge(unreadCount: verificationUnreadCount))
      VStack(alignment: .leading, spacing: 4) {
        NEKeywordWindowText(name, query: query, font: skin.fonts.body,
                            foreground: skin.colors.textPrimary, highlight: skin.colors.accent,
                            lineLimit: 1, emphasized: false)
          .frame(minHeight: style == .verification ? NEVerificationRowMetrics.nameLineHeight : nil)
        if let detail {
          NEKeywordWindowText(detail, query: query, font: skin.fonts.caption,
                              foreground: style == .verification ? skin.profileValueInk : skin.colors.textSecondary,
                              highlight: skin.colors.accent,
                              lineLimit: 1, emphasized: false)
            .frame(minHeight: style == .verification ? NEVerificationRowMetrics.detailLineHeight : nil)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

struct NEGlobalSearchResultHeader: View {
  let title: String
  var separated = false
  @Environment(\.neSkin) private var skin

  var body: some View {
    VStack(spacing: 0) {
      if separated { Color.clear.frame(height: NEContactSearchMetrics.sectionSpacing) }
      Text(title)
        .font(Font(ne: skin.fonts.caption.withSize(12)))
        .foregroundColor(skin.colors.textSecondary)
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: NEContactSearchMetrics.sectionHeaderHeight)
        .padding(.horizontal, 20)
    }
    .accessibilityAddTraits(.isHeader)
  }
}
