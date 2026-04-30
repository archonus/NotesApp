package com.notesapp.android.data

import androidx.room.Entity
import androidx.room.PrimaryKey

@Entity(tableName = "sync_actions")
data class SyncActionEntity(
    @PrimaryKey(autoGenerate = true)
    val id: Long = 0,
    val noteId: String,
    val actionType: String, // "UPDATE" or "DELETE"
    val attempts: Int = 0,
    val lastAttemptAt: Long = 0,
    val nextAttemptAt: Long = 0
) {
    companion object {
        const val TYPE_UPDATE = "UPDATE"
        const val TYPE_DELETE = "DELETE"
    }
}
