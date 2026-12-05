import SharedUI
import SwiftUI

/// Shows at a glance whether what's written on this device has reached the hub: a cloud that is checked (synced), arrowed (changes waiting),
/// spinning (syncing), slashed (offline) or alarmed (error). Tapping syncs now and says what's going on.
struct SyncBadge: View {
    let store: GraphStore

    var body: some View {
        if store.syncStatus != .off {
            Button(action: tap) {
                HStack(spacing: Space.xs) {
                    Image(systemName: symbol).appText(.row, weight: .semibold).foregroundStyle(tint)
                        .symbolEffect(.pulse, isActive: store.syncStatus == .syncing)
                    if !store.compact { Text(label).appText(.badge).foregroundStyle(ThemeColor.faint) }
                }
                .padding(.horizontal, Space.xs + Space.xxs).frame(height: Space.xl)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .help(detail)
        }
    }

    private var waiting: Int { store.pendingChanges }
    private var hasUnsent: Bool { store.pendingChanges > 0 || store.typingUnsaved }

    private var symbol: String {
        switch store.syncStatus {
        case .off: return "icloud"
        case .syncing: return "arrow.triangle.2.circlepath.icloud"
        case .offline: return "icloud.slash"
        case .failed: return "exclamationmark.icloud"
        case .synced: return hasUnsent ? "icloud.and.arrow.up" : "checkmark.icloud"
        }
    }

    private var tint: ThemeColor {
        switch store.syncStatus {
        case .off: return ThemeColor.background
        case .syncing: return ThemeColor.accent
        case .offline: return ThemeColor.warning
        case .failed: return ThemeColor.danger
        case .synced: return hasUnsent ? ThemeColor.accent : ThemeColor.done
        }
    }

    private var label: String {
        switch store.syncStatus {
        case .off: return ""
        case .syncing: return "Syncing…"
        case .offline: return waiting > 0 ? "Offline · \(waiting) unsent" : "Offline"
        case .failed: return "Sync error"
        case .synced(_, let c): return hasUnsent ? "Not synced yet" : (c > 0 ? "Synced · \(c) conflict\(c == 1 ? "" : "s") kept" : "Synced")
        }
    }

    private var detail: String {
        var parts = [label]
        if waiting > 0 { parts.append("\(waiting) change\(waiting == 1 ? "" : "s") waiting to send") }
        if store.typingUnsaved { parts.append("typing not saved yet") }
        if let t = store.lastSyncedAt { parts.append("last synced \(DisplayFormat.ago(t))") }
        if let e = store.lastSyncError { parts.append(e) }
        return DisplayFormat.summary(parts)
    }

    private func tap() {
        if case .failed = store.syncStatus, !store.syncIssues.isEmpty { store.showSyncIssues(); return }
        store.show(detail)
        store.syncNow()
    }
}
