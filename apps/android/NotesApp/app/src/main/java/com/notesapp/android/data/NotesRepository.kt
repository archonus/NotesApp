package com.notesapp.android.data

import android.content.Context
import com.notesapp.android.model.CreateNoteRequest
import com.notesapp.android.model.Note
import com.notesapp.android.model.NoteMetadata
import com.notesapp.android.model.UpdateNoteRequest
import com.notesapp.android.model.newNoteId
import com.notesapp.android.viewmodel.SyncStatus
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext

class NotesRepository(
    context: Context,
    private val client: NotesApiClient = NotesApiClient(),
) {
    private val localStore = NotesLocalStore(context)

    private val _syncStatus = MutableStateFlow<SyncStatus>(SyncStatus.Unsynced)
    val syncStatus: StateFlow<SyncStatus> = _syncStatus.asStateFlow()

    suspend fun loadNotes(): List<Note> {
        val notes = localStore.readNotes().sortedByDescending { it.updatedAt }
        computeSyncStatus(localStore.readNotesMetadata())
        return notes
    }

    suspend fun saveNote(noteId: String?, title: String, body: String): List<Note> = withContext(Dispatchers.IO) {
        val timestamp = System.currentTimeMillis()
        val existing = noteId?.let { localStore.readNote(it) }
        val note = Note(
            id = existing?.id ?: noteId ?: newNoteId(),
            title = title.trim(),
            body = body.trim(),
            createdAt = existing?.createdAt ?: timestamp,
            updatedAt = timestamp,
        )

        localStore.createNote(note)

        _syncStatus.value = SyncStatus.Syncing
        when (val syncResult = syncNote(note)) {
            is SyncResult.Success -> {
                if (syncResult.note != null) {
                    localStore.createNote(syncResult.note)
                }
                localStore.clearAllSyncActionsForNote(note.id)
                _syncStatus.value = SyncStatus.Synced
            }

            is SyncResult.Failure -> {
                localStore.recordFailedSyncAction(note.id, SyncActionEntity.TYPE_UPDATE)
                _syncStatus.value = SyncStatus.Failed(syncResult.errorMessage)
            }
        }

        loadNotes()
    }

    suspend fun deleteNote(noteId: String): List<Note> = withContext(Dispatchers.IO) {
        localStore.deleteNoteById(noteId)

        _syncStatus.value = SyncStatus.Syncing

        when (val syncResult = syncDelete(noteId)) {
            is SyncResult.Success -> {
                localStore.clearAllSyncActionsForNote(noteId)
                _syncStatus.value = SyncStatus.Synced
            }

            is SyncResult.Failure -> {
                localStore.recordFailedSyncAction(noteId, SyncActionEntity.TYPE_DELETE)
                _syncStatus.value = SyncStatus.Failed(syncResult.errorMessage)
            }
        }

        loadNotes()
    }

    suspend fun syncNotes(force: Boolean = false) = withContext(Dispatchers.IO) {
        _syncStatus.value = SyncStatus.Syncing
        val errors = mutableListOf<String>()

        retryPendingActions(force)

        val remoteMetadata = runCatching {
            client.getNotesMetadata()
        }.getOrElse {
            _syncStatus.value = SyncStatus.Failed(it.message ?: "Failed to fetch metadata")
            return@withContext
        }

        val localMetadata = localStore.readNotesMetadata()
        val remoteIds = remoteMetadata.map { it.id }.toSet()
        val localMetadataMap = localMetadata.associateBy { it.id }

        // 1. Process notes that exist remotely (updates or downloads)
        for (remote in remoteMetadata) {
            val local = localMetadataMap[remote.id]
            if (local == null || remote.updatedAt > local.updatedAt) {
                // Server is newer or local doesn't exist - Download
                runCatching { client.getNote(remote.id) }.fold(
                    onSuccess = { remoteNote ->
                        localStore.createNote(remoteNote)
                        localStore.clearAllSyncActionsForNote(remote.id)
                    },
                    onFailure = { errors.add("Download ${remote.title}: ${it.message}") }
                )
            } else if (local.updatedAt > (local.lastSyncedAt ?: 0L)) {
                // Local is newer than its last sync - Upload
                val fullNote = localStore.readNote(local.id)
                if (fullNote != null) {
                    when (val result = syncNote(fullNote)) {
                        is SyncResult.Success -> {
                            result.note?.let {
                                localStore.updateNote(it)
                            }
                            localStore.clearAllSyncActionsForNote(local.id)
                        }
                        is SyncResult.Failure -> {
                            localStore.recordFailedSyncAction(local.id, SyncActionEntity.TYPE_UPDATE)
                            errors.add("Upload ${local.title}: ${result.errorMessage}")
                        }
                    }
                }
            }
        }

        // 2. Process local-only notes (newly created offline)
        for (local in localMetadata) {
            if (!remoteIds.contains(local.id) && local.lastSyncedAt == null) {
                val fullNote = localStore.readNote(local.id)
                if (fullNote != null) {
                    when (val result = syncNote(fullNote)) {
                        is SyncResult.Success -> {
                            result.note?.let {
                                localStore.updateNote(it)
                            }
                            localStore.clearAllSyncActionsForNote(local.id)
                        }
                        is SyncResult.Failure -> {
                            localStore.recordFailedSyncAction(local.id, SyncActionEntity.TYPE_UPDATE)
                            errors.add("Create ${local.title}: ${result.errorMessage}")
                        }
                    }
                }
            }
        }

        _syncStatus.value = if (errors.isEmpty()) {
            SyncStatus.Synced
        } else {
            SyncStatus.Failed(errors.joinToString("; "))
        }
    }

    private suspend fun syncNote(note: Note): SyncResult {
        return runCatching {
            client.updateNote(
                note.id,
                UpdateNoteRequest(
                    title = note.title,
                    body = note.body,
                    lastSyncAt = note.lastSyncedAt,
                ),
            )
        }.fold(
            onSuccess = { synced -> SyncResult.Success(synced) },
            onFailure = { error ->
                if (error is NotesApiException && error.statusCode == 404) {
                    runCatching {
                        client.createNote(
                            CreateNoteRequest(
                                id = note.id,
                                title = note.title,
                                body = note.body,
                            ),
                        )
                    }.fold(
                        onSuccess = { created -> SyncResult.Success(created) },
                        onFailure = { createError ->
                            SyncResult.Failure(createError.message ?: "Failed to create note during sync")
                        },
                    )
                } else {
                    SyncResult.Failure(error.message ?: "Failed to sync note")
                }
            },
        )
    }
    

    private suspend fun retryPendingActions(force: Boolean = false) {
        val actions = localStore.getPendingSyncActions()
        val now = System.currentTimeMillis()
        for (action in actions) {
            // Only retry if the back-off time has passed or if we're forcing a sync
            if (force || now >= action.nextAttemptAt) {
                val result = when (action.actionType) {
                    SyncActionEntity.TYPE_UPDATE -> {
                        val note = localStore.readNote(action.noteId)
                        if (note != null) {
                            syncNote(note)
                        } else {
                            // Note was deleted locally, we can clear this update action
                            localStore.clearSyncAction(action.noteId, SyncActionEntity.TYPE_UPDATE)
                            SyncResult.Success()
                        }
                    }
                    SyncActionEntity.TYPE_DELETE -> {
                        syncDelete(action.noteId)
                    }
                    else -> SyncResult.Success()
                }

                when (result) {
                    is SyncResult.Success -> {
                        localStore.clearSyncAction(action.noteId, action.actionType)
                        if (action.actionType == SyncActionEntity.TYPE_UPDATE && result.note != null) {
                            localStore.updateNote(result.note)
                        }
                    }
                    is SyncResult.Failure -> {
                        localStore.recordFailedSyncAction(action.noteId, action.actionType)
                    }
                }
            }
        }
    }

    private fun computeSyncStatus(metadata: List<NoteMetadata>) {
        // A note is considered unsynced when its local `updatedAt` is newer than its `lastSyncedAt`.
        val hasUnsynced = metadata.any { note ->
            val last = note.lastSyncedAt ?: 0L
            note.updatedAt > last
        }
        _syncStatus.value = if (hasUnsynced) SyncStatus.Unsynced else SyncStatus.Synced
    }

    private suspend fun syncDelete(noteId: String): SyncResult {
        return runCatching {
            client.deleteNote(noteId)
        }.fold(
            onSuccess = { SyncResult.Success() },
            onFailure = { error -> SyncResult.Failure(error.message ?: "Failed to delete note during sync") },
        )
    }

    private sealed class SyncResult {
        data class Success(val note: Note? = null) : SyncResult()
        data class Failure(val errorMessage: String) : SyncResult()
    }
}
