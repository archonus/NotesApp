package com.notesapp.android.ui.theme

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

private val NotesColorScheme = lightColorScheme(
    primary = Color(0xFF29495C),
    secondary = Color(0xFF356B62),
    tertiary = Color(0xFFB96D2D),
    background = Color(0xFFF8F8F4),
    surface = Color.White,
)

@Composable
fun NotesTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = NotesColorScheme,
        content = content,
    )
}
