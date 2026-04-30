package com.notesapp.android.ui

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.foundation.layout.size
import androidx.compose.ui.Modifier
import com.notesapp.android.viewmodel.SyncStatus
import androidx.compose.ui.unit.dp

@Composable
fun SyncStatusIndicator(
    syncStatus: SyncStatus,
    modifier: Modifier = Modifier,
) {
    when (syncStatus) {
        SyncStatus.Synced -> {
            Icon(
                imageVector = Icons.Rounded.Check,
                contentDescription = "Synced",
                tint = MaterialTheme.colorScheme.primary,
                modifier = modifier.size(20.dp),
            )
        }
        SyncStatus.Syncing -> {
            CircularProgressIndicator(
                modifier = modifier.size(20.dp),
                strokeWidth = 2.dp,
            )
        }
        SyncStatus.Unsynced -> {
            Icon(
                imageVector = Icons.Rounded.Refresh,
                contentDescription = "Not synced",
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = modifier.size(20.dp),
            )
        }
        is SyncStatus.Failed -> {
            Icon(
                imageVector = Icons.Rounded.Close,
                contentDescription = "Sync failed",
                tint = MaterialTheme.colorScheme.error,
                modifier = modifier.size(20.dp),
            )
        }
    }
}
