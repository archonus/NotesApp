package com.notesapp.android

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.lifecycle.viewmodel.compose.viewModel
import com.notesapp.android.ui.NotesRoute

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            NotesTheme {
                NotesRoute(viewModel = viewModel(factory = com.notesapp.android.viewmodel.NotesViewModel.Factory))
            }
        }
    }
}

@Composable
fun NotesTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = lightColorScheme(
            primary = androidx.compose.ui.graphics.Color(0xFF29495C),
            secondary = androidx.compose.ui.graphics.Color(0xFF356B62),
            tertiary = androidx.compose.ui.graphics.Color(0xFFB96D2D),
            background = androidx.compose.ui.graphics.Color(0xFFF8F8F4),
            surface = androidx.compose.ui.graphics.Color.White,
        ),
        content = content,
    )
}
