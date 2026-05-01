import Foundation

struct NotesSnapshot: Equatable {
    let notes: [Note]
    let syncStatus: SyncStatus
}

final class NotesRepository {
    private let client: NotesAPIClient
    private let store: NotesLocalStore

    init(client: NotesAPIClient = NotesAPIClient(), store: NotesLocalStore = NotesLocalStore()) {
        self.client = client
        self.store = store
    }

    func loadNotes() async throws -> NotesSnapshot {
        let notes = try await store.loadNotes().sorted { $0.updatedAt > $1.updatedAt }
        let metadata = try await store.loadNotesMetadata()
        return NotesSnapshot(notes: notes, syncStatus: computeSyncStatus(metadata: metadata))
    }

    func saveNote(noteId: String?, title: String, body: String) async throws -> NotesSnapshot {
        let timestamp = currentTimestampMillis()
        let existing = try await noteIfAvailable(id: noteId)
        let note = Note(
            id: existing?.id ?? noteId ?? newNoteId(),
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            body: body.trimmingCharacters(in: .whitespacesAndNewlines),
            createdAt: existing?.createdAt ?? timestamp,
            updatedAt: timestamp,
            lastSyncedAt: existing?.lastSyncedAt
        )

        try await store.createNote(metadata: note.metadataValue(), content: note.contentValue())

        let syncResult = await syncNote(note)
        switch syncResult {
        case .success(let syncedNote):
            if let syncedNote {
                try await store.updateNote(metadata: syncedNote.metadataValue(), content: syncedNote.contentValue())
            }
            try await store.clearAllSyncActionsForNote(noteId: note.id)
        case .failure:
            try await store.recordFailedSyncAction(noteId: note.id, type: SyncActionEntity.typeUpdate)
        }

        let snapshot = try await loadNotes()
        return NotesSnapshot(
            notes: snapshot.notes,
            syncStatus: syncResult.status(overriding: snapshot.syncStatus)
        )
    }

    func deleteNote(noteId: String) async throws -> NotesSnapshot {
        try await store.deleteNoteById(noteId)

        let syncResult = await syncDelete(noteId)
        switch syncResult {
        case .success:
            try await store.clearAllSyncActionsForNote(noteId: noteId)
        case .failure:
            try await store.recordFailedSyncAction(noteId: noteId, type: SyncActionEntity.typeDelete)
        }

        let snapshot = try await loadNotes()
        return NotesSnapshot(
            notes: snapshot.notes,
            syncStatus: syncResult.status(overriding: snapshot.syncStatus)
        )
    }

    func syncNotes(force: Bool = false) async -> SyncStatus {
        await retryPendingActions(force: force)

        do {
            let remoteMetadata = try await client.getNotesMetadata()
            let localMetadata = try await store.loadNotesMetadata()
            let remoteIds = Set(remoteMetadata.map { $0.id })
            let localMetadataMap = Dictionary(uniqueKeysWithValues: localMetadata.map { ($0.id, $0) })
            var failures: [String] = []

            for remote in remoteMetadata {
                guard let local = localMetadataMap[remote.id] else {
                    do {
                        let remoteNote = try await client.getNote(id: remote.id)
                        try await store.createNote(metadata: remoteNote.metadataValue(), content: remoteNote.contentValue())
                        try await store.clearAllSyncActionsForNote(noteId: remote.id)
                    } catch {
                        failures.append("Download \(remote.title): \(error.localizedDescription)")
                    }
                    continue
                }

                if remote.updatedAt > local.updatedAt {
                    do {
                        let remoteNote = try await client.getNote(id: remote.id)
                        try await store.createNote(metadata: remoteNote.metadataValue(), content: remoteNote.contentValue())
                        try await store.clearAllSyncActionsForNote(noteId: remote.id)
                    } catch {
                        failures.append("Download \(remote.title): \(error.localizedDescription)")
                    }
                } else if local.updatedAt > (local.lastSyncedAt ?? 0) {
                    let fullNote = try await store.readNote(id: local.id)
                    if let fullNote {
                        let result = await syncNote(fullNote)
                        switch result {
                        case .success(let syncedNote):
                            if let syncedNote {
                                try await store.updateNote(metadata: syncedNote.metadataValue(), content: syncedNote.contentValue())
                            }
                            try await store.clearAllSyncActionsForNote(noteId: local.id)
                        case .failure(let errorMessage):
                            try await store.recordFailedSyncAction(noteId: local.id, type: SyncActionEntity.typeUpdate)
                            failures.append("Upload \(local.title): \(errorMessage)")
                        }
                    }
                }
            }

            for local in localMetadata where !remoteIds.contains(local.id) && local.lastSyncedAt == nil {
                let fullNote = try await store.readNote(id: local.id)
                if let fullNote {
                    let result = await syncNote(fullNote)
                    switch result {
                    case .success(let syncedNote):
                        if let syncedNote {
                            try await store.updateNote(metadata: syncedNote.metadataValue(), content: syncedNote.contentValue())
                        }
                        try await store.clearAllSyncActionsForNote(noteId: local.id)
                    case .failure(let errorMessage):
                        try await store.recordFailedSyncAction(noteId: local.id, type: SyncActionEntity.typeUpdate)
                        failures.append("Create \(local.title): \(errorMessage)")
                    }
                }
            }

            return failures.isEmpty ? .synced : .failed(failures.joined(separator: "; "))
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private func retryPendingActions(force: Bool = false) async {
        guard let actions = try? await store.getPendingSyncActions() else {
            return
        }

        let now = currentTimestampMillis()
        for action in actions {
            guard force || now >= action.nextAttemptAt else {
                continue
            }

            let result: SyncResult
            switch action.actionType {
            case SyncActionEntity.typeUpdate:
                if let note = try? await store.readNote(id: action.noteId) {
                    result = await syncNote(note)
                } else {
                    try? await store.clearSyncAction(noteId: action.noteId, type: SyncActionEntity.typeUpdate)
                    result = .success(nil)
                }
            case SyncActionEntity.typeDelete:
                result = await syncDelete(action.noteId)
            default:
                result = .success(nil)
            }

            switch result {
            case .success(let syncedNote):
                try? await store.clearSyncAction(noteId: action.noteId, type: action.actionType)
                if action.actionType == SyncActionEntity.typeUpdate, let syncedNote {
                    try? await store.updateNote(metadata: syncedNote.metadataValue(), content: syncedNote.contentValue())
                }
            case .failure:
                try? await store.recordFailedSyncAction(noteId: action.noteId, type: action.actionType)
            }
        }
    }

    private func noteIfAvailable(id: String?) async throws -> Note? {
        guard let id else { return nil }
        return try await store.readNote(id: id)
    }

    private func computeSyncStatus(metadata: [NoteMetadata]) -> SyncStatus {
        let hasUnsynced = metadata.contains { note in
            note.updatedAt > (note.lastSyncedAt ?? 0)
        }
        return hasUnsynced ? .unsynced : .synced
    }

    private func syncNote(_ note: Note) async -> SyncResult {
        do {
            let synced = try await client.updateNote(
                id: note.id,
                request: UpdateNoteRequest(title: note.title, body: note.body, lastSyncAt: note.lastSyncedAt)
            )
            return .success(synced)
        } catch let error as NotesAPIClient.ClientError {
            if error.statusCode == 404 {
                do {
                    let created = try await client.createNote(
                        request: CreateNoteRequest(id: note.id, title: note.title, body: note.body)
                    )
                    return .success(created)
                } catch {
                    return .failure(error.localizedDescription)
                }
            }
            return .failure(error.localizedDescription)
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    private func syncDelete(_ noteId: String) async -> SyncResult {
        do {
            try await client.deleteNote(id: noteId)
            return .success(nil)
        } catch let error as NotesAPIClient.ClientError {
            if error.statusCode == 404 {
                return .success(nil)
            }
            return .failure(error.localizedDescription)
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    private func currentTimestampMillis() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }

    private enum SyncResult {
        case success(Note?)
        case failure(String)

        func status(overriding snapshotStatus: SyncStatus) -> SyncStatus {
            switch self {
            case .success:
                return snapshotStatus
            case .failure(let errorMessage):
                return .failed(errorMessage)
            }
        }
    }
}