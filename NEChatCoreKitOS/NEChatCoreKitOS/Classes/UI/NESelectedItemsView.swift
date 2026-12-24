import SwiftUI

/// Presentation values only; callers retain the selected IDs and business state.
public struct NESelectedItem: Identifiable {
  public let id: String
  public let name: String
  public let avatarURL: URL?
  public let kind: NEAvatarView.Kind
  public let avatarAccountId: String

  public init(id: String, name: String, avatarURL: URL?, kind: NEAvatarView.Kind = .person,
              avatarAccountId: String? = nil) {
    self.id = id
    self.name = name
    self.avatarURL = avatarURL
    self.kind = kind
    self.avatarAccountId = avatarAccountId ?? id
  }
}

private enum NESelectionMetrics {
  static let avatar: CGFloat = 44
  static let summaryHeight: CGFloat = 52
  static let rowHeight: CGFloat = 64
}

/// Shared selected-avatar strip for forwarding, contact and group-member pickers.
public struct NESelectionSummaryView: View {
  private let items: [NESelectedItem]
  private let onOpen: () -> Void
  @Environment(\.neSkin) private var skin

  public init(items: [NESelectedItem], onOpen: @escaping () -> Void) {
    self.items = items
    self.onOpen = onOpen
  }

  public var body: some View {
    Button(action: onOpen) {
      HStack(spacing: skin.spacing.m) {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: skin.spacing.m) {
            ForEach(items) { item in
              NEAvatarView(url: item.avatarURL, name: item.name, accountId: item.avatarAccountId,
                           kind: item.kind, size: NESelectionMetrics.avatar)
            }
          }
        }
        NEIconView(skin.icons.chevron, size: 16, color: skin.colors.textSecondary)
      }
      .padding(.horizontal, skin.spacing.xl)
      .frame(height: NESelectionMetrics.summaryHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(NEL10n.format("picker_selected_title", items.count))
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { onOpen() }
  }
}

/// Inline detail page: the parent picker keeps its sheet and its selection state.
public struct NESelectedItemsView: View {
  private let items: [NESelectedItem]
  private let isEditable: Bool
  private let onBack: () -> Void
  private let onDone: () -> Void
  private let onRemove: (String) -> Void
  @Environment(\.neSkin) private var skin

  public init(items: [NESelectedItem], isEditable: Bool = true,
              onBack: @escaping () -> Void, onDone: @escaping () -> Void,
              onRemove: @escaping (String) -> Void) {
    self.items = items
    self.isEditable = isEditable
    self.onBack = onBack
    self.onDone = onDone
    self.onRemove = onRemove
  }

  public var body: some View {
    VStack(spacing: 0) {
      NENavigationBar(title: NEL10n.format("picker_selected_title", items.count), onBack: onBack,
                      titleFont: skin.pickerTitleFont, centeredTitle: true) {
        Button(NEL10n.text("common_done"), action: onDone)
          .font(Font(ne: skin.personListFont))
          .foregroundColor(skin.colors.accent)
          .padding(.horizontal, skin.spacing.l)
          .frame(height: 44)
          .modifier(NEGlassSurface(in: Capsule(), isInteractive: true))
          .accessibilityIdentifier("picker.selectedDetails.done")
      }
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(items) { item in
            VStack(spacing: 0) {
              HStack(spacing: skin.spacing.m) {
                NEAvatarView(url: item.avatarURL, name: item.name, accountId: item.avatarAccountId,
                             kind: item.kind, size: NESelectionMetrics.avatar)
                Text(item.name)
                  .font(Font(ne: skin.personListFont))
                  .foregroundColor(skin.colors.textPrimary)
                  .lineLimit(1)
                  .truncationMode(.tail)
                  .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                  guard isEditable else { return }
                  onRemove(item.id)
                } label: {
                  Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundColor(skin.colors.textSecondary)
                    .frame(width: 32, height: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!isEditable)
                .accessibilityLabel(NEL10n.text("common_remove"))
                .accessibilityIdentifier("picker.selected.\(item.id)")
              }
              .frame(minHeight: NESelectionMetrics.rowHeight)
              Rectangle().fill(skin.colors.separator).frame(height: skin.size.hairline)
                .padding(.leading, NESelectionMetrics.avatar + skin.spacing.m)
            }
          }
        }
        .padding(.horizontal, skin.spacing.xl)
      }
      .overlay {
        if items.isEmpty {
          NEEmptyStateView(assetIcon: skin.icons.tabContacts.assetName ?? "tab_contacts",
                           title: NEL10n.format("picker_selected_title", 0), message: "")
            .accessibilityIdentifier("picker.selectedDetails.empty")
        }
      }
    }
    .background(skin.colors.surface)
  }
}
