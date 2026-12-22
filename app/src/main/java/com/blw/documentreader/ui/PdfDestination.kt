package com.blw.documentreader.ui

import android.net.Uri
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Column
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
    val context = androidx.compose.ui.platform.LocalContext.current
    var checking by rememberSaveable { mutableStateOf(false) }
    val latestResult by rememberUpdatedState(onResult)
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/pdf")) { uri ->
        onResult(uri?.let { PdfTarget(it) })
    }
    fun dismiss() { checking = false; pending = null; onResult(null) }
    pending?.let { name ->
        var conflict by remember(name) { mutableStateOf<DeviceFiles.Conflict?>(null) }
        LaunchedEffect(name, checking) {
            if (checking) {
                val result = DeviceFiles.conflict(context, name, "PDF")
                if (result == DeviceFiles.Conflict.CLEAR) {
                    checking = false
                    pending = null
                    latestResult(PdfTarget(null))
                } else conflict = result
            }
        }
        if (conflict != null) {
            CopyConflictDialog(name, conflict == DeviceFiles.Conflict.UNKNOWN, false) { save, _ ->
                checking = false
                pending = null
                onResult(if (save) PdfTarget(null) else null)
            }
        } else WReaderAlertDialog(
            onDismissRequest = { dismiss() },
            title = { WReaderDialogTitle("Save PDF") },
            text = {
                Column {
                    Text(name, maxLines = 2, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
                    Text(DeviceFiles.label, style = MaterialTheme.typography.titleSmall)
                    Text("This copy stays on your device after uninstall.", style = MaterialTheme.typography.bodySmall)
                    TextButton(enabled = !checking, onClick = {
                        pending = null
                        try { picker.launch(name) } catch (_: android.content.ActivityNotFoundException) { onResult(null) }
                    }) { Text("Choose another folder") }
                }
            },
            confirmButton = { Button(enabled = !checking, onClick = { checking = true }) { Text("Save to device") } },
            dismissButton = { TextButton(onClick = { dismiss() }) { Text("Cancel") } })
    }
    return PdfDestination { name ->
        if (Build.VERSION.SDK_INT >= 29) pending = name else picker.launch(name)
    }
}

@Composable
internal fun CopyConflictDialog(name: String, uncertain: Boolean, bulk: Boolean,
                                answer: (Boolean, Boolean) -> Unit) {
    var all by rememberSaveable(name) { mutableStateOf(false) }
    WReaderAlertDialog(
        onDismissRequest = { answer(false, false) },
        title = { WReaderDialogTitle(if (uncertain) "Could not check folder" else "File already exists") },
        text = {
            Column {
                Text(name, style = MaterialTheme.typography.titleMedium)
                Text(if (uncertain) "The folder could not be checked for duplicates."
                    else "A file with this name is already in the destination folder.")
                Text("Save a separate copy? Existing files will stay unchanged.")
                if (bulk && !uncertain) {
                    androidx.compose.foundation.layout.Row(verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                        Checkbox(checked = all, onCheckedChange = { all = it })
                        Text("Apply to remaining duplicates")
                    }
                }
            }
        },
        confirmButton = { Button(onClick = { answer(true, all) }) { Text("Save a copy") } },
        dismissButton = { TextButton(onClick = { answer(false, all) }) { Text(if (bulk) "Skip" else "Cancel") } }
    )
}
