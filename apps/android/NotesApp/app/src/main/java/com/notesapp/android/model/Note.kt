package com.notesapp.android.model

import java.util.UUID

data class Note(
    val id: String,
    val title: String,
    val body: String,
    val createdAt: Long,
    val updatedAt: Long,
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
}

data class CreateNoteRequest(
    val id: String? = null,
    val title: String,
    val body: String,
)

data class UpdateNoteRequest(
    val title: String,
    val body: String,
)

data class ApiError(
    val error: String,
)

fun newNoteId(): String = UUID.randomUUID().toString()
