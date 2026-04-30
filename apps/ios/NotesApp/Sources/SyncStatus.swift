import Foundation

enum SyncStatus: Equatable {
    case syncing
    case synced
    case failed(String)
}
