import AltAminoCore
import SwiftUI

/// Amino's daily Lucky Draw, opened by a check-in: what the check-in gave you, then a gift to
/// tap that opens into the coins you won. One draw a day per account.
struct LuckyDrawSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let checkIns: DailyCheckIn
    let offer: DailyCheckIn.Offer

    @State private var phase: Phase = .ready
    @State private var shownCoins = 0
    @State private var burst = false

    enum Phase: Equatable {
        case ready, opening
        case won(Int)
        case failed(String)
    }

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 6) {
                Text("Lucky Draw").font(.system(size: 26, weight: .heavy))
                if let summary { Text(summary).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.secondaryText) }
            }
            .multilineTextAlignment(.center)
            .padding(.top, 28)

            Spacer(minLength: 0)
            stage.frame(height: 190)
            caption
            Spacer(minLength: 0)

            Button { dismiss() } label: {
                Text(buttonTitle)
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(isWon ? .black : .white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(isWon ? AnyShapeStyle(Theme.gold) : AnyShapeStyle(.white.opacity(0.12)), in: Capsule())
            }
            .buttonStyle(PressableStyle())
            .disabled(phase == .opening)
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity)
        .background {
            RadialGradient(colors: [Theme.coin.opacity(isWon ? 0.28 : 0.14), Theme.background], center: .center, startRadius: 10, endRadius: 320)
                .ignoresSafeArea()
                .animation(.easeOut(duration: 0.6), value: isWon)
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(phase == .opening)
        .sensoryFeedback(.success, trigger: isWon)
        .preferredColorScheme(.dark)
    }

    private var isWon: Bool { if case .won = phase { true } else { false } }

    private var summary: String? {
        guard offer.communities > 0 else { return nil }
        var parts = [offer.communities == 1 ? "Checked in" : "Checked in to \(offer.communities) communities"]
        if let streak = offer.streak, streak > 0 { parts.append("Day \(streak)") }
        if offer.reputation > 0 { parts.append("+\(offer.reputation) Rep") }
        if offer.coins > 0 { parts.append("+\(offer.coins) coin\(offer.coins == 1 ? "" : "s")") }
        return parts.joined(separator: " · ")
    }

    private var buttonTitle: String {
        switch phase {
        case .won: "Collect"
        case .failed: "Close"
        default: "Maybe Later"
        }
    }

    // MARK: The gift and the prize

    @ViewBuilder private var stage: some View {
        switch phase {
        case .ready, .opening:
            Button(action: open) { gift }
                .buttonStyle(.plain)
                .disabled(phase == .opening)
                .accessibilityLabel("Open the gift")
        case .won:
            prize
        case .failed:
            Image(systemName: "gift")
                .font(.system(size: 80, weight: .regular))
                .foregroundStyle(.white.opacity(0.3))
        }
    }

    private var gift: some View {
        let opening = phase == .opening
        return ZStack {
            Circle()
                .fill(Theme.coin.opacity(0.16))
                .frame(width: 170, height: 170)
                .blur(radius: 18)
            Image(systemName: "gift.fill")
                .font(.system(size: 92, weight: .bold))
                .foregroundStyle(LinearGradient(colors: [Color(hex: "#FFD166"), Color(hex: "#F4A100")], startPoint: .top, endPoint: .bottom))
                .shadow(color: Theme.coin.opacity(0.5), radius: 16)
                // A gentle wiggle that invites a tap; a quick shake while it opens.
                .phaseAnimator(reduceMotion ? [0.0] : (opening ? [-9.0, 9.0] : [0.0, -6.0, 6.0, 0.0, 0.0]),
                               content: { view, angle in view.rotationEffect(.degrees(angle)) },
                               animation: { _ in opening ? .linear(duration: 0.07) : .easeInOut(duration: 0.18) })
                .scaleEffect(opening ? 1.08 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.6), value: opening)
        }
    }

    private var prize: some View {
        ZStack {
            // Coins thrown outward as the gift opens.
            ForEach(0..<10, id: \.self) { index in
                let angle = Double(index) / 10 * 2 * .pi
                CoinIcon(size: 22)
                    .offset(x: burst ? cos(angle) * 120 : 0, y: burst ? sin(angle) * 80 : 0)
                    .opacity(burst ? 0 : 1)
                    .scaleEffect(burst ? 0.6 : 1)
            }
            VStack(spacing: 10) {
                CoinIcon(size: 84)
                    .shadow(color: Theme.coin.opacity(0.6), radius: 18)
                Text("+\(shownCoins)")
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.gold)
                    .contentTransition(.numericText(value: Double(shownCoins)))
                    .monospacedDigit()
            }
            .transition(.scale(scale: 0.4).combined(with: .opacity))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("You won \(shownCoins) coins")
    }

    @ViewBuilder private var caption: some View {
        Group {
            switch phase {
            case .ready: Text("Tap the gift to open it")
            case .opening: Text("Opening…")
            case .won(let coins): Text("You won \(coins) coin\(coins == 1 ? "" : "s")! Come back tomorrow for another draw.")
            case .failed(let message): Text(message)
            }
        }
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(Theme.secondaryText)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 30)
    }

    private func open() {
        phase = .opening
        Task {
            do {
                let coins = try await checkIns.playLuckyDraw(ndcId: offer.ndcId)
                withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { phase = .won(coins) }
                if !reduceMotion { withAnimation(.easeOut(duration: 0.9)) { burst = true } }
                withAnimation(.easeOut(duration: reduceMotion ? 0 : 0.8).delay(0.15)) { shownCoins = coins }
            } catch {
                withAnimation { phase = .failed(AminoError.wrap(error).message) }
            }
        }
    }
}
