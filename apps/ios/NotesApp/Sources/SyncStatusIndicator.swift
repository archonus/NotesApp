import SwiftUI

struct SyncStatusIndicator: View {
    let status: SyncStatus

    var body: some View {
        HStack(spacing: 8) {
            switch status {
            case .syncing:
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.secondary)
                Text("Syncing")
            case .synced:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("Synced")
            case .failed(let message):
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(message.isEmpty ? "Sync failed" : "Sync failed")
            }
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.white.opacity(0.35), lineWidth: 1)
        )
    }
}
