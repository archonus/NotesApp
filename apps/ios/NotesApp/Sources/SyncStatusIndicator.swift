import SwiftUI

struct SyncStatusIndicator: View {
    let syncStatus: SyncStatus
    let onSyncNow: () -> Void
    let enabled: Bool

    init(syncStatus: SyncStatus, onSyncNow: @escaping () -> Void = {}, enabled: Bool = true) {
        self.syncStatus = syncStatus
        self.onSyncNow = onSyncNow
        self.enabled = enabled
    }

    var body: some View {
        Button(action: handleTap) {
            Group {
                switch syncStatus {
                case .synced:
                    Image(systemName: "checkmark")
                        .foregroundStyle(.green)
                case .syncing:
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.secondary)
                case .unsynced:
                    Image(systemName: "arrow.clockwise")
                        .foregroundStyle(.secondary)
                case .failed:
                    Image(systemName: "xmark")
                        .foregroundStyle(.red)
                }
            }
            .font(.caption.weight(.semibold))
            .frame(width: 24, height: 24)
            .padding(8)
            .background(.ultraThinMaterial, in: Capsule(style: .continuous))
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Color.white.opacity(0.35), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(!isClickable)
        .opacity(isClickable ? 1.0 : 0.6)
    }

    private var isClickable: Bool {
        enabled && syncStatus != .syncing
    }

    private func handleTap() {
        if isClickable {
            onSyncNow()
        }
    }
}