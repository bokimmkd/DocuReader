package com.blw.documentreader.ui

import android.graphics.Bitmap
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import androidx.compose.foundation.Image
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.blw.documentreader.printing.*
import kotlinx.coroutines.*

@Composable
private fun Choice(title: String, value: String, options: List<String>, changed: (String) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        OutlinedButton(onClick = { open = true }, modifier = Modifier.fillMaxWidth(),
            contentPadding = PaddingValues(horizontal = 12.dp, vertical = 8.dp)) {
            Text(title, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.width(8.dp))
            Text(value, Modifier.weight(1f), maxLines = 2, overflow = TextOverflow.Ellipsis)
            Icon(Icons.Default.ArrowDropDown, null)
        }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            options.forEach { option ->
                DropdownMenuItem(text = { Text(option) }, onClick = { open = false; changed(option) })
            }
        }
    }
}

@Composable
internal fun OfficeExportOptions(layout: OfficeLayout, update: (OfficeLayout) -> Unit,
    excel: Boolean, mode: String, setMode: (String) -> Unit, sheets: List<SheetChoice>, chosen: Set<Int>, select: (Set<Int>) -> Unit) {
    if (excel) {
        val current = sheets.firstOrNull { it.current }
        Choice("Worksheets", mode, listOf("Current sheet", "Selected sheets", "All visible sheets")) {
            setMode(it)
            if (it == "Current sheet") select(setOfNotNull(current?.id))
            if (it == "All visible sheets") select(sheets.map { sheet -> sheet.id }.toSet())
        }
        if (mode == "Current sheet") Text(current?.name ?: "Reading worksheets…")
        if (mode == "Selected sheets") sheets.forEach { tab ->
            val checked = tab.id in chosen
            Row(Modifier.fillMaxWidth().clickable { select(if (checked) chosen - tab.id else chosen + tab.id) },
                verticalAlignment = Alignment.CenterVertically) {
                Checkbox(checked, onCheckedChange = null, modifier = Modifier.padding(8.dp))
                Text(tab.name)
            }
        }
        if (mode != "Current sheet") Text("${chosen.size} selected · Each sheet starts on a new page.",
            style = MaterialTheme.typography.bodySmall)
    }
    Choice("Paper", layout.paper, listOf("Original", "A4", "A5", "Letter", "Legal")) { update(layout.copy(paper = it)) }
    Choice("Orientation", layout.orientation, listOf("Auto", "Portrait", "Landscape")) { update(layout.copy(orientation = it)) }
    Choice("Margins", layout.margin, listOf("Original", "Narrow", "Normal")) { update(layout.copy(margin = it)) }
    val scales = linkedMapOf("Width" to if (excel) "Fit all columns" else "Fit width",
        "Page" to if (excel) "Fit sheet to one page" else "Fit to one page", "Original" to "Actual size")
    if (excel) scales["Rows"] = "Fit all rows"
    Choice("Scale", scales.getValue(layout.scale), scales.values.toList()) { option ->
        update(layout.copy(scale = scales.entries.first { it.value == option }.key))
    }
    if (layout.scale == "Page") Text("Check text size in Preview before saving.", style = MaterialTheme.typography.bodySmall)
}

@Composable
internal fun OfficePreview(result: OfficeResult, name: String, back: () -> Unit, save: () -> Unit) {
    var index by remember(result) { mutableIntStateOf(0) }
    var image by remember(result, index) { mutableStateOf<Bitmap?>(null) }
    var failed by remember(result, index) { mutableStateOf(false) }
    LaunchedEffect(result, index) {
        val pageNumber = index
        try {
            image = withContext(Dispatchers.IO) {
                ParcelFileDescriptor.open(result.file, ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
                    PdfRenderer(fd).use { renderer ->
                        renderer.openPage(pageNumber).use { page ->
                            val factor = 1500f / maxOf(page.width, page.height)
                            Bitmap.createBitmap(maxOf(1,(page.width*factor).toInt()), maxOf(1,(page.height*factor).toInt()),
                                Bitmap.Config.ARGB_8888).also { bitmap ->
                                bitmap.eraseColor(android.graphics.Color.WHITE)
                                page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                            }
                        }
                    }
                }
            }
        } catch (cancel: CancellationException) { throw cancel }
        catch (_: Exception) { failed = true }
    }
    Dialog(onDismissRequest = back, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.surfaceContainer) {
            Column(Modifier.safeDrawingPadding().padding(12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Text(name, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (result.labels[index].isNotBlank()) Text(result.labels[index], maxLines = 1, overflow = TextOverflow.Ellipsis)
                Box(Modifier.weight(1f).fillMaxWidth().padding(vertical = 6.dp), contentAlignment = Alignment.Center) {
                    val bitmap = image
                    when {
                        failed -> Text("Preview unavailable. Go back and retry.")
                        bitmap != null -> Image(bitmap.asImageBitmap(), "PDF preview", Modifier.fillMaxSize())
                        else -> CircularProgressIndicator()
                    }
                }
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically) {
                    IconButton(onClick = { if (index > 0) index-- }, enabled = index > 0) { Icon(Icons.Default.ChevronLeft, "Previous page") }
                    Text("${index+1} / ${result.labels.size}")
                    IconButton(onClick = { if (index < result.labels.lastIndex) index++ }, enabled = index < result.labels.lastIndex) { Icon(Icons.Default.ChevronRight, "Next page") }
                }
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    TextButton(onClick = back) { Text("Back to options") }
                    Button(onClick = save, enabled = image != null) { Text("Save PDF") }
                }
            }
        }
    }
}
