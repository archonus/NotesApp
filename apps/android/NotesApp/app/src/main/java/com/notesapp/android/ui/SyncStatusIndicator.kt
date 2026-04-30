package com.notesapp.android.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.notesapp.android.viewmodel.SyncStatus

@Composable
fun SyncStatusIndicator(
    syncStatus: SyncStatus,
    onSyncNow: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
) {
    val interactionSource = remember { MutableInteractionSource() }
    val clickableModifier = if (enabled && syncStatus != SyncStatus.Syncing) {
        Modifier.clickable(
            interactionSource = interactionSource,
            indication = null,
            onClick = onSyncNow
        )
    } else {
        Modifier
    }

    Box(modifier = modifier.then(clickableModifier)) {
        when (syncStatus) {
            SyncStatus.Synced -> {
                Icon(
                    imageVector = Icons.Rounded.Check,
                    contentDescription = "Synced. Tap to re-sync.",
                    tint = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.size(20.dp),
                )
            }
            SyncStatus.Syncing -> {
                CircularProgressIndicator(
                    modifier = Modifier.size(20.dp),
                    strokeWidth = 2.dp,
                )
            }
            SyncStatus.Unsynced -> {
                Icon(
                    imageVector = Icons.Rounded.Refresh,
                    contentDescription = "Not synced. Tap to sync now.",
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.size(20.dp),
                )
            }
            is SyncStatus.Failed -> {
                Icon(
                    imageVector = Icons.Rounded.Close,
                    contentDescription = "Sync failed. Tap to retry.",
                    tint = MaterialTheme.colorScheme.error,
                    modifier = Modifier.size(20.dp),
                )
            }
        }
    }
}
