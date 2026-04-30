import Foundation

struct SyncActionEntity: Identifiable, Equatable {
    static let typeUpdate = "update"
    static let typeDelete = "delete"

    let id: Int64
    let noteId: String
    let actionType: String
    let attempts: Int
    let lastAttemptAt: Int64
    let nextAttemptAt: Int64
}