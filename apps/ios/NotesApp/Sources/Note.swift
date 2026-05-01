import Foundation

struct Note: Identifiable, Codable, Equatable {
    let id: String
    var title: String
    var body: String
    let createdAt: Int64
    var updatedAt: Int64
    var lastSyncedAt: Int64?

    var preview: String {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= 120 {
            return trimmed
        }
        return String(trimmed.prefix(119)) + "…"
    }

    var formattedUpdatedAt: String {
        updatedAt.formattedTimestamp()
    }

    var formattedCreatedAt: String {
        createdAt.formattedTimestamp()
    }
}

struct NoteMetadata: Identifiable, Codable, Equatable {
    let id: String
    let title: String
    let createdAt: Int64
    let updatedAt: Int64
    var lastSyncedAt: Int64?

    var formattedUpdatedAt: String {
        updatedAt.formattedTimestamp()
    }

    var formattedCreatedAt: String {
        createdAt.formattedTimestamp()
    }
}

struct NoteContent: Identifiable, Codable, Equatable {
    let id: String
    var body: String
}

extension Note {
    func metadataValue() -> NoteMetadata {
        NoteMetadata(
            id: id,
            title: title,
            createdAt: createdAt,
            updatedAt: updatedAt,
            lastSyncedAt: lastSyncedAt
        )
    }

    func contentValue() -> NoteContent {
        NoteContent(id: id, body: body)
    }
}

struct CreateNoteRequest: Codable {
    let id: String?
    let title: String
    let body: String
}

struct UpdateNoteRequest: Codable {
    let title: String
    let body: String
    let lastSyncAt: Int64?
}

struct ApiError: Codable, Equatable {
    let error: String
}

func newNoteId() -> String {
    UUID().uuidString
}

private let noteTimestampFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "MMM d, h:mm a"
    formatter.locale = .current
    formatter.timeZone = .current
    return formatter
}()

private extension Int64 {
    func formattedTimestamp() -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(self) / 1000.0)
        return noteTimestampFormatter.string(from: date)
    }
}
