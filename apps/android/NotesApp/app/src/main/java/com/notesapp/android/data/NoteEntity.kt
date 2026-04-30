package com.notesapp.android.data

import androidx.room.Embedded
import androidx.room.Entity
import androidx.room.PrimaryKey
import androidx.room.Relation
import com.notesapp.android.model.Note
import com.notesapp.android.model.NoteMetadata

@Entity(tableName = "note_metadata")
data class NoteMetadataEntity(
    @PrimaryKey
    val id: String,
    val title: String,
    val createdAt: Long,
    val updatedAt: Long,
    val lastSyncedAt: Long? = null,
) {
    fun toNoteMetadata(): NoteMetadata {
        return NoteMetadata(
            id = id,
            title = title,
            createdAt = createdAt,
            updatedAt = updatedAt,
            lastSyncedAt = lastSyncedAt
        )
    }
}

@Entity(tableName = "note_content")
data class NoteContentEntity(
    @PrimaryKey
    val id: String,
    val body: String,
)

data class NoteWithContent(
    @Embedded
    val metadata: NoteMetadataEntity,
    @Relation(
        parentColumn = "id",
        entityColumn = "id"
    )
    val content: NoteContentEntity?
) {
    fun toNote(): Note {
        return Note(
            id = metadata.id,
            title = metadata.title,
            body = content?.body ?: "",
            createdAt = metadata.createdAt,
            updatedAt = metadata.updatedAt,
            lastSyncedAt = metadata.lastSyncedAt
        )
    }
}

fun Note.toMetadataEntity(): NoteMetadataEntity {
    return NoteMetadataEntity(
        id = id,
        title = title,
        createdAt = createdAt,
        updatedAt = updatedAt,
        lastSyncedAt = lastSyncedAt
    )
}

fun Note.toContentEntity(): NoteContentEntity {
    return NoteContentEntity(
        id = id,
        body = body
    )
}
