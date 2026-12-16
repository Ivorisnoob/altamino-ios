import SwiftUI
import UIKit

/// A short message that drops in at the top and goes away by itself ("Added to My Stickers").
private struct ToastModifier: ViewModifier {
    @Binding var text: String?
    var topPadding: CGFloat

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let text {
                    Text(text)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background {
                            Capsule().fill(.ultraThinMaterial)
                            Capsule().fill(Color(white: 0.08, opacity: 0.75))
                        }
                        .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 1))
                        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                        .padding(.horizontal, 24)
                        .padding(.top, topPadding)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .id(text)
                        .accessibilityAddTraits(.isStaticText)
                        .onTapGesture { self.text = nil }
                }
            }
            .animation(.spring(response: 0.38, dampingFraction: 0.8), value: text)
            .task(id: text) {
                guard text != nil else { return }
                UIAccessibility.post(notification: .announcement, argument: text)
                try? await Task.sleep(for: .seconds(2.4))
                if !Task.isCancelled { text = nil }
            }
    }
}

extension View {
    func toast(_ text: Binding<String?>, topPadding: CGFloat = 8) -> some View {
        modifier(ToastModifier(text: text, topPadding: topPadding))
    }
}
