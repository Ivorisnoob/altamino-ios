import AltAminoCore
import SwiftUI

/// The props button under a post: a coin and how many coins the post got.
struct PropsButton: View {
    let tip: TipInfo
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                CoinIcon(size: 18)
                Text(tip.coins > 0 ? tip.coins.formatted() : "Props")
                    .contentTransition(.numericText(value: Double(tip.coins)))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tip.coins > 0 ? "Props, \(tip.coins) coins" : "Give props")
        .animation(.snappy, value: tip.coins)
    }
}

/// Giving a post props, as in Amino: one-tap amounts or your own, your wallet, and the people
/// who gave the most. Your own post shows who supported it.
struct PropsSheet: View {
    let model: PostModel

    @Environment(AminoSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var amount: Int
    @State private var customText = ""
    @State private var isCustom = false
    @State private var isSending = false
    @State private var error: String?
    @State private var sentTick = 0
    @State private var justSent: Int?
    @FocusState private var customFocused: Bool

    init(model: PostModel) {
        self.model = model
        _amount = State(initialValue: model.post.tip.presets.first ?? 1)
    }

    private var tip: TipInfo { model.post.tip }
    private var wallet: Int? { session.coins }
    private var canAfford: Bool { wallet.map { $0 >= amount } ?? true }
    private var isValid: Bool { amount >= tip.minCoins && amount <= tip.maxCoins }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    total
                    if model.isMine {
                        Text("People can give your post coins. They go straight to your wallet.")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.secondaryText)
                            .multilineTextAlignment(.center)
                    } else if tip.isTippable {
                        picker
                        sendButton
                    }
                    supporters
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle("Props")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        .sensoryFeedback(.success, trigger: sentTick)
        .task {
            async let list: Void = model.loadTippers()
            async let coins: Void = session.refreshWallet()
            _ = await (list, coins)
        }
        .alert("Couldn't give props", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
    }

    private var total: some View {
        VStack(spacing: 6) {
            CoinIcon(size: 46)
                .symbolEffect(.bounce, value: sentTick)
                .scaleEffect(justSent == nil ? 1 : 1.12)
                .animation(.spring(response: 0.3, dampingFraction: 0.5), value: justSent)
            Text(tip.coins.formatted())
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .contentTransition(.numericText(value: Double(tip.coins)))
                .animation(.snappy, value: tip.coins)
            Text(tip.tippersCount == 0 ? "No props yet" : tip.tippersCount == 1 ? "from 1 person" : "from \(tip.tippersCount) people")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
            if let justSent {
                Label("You gave \(justSent) coins", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.accent)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.snappy, value: justSent)
        .accessibilityElement(children: .combine)
    }

    private var picker: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                ForEach(tip.presets, id: \.self) { value in
                    choice(label: value.formatted(), isOn: !isCustom && amount == value) {
                        isCustom = false
                        customFocused = false
                        amount = value
                    }
                }
                choice(label: "Other", isOn: isCustom) {
                    isCustom = true
                    customText = isCustom && !customText.isEmpty ? customText : ""
                    customFocused = true
                }
            }
            if isCustom {
                HStack(spacing: 8) {
                    CoinIcon(size: 20)
                    TextField("1–\(tip.maxCoins)", text: $customText)
                        .keyboardType(.numberPad)
                        .focused($customFocused)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .onChange(of: customText) { _, text in
                            let digits = String(text.filter(\.isNumber).prefix(4))
                            if digits != text { customText = digits }
                            amount = Int(digits) ?? 0
                        }
                }
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            Text(walletLine)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(canAfford ? Theme.secondaryText : Theme.unreadRed)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .animation(.snappy, value: isCustom)
    }

    private var walletLine: String {
        guard let wallet else { return " " }
        if isCustom && amount > tip.maxCoins { return "Up to \(tip.maxCoins) coins at a time." }
        if !canAfford { return "You have \(wallet.formatted()) coins: not enough for this." }
        return "You have \(wallet.formatted()) coins."
    }

    private func choice(label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .foregroundStyle(isOn ? .black : .white)
                .background {
                    if isOn {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.gold)
                    } else {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.08))
                    }
                }
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isOn)
    }

    private var sendButton: some View {
        Button { Task { await send() } } label: {
            HStack(spacing: 8) {
                if isSending { ProgressView().tint(.black) } else { CoinIcon(size: 18) }
                Text(isValid ? "Give \(amount.formatted()) Coins" : "Give Coins")
            }
            .font(.system(size: 17, weight: .heavy))
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .foregroundStyle(.black)
            .background(Theme.accent, in: Capsule())
            .opacity(isValid && canAfford ? 1 : 0.45)
        }
        .buttonStyle(PressableStyle())
        .disabled(!isValid || !canAfford || isSending)
    }

    @ViewBuilder private var supporters: some View {
        if !model.tippers.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Top Supporters").font(.system(size: 17, weight: .heavy))
                ForEach(Array(model.tippers.enumerated()), id: \.element.id) { index, tipper in
                    HStack(spacing: 10) {
                            Text("\(index + 1)")
                                .font(.system(size: 14, weight: .heavy, design: .rounded))
                                .foregroundStyle(index < 3 ? Color(hex: "#FFD25A") : Theme.tertiaryText)
                                .frame(width: 22)
                            Avatar(user: tipper.user, size: 36)
                            NameText(user: tipper.user, font: .system(size: 15, weight: .bold))
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            CoinIcon(size: 15)
                            Text(tipper.coins.formatted())
                                .font(.system(size: 15, weight: .bold).monospacedDigit())
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if model.tippersState.isLoading {
            ProgressView()
        }
    }

    private func send() async {
        let coins = amount
        isSending = true
        defer { isSending = false }
        do {
            try await model.tip(coins)
            sentTick += 1
            justSent = coins
            customFocused = false
        } catch {
            let wrapped = AminoError.wrap(error)
            self.error = switch wrapped.code {
            case APICode.notEnoughCoins: "You don't have enough coins."
            case APICode.tooManyRequests: "That's a lot of props at once. Try again in a minute."
            case APICode.notEnoughRights: "Join the community to give props."
            default: wrapped.message
            }
        }
    }
}
