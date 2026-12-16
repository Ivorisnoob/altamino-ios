import SwiftUI

/// The Amino coin: a gold disc with an "A".
struct CoinIcon: View {
    var size: CGFloat = 18

    var body: some View {
        Circle()
            .fill(Theme.gold)
            .overlay(Circle().strokeBorder(Color(hex: "#C98F1E").opacity(0.7), lineWidth: max(1, size / 14)))
            .overlay(
                Text("A")
                    .font(.system(size: size * 0.56, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color(hex: "#B97E12"))
            )
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Your coin balance, as in the top corner of the official store.
struct CoinBalance: View {
    let coins: Int?

    var body: some View {
        HStack(spacing: 6) {
            CoinIcon(size: 20)
            Text(coins.map { $0.formatted() } ?? "–")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .padding(.leading, 5)
        .padding(.trailing, 11)
        .padding(.vertical, 4)
        .background(Capsule().fill(Theme.coinBlue))
        .foregroundStyle(.white)
        .animation(.snappy, value: coins)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(coins ?? 0) coins")
    }
}
