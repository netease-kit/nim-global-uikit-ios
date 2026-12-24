import SwiftUI

public struct NEConfirmDialog: ViewModifier {
  @Binding private var isPresented: Bool
  private let title: String
  private let message: String
  private let confirmTitle: String
  private let cancelTitle: String
  private let destructive: Bool
  private let onConfirm: () -> Void

  public init(
    isPresented: Binding<Bool>,
    title: String,
    message: String,
    confirmTitle: String,
    cancelTitle: String,
    destructive: Bool = false,
    onConfirm: @escaping () -> Void
  ) {
    _isPresented = isPresented
    self.title = title
    self.message = message
    self.confirmTitle = confirmTitle
    self.cancelTitle = cancelTitle
    self.destructive = destructive
    self.onConfirm = onConfirm
  }

  public func body(content: Content) -> some View {
    content.alert(title, isPresented: $isPresented) {
      Button(cancelTitle, role: .cancel) {}
      if destructive {
        Button(confirmTitle, role: .destructive, action: onConfirm)
      } else {
        Button(confirmTitle, action: onConfirm)
      }
    } message: {
      Text(message)
    }
  }
}

public extension View {
  func neConfirmDialog(
    isPresented: Binding<Bool>,
    title: String,
    message: String,
    confirmTitle: String,
    cancelTitle: String,
    destructive: Bool = false,
    onConfirm: @escaping () -> Void
  ) -> some View {
    modifier(
      NEConfirmDialog(
        isPresented: isPresented,
        title: title,
        message: message,
        confirmTitle: confirmTitle,
        cancelTitle: cancelTitle,
        destructive: destructive,
        onConfirm: onConfirm
      )
    )
  }
}
