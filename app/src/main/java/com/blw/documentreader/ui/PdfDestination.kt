package com.blw.documentreader.ui

import android.net.Uri
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import com.blw.documentreader.data.DeviceFiles

internal data class PdfTarget(val custom: Uri?)
internal class PdfDestination(private val request: (String) -> Unit) {
    fun launch(name: String) = request(name)
}

@Composable
internal fun rememberPdfDestination(onResult: (PdfTarget?) -> Unit): PdfDestination {
    var pending by rememberSaveable { mutableStateOf<String?>(null) }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/pdf")) { uri ->
        onResult(uri?.let { PdfTarget(it) })
    }
    fun dismiss() { pending = null; onResult(null) }
    pending?.let { name ->
        AlertDialog(
            onDismissRequest = { dismiss() },
            title = { Text("Save PDF to device") },
            text = { Text(name + "\n\n" + DeviceFiles.label + "\nFiles here stay on your device if you uninstall W Reader.") },
            confirmButton = { Button(onClick = { pending = null; onResult(PdfTarget(null)) }) { Text("Save to device") } },
            dismissButton = {
                androidx.compose.foundation.layout.Column {
                    TextButton(onClick = {
                        pending = null
                        try { picker.launch(name) } catch (_: android.content.ActivityNotFoundException) { onResult(null) }
                    }) { Text("Choose another folder") }
                    TextButton(onClick = { dismiss() }) { Text("Cancel") }
                }
            })
    }
    return PdfDestination { name ->
        if (Build.VERSION.SDK_INT >= 29) pending = name else picker.launch(name)
    }
}
