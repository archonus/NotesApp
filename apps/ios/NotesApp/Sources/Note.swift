import Foundation

struct Note: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var body: String
    let createdAt: Int64
    var updatedAt: Int64

    var preview: String {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= 120 {
            return trimmed
        }
        return String(trimmed.prefix(119)) + "…"
    }

    var updatedDate: Date {
        Date(timeIntervalSince1970: TimeInterval(updatedAt) / 1000.0)
    }
}

struct CreateNoteRequest: Codable {
    let id: UUID?
    let title: String
    let body: String
}

struct UpdateNoteRequest: Codable {
    let title: String?
    let body: String?
}
