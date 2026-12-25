import SwiftUI
import UIKit
import NEChatCoreKitOS
struct PersonalProfileView: View {
  @StateObject private var store = NEPersonalProfileStore()
  @EnvironmentObject private var appState: NEAppState
  @Environment(\.neSkin) private var skin
  @State private var editing: NEPersonalProfileField?
  @State private var draft = ""
  @State private var showsBirthday = false
  @State private var birthday = Date()
  @State private var avatarSource: UIImagePickerController.SourceType?

  private var accountId: String { appState.authStore.currentAccountId ?? "" }
  private var birthdayFormatter: DateFormatter {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter
  }

  var body: some View {
    Group {
      if store.isLoading && store.profile == nil {
        NELoadingView(style: .skeleton(rows: 7))
      } else if let profile = store.profile {
        Form {
          Section {
            NEPersonalProfileAvatarMenu(isSaving: { store.isSaving }, onSelect: { avatarSource = $0 }) {
              if let image = store.pendingAvatarImage {
                NEAnimatedImage(image: image, contentMode: .scaleAspectFill)
                  .frame(width: 64, height: 64).clipShape(Circle())
                  .accessibilityIdentifier("profile.avatar.pending")
              } else {
                NEAvatarView(url: profile.avatarURL, name: profile.name, accountId: accountId, size: 64)
              }
            }
            fieldRow(.name)
            Button {
              UIPasteboard.general.string = accountId
              NEToast.show(NEL10n.text("common_copied"))
            } label: {
              detailRow(NEL10n.text("profile_account_id"), value: accountId, showsChevron: false)
            }
            .accessibilityIdentifier("profile.account")
            NEPersonalProfileGenderMenu(value: genderText(profile.gender), isSaving: { store.isSaving }) { value in
              Task { @MainActor in
                guard !store.isSaving else { return }
                _ = await store.updateGender(value)
              }
            }
            Button {
              store.clearError()
              birthday = birthdayFormatter.date(from: profile.birthday) ?? Date()
              showsBirthday = true
            } label: {
              detailRow(NEL10n.text("profile_birthday"), value: profile.birthday)
            }
            .accessibilityIdentifier("profile.birthday")
            fieldRow(.mobile)
            fieldRow(.email)
          }
          Section { fieldRow(.sign) }
          if let error = store.errorMessage {
            Section { Text(error).foregroundColor(skin.colors.dangerInk) }
          }
        }
        .disabled(store.isSaving)
      } else {
        VStack(spacing: 16) {
          Text(store.errorMessage ?? NEL10n.text("common_failed"))
            .foregroundColor(skin.colors.textSecondary)
          Button(NEL10n.text("common_retry")) { Task { await store.load() } }
            .foregroundColor(skin.colors.accent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .overlay { if store.isSaving { ProgressView().tint(skin.colors.accent) } }
    .background(skin.colors.canvas)
    .tint(skin.colors.accent)
    .navigationTitle(NEL10n.text("personal_profile"))
    .navigationBarTitleDisplayMode(.inline)
    .onAppear { store.start() }
    .onDisappear { store.stop() }
    .fullScreenCover(item: $editing) { field in editSheet(field) }
    .fullScreenCover(isPresented: $showsBirthday) { birthdaySheet }
    .sheet(isPresented: Binding(get: { avatarSource != nil }, set: { if !$0 { avatarSource = nil } })) {
      if let source = avatarSource {
        NEPhotoPicker(sourceType: source, allowEditing: true, onAvatarPick: { selection in
          avatarSource = nil
          Task { _ = await store.updateAvatar(selection) }
        })
      }
    }
  }

  private func fieldRow(_ field: NEPersonalProfileField) -> some View {
    Button {
      store.clearError()
      draft = store.value(for: field)
      editing = field
    } label: {
      detailRow(NEL10n.text(field.titleKey), value: store.value(for: field))
    }
    .accessibilityIdentifier("profile.\(field.rawValue)")
  }

  private func detailRow(_ title: String, value: String, showsChevron: Bool = true) -> some View {
    NEPersonalProfileDetailRow(title: title, value: value, showsChevron: showsChevron)
  }

  private func editSheet(_ field: NEPersonalProfileField) -> some View {
    NEFieldEditView(
      title: NEL10n.text(field.titleKey),
      text: $draft,
      characterLimit: field.limit,
      multiline: field == .sign,
      onCancel: { if !store.isSaving { editing = nil } },
      canSubmit: { !store.isSaving && field.isValid(draft) },
      message: store.errorMessage,
      keyboardType: field == .email ? .emailAddress : field == .mobile ? .phonePad : .default,
      autocapitalization: .never
    ) {
      Task { if await store.update(field, value: draft) { editing = nil } }
    }
  }

  private var birthdaySheet: some View {
    VStack(spacing: 0) {
      NENavigationBar(title: NEL10n.text("profile_birthday"), onBack: {
        if !store.isSaving { showsBirthday = false }
      }, titleFont: skin.fonts.headline, centeredTitle: true) {
        Button(NEL10n.text("common_done")) {
          guard !store.isSaving else { return }
          Task {
            if await store.updateBirthday(birthdayFormatter.string(from: birthday)) { showsBirthday = false }
          }
        }
        .font(.system(size: 15, weight: .medium))
        .foregroundColor(skin.colors.accent)
        .padding(.horizontal, 16)
        .frame(height: 44)
        .modifier(NEGlassSurface(in: Capsule(), isInteractive: true))
        .disabled(store.isSaving)
        .accessibilityIdentifier("profile.birthday.done")
      }
      DatePicker(NEL10n.text("profile_birthday"), selection: $birthday, in: ...Date(), displayedComponents: .date)
        .datePickerStyle(.wheel)
        .labelsHidden()
        .padding()
        .disabled(store.isSaving)
      if let error = store.errorMessage {
        Text(error).foregroundColor(skin.colors.dangerInk).padding(.horizontal)
      }
      Spacer()
    }
    .background(skin.colors.canvas)
    .tint(skin.colors.accent)
    .interactiveDismissDisabled(store.isSaving)
  }

  private func genderText(_ value: Int) -> String {
    NEL10n.text(value == 1 ? "profile_male" : value == 2 ? "profile_female" : "profile_unknown")
  }
}


@MainActor
struct NEPersonalProfileGenderMenu: View {
  let value: String
  let isSaving: () -> Bool
  let onSelect: (Int) -> Void

  var body: some View {
    Menu {
      Button(NEL10n.text("profile_male")) { choose(1) }
        .accessibilityIdentifier("profile.gender.option.1")
      Button(NEL10n.text("profile_female")) { choose(2) }
        .accessibilityIdentifier("profile.gender.option.2")
    } label: {
      NEPersonalProfileDetailRow(title: NEL10n.text("profile_gender"), value: value)
    }
    .disabled(isSaving())
    .accessibilityIdentifier("profile.gender")
  }

  private func choose(_ value: Int) {
    guard !isSaving() else { return }
    onSelect(value)
  }
}

@MainActor
struct NEPersonalProfileAvatarMenu<Avatar: View>: View {
  let isSaving: () -> Bool
  let onSelect: (UIImagePickerController.SourceType) -> Void
  private let avatar: Avatar
  @Environment(\.neSkin) private var skin

  init(isSaving: @escaping () -> Bool, onSelect: @escaping (UIImagePickerController.SourceType) -> Void,
       @ViewBuilder avatar: () -> Avatar) {
    self.isSaving = isSaving
    self.onSelect = onSelect
    self.avatar = avatar()
  }

  var body: some View {
    Menu {
      if UIImagePickerController.isSourceTypeAvailable(.camera) {
        Button(NEL10n.text("avatar_take_photo")) { choose(.camera) }
          .accessibilityIdentifier("profile.avatar.option.camera")
      }
      Button(NEL10n.text("avatar_choose_album")) { choose(.photoLibrary) }
        .accessibilityIdentifier("profile.avatar.option.album")
    } label: {
      HStack {
        Text(NEL10n.text("profile_avatar")).foregroundColor(skin.colors.textPrimary)
        Spacer()
        avatar
        NEIconView(skin.icons.chevron, size: 16, color: skin.colors.textPlaceholder)
      }
    }
    .disabled(isSaving())
    .accessibilityIdentifier("profile.avatar")
  }

  private func choose(_ source: UIImagePickerController.SourceType) {
    guard !isSaving() else { return }
    if source == .camera, !UIImagePickerController.isSourceTypeAvailable(.camera) { return }
    onSelect(source)
  }
}

private struct NEPersonalProfileDetailRow: View {
  let title: String
  let value: String
  var showsChevron = true
  @Environment(\.neSkin) private var skin

  var body: some View {
    HStack(spacing: 12) {
      Text(title).foregroundColor(skin.colors.textPrimary)
      Spacer(minLength: 12)
      Text(value.isEmpty ? NEL10n.text("profile_not_set") : value)
        .foregroundColor(skin.colors.textSecondary)
        .lineLimit(2)
        .multilineTextAlignment(.trailing)
      if showsChevron { NEIconView(skin.icons.chevron, size: 16, color: skin.colors.textPlaceholder) }
    }
    .font(Font(ne: skin.fonts.body))
    .frame(minHeight: 44)
    .contentShape(Rectangle())
  }
}
