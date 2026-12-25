import SwiftUI
import UIKit

/// Shared timeline typography and spacing from the updated notice design.
public enum NEMessageNoticeMetrics {
  public static let fontSize: CGFloat = 12
  public static let lineHeight: CGFloat = 16
  public static let contentMinHeight: CGFloat = 20
  public static let hInset: CGFloat = 8
  public static let topPadding: CGFloat = 12
  public static let itemSpacing: CGFloat = 8
}

public extension NESkinToken {
  /// Keep the active skin's font family at the design's fixed notice size.
  var messageNoticeFont: UIFont {
    fonts.messageQuote.withSize(NEMessageNoticeMetrics.fontSize)
  }
}

public extension NESkinToken {
  var recordingActionInk: Color {
    name == "default" && !isDark ? Color(uiColor: UIColor(neHex: 0x555555)) : colors.textPrimary
  }

  var unreadDotSize: CGFloat { 8 }
  var tabIconSize: CGFloat { 28 }

  /// Shared 17pt people rows preserve each skin's typeface and accessibility scale.
  var personListFont: UIFont {
    UIFontMetrics(forTextStyle: .body).scaledFont(for: fonts.body.withSize(17))
  }

  var pickerTitleFont: UIFont {
    UIFontMetrics(forTextStyle: .headline).scaledFont(for: fonts.headline.withSize(17))
  }

  var profileTitleFont: UIFont {
    UIFontMetrics(forTextStyle: .title2).scaledFont(for: fonts.title.withSize(24))
  }

  var profileRowFont: UIFont {
    UIFontMetrics(forTextStyle: .body).scaledFont(for: fonts.body.withSize(15))
  }

  var teamRoleBadgeBorder: Color {
    name == "default" && !isDark ? Color(uiColor: UIColor(neHex: 0xEEF0F6)) : colors.separator
  }
}

/// Semantic tokens: components use semantic names rather than concrete color values.

/// Adding a skin requires only one additional `NESkinToken` value.
public struct NESkinToken {
  public struct Colors {
    public let canvas: Color
    public let surface: Color
    public let surfaceAlt: Color
    public let surfaceElevated: Color
    public let separator: Color
    public let separatorBand: Color

    public let textTitle: Color
    public let textPrimary: Color
    public let textSecondary: Color
    public let textPlaceholder: Color
    public let textInverse: Color

    public let accent: Color
    public let onAccent: Color
    public let accentPressed: Color

    public let danger: Color
    public let onDanger: Color
    public let dangerInk: Color
    public let success: Color
    public let readReceipt: Color
    public let readReceiptTrack: Color
    public let warning: Color
    public let warningInk: Color
    public let online: Color
    public let unread: Color
    public let onlineDot: Color
    public let onlineDotBorder: Color

    public let bubbleIn: Color
    public let bubbleInText: Color
    public let bubbleOut: Color
    public let bubbleOutText: Color
    public let bubbleOutMeta: Color
    public let bubbleQuote: Color

    public let inputBackground: Color
    public let navBackground: Color
    public let tabBackground: Color
    public let tabSelectedBackground: Color

    public let skeleton: Color
    public let shadow: Color
    public let scrim: Color
    public let ripple: Color
    public let switchKnob: Color
    public let mentionBackground: Color

    public let disabledOpacity: CGFloat

    public init(
      canvas: UIColor, surface: UIColor, surfaceAlt: UIColor, surfaceElevated: UIColor,
      separator: UIColor, separatorBand: UIColor,
      textTitle: UIColor, textPrimary: UIColor, textSecondary: UIColor, textPlaceholder: UIColor, textInverse: UIColor,
      accent: UIColor, onAccent: UIColor, accentPressed: UIColor,
      danger: UIColor, onDanger: UIColor, dangerInk: UIColor,
      success: UIColor, warning: UIColor, warningInk: UIColor,
      online: UIColor, unread: UIColor, onlineDot: UIColor, onlineDotBorder: UIColor,
      bubbleIn: UIColor, bubbleInText: UIColor,
      bubbleOut: UIColor, bubbleOutText: UIColor, bubbleOutMeta: UIColor, bubbleQuote: UIColor,
      inputBackground: UIColor, navBackground: UIColor, tabBackground: UIColor, tabSelectedBackground: UIColor,
      skeleton: UIColor, shadow: UIColor, scrim: UIColor,
      ripple: UIColor, switchKnob: UIColor, mentionBackground: UIColor,
      disabledOpacity: CGFloat = 0.4,
      readReceipt: UIColor = UIColor(red: 52.0 / 255, green: 199.0 / 255, blue: 89.0 / 255, alpha: 1),
      readReceiptTrack: UIColor = UIColor(red: 237.0 / 255, green: 240.0 / 255, blue: 246.0 / 255, alpha: 0.8)
    ) {
      self.canvas = Color(uiColor: canvas)
      self.surface = Color(uiColor: surface)
      self.surfaceAlt = Color(uiColor: surfaceAlt)
      self.surfaceElevated = Color(uiColor: surfaceElevated)
      self.separator = Color(uiColor: separator)
      self.separatorBand = Color(uiColor: separatorBand)
      self.textTitle = Color(uiColor: textTitle)
      self.textPrimary = Color(uiColor: textPrimary)
      self.textSecondary = Color(uiColor: textSecondary)
      self.textPlaceholder = Color(uiColor: textPlaceholder)
      self.textInverse = Color(uiColor: textInverse)
      self.accent = Color(uiColor: accent)
      self.onAccent = Color(uiColor: onAccent)
      self.accentPressed = Color(uiColor: accentPressed)
      self.danger = Color(uiColor: danger)
      self.onDanger = Color(uiColor: onDanger)
      self.dangerInk = Color(uiColor: dangerInk)
      self.success = Color(uiColor: success)
      self.readReceipt = Color(uiColor: readReceipt)
      self.readReceiptTrack = Color(uiColor: readReceiptTrack)
      self.warning = Color(uiColor: warning)
      self.warningInk = Color(uiColor: warningInk)
      self.online = Color(uiColor: online)
      self.unread = Color(uiColor: unread)
      self.onlineDot = Color(uiColor: onlineDot)
      self.onlineDotBorder = Color(uiColor: onlineDotBorder)
      self.bubbleIn = Color(uiColor: bubbleIn)
      self.bubbleInText = Color(uiColor: bubbleInText)
      self.bubbleOut = Color(uiColor: bubbleOut)
      self.bubbleOutText = Color(uiColor: bubbleOutText)
      self.bubbleOutMeta = Color(uiColor: bubbleOutMeta)
      self.bubbleQuote = Color(uiColor: bubbleQuote)
      self.inputBackground = Color(uiColor: inputBackground)
      self.navBackground = Color(uiColor: navBackground)
      self.tabBackground = Color(uiColor: tabBackground)
      self.tabSelectedBackground = Color(uiColor: tabSelectedBackground)
      self.skeleton = Color(uiColor: skeleton)
      self.shadow = Color(uiColor: shadow)
      self.scrim = Color(uiColor: scrim)
      self.ripple = Color(uiColor: ripple)
      self.switchKnob = Color(uiColor: switchKnob)
      self.mentionBackground = Color(uiColor: mentionBackground)
      self.disabledOpacity = disabledOpacity
    }
  }

  public struct Fonts {
    public let largeTitle: UIFont
    public let title: UIFont
    public let headline: UIFont
    public let body: UIFont
    public let caption: UIFont
    public let tiny: UIFont
    public let message: UIFont
    public let messageQuote: UIFont
    public let chatTitle: UIFont

    public init(
      largeTitle: UIFont = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: .systemFont(ofSize: 32, weight: .semibold)),
      title: UIFont = UIFontMetrics(forTextStyle: .title2).scaledFont(for: .systemFont(ofSize: 20, weight: .semibold)),
      headline: UIFont = UIFontMetrics(forTextStyle: .headline).scaledFont(for: .systemFont(ofSize: 16, weight: .semibold)),
      body: UIFont = UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 15, weight: .regular)),
      caption: UIFont = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .systemFont(ofSize: 13, weight: .regular)),
      tiny: UIFont = UIFontMetrics(forTextStyle: .caption2).scaledFont(for: .systemFont(ofSize: 11, weight: .regular)),
      message: UIFont = UIFont(name: "PingFangSC-Regular", size: 15) ?? .systemFont(ofSize: 15),
      messageQuote: UIFont = UIFont(name: "PingFangSC-Regular", size: 12) ?? .systemFont(ofSize: 12),
      chatTitle: UIFont = UIFont(name: "PingFangSC-Semibold", size: 14) ?? .systemFont(ofSize: 14, weight: .semibold)
    ) {
      self.largeTitle = largeTitle
      self.title = title
      self.headline = headline
      self.body = body
      self.caption = caption
      self.tiny = tiny
      self.message = message
      self.messageQuote = messageQuote
      self.chatTitle = chatTitle
    }
  }

  public struct Radius {
    public let bubble: CGFloat
    public let bubbleTail: CGFloat
    public let card: CGFloat
    public let sheet: CGFloat
    public let avatar: CGFloat

    public init(bubble: CGFloat = 20, bubbleTail: CGFloat = 6, card: CGFloat = 14, sheet: CGFloat = 18, avatar: CGFloat = 20) {
      self.bubble = bubble
      self.bubbleTail = bubbleTail
      self.card = card
      self.sheet = sheet
      self.avatar = avatar
    }
  }

  public struct Spacing {
    public let xs: CGFloat
    public let s: CGFloat
    public let m: CGFloat
    public let l: CGFloat
    public let xl: CGFloat

    public init(xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12, l: CGFloat = 16, xl: CGFloat = 20) {
      self.xs = xs
      self.s = s
      self.m = m
      self.l = l
      self.xl = xl
    }
  }

  public struct Size {
    public let rowHeight: CGFloat
    public let settingsRowHeight: CGFloat
    public let friendRowHeight: CGFloat
    public let avatar: CGFloat
    public let avatarSmall: CGFloat
    public let avatarLarge: CGFloat
    public let chatAvatar: CGFloat
    public let bubbleMaxWidth: CGFloat
    public let navBarHeight: CGFloat
    public let tabBarHeight: CGFloat
    public let tabIcon: CGFloat
    public let onlineDot: CGFloat
    public let onlineDotBorder: CGFloat
    public let hairline: CGFloat

    public init(
      rowHeight: CGFloat = 64,
      settingsRowHeight: CGFloat = 60,
      friendRowHeight: CGFloat = 56,
      avatar: CGFloat = 40,
      avatarSmall: CGFloat = 34,
      avatarLarge: CGFloat = 80,
      chatAvatar: CGFloat = 36,
      bubbleMaxWidth: CGFloat = 252,
      navBarHeight: CGFloat = 56,
      tabBarHeight: CGFloat = 102,
      tabIcon: CGFloat = 28,
      onlineDot: CGFloat = 11,
      onlineDotBorder: CGFloat = 2,
      hairline: CGFloat = 1
    ) {
      self.rowHeight = rowHeight
      self.settingsRowHeight = settingsRowHeight
      self.friendRowHeight = friendRowHeight
      self.avatar = avatar
      self.avatarSmall = avatarSmall
      self.avatarLarge = avatarLarge
      self.chatAvatar = chatAvatar
      self.bubbleMaxWidth = bubbleMaxWidth
      self.navBarHeight = navBarHeight
      self.tabBarHeight = tabBarHeight
      self.tabIcon = tabIcon
      self.onlineDot = onlineDot
      self.onlineDotBorder = onlineDotBorder
      self.hairline = hairline
    }
  }

  /// Prefer SVG/PDF assets exported from the design; use SF Symbols for actions without a design asset.
  public struct NEIcon: Hashable {
    public let assetName: String?
    public let systemName: String?
    public let mirrored: Bool

    public init(asset: String, mirrored: Bool = false) {
      self.assetName = asset
      self.systemName = nil
      self.mirrored = mirrored
    }

    public init(system: String, mirrored: Bool = false) {
      self.assetName = nil
      self.systemName = system
      self.mirrored = mirrored
    }
  }

  public struct Icons: Equatable {
    // Icons explicitly provided by the design.
    public let compose = NEIcon(asset: "compose")
    public let edit = NEIcon(asset: "edit")
    public let search = NEIcon(asset: "search")
    public let mute = NEIcon(asset: "mute")
    public let conversationMuteMark = NEIcon(asset: "conversation_mute_mark")
    public let tabChat = NEIcon(asset: "tab_chat")
    public let profileMessage = NEIcon(asset: "profile_message")
    public let profileVideo = NEIcon(asset: "profile_video")
    public let tabContacts = NEIcon(asset: "tab_contacts")
    public let tabSettings = NEIcon(asset: "tab_settings")
    public let addPerson = NEIcon(asset: "add_person")
    public let contactsAdd = NEIcon(asset: "contacts_add")
    public let contactsGroup = NEIcon(asset: "contacts_group")
    public let contactsBlocked = NEIcon(asset: "contacts_blocked")
    public let contactsVerification = NEIcon(asset: "contacts_verification")
    public let chevron = NEIcon(asset: "chevron_right", mirrored: true)
    public let security = NEIcon(asset: "security")
    public let lock = NEIcon(asset: "lock")
    public let bell = NEIcon(asset: "bell")
    public let palette = NEIcon(asset: "palette")
    public let globe = NEIcon(asset: "globe")
    public let help = NEIcon(asset: "help")
    public let info = NEIcon(asset: "info")
    public let logout = NEIcon(asset: "logout")
    public let back = NEIcon(asset: "back", mirrored: true)
    public let video = NEIcon(asset: "video")
    public let phone = NEIcon(asset: "phone")
    public let more = NEIcon(asset: "more")
    public let play = NEIcon(asset: "play")
    public let doubleCheck = NEIcon(asset: "double_check")
    public let plus = NEIcon(asset: "plus")
    public let emoji = NEIcon(asset: "emoji")
    public let send = NEIcon(asset: "send", mirrored: true)
    public let pin = NEIcon(asset: "pin")
    public let attach = NEIcon(asset: "attach")
    public let reply = NEIcon(asset: "action_reply", mirrored: true)
    public let forward = NEIcon(asset: "action_forward", mirrored: true)
    public let copy = NEIcon(asset: "action_copy")
    public let delete = NEIcon(asset: "action_delete")
    public let unsend = NEIcon(asset: "action_unsend", mirrored: true)
    public let messageMore = NEIcon(asset: "action_more")
    public let messageMark = NEIcon(asset: "action_mark")
    public let messageSelect = NEIcon(asset: "action_select")
    public let messageSendFailure = NEIcon(asset: "message_send_failed")

    // Actions without a design asset keep an SF Symbol fallback.
    public let close = NEIcon(system: "xmark")
    public let composerReplyClose = NEIcon(asset: "composer_reply_close")
    public let selectionMerge = NEIcon(asset: "selection_merge")
    public let selectionForward = NEIcon(asset: "selection_forward")
    public let selectionDelete = NEIcon(asset: "selection_delete")
    public let recordingDelete = NEIcon(asset: "recording_delete")
    public let check = NEIcon(system: "checkmark")
    public let translate = NEIcon(system: "character.book.closed")
    public let reaction = NEIcon(system: "face.smiling")
    public let group = NEIcon(system: "person.2")
    public let inputEmoji = NEIcon(asset: "input_emoji")
    public let inputCamera = NEIcon(asset: "input_camera")
    public let inputMic = NEIcon(asset: "input_mic")
    public let inputPlus = NEIcon(asset: "input_plus")
    public let inputAlbum = NEIcon(asset: "input_album")
    public let inputFile = NEIcon(asset: "input_file")
    public let tabHeart = NEIcon(asset: "tab_heart")

    public init() {}
  }

  public let name: String
  public let isDark: Bool
  public let colors: Colors
  public let fonts: Fonts
  public let radius: Radius
  public let spacing: Spacing
  public let size: Size
  public let icons: Icons

  public init(
    name: String,
    isDark: Bool,
    colors: Colors,
    fonts: Fonts = Fonts(),
    radius: Radius = Radius(),
    spacing: Spacing = Spacing(),
    size: Size = Size(),
    icons: Icons = Icons()
  ) {
    self.name = name
    self.isDark = isDark
    self.colors = colors
    self.fonts = fonts
    self.radius = radius
    self.spacing = spacing
    self.size = size
    self.icons = icons
  }
}

extension UIColor {
  /// Only token definitions may use this; business views must not call it directly.
  convenience init(neHex: UInt32, alpha: CGFloat = 1) {
    self.init(
      red: CGFloat((neHex >> 16) & 0xFF) / 255,
      green: CGFloat((neHex >> 8) & 0xFF) / 255,
      blue: CGFloat(neHex & 0xFF) / 255,
      alpha: alpha
    )
  }
}

public extension Font {
  /// Tokens store UIFont values for UIKit navigation bars; SwiftUI uses the shared bridge.
  init(ne uiFont: UIFont) {
    self.init(uiFont as CTFont)
  }
}

// MARK: - Merged forward presentation
public extension NESkinToken {
  /// The transcript marker uses the theme orange token.
  /// Other skins retain their configured warm accent rather than the outgoing bubble color.
  var mergedForwardAccent: Color {
    name == "default" && !isDark ? Color(uiColor: UIColor(neHex: 0xFF9500)) : colors.warning
  }
}

// MARK: - Message reaction semantic colors
public extension NESkinToken {
  var reactionSelectionBorder: Color {
    name == "default" && !isDark ? Color(uiColor: UIColor(neHex: 0x1861DF)) : colors.accent
  }

  var reactionIcon: Color {
    name == "default" && !isDark ? Color(uiColor: UIColor(neHex: 0x555555)) : colors.textPrimary
  }
}

// MARK: - Search history presentation
public extension NESkinToken {
  /// The history removal glyph uses the design's neutral ink in the default light skin.
  var searchHistoryRemoveInk: Color {
    name == "default" && !isDark ? Color(uiColor: UIColor(neHex: 0x535353)) : colors.textSecondary
  }

  /// Search-history tabs use the neutral ink from the current overseas design.
  /// The selected tab is #111111 and the inactive tabs are #555555 in the
  /// default light skin; custom skins keep their own primary/secondary inks.
  var searchTabSelectedInk: Color {
    name == "default" && !isDark ? Color(uiColor: UIColor(neHex: 0x111111)) : colors.textPrimary
  }

  var searchTabInactiveInk: Color {
    name == "default" && !isDark ? Color(uiColor: UIColor(neHex: 0x555555)) : colors.textSecondary
  }
}

// MARK: - Contact profile presentation
public extension NESkinToken {
  /// The decorative header keeps a fixed 260pt height.
  var contactProfileBackdropHeight: CGFloat { 260 }

  /// The common neutral artwork blends into each skin's own page surface.
  var contactProfileBackdropTint: Color {
    if name == "default", !isDark { return .clear }
    return colors.canvas.opacity(isDark ? 0.88 : 0.2)
  }
}


// MARK: - Message receipt presentation
public extension NESkinToken {
  /// The updated default design separates the deeper outline from the progress fill.
  /// Custom and dark skins continue to use their configured receipt foreground.
  var messageReceiptStroke: Color {
    name == "default" && !isDark ? Color(uiColor: UIColor(neHex: 0x269244)) : colors.readReceipt
  }
}

// MARK: - Mention presentation
public extension NESkinToken {
  var mentionIncomingFill: Color {
    name == "default" && !isDark ? Color(uiColor: UIColor(neHex: 0xD6E5F6)) : colors.mentionBackground
  }

  var mentionIncomingText: Color {
    name == "default" && !isDark ? Color(uiColor: UIColor(neHex: 0x1861DF)) : colors.accent
  }

  var mentionOutgoingFill: Color {
    name == "default" && !isDark ? Color(uiColor: UIColor(neHex: 0x1861DF)) : Color.black.opacity(isDark ? 0.22 : 0.14)
  }

  var mentionOutgoingText: Color { colors.bubbleOutText }
  var mentionComposerText: Color { mentionIncomingText }
  var mentionSummaryText: Color { colors.accent }
  var mentionPickerCandidateFont: UIFont {
    UIFontMetrics(forTextStyle: .body).scaledFont(for:
      UIFont(name: "PingFangSC-Regular", size: 17) ?? fonts.body.withSize(17))
  }

  var mentionSummaryFont: UIFont {
    UIFont(name: "PingFangSC-Semibold", size: 13) ?? .systemFont(ofSize: 13, weight: .semibold)
  }
}


// MARK: - Contacts quick entries
public extension NESkinToken {
  var verificationUnreadBackground: Color {
    name == "default" && !isDark ? Color(uiColor: UIColor(neHex: 0xF3F5F7)) : colors.inputBackground
  }

  var contactsNewBackground: Color { colors.accent }
  var contactsGroupBackground: Color { Color(uiColor: UIColor(neHex: 0x1861DF)) }
  var contactsBlockedBackground: Color { Color(uiColor: UIColor(neHex: 0x333333)) }
  var contactsVerificationBackground: Color { Color(uiColor: UIColor(neHex: 0x5856D6)) }
}


// MARK: - Profile and chat presence presentation
public extension NESkinToken {
  var profileOnlineDotSize: CGFloat { chatHeaderOnlineDotSize }
  var profileOnlineDotBorder: CGFloat { chatHeaderOnlineDotBorder }
  var chatHeaderOnlineDotSize: CGFloat { 10 }
  var chatHeaderOnlineDotBorder: CGFloat { 1 }
  var profileOnlineFill: Color {
    name == "default" && !isDark ? Color(uiColor: UIColor(neHex: 0x34C759)) : colors.onlineDot
  }
  var profileValueInk: Color {
    name == "default" && !isDark ? Color(uiColor: UIColor(neHex: 0x555555)) : colors.textSecondary
  }
}

// MARK: - Conversation swipe actions
public extension NESkinToken {
  var conversationSwipeMuteBackground: Color {
    name == "default" && !isDark ? Color(uiColor: UIColor(neHex: 0x555555)) : colors.textSecondary
  }

  /// Swipe background for unpinning a pinned conversation.
  var conversationSwipeUnpinBackground: Color {
    name == "default" && !isDark ? Color(uiColor: UIColor(neHex: 0x1861DF)) : colors.accent
  }
}
