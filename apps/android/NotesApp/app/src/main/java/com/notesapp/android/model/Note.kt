package com.notesapp.android.model

import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import java.util.UUID

data class Note(
    val id: String,
    val title: String,
    val body: String,
    val createdAt: Long,
    val updatedAt: Long,
    val lastSyncedAt: Long? = null,
) {
    val preview: String
        get() {
            val trimmed = body.trim()
            return if (trimmed.length <= 120) {
                trimmed
            } else {
                trimmed.take(119) + "…"
            }
        }

    val formattedUpdatedAt: String get() = updatedAt.formatTimestamp()
    val formattedCreatedAt: String get() = createdAt.formatTimestamp()
}

data class NoteMetadata(
    val id: String,
    val title: String,
    val createdAt: Long,
    val updatedAt: Long,
    val lastSyncedAt: Long? = null,
) {
    val formattedUpdatedAt: String get() = updatedAt.formatTimestamp()
    val formattedCreatedAt: String get() = createdAt.formatTimestamp()
}

data class CreateNoteRequest(
    val id: String? = null,
    val title: String,
    val body: String,
)

data class UpdateNoteRequest(
    val title: String,
    val body: String,
    val lastSyncAt: Long? = null,
)

data class ApiError(
    val error: String,
)

fun newNoteId(): String = UUID.randomUUID().toString()

private fun Long.formatTimestamp(): String {
    val instant = Instant.ofEpochMilli(this)
    val formatter = DateTimeFormatter.ofPattern("MMM d, h:mm a", Locale.getDefault())
        .withZone(ZoneId.systemDefault())
    return formatter.format(instant)
}
