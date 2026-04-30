import Foundation
import SQLite3

final class NotesLocalStore {
    private struct NoteDelta: Codable {
        let title: String?
        let body: String?
        let createdAt: Int64?
        let updatedAt: Int64?
        let deleted: Bool?
    }

    private enum StoreError: LocalizedError {
        case databaseOpenFailed
        case databasePrepareFailed(String)
        case databaseExecutionFailed(String)
        case noteNotFound

        var errorDescription: String? {
            switch self {
            case .databaseOpenFailed:
                return "The local database could not be opened."
            case .databasePrepareFailed(let message):
                return message
            case .databaseExecutionFailed(let message):
                return message
            case .noteNotFound:
                return "The note could not be found in local storage."
            }
        }
    }

    private let databaseURL: URL
    private let queue = DispatchQueue(label: "com.notesapp.ios.local-store")
    private let encoder = JSONEncoder()

    init(fileManager: FileManager = .default) {
        let appSupportURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        try? fileManager.createDirectory(at: appSupportURL, withIntermediateDirectories: true)
        databaseURL = appSupportURL.appendingPathComponent("notes.sqlite3")

        do {
            try queue.sync {
                let db = try openDatabase()
                defer { sqlite3_close(db) }
                try createSchema(in: db)
            }
        } catch {
            assertionFailure(error.localizedDescription)
        }
    }

    func loadNotes() async throws -> [Note] {
        try queue.sync {
            let db = try openDatabase()
            defer { sqlite3_close(db) }
            return try loadNotes(in: db)
        }
    }

    func replaceAll(notes: [Note]) async throws {
        try queue.sync {
            let db = try openDatabase()
            defer { sqlite3_close(db) }
            try execute("BEGIN TRANSACTION;", in: db)
            do {
                try execute("DELETE FROM note_versions;", in: db)
                try execute("DELETE FROM notes;", in: db)
                for note in notes {
                    try insertCurrentNote(note, revision: 1, in: db)
                }
                try execute("COMMIT;", in: db)
            } catch {
                _ = try? execute("ROLLBACK;", in: db)
                throw error
            }
        }
    }

    func createNote(title: String, body: String) async throws -> Note {
        try queue.sync {
            let db = try openDatabase()
            defer { sqlite3_close(db) }

            let timestamp = currentTimestampMillis()
            let note = Note(
                id: UUID(),
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                body: body.trimmingCharacters(in: .whitespacesAndNewlines),
                createdAt: timestamp,
                updatedAt: timestamp
            )

            try execute("BEGIN TRANSACTION;", in: db)
            do {
                try insertCurrentNote(note, revision: 1, in: db)
                try insertVersion(noteId: note.id, revision: 1, delta: NoteDelta(title: note.title, body: note.body, createdAt: note.createdAt, updatedAt: note.updatedAt, deleted: false), in: db)
                try execute("COMMIT;", in: db)
                return note
            } catch {
                _ = try? execute("ROLLBACK;", in: db)
                throw error
            }
        }
    }

    func deleteNote(id: UUID) async throws {
        try queue.sync {
            let db = try openDatabase()
            defer { sqlite3_close(db) }

            guard let existing = try loadNoteRecord(id: id, in: db) else {
                throw StoreError.noteNotFound
            }

            let nextRevision = existing.revision + 1
            try execute("BEGIN TRANSACTION;", in: db)
            do {
                try insertVersion(noteId: id, revision: nextRevision, delta: NoteDelta(title: existing.note.title, body: existing.note.body, createdAt: existing.note.createdAt, updatedAt: currentTimestampMillis(), deleted: true), in: db)
                try deleteCurrentNote(id: id, in: db)
                try execute("COMMIT;", in: db)
            } catch {
                _ = try? execute("ROLLBACK;", in: db)
                throw error
            }
        }
    }

    func updateNote(id: UUID, title: String, body: String) async throws -> Note {
        try queue.sync {
            let db = try openDatabase()
            defer { sqlite3_close(db) }

            guard let existing = try loadNoteRecord(id: id, in: db) else {
                throw StoreError.noteNotFound
            }

            let updatedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let updatedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
            let updatedNote = Note(
                id: id,
                title: updatedTitle,
                body: updatedBody,
                createdAt: existing.note.createdAt,
                updatedAt: currentTimestampMillis()
            )
            let nextRevision = existing.revision + 1
            let delta = NoteDelta(
                title: updatedTitle == existing.note.title ? nil : updatedTitle,
                body: updatedBody == existing.note.body ? nil : updatedBody,
                createdAt: nil,
                updatedAt: updatedNote.updatedAt,
                deleted: false
            )

            try execute("BEGIN TRANSACTION;", in: db)
            do {
                try insertCurrentNote(updatedNote, revision: nextRevision, in: db)
                try insertVersion(noteId: id, revision: nextRevision, delta: delta, in: db)
                try execute("COMMIT;", in: db)
                return updatedNote
            } catch {
                _ = try? execute("ROLLBACK;", in: db)
                throw error
            }
        }
    }

    func loadCachedNotesIfNeeded() async throws -> [Note] {
        let notes = try await loadNotes()
        if notes.isEmpty {
            return []
        }
        return notes
    }

    private func openDatabase() throws -> OpaquePointer {
        var database: OpaquePointer?
        if sqlite3_open(databaseURL.path, &database) != SQLITE_OK || database == nil {
            throw StoreError.databaseOpenFailed
        }

        guard let db = database else {
            throw StoreError.databaseOpenFailed
        }

        try execute("PRAGMA foreign_keys = ON;", in: db)
        return db
    }

    private func createSchema(in db: OpaquePointer) throws {
        try execute(
            """
            CREATE TABLE IF NOT EXISTS notes (
                id TEXT PRIMARY KEY,
                title TEXT NOT NULL,
                body TEXT NOT NULL,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                revision INTEGER NOT NULL
            );
            """,
            in: db
        )

        try execute(
            """
            CREATE TABLE IF NOT EXISTS note_versions (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                note_id TEXT NOT NULL,
                revision INTEGER NOT NULL,
                delta_json TEXT NOT NULL,
                created_at INTEGER NOT NULL
            );
            """,
            in: db
        )

        try execute("CREATE INDEX IF NOT EXISTS idx_note_versions_note_id ON note_versions(note_id);", in: db)
        try execute("CREATE INDEX IF NOT EXISTS idx_note_versions_created_at ON note_versions(created_at);", in: db)
    }

    private func loadNotes(in db: OpaquePointer) throws -> [Note] {
        let statement = try prepare(
            "SELECT id, title, body, created_at, updated_at FROM notes ORDER BY updated_at DESC, created_at DESC;",
            in: db
        )
        defer { sqlite3_finalize(statement) }

        var notes: [Note] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            notes.append(try readNote(from: statement))
        }

        if sqlite3_errcode(db) != SQLITE_OK && sqlite3_errcode(db) != SQLITE_DONE {
            throw StoreError.databaseExecutionFailed(databaseMessage(in: db))
        }

        return notes
    }

    private func loadNoteRecord(id: UUID, in db: OpaquePointer) throws -> (note: Note, revision: Int64)? {
        let statement = try prepare(
            "SELECT id, title, body, created_at, updated_at, revision FROM notes WHERE id = ?1 LIMIT 1;",
            in: db
        )
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_text(statement, 1, id.uuidString, -1, SQLITE_TRANSIENT)
        guard sqlite3_step(statement) == SQLITE_ROW else {
            return nil
        }

        let note = try readNote(from: statement)
        let revision = sqlite3_column_int64(statement, 5)
        return (note, revision)
    }

    private func insertCurrentNote(_ note: Note, revision: Int64, in db: OpaquePointer) throws {
        let statement = try prepare(
            "INSERT INTO notes (id, title, body, created_at, updated_at, revision) VALUES (?1, ?2, ?3, ?4, ?5, ?6) ON CONFLICT(id) DO UPDATE SET title = excluded.title, body = excluded.body, created_at = excluded.created_at, updated_at = excluded.updated_at, revision = excluded.revision;",
            in: db
        )
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_text(statement, 1, note.id.uuidString, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(statement, 2, note.title, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(statement, 3, note.body, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int64(statement, 4, note.createdAt)
        sqlite3_bind_int64(statement, 5, note.updatedAt)
        sqlite3_bind_int64(statement, 6, revision)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StoreError.databaseExecutionFailed(databaseMessage(in: db))
        }
    }

    private func deleteCurrentNote(id: UUID, in db: OpaquePointer) throws {
        let statement = try prepare("DELETE FROM notes WHERE id = ?1;", in: db)
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_text(statement, 1, id.uuidString, -1, SQLITE_TRANSIENT)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StoreError.databaseExecutionFailed(databaseMessage(in: db))
        }
    }

    private func insertVersion(noteId: UUID, revision: Int64, delta: NoteDelta, in db: OpaquePointer) throws {
        let statement = try prepare(
            "INSERT INTO note_versions (note_id, revision, delta_json, created_at) VALUES (?1, ?2, ?3, ?4);",
            in: db
        )
        defer { sqlite3_finalize(statement) }

        let deltaData = try encoder.encode(delta)
        let deltaJSON = String(decoding: deltaData, as: UTF8.self)

        sqlite3_bind_text(statement, 1, noteId.uuidString, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int64(statement, 2, revision)
        sqlite3_bind_text(statement, 3, deltaJSON, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int64(statement, 4, currentTimestampMillis())

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StoreError.databaseExecutionFailed(databaseMessage(in: db))
        }
    }

    private func prepare(_ sql: String, in db: OpaquePointer) throws -> OpaquePointer {
        var statement: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &statement, nil) != SQLITE_OK || statement == nil {
            throw StoreError.databasePrepareFailed(databaseMessage(in: db))
        }

        guard let prepared = statement else {
            throw StoreError.databasePrepareFailed(databaseMessage(in: db))
        }

        return prepared
    }

    private func execute(_ sql: String, in db: OpaquePointer) throws {
        var errorMessage: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errorMessage) != SQLITE_OK {
            let message = errorMessage.map { String(cString: $0) } ?? databaseMessage(in: db)
            if let errorMessage {
                sqlite3_free(errorMessage)
            }
            throw StoreError.databaseExecutionFailed(message)
        }
    }

    private func readNote(from statement: OpaquePointer) throws -> Note {
        guard
            let identifier = sqlite3_column_text(statement, 0),
            let titleText = sqlite3_column_text(statement, 1),
            let bodyText = sqlite3_column_text(statement, 2)
        else {
            throw StoreError.databaseExecutionFailed("Failed to read note row.")
        }

        return Note(
            id: UUID(uuidString: String(cString: identifier)) ?? UUID(),
            title: String(cString: titleText),
            body: String(cString: bodyText),
            createdAt: sqlite3_column_int64(statement, 3),
            updatedAt: sqlite3_column_int64(statement, 4)
        )
    }

    private func databaseMessage(in db: OpaquePointer) -> String {
        String(cString: sqlite3_errmsg(db))
    }

    private func currentTimestampMillis() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }
}
