package com.blw.documentreader.ui

import android.net.Uri
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.ui.Modifier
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
        WReaderAlertDialog(
            onDismissRequest = { dismiss() },
            title = { WReaderDialogTitle("Save PDF") },
            text = {
                Column(Modifier.verticalScroll(rememberScrollState())) {
                    Text(name, maxLines = 2, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
                    Text(DeviceFiles.label, style = MaterialTheme.typography.titleSmall)
                    Text("This copy stays on your device after uninstall.", style = MaterialTheme.typography.bodySmall)
                    TextButton(onClick = {
                        pending = null
                        try { picker.launch(name) } catch (_: android.content.ActivityNotFoundException) { onResult(null) }
                    }) { Text("Choose another folder") }
                }
            },
            confirmButton = { Button(onClick = { pending = null; onResult(PdfTarget(null)) }) { Text("Save to device") } },
            dismissButton = { TextButton(onClick = { dismiss() }) { Text("Cancel") } })
    }
    return PdfDestination { name ->
        if (Build.VERSION.SDK_INT >= 29) pending = name else picker.launch(name)
    }
}
