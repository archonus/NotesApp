import SwiftUI

struct SyncStatusIndicator: View {
    let syncStatus: SyncStatus

    var body: some View {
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
}