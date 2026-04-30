import Foundation
import SQLite3

final class NotesLocalStore {
    private struct NoteDelta: Codable {
        let title: String?
        let body: String?
        let createdAt: Int64?
        let updatedAt: Int64?
        let lastSyncedAt: Int64?
        let deleted: Bool?
    }

    private enum StoreError: LocalizedError {
        case databaseOpenFailed
        case databasePrepareFailed(String)
        case databaseExecutionFailed(String)

        var errorDescription: String? {
            switch self {
            case .databaseOpenFailed:
                return "The local database could not be opened."
            case .databasePrepareFailed(let message):
                return message
            case .databaseExecutionFailed(let message):
                return message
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

    func loadNotesMetadata() async throws -> [NoteMetadata] {
        try queue.sync {
            let db = try openDatabase()
            defer { sqlite3_close(db) }
            return try loadNotesMetadata(in: db)
        }
    }

    func readNote(id: String) async throws -> Note? {
        try queue.sync {
            let db = try openDatabase()
            defer { sqlite3_close(db) }
            return try loadNoteRecord(id: id, in: db)?.note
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
                    try upsertNote(note, in: db)
                }
                try execute("COMMIT;", in: db)
            } catch {
                _ = try? execute("ROLLBACK;", in: db)
                throw error
            }
        }
    }

    func createNote(_ note: Note) async throws {
        try queue.sync {
            let db = try openDatabase()
            defer { sqlite3_close(db) }
            try execute("BEGIN TRANSACTION;", in: db)
            do {
                try upsertNote(note, in: db)
                try execute("COMMIT;", in: db)
            } catch {
                _ = try? execute("ROLLBACK;", in: db)
                throw error
            }
        }
    }

    func updateNote(_ note: Note) async throws {
        try await createNote(note)
    }

    func deleteNoteById(_ id: String) async throws {
        try queue.sync {
            let db = try openDatabase()
            defer { sqlite3_close(db) }

            guard let existing = try loadNoteRecord(id: id, in: db) else {
                return
            }

            try execute("BEGIN TRANSACTION;", in: db)
            do {
                try insertVersion(
                    noteId: id,
                    revision: existing.revision + 1,
                    delta: NoteDelta(
                        title: existing.note.title,
                        body: existing.note.body,
                        createdAt: existing.note.createdAt,
                        updatedAt: currentTimestampMillis(),
                        lastSyncedAt: existing.note.lastSyncedAt,
                        deleted: true
                    ),
                    in: db
                )
                try deleteCurrentNote(id: id, in: db)
                try execute("COMMIT;", in: db)
            } catch {
                _ = try? execute("ROLLBACK;", in: db)
                throw error
            }
        }
    }

    func getPendingSyncActions() async throws -> [SyncActionEntity] {
        try queue.sync {
            let db = try openDatabase()
            defer { sqlite3_close(db) }
            return try loadPendingSyncActions(in: db)
        }
    }

    func recordFailedSyncAction(noteId: String, type: String) async throws {
        try queue.sync {
            let db = try openDatabase()
            defer { sqlite3_close(db) }

            let existing = try loadSyncAction(noteId: noteId, type: type, in: db)
            let attempts = (existing?.attempts ?? 0) + 1
            let backoffMillis = min(Int64(pow(2.0, Double(attempts))) * 1000, 3_600_000)
            let now = currentTimestampMillis()

            try upsertSyncAction(
                noteId: noteId,
                type: type,
                attempts: attempts,
                lastAttemptAt: now,
                nextAttemptAt: now + backoffMillis,
                in: db
            )
        }
    }

    func clearSyncAction(noteId: String, type: String) async throws {
        try queue.sync {
            let db = try openDatabase()
            defer { sqlite3_close(db) }
            try deleteSyncAction(noteId: noteId, type: type, in: db)
        }
    }

    func clearAllSyncActionsForNote(noteId: String) async throws {
        try queue.sync {
            let db = try openDatabase()
            defer { sqlite3_close(db) }
            try deleteSyncActionsByNoteId(noteId: noteId, in: db)
        }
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
                last_synced_at INTEGER,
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

        try execute(
            """
            CREATE TABLE IF NOT EXISTS sync_actions (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                note_id TEXT NOT NULL,
                action_type TEXT NOT NULL,
                attempts INTEGER NOT NULL,
                last_attempt_at INTEGER NOT NULL,
                next_attempt_at INTEGER NOT NULL,
                UNIQUE(note_id, action_type)
            );
            """,
            in: db
        )

        try ensureColumnExists(table: "notes", column: "last_synced_at", definition: "INTEGER", in: db)
        try execute("CREATE INDEX IF NOT EXISTS idx_note_versions_note_id ON note_versions(note_id);", in: db)
        try execute("CREATE INDEX IF NOT EXISTS idx_note_versions_created_at ON note_versions(created_at);", in: db)
        try execute("CREATE INDEX IF NOT EXISTS idx_sync_actions_note_id ON sync_actions(note_id);", in: db)
        try execute("CREATE INDEX IF NOT EXISTS idx_sync_actions_next_attempt_at ON sync_actions(next_attempt_at);", in: db)
    }

    private func ensureColumnExists(table: String, column: String, definition: String, in db: OpaquePointer) throws {
        if try table(table, hasColumn: column, in: db) {
            return
        }

        try execute("ALTER TABLE \(table) ADD COLUMN \(column) \(definition);", in: db)
    }

    private func table(_ table: String, hasColumn column: String, in db: OpaquePointer) throws -> Bool {
        let statement = try prepare("PRAGMA table_info(\(table));", in: db)
        defer { sqlite3_finalize(statement) }

        while sqlite3_step(statement) == SQLITE_ROW {
            if let columnName = sqlite3_column_text(statement, 1), String(cString: columnName) == column {
                return true
            }
        }

        return false
    }

    private func loadNotes(in db: OpaquePointer) throws -> [Note] {
        let statement = try prepare(
            "SELECT id, title, body, created_at, updated_at, last_synced_at FROM notes ORDER BY updated_at DESC, created_at DESC;",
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

    private func loadNotesMetadata(in db: OpaquePointer) throws -> [NoteMetadata] {
        let statement = try prepare(
            "SELECT id, title, created_at, updated_at, last_synced_at FROM notes ORDER BY updated_at DESC, created_at DESC;",
            in: db
        )
        defer { sqlite3_finalize(statement) }

        var metadata: [NoteMetadata] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            metadata.append(try readMetadata(from: statement))
        }

        if sqlite3_errcode(db) != SQLITE_OK && sqlite3_errcode(db) != SQLITE_DONE {
            throw StoreError.databaseExecutionFailed(databaseMessage(in: db))
        }

        return metadata
    }

    private func loadNoteRecord(id: String, in db: OpaquePointer) throws -> (note: Note, revision: Int64)? {
        let statement = try prepare(
            "SELECT id, title, body, created_at, updated_at, last_synced_at, revision FROM notes WHERE id = ?1 LIMIT 1;",
            in: db
        )
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_text(statement, 1, id, -1, SQLITE_TRANSIENT)
        guard sqlite3_step(statement) == SQLITE_ROW else {
            return nil
        }

        let note = try readNote(from: statement)
        let revision = sqlite3_column_int64(statement, 6)
        return (note, revision)
    }

    private func upsertNote(_ note: Note, in db: OpaquePointer) throws {
        let existing = try loadNoteRecord(id: note.id, in: db)
        let nextRevision = (existing?.revision ?? 0) + 1

        try insertCurrentNote(note, revision: nextRevision, in: db)
        try insertVersion(
            noteId: note.id,
            revision: nextRevision,
            delta: NoteDelta(
                title: existing?.note.title == note.title ? nil : note.title,
                body: existing?.note.body == note.body ? nil : note.body,
                createdAt: existing == nil ? note.createdAt : nil,
                updatedAt: note.updatedAt,
                lastSyncedAt: note.lastSyncedAt,
                deleted: false
            ),
            in: db
        )
    }

    private func insertCurrentNote(_ note: Note, revision: Int64, in db: OpaquePointer) throws {
        let statement = try prepare(
            "INSERT INTO notes (id, title, body, created_at, updated_at, last_synced_at, revision) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7) ON CONFLICT(id) DO UPDATE SET title = excluded.title, body = excluded.body, created_at = excluded.created_at, updated_at = excluded.updated_at, last_synced_at = excluded.last_synced_at, revision = excluded.revision;",
            in: db
        )
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_text(statement, 1, note.id, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(statement, 2, note.title, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(statement, 3, note.body, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int64(statement, 4, note.createdAt)
        sqlite3_bind_int64(statement, 5, note.updatedAt)
        if let lastSyncedAt = note.lastSyncedAt {
            sqlite3_bind_int64(statement, 6, lastSyncedAt)
        } else {
            sqlite3_bind_null(statement, 6)
        }
        sqlite3_bind_int64(statement, 7, revision)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StoreError.databaseExecutionFailed(databaseMessage(in: db))
        }
    }

    private func deleteCurrentNote(id: String, in db: OpaquePointer) throws {
        let statement = try prepare("DELETE FROM notes WHERE id = ?1;", in: db)
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_text(statement, 1, id, -1, SQLITE_TRANSIENT)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StoreError.databaseExecutionFailed(databaseMessage(in: db))
        }
    }

    private func insertVersion(noteId: String, revision: Int64, delta: NoteDelta, in db: OpaquePointer) throws {
        let statement = try prepare(
            "INSERT INTO note_versions (note_id, revision, delta_json, created_at) VALUES (?1, ?2, ?3, ?4);",
            in: db
        )
        defer { sqlite3_finalize(statement) }

        let deltaData = try encoder.encode(delta)
        let deltaJSON = String(decoding: deltaData, as: UTF8.self)

        sqlite3_bind_text(statement, 1, noteId, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int64(statement, 2, revision)
        sqlite3_bind_text(statement, 3, deltaJSON, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int64(statement, 4, currentTimestampMillis())

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StoreError.databaseExecutionFailed(databaseMessage(in: db))
        }
    }

    private func loadPendingSyncActions(in db: OpaquePointer) throws -> [SyncActionEntity] {
        let statement = try prepare(
            "SELECT id, note_id, action_type, attempts, last_attempt_at, next_attempt_at FROM sync_actions ORDER BY next_attempt_at ASC, last_attempt_at ASC;",
            in: db
        )
        defer { sqlite3_finalize(statement) }

        var actions: [SyncActionEntity] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            actions.append(try readSyncAction(from: statement))
        }

        if sqlite3_errcode(db) != SQLITE_OK && sqlite3_errcode(db) != SQLITE_DONE {
            throw StoreError.databaseExecutionFailed(databaseMessage(in: db))
        }

        return actions
    }

    private func loadSyncAction(noteId: String, type: String, in db: OpaquePointer) throws -> SyncActionEntity? {
        let statement = try prepare(
            "SELECT id, note_id, action_type, attempts, last_attempt_at, next_attempt_at FROM sync_actions WHERE note_id = ?1 AND action_type = ?2 LIMIT 1;",
            in: db
        )
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_text(statement, 1, noteId, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(statement, 2, type, -1, SQLITE_TRANSIENT)
        guard sqlite3_step(statement) == SQLITE_ROW else {
            return nil
        }

        return try readSyncAction(from: statement)
    }

    private func upsertSyncAction(noteId: String, type: String, attempts: Int, lastAttemptAt: Int64, nextAttemptAt: Int64, in db: OpaquePointer) throws {
        let statement = try prepare(
            "INSERT INTO sync_actions (note_id, action_type, attempts, last_attempt_at, next_attempt_at) VALUES (?1, ?2, ?3, ?4, ?5) ON CONFLICT(note_id, action_type) DO UPDATE SET attempts = excluded.attempts, last_attempt_at = excluded.last_attempt_at, next_attempt_at = excluded.next_attempt_at;",
            in: db
        )
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_text(statement, 1, noteId, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(statement, 2, type, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int64(statement, 3, Int64(attempts))
        sqlite3_bind_int64(statement, 4, lastAttemptAt)
        sqlite3_bind_int64(statement, 5, nextAttemptAt)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StoreError.databaseExecutionFailed(databaseMessage(in: db))
        }
    }

    private func deleteSyncAction(noteId: String, type: String, in db: OpaquePointer) throws {
        let statement = try prepare("DELETE FROM sync_actions WHERE note_id = ?1 AND action_type = ?2;", in: db)
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_text(statement, 1, noteId, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(statement, 2, type, -1, SQLITE_TRANSIENT)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StoreError.databaseExecutionFailed(databaseMessage(in: db))
        }
    }

    private func deleteSyncActionsByNoteId(noteId: String, in db: OpaquePointer) throws {
        let statement = try prepare("DELETE FROM sync_actions WHERE note_id = ?1;", in: db)
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_text(statement, 1, noteId, -1, SQLITE_TRANSIENT)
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
            id: String(cString: identifier),
            title: String(cString: titleText),
            body: String(cString: bodyText),
            createdAt: sqlite3_column_int64(statement, 3),
            updatedAt: sqlite3_column_int64(statement, 4),
            lastSyncedAt: sqlite3_column_type(statement, 5) == SQLITE_NULL ? nil : sqlite3_column_int64(statement, 5)
        )
    }

    private func readMetadata(from statement: OpaquePointer) throws -> NoteMetadata {
        guard
            let identifier = sqlite3_column_text(statement, 0),
            let titleText = sqlite3_column_text(statement, 1)
        else {
            throw StoreError.databaseExecutionFailed("Failed to read note metadata row.")
        }

        return NoteMetadata(
            id: String(cString: identifier),
            title: String(cString: titleText),
            createdAt: sqlite3_column_int64(statement, 2),
            updatedAt: sqlite3_column_int64(statement, 3),
            lastSyncedAt: sqlite3_column_type(statement, 4) == SQLITE_NULL ? nil : sqlite3_column_int64(statement, 4)
        )
    }

    private func readSyncAction(from statement: OpaquePointer) throws -> SyncActionEntity {
        guard
            let noteIdText = sqlite3_column_text(statement, 1),
            let actionTypeText = sqlite3_column_text(statement, 2)
        else {
            throw StoreError.databaseExecutionFailed("Failed to read sync action row.")
        }

        return SyncActionEntity(
            id: sqlite3_column_int64(statement, 0),
            noteId: String(cString: noteIdText),
            actionType: String(cString: actionTypeText),
            attempts: Int(sqlite3_column_int64(statement, 3)),
            lastAttemptAt: sqlite3_column_int64(statement, 4),
            nextAttemptAt: sqlite3_column_int64(statement, 5)
        )
    }

    private func databaseMessage(in db: OpaquePointer) -> String {
        String(cString: sqlite3_errmsg(db))
    }

    private func currentTimestampMillis() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }
}