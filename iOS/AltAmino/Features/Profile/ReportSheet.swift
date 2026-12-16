import AltAminoCore
import SwiftUI

/// Reporting someone to the community's moderators: a reason, optional details, sent.
struct ReportSheet: View {
    let name: String
    let send: (ReportReason, String) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var reason: ReportReason?
    @State private var details = ""
    @State private var isSending = false
    @State private var sent = false

    var body: some View {
        NavigationStack {
            Group {
                if sent {
                    ContentUnavailableView {
                        Label("Thanks for telling us", systemImage: "checkmark.shield.fill")
                    } description: {
                        Text("Moderators will look at your report. \(name) isn't told who reported them.")
                    } actions: {
                        Button("Done") { dismiss() }.buttonStyle(.borderedProminent)
                    }
                } else {
                    form
                }
            }
            .navigationTitle(sent ? "" : "Report \(name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !sent {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        if isSending {
                            ProgressView()
                        } else {
                            Button("Send") { submit() }.disabled(reason == nil).fontWeight(.semibold)
                        }
                    }
                }
            }
        }
        .sensoryFeedback(.success, trigger: sent)
        .interactiveDismissDisabled(isSending)
    }

    private var form: some View {
        Form {
            Section("What's wrong?") {
                ForEach(ReportReason.allCases) { option in
                    Button {
                        reason = option
                    } label: {
                        HStack {
                            Text(option.title).foregroundStyle(.white)
                            Spacer()
                            if reason == option { Image(systemName: "checkmark").foregroundStyle(Theme.accent).fontWeight(.semibold) }
                        }
                    }
                }
            }
            Section {
                TextField("Anything moderators should know (optional)", text: $details, axis: .vertical)
                    .lineLimit(3...8)
            } footer: {
                Text("Reports go to the moderators. Use Block if you just don't want to hear from someone.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
    }

    private func submit() {
        guard let reason else { return }
        isSending = true
        Task {
            let ok = await send(reason, details.trimmingCharacters(in: .whitespacesAndNewlines))
            isSending = false
            if ok { withAnimation { sent = true } } else { dismiss() }
        }
    }
}
