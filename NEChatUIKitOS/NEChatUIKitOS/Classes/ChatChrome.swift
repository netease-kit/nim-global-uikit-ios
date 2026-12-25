import NEChatCoreKitOS
import SwiftUI
import UIKit

/// A fading system material protects header/composer legibility while keeping the
/// conversation visible underneath. Floating controls supply their own native glass.
struct ChatGlassBackground: View {
  enum Edge { case top, bottom }
  let edge: Edge
  @Environment(\.neSkin) private var skin
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  var body: some View {
    if reduceTransparency {
      skin.colors.surface
    } else {
      Rectangle()
        .fill(edge == .top ? .regularMaterial : .ultraThinMaterial)
        .mask {
          LinearGradient(
            stops: edge == .top ? [
              .init(color: .black, location: 0),
              // Keep messages blurred across the controls, including when the
              // background extends into the status-bar safe area.
              .init(color: .black, location: 0.85),
              .init(color: .clear, location: 1),
            ] : [
              .init(color: .clear, location: 0),
              .init(color: .black.opacity(0.5), location: 0.55),
              .init(color: .black, location: 1),
            ], startPoint: .top, endPoint: .bottom
          )
        }
        .allowsHitTesting(false)
    }
  }
}

struct ChatInputPillBackground: View {
  var body: some View {
    Color.clear
      .modifier(NEGlassSurface(in: RoundedRectangle(cornerRadius: 20, style: .continuous)))
      .allowsHitTesting(false)
  }
}

struct ChatHeaderBar: View {
  let title: String
  let avatarURL: URL?
  let accountId: String
  let kind: NEAvatarView.Kind
  let subtitle: String?
  let subtitleColor: Color
  let onBack: () -> Void
  let onTitle: () -> Void
  let onMore: () -> Void
  var selectionCount: Int? = nil
  var onAudioCall: (() -> Void)? = nil
  var onVideoCall: (() -> Void)? = nil
  var isOnline: Bool? = nil
  @Environment(\.neSkin) private var skin

  var body: some View {
    HStack(spacing: 0) {
      Button(action: onBack) {
        NEIconView(skin.icons.back, size: 24, color: skin.colors.textPrimary)
          .frame(width: 44, height: 44)
          .modifier(NEGlassCircleControl())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(NEL10n.text("common_back"))
      .accessibilityIdentifier("chat.back")
      .padding(.trailing, 12)

      if let selectionCount {
        Text(NEL10n.format("chat_selection_title", selectionCount))
          .font(Font(ne: skin.fonts.chatTitle))
          .foregroundColor(skin.colors.textPrimary)
          .frame(maxWidth: .infinity)
          .accessibilityIdentifier("chat.selection.count")
      } else {
        Button(action: onTitle) {
          HStack(spacing: 8) {
            NEAvatarView(url: avatarURL, name: title, accountId: accountId, kind: kind, size: 40,
              isOnline: kind == .person ? isOnline : nil,
              showOnlineDot: kind == .person && isOnline == true,
              onlineIndicatorStyle: .chatHeader)
            VStack(alignment: .leading, spacing: 2) {
              Text(title)
                .font(Font(ne: skin.fonts.chatTitle))
                .foregroundColor(skin.colors.textPrimary)
                .lineLimit(1)
              if let subtitle {
                Text(subtitle).font(Font(ne: skin.fonts.messageQuote)).foregroundColor(subtitleColor)
              }
            }
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("chat.header.profile")
        Spacer(minLength: 8)
      }
      if selectionCount != nil {
        // Balance the back control without exposing any action during selection.
        Color.clear.frame(width: 56, height: 44).accessibilityHidden(true)
      } else if let onAudioCall, let onVideoCall {
        HStack(spacing: 12) {
          headerAction(skin.icons.phone, label: NEL10n.text("chat_more_call"), id: "chat.header.audio", action: onAudioCall)
          headerAction(skin.icons.video, label: NEL10n.text("chat_more_video_call"), id: "chat.header.video", action: onVideoCall)
        }
      } else {
        headerAction(skin.icons.more, label: NEL10n.text("chat_more_actions"), id: "chat.header.more", action: onMore)
      }
    }
    .padding(.horizontal, 16)
    .frame(height: 60)
    .background(ChatGlassBackground(edge: .top).ignoresSafeArea(edges: .top))
  }

  private func headerAction(_ icon: NESkinToken.NEIcon, label: String, id: String,
                            action: @escaping () -> Void) -> some View {
    Button(action: action) {
      NEIconView(icon, size: 24, color: skin.colors.textPrimary)
        .frame(width: 44, height: 44)
        .modifier(NEGlassCircleControl())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
    .accessibilityIdentifier(id)
  }

}

/// Active recording replaces the composer with a single 40pt pill.
/// Meter samples come from AVAudioRecorder; interpolation smooths each 80ms update.
struct ChatRecordingBar: View {
  let levels: [CGFloat]
  let elapsed: TimeInterval
  let isRecording: Bool
  let onCancel: () -> Void
  let onSend: () -> Void
  @Environment(\.neSkin) private var skin
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(spacing: 8) {
      Button(action: onCancel) {
        NEIconView(skin.icons.recordingDelete, size: 24, color: skin.recordingActionInk)
          .frame(width: 32, height: 32)
          .background(Circle().fill(skin.colors.surface))
      }
      .buttonStyle(.plain)
      .accessibilityLabel(NEL10n.text("common_cancel"))
      .accessibilityIdentifier("chat.record.cancel")

      ChatAudioWaveform(levels: levels, color: skin.colors.onAccent, animated: !reduceMotion)
        .frame(maxWidth: .infinity)
        .frame(height: 24)
        .accessibilityLabel(NEL10n.text("chat_more_record"))
      .accessibilityIdentifier("chat.record.waveform")

      Text(String(format: "%d:%02d", Int(elapsed) / 60, Int(elapsed) % 60))
        .font(Font(ne: skin.fonts.chatTitle).monospacedDigit())
        .foregroundColor(skin.colors.onAccent)
        .accessibilityIdentifier("chat.record.duration")
        .fixedSize()

      Button(action: onSend) {
        NEIconView(skin.icons.send, size: 20, color: skin.colors.accent)
          .frame(width: 48, height: 32)
          .background(Capsule().fill(skin.colors.surface))
      }
      .buttonStyle(.plain)
      .disabled(!isRecording)
      .accessibilityLabel(NEL10n.text("chat_send"))
      .accessibilityIdentifier("chat.record.send")
    }
    .padding(4)
    .frame(height: 40)
    .background(Capsule().fill(skin.colors.accent))
  }
}


struct ChatSelectionToolbar: View {
  let canMerge: Bool
  let canForward: Bool
  let canDelete: Bool
  let isBusy: Bool
  let onMerge: () -> Void
  let onForward: () -> Void
  let onDelete: () -> Void
  @Environment(\.neSkin) private var skin

  var body: some View {
    HStack(spacing: 8) {
      action(skin.icons.selectionMerge, label: NEL10n.text("chat_merge_forward"),
             id: "chat.selection.merge", enabled: canMerge, perform: onMerge)
      action(skin.icons.selectionForward, label: NEL10n.text("action_forward"),
             id: "chat.selection.forward", enabled: canForward, perform: onForward)
      action(skin.icons.selectionDelete, label: NEL10n.text("common_delete"),
             id: "chat.selection.delete", enabled: canDelete, perform: onDelete)
    }
    .padding(.horizontal, 20)
    .padding(.top, 8)
    .padding(.bottom, 6)
    .background(skin.colors.inputBackground.ignoresSafeArea(edges: .bottom))
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("chat.selection.toolbar")
  }

  private func action(_ icon: NESkinToken.NEIcon, label: String, id: String, enabled: Bool,
                      perform: @escaping () -> Void) -> some View {
    Button(action: perform) {
      NEIconView(icon, size: 24, color: skin.colors.textPrimary)
        .frame(maxWidth: .infinity)
        .frame(height: 40)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!enabled || isBusy)
    .opacity(enabled && !isBusy ? 1 : 0.35)
    .accessibilityLabel(label)
    .accessibilityIdentifier(id)
  }
}
