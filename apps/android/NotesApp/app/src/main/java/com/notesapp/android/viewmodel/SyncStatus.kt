package com.notesapp.android.viewmodel

sealed class SyncStatus {
    data object Synced : SyncStatus()
    data object Syncing : SyncStatus()
    data class Failed(val error: String) : SyncStatus()
}
