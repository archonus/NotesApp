import Foundation

enum SyncStatus: Equatable {
    case synced
    case syncing
    case unsynced
    case failed(String)
}
