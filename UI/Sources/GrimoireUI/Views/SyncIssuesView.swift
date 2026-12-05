import GrimoireCore
import SharedUI
import SwiftUI

/// What sync couldn't apply or send: changes the hub rejected, ones that no longer fit after another device's edits, and ones this version can't read.
/// They were already dropped from this device (nothing is stuck); the list is the record so nothing disappears silently.
struct SyncIssuesView: View {
    let store: GraphStore

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea().onTapGesture { store.issuesVisible = false }
            VStack(alignment: .leading, spacing: Space.m) {
                Text("Sync issues").appText(.heading, weight: .semibold).foregroundStyle(ThemeColor.text)
                Text("These changes didn't make it to the other devices. Each was dropped here so sync keeps going; the text is shown so you can redo anything that mattered.")
                    .appText(.note).foregroundStyle(ThemeColor.dim)
                if store.syncIssues.isEmpty {
                    Text("Nothing to show.").appText(.row).foregroundStyle(ThemeColor.faint)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(store.syncIssues.reversed()) { issue in row(issue) }
                        }
                    }
                    .frame(maxHeight: 360)
                }
                HStack {
                    Spacer()
                    Button("Close") { store.issuesVisible = false }.buttonStyle(.secondary(fills: false))
                    if !store.syncIssues.isEmpty {
                        Button("Clear all") { store.clearSyncIssues() }.buttonStyle(.primary(compact: true))
                    }
                }
            }
            .padding(20).frame(maxWidth: 480)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(ThemeColor.field))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).stroke(ThemeColor.line, lineWidth: 1))
            .padding(20)
        }
        .accessibilityIdentifier("sync-issues")
    }

    private func row(_ issue: SyncClient.Issue) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(label(issue.source)) · \(issue.at.formatted(date: .abbreviated, time: .shortened))")
                .appText(.meta).foregroundStyle(ThemeColor.faint)
            Text(issue.reason).appText(.barTitle).foregroundStyle(ThemeColor.text).textSelection(.enabled)
            Text(issue.payload).appText(.meta, design: .monospaced).foregroundStyle(ThemeColor.dim)
                .lineLimit(3).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(RoundedRectangle(cornerRadius: Radius.small, style: .continuous).fill(ThemeColor.background))
        .accessibilityElement(children: .combine)
    }

    private func label(_ source: String) -> String {
        switch source {
        case "push": return "Rejected by the hub"
        case "pull": return "From the hub"
        case "rebase": return "After another device's edits"
        default: return source
        }
    }
}
