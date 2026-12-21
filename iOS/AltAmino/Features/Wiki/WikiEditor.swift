import AltAminoCore
import SwiftUI

/// One detail row being edited; the id keeps rows apart while they're added and removed.
struct WikiRow: Identifiable, Hashable {
    let id = UUID()
    var prop: WikiProperty

    /// A new entry starts with Amino's usual rows; empty ones aren't published.
    static let starter: [WikiRow] = [
        WikiRow(prop: WikiProperty(title: "My Rating", kind: .stars, value: "")),
        WikiRow(prop: WikiProperty(title: "What I Like", kind: .text, value: "")),
        WikiRow(prop: WikiProperty(title: "Dislike", kind: .text, value: "")),
    ]

    /// The rows worth publishing: titled, with something in them.
    static func published(_ rows: [WikiRow]) -> [WikiProperty] {
        rows.map(\.prop).filter { prop in
            let title = prop.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = prop.value.trimmingCharacters(in: .whitespacesAndNewlines)
            return !title.isEmpty && !value.isEmpty && (prop.level ?? 1) > 0
        }
    }
}

extension WikiProperty.Kind {
    var label: String {
        switch self {
        case .text: "Text"
        case .date: "Date"
        case .stars: "Stars"
        case .hearts: "Hearts"
        case .cost: "Cost"
        }
    }

    var symbol: String {
        switch self {
        case .text: "text.alignleft"
        case .date: "calendar"
        case .stars: "star.fill"
        case .hearts: "heart.fill"
        case .cost: "dollarsign.circle.fill"
        }
    }

    var isLevel: Bool { self == .stars || self == .hearts || self == .cost }
}

/// The detail rows under a wiki's title, editable: a name, a type, and text or a 0–5 rating.
struct WikiDetailsEditor: View {
    @Binding var rows: [WikiRow]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Details").font(.system(size: 17, weight: .heavy))
                Spacer()
                Menu {
                    ForEach(WikiProperty.Kind.allCases, id: \.self) { kind in
                        Button { add(kind) } label: { Label(kind.label, systemImage: kind.symbol) }
                    }
                } label: {
                    Label("Add", systemImage: "plus.circle.fill").font(.system(size: 15, weight: .semibold))
                }
            }
            VStack(spacing: 0) {
                ForEach($rows) { $row in
                    WikiRowEditor(row: $row) { withAnimation(.snappy) { rows.removeAll { $0.id == row.id } } }
                    if row.id != rows.last?.id { Divider().overlay(.white.opacity(0.06)) }
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Text("Empty rows aren't shown.").font(.footnote).foregroundStyle(Theme.tertiaryText)
        }
    }

    private func add(_ kind: WikiProperty.Kind) {
        withAnimation(.snappy) { rows.append(WikiRow(prop: WikiProperty(title: "", kind: kind, value: ""))) }
    }
}

private struct WikiRowEditor: View {
    @Binding var row: WikiRow
    let onRemove: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            TextField("Name", text: $row.prop.title)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 100)
            if row.prop.kind.isLevel {
                LevelPicker(kind: row.prop.kind, value: $row.prop.value)
            } else {
                TextField(row.prop.kind == .date ? "Date" : "Value", text: $row.prop.value, axis: .vertical)
                    .font(.system(size: 14))
                    .lineLimit(1...4)
            }
            Spacer(minLength: 0)
            Button(action: onRemove) {
                Image(systemName: "minus.circle.fill").foregroundStyle(.white.opacity(0.35))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(row.prop.title.isEmpty ? "row" : row.prop.title)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

/// Five stars, hearts or coins; tapping the current one again clears it.
private struct LevelPicker: View {
    let kind: WikiProperty.Kind
    @Binding var value: String

    var body: some View {
        let level = Int(value) ?? 0
        HStack(spacing: 4) {
            ForEach(1...5, id: \.self) { index in
                Image(systemName: kind.symbol)
                    .font(.system(size: 17))
                    .foregroundStyle(style(filled: index <= level))
                    .contentShape(Rectangle())
                    .onTapGesture { value = index == level ? "" : String(index) }
            }
        }
        .sensoryFeedback(.selection, trigger: value)
        .accessibilityElement()
        .accessibilityLabel(kind.label)
        .accessibilityValue("\(level) of 5")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = String(min(5, level + 1))
            case .decrement: value = level <= 1 ? "" : String(level - 1)
            @unknown default: break
            }
        }
    }
}

extension LevelPicker {
    fileprivate func style(filled: Bool) -> AnyShapeStyle {
        guard filled else { return AnyShapeStyle(.white.opacity(0.18)) }
        return kind == .hearts ? AnyShapeStyle(Theme.unreadRed) : AnyShapeStyle(Theme.gold)
    }
}

/// The entry's background colour: a colour well, and None.
struct WikiBackgroundPicker: View {
    @Binding var hex: String?

    var body: some View {
        HStack(spacing: 12) {
            Text("Background").font(.system(size: 17, weight: .heavy))
            Spacer()
            if hex != nil {
                Button("None") { withAnimation { hex = nil } }.font(.system(size: 15, weight: .semibold))
            }
            ColorPicker("Background colour",
                        selection: Binding(get: { hex.map { Color(hex: $0) } ?? Theme.surface }, set: { hex = $0.hexString }),
                        supportsOpacity: false)
                .labelsHidden()
        }
    }
}

/// What's behind a wiki entry: its picture or colour, darkened so white text stays readable.
struct WikiBackground: View {
    var color: String?
    var image: URL?

    var body: some View {
        ZStack {
            Theme.background
            if let image {
                RemoteImage(url: image, maxPixel: 1200)
                Color.black.opacity(0.5)
            } else if let color {
                Color(hex: color)
                LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
            }
        }
        .ignoresSafeArea()
    }
}

extension Post {
    /// Has a background of its own (wikis only).
    var hasOwnBackground: Bool { isWiki && (backgroundColor != nil || backgroundImage != nil) }
}
