@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
package com.blw.documentreader.ui

import com.blw.documentreader.Usage
import android.content.ActivityNotFoundException
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed as gridItemsIndexed
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.unit.IntSize
import kotlinx.coroutines.delay
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.blw.documentreader.MainViewModel
import com.blw.documentreader.data.DocumentEntry
import com.blw.documentreader.data.DocumentFormats
import com.blw.documentreader.pdf.PdfSession
import com.blw.documentreader.pdf.PdfSearchResult
import com.blw.documentreader.pdf.PdfHit
import androidx.compose.foundation.Canvas
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.foundation.gestures.scrollBy
import com.blw.documentreader.pdf.ToolPage
import com.blw.documentreader.pdf.thumbnail
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.withContext
import kotlinx.coroutines.launch

private val BrandBlue = Color(0xFF0869E8)
private val PdfRed = Color(0xFFE74742)
private val WordBlue = Color(0xFF176CE1)
private val ExcelGreen = Color(0xFF14895B)
private val TextGrey = Color(0xFF738DAA)

@Composable
private fun DocumentBadge(type: String) {
    val isDark = MaterialTheme.colorScheme.background.luminance() < 0.5f
    val (icon, tint) = when (type) {
        "PDF" -> Icons.Default.PictureAsPdf to (if (isDark) Color(0xFFF05C55) else PdfRed)
        "Word" -> Icons.Default.Description to (if (isDark) Color(0xFF66B6FF) else WordBlue)
        "Excel" -> Icons.Default.TableChart to (if (isDark) Color(0xFF36C77B) else ExcelGreen)
        else -> Icons.Default.TextSnippet to TextGrey
    }
    Box(Modifier.size(38.dp).clip(MaterialTheme.shapes.small)
        .background(tint.copy(alpha = 0.12f)), contentAlignment = Alignment.Center) {
        Icon(icon, contentDescription = type, tint = tint, modifier = Modifier.size(23.dp))
    }
}

@Composable
private fun DocumentRow(doc: DocumentEntry, onFavorite: () -> Unit, onOpen: () -> Unit) {
    Row(Modifier.fillMaxWidth().clip(MaterialTheme.shapes.medium)
        .clickable(onClick = onOpen).padding(horizontal = 4.dp, vertical = if (compactLandscape()) 0.dp else 3.dp),
        verticalAlignment = Alignment.CenterVertically) {
        DocumentBadge(doc.type)
        Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f)) {
            Text(doc.name, style = MaterialTheme.typography.bodyMedium,
                fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(doc.type + if (doc.lastPage > 0) " · Page ${doc.lastPage + 1}" else " · Local file",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        IconButton(onClick = onFavorite, modifier = Modifier.size(40.dp)) {
            Icon(if (doc.favorite) Icons.Default.Star else Icons.Default.StarBorder,
                contentDescription = if (doc.favorite) "Remove favorite" else "Add favorite",
                tint = if (doc.favorite) Color(0xFFF3B900) else MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun FormatCard(
    title: String,
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    tint: Color,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val isDark = MaterialTheme.colorScheme.background.luminance() < 0.5f
    val accent = if (isDark) when (title) {
        "PDF" -> Color(0xFFF05C55)
        "Word" -> Color(0xFF66B6FF)
        "Excel" -> Color(0xFF36C77B)
        else -> Color(0xFF9FB5CC)
    } else tint
    val bg = if (isDark) Color(0xFF252525) else Color(0xFFEDF2F8)
    val labelColor = if (isDark) Color(0xFFF5F6FA) else Color(0xFF152438)
    Card(
        onClick = onClick,
        modifier = modifier.height(56.dp),
        shape = androidx.compose.foundation.shape.RoundedCornerShape(12.dp),
        colors = CardDefaults.cardColors(containerColor = bg),
        border = androidx.compose.foundation.BorderStroke(
            if (selected) 2.dp else 1.dp,
            if (selected) accent else if (isDark) Color(0xFF252525) else Color(0xFFE1E7EF)
        )
    ) {
        Column(
            Modifier.fillMaxSize().padding(vertical = 4.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(3.dp, Alignment.CenterVertically)
        ) {
            Icon(icon, contentDescription = null, tint = accent, modifier = Modifier.size(21.dp))
            Text(title, color = labelColor, fontWeight = FontWeight.Bold, fontSize = 11.sp, lineHeight = 14.sp)
        }
    }
}

@Composable
fun HomeScreen(
    vm: MainViewModel,
    openPicker: () -> Unit,
    reopen: (DocumentEntry) -> Unit,
    onLibrary: (String) -> Unit
) {
    val compact = compactLandscape()
    val recents = vm.recent.filter { it.isRecent(days = vm.recentDays) }
        .sortedByDescending { it.openedAt }.take(3)
    val favorites = vm.recent.filter { it.favorite }.take(3)
    LazyColumn(Modifier.fillMaxSize().padding(horizontal = 16.dp),
        contentPadding = if (compact) PaddingValues(vertical = 1.dp) else PaddingValues(top = 5.dp, bottom = 8.dp),
        verticalArrangement = Arrangement.spacedBy(if (compact) 0.dp else 2.dp)) {
        if (compact) item {
            LazyRow(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                item {
                    Button(onClick = openPicker, modifier = Modifier.heightIn(min = 40.dp),
                        colors = ButtonDefaults.buttonColors(containerColor = BrandBlue, contentColor = Color.White),
                        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 4.dp)) {
                        Icon(Icons.Default.FolderOpen, null, Modifier.size(18.dp))
                        Spacer(Modifier.width(6.dp))
                        Text("Open document", fontSize = 13.sp)
                    }
                }
                items(listOf("PDF", "Word", "Excel", "TXT", "CSV", "PowerPoint", "EPUB", "RTF", "ODT", "Images")) { label ->
                    AssistChip(onClick = { onLibrary(label) }, label = { Text(label, fontSize = 12.sp) })
                }
            }
        } else {
            item {
                Button(onClick = openPicker, modifier = Modifier.fillMaxWidth().height(44.dp),
                    colors = ButtonDefaults.buttonColors(containerColor = BrandBlue, contentColor = Color.White),
                    shape = androidx.compose.foundation.shape.RoundedCornerShape(14.dp)) {
                    Icon(Icons.Default.FolderOpen, null, modifier = Modifier.size(20.dp))
                    Spacer(Modifier.width(9.dp))
                    Text("Open document", fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                }
            }
            item {
                Row(Modifier.fillMaxWidth().padding(top = 5.dp),
                    horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    FormatCard("PDF", Icons.Default.PictureAsPdf, PdfRed, false,
                        { onLibrary("PDF") }, modifier = Modifier.weight(1f))
                    FormatCard("Word", Icons.Default.Description, WordBlue, false,
                        { onLibrary("Word") }, modifier = Modifier.weight(1f))
                    FormatCard("Excel", Icons.Default.TableChart, ExcelGreen, false,
                        { onLibrary("Excel") }, modifier = Modifier.weight(1f))
                    FormatCard("TXT", Icons.Default.TextSnippet, TextGrey, false,
                        { onLibrary("TXT") }, modifier = Modifier.weight(1f))
                }
            }
            item {
                LazyRow(horizontalArrangement=Arrangement.spacedBy(6.dp)) {
                    items(listOf("CSV","PowerPoint","EPUB","RTF","ODT","Images")) { label ->
                        AssistChip(onClick={onLibrary(label)},label={Text(label,fontSize=11.sp)})
                    }
                }
            }
        }
        item {
            Row(Modifier.fillMaxWidth().padding(top = if (compact) 0.dp else 4.dp).heightIn(min = if (compact) 32.dp else 34.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically) {
                Text("Recent", fontSize = 16.sp, fontWeight = FontWeight.Bold)
                TextButton(onClick = { onLibrary("Recent") }, modifier = Modifier.height(32.dp), contentPadding = PaddingValues(horizontal = 8.dp, vertical = 0.dp)) {
                    Text("See all", fontSize = 12.sp)
                }
            }
        }
        if (recents.isEmpty()) item {
            Text("Your opened documents will appear here",
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                fontSize = 12.sp, modifier = Modifier.padding(vertical = if (compact) 2.dp else 9.dp))
        }
        items(recents, key = { "recent:" + it.uri }) { doc ->
            DocumentRow(doc, onFavorite = { vm.favorite(doc) }, onOpen = { reopen(doc) })
            HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant.copy(alpha=.45f))
        }
        item {
            Row(Modifier.fillMaxWidth().padding(top = if (compact) 0.dp else 4.dp).heightIn(min = if (compact) 32.dp else 34.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically) {
                Text("Favorites", fontSize = 16.sp, fontWeight = FontWeight.Bold)
                TextButton(onClick = { onLibrary("Favorites") }, modifier = Modifier.height(32.dp), contentPadding = PaddingValues(horizontal = 8.dp, vertical = 0.dp)) {
                    Text("See all", fontSize = 12.sp)
                }
            }
        }
        if (favorites.isEmpty()) item {
            Row(Modifier.fillMaxWidth().padding(vertical = if (compact) 2.dp else 8.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Default.StarBorder, null,
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.size(17.dp))
                Spacer(Modifier.width(8.dp))
                Text("Star documents for quick access",
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    fontSize = 12.sp)
            }
        }
        items(favorites, key = { "favorite:" + it.uri }) { doc ->
            DocumentRow(doc, onFavorite = { vm.favorite(doc) }, onOpen = { reopen(doc) })
            HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant.copy(alpha=.45f))
        }
    }
}

@Composable
fun ReaderScreen(vm: MainViewModel, onBack: () -> Unit,
                 onShare: () -> Unit, onPrint: () -> Unit, onOrganize: () -> Unit,
                 onSign: (Int) -> Unit = {}, onStamp: (Int) -> Unit = {}, onProtect: () -> Unit = {},
                 readingMode: Boolean = false, onDocumentView: () -> Unit = {}) {
    val doc = vm.current ?: return
    val session = vm.pdf ?: return
    val context = LocalContext.current
    val readingPrefs = remember { context.getSharedPreferences("pdf-reading", android.content.Context.MODE_PRIVATE) }
    val bookmarkKey = remember(doc.uri) { "marks-" + java.security.MessageDigest.getInstance("SHA-256")
        .digest(doc.uri.toByteArray()).joinToString("") { "%02x".format(it) } }
    var bookmarks by remember(doc.uri) { mutableStateOf(readingPrefs.getString(bookmarkKey, "").orEmpty()
        .split(',').mapNotNull { it.toIntOrNull() }.filter { it in 0 until session.pageCount }.distinct()) }
    var bookmarksOpen by remember(doc.uri) { mutableStateOf(false) }
    fun saveBookmarks(values: List<Int>) { bookmarks = values.distinct().sorted(); readingPrefs.edit().putString(bookmarkKey, bookmarks.joinToString(",")).apply() }
    val listState = rememberLazyListState(initialFirstVisibleItemIndex = doc.lastPage.coerceIn(0, session.pageCount - 1))
    val scope = rememberCoroutineScope()
    var goDialog by remember(doc.uri) { mutableStateOf(false) }
    var thumbDialog by remember(doc.uri) { mutableStateOf(false) }
    var searchDialog by remember(session) { mutableStateOf(false) }
    var pageText by remember { mutableStateOf("") }
    var query by remember(session) { mutableStateOf("") }
    var results by remember(session) { mutableStateOf(PdfSearchResult(emptyList())) }
    var selectedHit by remember(session) { mutableIntStateOf(-1) }
    val active = results.hits.getOrNull(selectedHit)
    var focusRequest by remember(session) { mutableStateOf<PdfHit?>(null) }
    fun clearSearch() {
        results = PdfSearchResult(emptyList())
        selectedHit = -1
        focusRequest = null
    }
    var toolsMenu by remember { mutableStateOf(false) }
    var shareMenu by remember(doc.uri) { mutableStateOf(false) }
    val pageTransforms = remember(session) { mutableMapOf<Int, MutableState<PdfPageTransform>>() }
    fun transformFor(page: Int) = pageTransforms.getOrPut(page) { mutableStateOf(PdfPageTransform()) }
    var singlePage by remember(session) { mutableStateOf(false) }
    var currentPage by remember(doc.uri) { mutableIntStateOf(doc.lastPage.coerceIn(0, session.pageCount - 1)) }
    LaunchedEffect(session, singlePage) {
        if (singlePage) return@LaunchedEffect
        snapshotFlow {
            val layout = listState.layoutInfo
            layout.visibleItemsInfo.maxByOrNull { item ->
                minOf(item.offset + item.size, layout.viewportEndOffset) - maxOf(item.offset, layout.viewportStartOffset)
            }?.index ?: listState.firstVisibleItemIndex
        }.distinctUntilChanged().collect { index ->
            currentPage = index
            vm.pageChanged(index)
        }
    }
    fun navigate(page: Int) {
        val target = page.coerceIn(0, session.pageCount - 1)
        currentPage = target; vm.pageChanged(target)
        if (!singlePage) scope.launch { listState.scrollToItem(target) }
    }
    fun selectHit(number: Int) {
        val hit = results.hits.getOrNull(number) ?: return
        selectedHit = number
        searchDialog = false
        val state = transformFor(hit.page)
        val scale = state.value.scale
        val box = hit.boxes.first()
        val limit = (scale - 1f) / 2f
        state.value = PdfPageTransform(scale, ((.5f - box.cx) * scale).coerceIn(-limit, limit),
            ((.5f - box.cy) * scale).coerceIn(-limit, limit))
        focusRequest = if (singlePage) null else hit
        navigate(hit.page)
    }
    // Only center once the real bitmap has replaced the loading placeholder.
    fun centerHit(hit: PdfHit, y: Float) {
        if (focusRequest !== hit) return
        focusRequest = null
        scope.launch {
            val layout = listState.layoutInfo
            val item = layout.visibleItemsInfo.firstOrNull { it.index == hit.page } ?: return@launch
            listState.scrollBy(item.offset + y - layout.viewportEndOffset * .42f)
        }
    }
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") }
            Column(Modifier.weight(1f)) {
                Text(doc.name, style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text("${currentPage + 1} / ${session.pageCount}" + if (readingMode) " · Book mode" else "", style = MaterialTheme.typography.labelSmall)
            }
            if (readingMode) IconButton(onClick = {
                saveBookmarks(if (currentPage in bookmarks) bookmarks - currentPage else bookmarks + currentPage)
            }) { Icon(if (currentPage in bookmarks) Icons.Default.Bookmark else Icons.Default.BookmarkBorder, "Bookmark page") }
            else IconButton(onClick = { vm.favorite(doc) }) { Icon(if (doc.favorite) Icons.Default.Star else Icons.Default.StarBorder, "Favorite") }
            Box {
                IconButton(onClick = { shareMenu = true }) { Icon(Icons.Default.Share, "Share options") }
                DropdownMenu(shareMenu, { shareMenu = false }) {
                    if (readingMode) {
                        DocumentActionItem("Bookmarks", Icons.Default.Bookmark, { shareMenu = false; bookmarksOpen = true })
                        DocumentActionItem("Document view", Icons.Default.Description, { shareMenu = false; onDocumentView() })
                    }
                    DocumentActionItem(if (singlePage) "Continuous scroll" else "Single page", Icons.Default.ChromeReaderMode, {
                        shareMenu = false
                        singlePage = !singlePage
                        if (!singlePage) scope.launch { listState.scrollToItem(currentPage) }
                    })
                    if (!doc.savedLocally) DocumentActionItem("Save to Library", Icons.Default.Download,
                        { shareMenu = false; vm.saveToLibrary(Uri.parse(doc.uri), doc, reveal = false) })
                    DocumentActionItem("Share file", Icons.Default.Share, { shareMenu = false; onShare() })
                    DocumentActionItem("Sign PDF", Icons.Default.Draw, { shareMenu = false; onSign(currentPage) })
                    DocumentActionItem("Share with password", Icons.Default.Lock, { shareMenu = false; onProtect() })
                }
            }
            IconButton(onClick = onPrint) { Icon(Icons.Default.Print, "Print") }
        }
        if (!readingMode) Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly, verticalAlignment = Alignment.CenterVertically) {
            TextButton(onClick = { thumbDialog = true }) { Icon(Icons.Default.GridView, null); Text("Pages") }
            TextButton(onClick = { searchDialog = true }) { Icon(Icons.Default.Search, null); Text("Find") }
            TextButton(onClick = { pageText = "${currentPage + 1}"; goDialog = true }) { Text("Go to") }
            Box {
                TextButton(onClick = { toolsMenu = true }) { Icon(Icons.Default.Build, null); Text("Tools") }
                DropdownMenu(toolsMenu, { toolsMenu = false }) {
                    DocumentActionItem("Organize pages", Icons.Default.Dashboard, { toolsMenu = false; onOrganize() })
                    DocumentActionItem("Sign PDF", Icons.Default.Draw, { toolsMenu = false; onSign(currentPage) })
                    DocumentActionItem("Stamp PDF", Icons.Default.Approval, { toolsMenu = false; onStamp(currentPage) })
                }
            }
        }
        HorizontalDivider()
        Box(Modifier.weight(1f).fillMaxWidth()) {
            if (singlePage) BoxWithConstraints(Modifier.fillMaxSize().padding(start = 8.dp, end = 8.dp, top = 8.dp, bottom = 72.dp),
                contentAlignment = Alignment.Center) {
                key(session, currentPage) {
                    ReaderPage(session, currentPage, transformFor(currentPage), results.byPage[currentPage].orEmpty(),
                        active, fitHeight = maxHeight.value)
                }
            } else LazyColumn(state = listState, modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(start = 8.dp, end = 8.dp, top = 8.dp, bottom = 76.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)) {
                items(session.pageCount, key = { it }) { index ->
                    ReaderPage(session, index, transformFor(index), results.byPage[index].orEmpty(), active,
                        focus = focusRequest?.takeIf { it.page == index }, onFocus = ::centerHit)
                }
            }
            if (!readingMode) {
                val bar = Modifier.align(Alignment.BottomCenter).padding(bottom = 10.dp)
                if (active == null) FloatingPageNavigation(currentPage, session.pageCount,
                    { navigate(currentPage - 1) }, { navigate(currentPage + 1) }, bar)
                else Surface(bar, shape = MaterialTheme.shapes.extraLarge, shadowElevation = 5.dp,
                    color = MaterialTheme.colorScheme.surfaceContainer) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        IconButton(onClick = { selectHit(selectedHit - 1) }, enabled = selectedHit > 0) {
                            Icon(Icons.Default.ChevronLeft, "Previous match")
                        }
                        Text("${selectedHit + 1} / ${results.hits.size}" + if (results.truncated) "+" else "",
                            style = MaterialTheme.typography.labelLarge)
                        IconButton(onClick = { selectHit(selectedHit + 1) }, enabled = selectedHit < results.hits.lastIndex) {
                            Icon(Icons.Default.ChevronRight, "Next match")
                        }
                        IconButton(onClick = { clearSearch() }) { Icon(Icons.Default.Close, "Clear highlights") }
                    }
                }
            }
        }
        if (readingMode) Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically) {
            TextButton(enabled = currentPage > 0, onClick = { navigate(currentPage - 1) }) {
                Icon(Icons.Default.ChevronLeft, null, Modifier.size(18.dp)); Text("Previous")
            }
            TextButton(onClick = { bookmarksOpen = true }) { DialogActionLabel("Bookmarks", Icons.Default.Bookmark) }
            TextButton(enabled = currentPage < session.pageCount - 1, onClick = { navigate(currentPage + 1) }) {
                Text("Next"); Icon(Icons.Default.ChevronRight, null, Modifier.size(18.dp))
            }
        }
    }
    if (bookmarksOpen) WReaderAlertDialog(onDismissRequest = { bookmarksOpen = false },
        title = { WReaderDialogTitle("Bookmarks") }, text = {
            Column {
                if (bookmarks.isEmpty()) Text("Tap the bookmark icon to save this page.")
                bookmarks.forEach { index -> Row(verticalAlignment = Alignment.CenterVertically) {
                    TextButton(onClick = { navigate(index); bookmarksOpen = false }, modifier = Modifier.weight(1f)) { Text("Page ${index + 1}") }
                    IconButton(onClick = { saveBookmarks(bookmarks - index) }) { Icon(Icons.Default.DeleteOutline, "Remove bookmark on page ${index + 1}") }
                } }
            }
        }, confirmButton = { TextButton(onClick = { bookmarksOpen = false }) { DialogActionLabel("Done", Icons.Default.Check) } })
    if (goDialog) WReaderAlertDialog(onDismissRequest = { goDialog = false }, title = { WReaderDialogTitle("Go to page") },
        text = { OutlinedTextField(pageText, { pageText = it }, label = { Text("1–${session.pageCount}") }, singleLine = true) },
        confirmButton = { TextButton(onClick = {
            pageText.toIntOrNull()?.let { if (it in 1..session.pageCount) navigate(it - 1) }
            goDialog = false
        }) { DialogActionLabel("Go", Icons.Default.ArrowForward) } }, dismissButton = { TextButton(onClick = { goDialog = false }) { DialogActionLabel("Cancel", Icons.Default.Close) } })
    if (searchDialog) {
        var running by remember(session) { mutableStateOf(false) }
        var feedback by remember(session) { mutableStateOf("") }
        // Leaving this dialog cancels the search, including on document replacement.
        LaunchedEffect(session, running) {
            if (!running) return@LaunchedEffect
            try {
                val found = session.findText(query)
                results = found
                if (found.hits.isEmpty()) feedback = "No matches found."
                else selectHit(0)
            } catch (cancel: kotlinx.coroutines.CancellationException) { throw cancel }
            catch (_: Exception) { feedback = "Text search couldn't finish for this PDF." }
            finally { running = false }
        }
        WReaderAlertDialog(onDismissRequest = { searchDialog = false }, title = { WReaderDialogTitle("Search PDF") },
            text = {
                Column {
                    OutlinedTextField(query, {
                        query = it
                        clearSearch()
                        feedback = ""
                    }, singleLine = true, enabled = !running, label = { Text("Search PDF") })
                    Spacer(Modifier.height(8.dp))
                    Text("Image-only scans cannot be searched without OCR.", style = MaterialTheme.typography.bodySmall)
                    if (running) LinearProgressIndicator(Modifier.fillMaxWidth())
                    if (feedback.isNotEmpty()) Text(feedback)
                    if (results.hits.isNotEmpty()) {
                        if (results.truncated) Text("Showing the first 10,000 matches. Try a longer search.")
                        LazyColumn(Modifier.heightIn(max = 240.dp)) {
                            items(results.hits.size) { i ->
                                TextButton(onClick = { selectHit(i) }) {
                                    Text("Match ${i + 1} · Page ${results.hits[i].page + 1}")
                                }
                            }
                        }
                    }
                }
            }, confirmButton = { TextButton(enabled = query.isNotBlank() && !running, onClick = {
                clearSearch()
                feedback = ""
                running = true
            }) { DialogActionLabel("Find", Icons.Default.Search) } },
            dismissButton = { TextButton(onClick = { searchDialog = false }) { DialogActionLabel("Close", Icons.Default.Close) } })
    }
    if (thumbDialog) WReaderAlertDialog(onDismissRequest = { thumbDialog = false }, title = { WReaderDialogTitle("Page thumbnails") },
        text = {
            LazyColumn(Modifier.heightIn(max = 400.dp)) {
                items(session.pageCount) { index ->
                    Row(Modifier.fillMaxWidth().clickable {
                        navigate(index); thumbDialog = false
                    }.padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                        PdfThumb(session, index)
                        Spacer(Modifier.width(12.dp)); Text("Page ${index + 1}")
                    }
                }
            }
        }, confirmButton = { TextButton(onClick = { thumbDialog = false }) { DialogActionLabel("Close", Icons.Default.Close) } })
}

private data class PdfViewport(val width: Int, val height: Int, val zoom: Float, val x: Float, val y: Float)

@Composable
private fun ReaderPage(session: PdfSession, index: Int, transformState: MutableState<PdfPageTransform>,
    hits: List<PdfHit>, active: PdfHit?, fitHeight: Float? = null,
    focus: PdfHit? = null, onFocus: (PdfHit, Float) -> Unit = { _, _ -> }) {
    val density = LocalDensity.current.density
    val targetPixels = (LocalConfiguration.current.screenWidthDp * density).toInt()
    val image by produceState<Bitmap?>(initialValue = null, session, index, targetPixels) {
        value = try { session.render(index, targetPixels) } catch (_: Exception) { null }
    }
    var bounds by remember(session, index) { mutableStateOf(IntSize.Zero) }
    var transform by transformState
    val scale = transform.scale
    val x = transform.offsetX * bounds.width
    val y = transform.offsetY * bounds.height
    var renderedSize by remember(session, index) { mutableStateOf(IntSize.Zero) }
    LaunchedEffect(focus, renderedSize) {
        if (focus != null && renderedSize.height > 0) {
            withFrameNanos { }
            onFocus(focus, ((focus.boxes.first().cy - .5f) * scale + .5f + transform.offsetY) * renderedSize.height)
        }
    }
    val viewport = PdfViewport(bounds.width, bounds.height, scale, x, y)
    val sharp by produceState<Pair<PdfViewport, Bitmap>?>(null, session, index, viewport) {
        if (viewport.width > 0 && viewport.height > 0 && scale > 1.01f) {
            delay(120) // Keep gestures responsive; replace the preview once the fingers settle.
            try { value = viewport to session.renderViewport(index, viewport.width, viewport.height, scale, x, y) }
            catch (cancel: kotlinx.coroutines.CancellationException) { throw cancel }
            catch (_: Exception) { value = null }
        } else value = null
    }
    val pageWidth = if (fitHeight != null && image != null)
        ((fitHeight - 24f).coerceAtLeast(1f) * image!!.width / image!!.height).dp else androidx.compose.ui.unit.Dp.Unspecified
    Column(if (pageWidth != androidx.compose.ui.unit.Dp.Unspecified) Modifier.widthIn(max = pageWidth).fillMaxWidth() else Modifier.fillMaxWidth(),
        horizontalAlignment = Alignment.CenterHorizontally) {
        Box(Modifier.fillMaxWidth().clipToBounds().onSizeChanged { bounds = it }
            .background(MaterialTheme.colorScheme.surfaceContainerLow)
            .pointerInput(session, index) {
                awaitEachGesture {
                    awaitFirstDown(requireUnconsumed = false)
                    var multiTouch = false
                    do {
                        val event = awaitPointerEvent(androidx.compose.ui.input.pointer.PointerEventPass.Initial)
                        if (event.changes.count { it.pressed } >= 2) multiTouch = true
                        if (multiTouch || transform.scale > 1f) {
                            val previous = transform
                            val focus = event.calculateCentroid(useCurrent = false)
                            if (focus != androidx.compose.ui.geometry.Offset.Unspecified &&
                                bounds.width > 0 && bounds.height > 0) {
                                val pan = event.calculatePan()
                                val next = previous.move(event.calculateZoom(),
                                    focus.x / bounds.width - 0.5f, focus.y / bounds.height - 0.5f,
                                    pan.x / bounds.width, pan.y / bounds.height)
                                val verticalDrag = kotlin.math.abs(pan.y) >= kotlin.math.abs(pan.x)
                                val handOffToList = !multiTouch && fitHeight == null && verticalDrag &&
                                    next.offsetY == previous.offsetY
                                if (!handOffToList) {
                                    transform = next
                                    if (multiTouch || next != previous)
                                        event.changes.forEach { if (it.pressed) it.consume() }
                                }
                            }
                        }
                    } while (event.changes.any { it.pressed })
                }
            }) {
            if (image == null) Box(Modifier.fillMaxWidth().height(300.dp), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(Modifier.size(24.dp))
            } else {
                Image(image!!.asImageBitmap(), "Page ${index + 1}", Modifier.fillMaxWidth().onSizeChanged { renderedSize = it }.graphicsLayer {
                    scaleX = scale; scaleY = scale; translationX = x; translationY = y
                }, contentScale = ContentScale.FillWidth)
                sharp?.takeIf { it.first == viewport }?.let { rendered ->
                    Image(rendered.second.asImageBitmap(), null, Modifier.matchParentSize(), contentScale = ContentScale.FillBounds)
                }
                // Draw above both render paths, using the same center-based scale and pan.
                if (hits.isNotEmpty()) Canvas(Modifier.matchParentSize()) {
                    for (hit in hits) for (rect in hit.boxes) {
                        val origin = Offset(((rect.left - .5f) * scale + .5f) * size.width + x,
                            ((rect.top - .5f) * scale + .5f) * size.height + y)
                        val extent = Size((rect.right - rect.left) * size.width * scale,
                            (rect.bottom - rect.top) * size.height * scale)
                        drawRect(if (hit === active) Color(0x88FF9100) else Color(0x70FFEB3B), origin, extent)
                        if (hit === active) drawRect(Color(0xDDC45700), origin, extent,
                            style = Stroke(width = 1.dp.toPx()))
                    }
                }
            }
        }
        Spacer(Modifier.height(3.dp))
        Text("${index + 1}", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun PdfThumb(session: PdfSession, index: Int) {
    val bitmap by produceState<Bitmap?>(null, session, index) {
        value = try { session.render(index, 136) } catch (_: Exception) { null }
    }
    if (bitmap != null) Image(bitmap!!.asImageBitmap(), "Page ${index + 1} preview", Modifier.width(70.dp).height(95.dp), contentScale = ContentScale.Fit)
    else Box(Modifier.width(70.dp).height(95.dp), contentAlignment = Alignment.Center) { Text("…") }
}

@Composable
private fun ToolChoice(icon: androidx.compose.ui.graphics.vector.ImageVector,
                       title: String, detail: String, color: Color, onClick: () -> Unit,
                       artwork: (@Composable () -> Unit)? = null) {
    Card(onClick = onClick, modifier = Modifier.fillMaxWidth(),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
        border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = if (compactLandscape()) 3.dp else 10.dp),
            verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(42.dp).clip(MaterialTheme.shapes.medium)
                .background(color.copy(alpha = 0.12f)), contentAlignment = Alignment.Center) {
                if (artwork != null) artwork() else Icon(icon, null, Modifier.size(23.dp), tint = color)
            }
            Spacer(Modifier.width(10.dp))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(title, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                Text(detail, fontSize = 11.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Icon(Icons.Default.ChevronRight, null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(18.dp))
        }
    }
}

@Composable
fun ToolsStartScreen(onChoosePdf: () -> Unit, onConvert: () -> Unit, onSign: () -> Unit = {}) {
    val context = LocalContext.current
    val scanPackage = "app.scancabinet.android"
    var showScanOffer by rememberSaveable { mutableStateOf(false) }
    if (showScanOffer) WReaderAlertDialog(
        onDismissRequest = { showScanOffer = false },
        title = { WReaderDialogTitle("Scan with ScanCabinet") },
        text = { Text("Get ScanCabinet to scan paper documents to PDF.") },
        confirmButton = {
            TextButton(onClick = {
                showScanOffer = false
                val listing = Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=$scanPackage"))
                try {
                    context.startActivity(Intent(listing).setPackage("com.android.vending"))
                } catch (_: ActivityNotFoundException) {
                    try {
                        context.startActivity(listing)
                    } catch (_: ActivityNotFoundException) {
                        android.widget.Toast.makeText(context, "No app available to open Google Play.", android.widget.Toast.LENGTH_LONG).show()
                    }
                }
            }) { Text("Get ScanCabinet") }
        },
        dismissButton = { TextButton(onClick = { showScanOffer = false }) { Text("Cancel") } }
    )
    val compact = compactLandscape()
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = if (compact) 2.dp else 12.dp),
        verticalArrangement = Arrangement.spacedBy(if (compact) 3.dp else 10.dp)) {
        ToolChoice(Icons.Default.PictureAsPdf, "Convert to PDF", "Documents, books or images · Save as PDF", BrandBlue, onConvert)
        ToolChoice(Icons.Default.CameraAlt, "Scan with ScanCabinet", "Scan paper documents to PDF", BrandBlue, onClick = {
            val scan = Intent(Intent.ACTION_VIEW).setClassName(scanPackage, "$scanPackage.MainActivity")
                .putExtra("shortcut", "scan")
            try {
                context.startActivity(scan)
            } catch (_: ActivityNotFoundException) {
                showScanOffer = true
            } catch (_: SecurityException) {
                showScanOffer = true
            }
        }, artwork = {
            Image(androidx.compose.ui.res.painterResource(com.blw.documentreader.R.drawable.scancabinet_logo),
                null, modifier = Modifier.size(36.dp).clip(MaterialTheme.shapes.small))
        })
        Text("PDF Tools", fontSize = 18.sp, fontWeight = FontWeight.Bold)
        Text("Edit pages. Keep your original unchanged.",
            fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        ToolChoice(Icons.Default.Draw, "Sign PDF", "Draw, place and reuse your signature", BrandBlue, onSign)
        ToolChoice(Icons.Default.PostAdd, "Add Pages", "Import pages from another PDF", PdfRed, onChoosePdf)
        ToolChoice(Icons.Default.ContentCut, "Extract Pages", "Save selected pages to a new PDF", BrandBlue, onChoosePdf)
        ToolChoice(Icons.Default.SwapVert, "Organize Pages", "Reorder, rotate or delete pages", Color(0xFF6B59D9), onChoosePdf)
    }
}

@Composable
fun ToolEditor(vm: MainViewModel, addPdf: () -> Unit, onSave: () -> Unit, onBack: () -> Unit,
               openOutput: (Uri) -> Unit, shareOutput: (Uri) -> Unit,
               initialAction: PdfLibraryAction? = null, onInitialActionHandled: () -> Unit = {}) {
    var showRange by rememberSaveable { mutableStateOf(false) }
    var rangeText by rememberSaveable { mutableStateOf("") }
    var warning by remember { mutableStateOf(false) }
    val selected = remember { mutableStateListOf<Int>() }
    val pages = vm.toolPages
    val singleIndex = selected.singleOrNull()
    LaunchedEffect(initialAction) {
        if (initialAction != null) {
            selected.clear()
            when (initialAction) {
                PdfLibraryAction.AddPages -> addPdf()
                PdfLibraryAction.ExtractPages -> { rangeText = ""; showRange = true }
                PdfLibraryAction.DeletePages -> vm.report("Select pages, then tap Delete. Save a new PDF when finished.")
                else -> Unit
            }
            onInitialActionHandled()
        }
    }
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") }
            Column(Modifier.weight(1f)) {
                Text("Organize Pages", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                Text("${pages.size} pages · New document", style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp),
            horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
            Text(vm.toolTitle, maxLines = 1, overflow = TextOverflow.Ellipsis,
                style = MaterialTheme.typography.labelMedium, modifier = Modifier.weight(1f))
            TextButton(onClick = { if (selected.size == pages.size) selected.clear()
                else { selected.clear(); selected.addAll(pages.indices.toList()) } }) {
                Text(if (selected.size == pages.size && pages.isNotEmpty()) "Clear selection" else "Select all")
            }
        }
        HorizontalDivider()
        LazyVerticalGrid(columns = GridCells.Fixed(3), modifier = Modifier.weight(1f),
            contentPadding = PaddingValues(8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            gridItemsIndexed(pages, key = { index, page -> "${page.file.path}_${page.originalIndex}_${index}" }) { index, page ->
                PdfPageTile(page, index, index in selected, onClick = {
                    if (index in selected) selected.remove(index) else selected.add(index)
                })
            }
        }
        HorizontalDivider()
        Row(Modifier.fillMaxWidth().padding(horizontal = 7.dp, vertical = 3.dp),
            horizontalArrangement = Arrangement.SpaceEvenly,
            verticalAlignment = Alignment.CenterVertically) {
            ToolAction(Icons.Default.AddBox, "Add", addPdf)
            ToolAction(Icons.Default.ContentCut, "Extract", {
                if (selected.isNotEmpty()) {
                    val copies = selected.sorted().mapNotNull { pages.getOrNull(it) }
                    if (copies.isNotEmpty()) {
                        pages.clear(); pages.addAll(copies); selected.clear()
                        vm.report("Selected pages kept. Save as a new PDF.")
                    }
                } else {
                    rangeText = ""; showRange = true
                }
            })
            ToolAction(Icons.Default.KeyboardArrowLeft, "Left", {
                singleIndex?.let { vm.swap(it, -1); selected.clear(); selected.add(it - 1) }
            }, enabled = singleIndex != null && singleIndex > 0)
            ToolAction(Icons.Default.KeyboardArrowRight, "Right", {
                singleIndex?.let { vm.swap(it, 1); selected.clear(); selected.add(it + 1) }
            }, enabled = singleIndex != null && singleIndex < pages.size - 1)
            ToolAction(Icons.Default.DeleteOutline, "Delete", {
                if (selected.size >= pages.size) vm.report("A PDF must contain at least one page.")
                else { selected.sortedDescending().forEach { vm.remove(it) }; selected.clear() }
            }, enabled = selected.isNotEmpty())
            ToolAction(Icons.Default.RotateRight, "Rotate", {
                selected.forEach { if (it in pages.indices) vm.rotate(it) }
            }, enabled = selected.isNotEmpty())
        }
        Button(onClick = { warning = true }, enabled = pages.isNotEmpty(),
            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 3.dp).height(44.dp),
            colors = ButtonDefaults.buttonColors(containerColor = BrandBlue)) {
            Icon(Icons.Default.SaveAlt, null, modifier = Modifier.size(19.dp))
            Spacer(Modifier.width(8.dp))
            Text("Save new PDF", fontSize = 13.sp)
        }
        vm.toolSaveResult?.let { uri ->
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center) {
                TextButton(onClick = { openOutput(uri) }) { Icon(Icons.Default.OpenInNew, null); Text("Open result") }
                TextButton(onClick = { shareOutput(uri) }) { Icon(Icons.Default.Share, null); Text("Share result") }
            }
        }
    }
    if (vm.sourceForSelection != null) {
        val source = vm.sourceForSelection!!
        val picked = remember(source.file.path) {
            mutableStateListOf<Int>().also { it.addAll(0 until source.count) }
        }
        var typedRange by remember(source.file.path) { mutableStateOf("") }
        WReaderAlertDialog(onDismissRequest = { vm.clearSelection() },
            title = { WReaderDialogTitle(if (vm.addSource) "Add pages from PDF" else "Choose starting pages") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text("${source.name} · ${source.count} pages", style = MaterialTheme.typography.bodySmall)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        TextButton(onClick = { picked.clear(); picked.addAll(0 until source.count) }) { Text("All") }
                        TextButton(onClick = { picked.clear() }) { DialogActionLabel("Clear", Icons.Default.Clear) }
                        Text("${picked.size} selected", style = MaterialTheme.typography.labelSmall)
                    }
                    LazyVerticalGrid(columns = GridCells.Fixed(3), modifier = Modifier.heightIn(max = 310.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        gridItemsIndexed((0 until source.count).toList()) { _, index ->
                            PdfPageTile(ToolPage(source.file, index), index, index in picked) {
                                if (index in picked) picked.remove(index) else picked.add(index)
                                typedRange = ""
                            }
                        }
                    }
                    OutlinedTextField(typedRange, { typedRange = it }, singleLine = true,
                        label = { Text("Or enter pages: 2, 5, 10-12") },
                        modifier = Modifier.fillMaxWidth())
                }
            },
            confirmButton = { TextButton(onClick = {
                if (typedRange.isBlank()) vm.addSelectedPages(picked.sorted()) else vm.addSelected(typedRange)
            }) { Text(if (vm.addSource) "Add pages" else "Continue") } },
            dismissButton = { TextButton(onClick = { vm.clearSelection() }) { DialogActionLabel("Cancel", Icons.Default.Close) } })
    }
    if (showRange) WReaderAlertDialog(onDismissRequest = { showRange = false }, title = { WReaderDialogTitle("Extract selected pages") },
        text = { Column {
            Text("Keep only these positions from the current page order.")
            OutlinedTextField(rangeText, { rangeText = it }, label = { Text("e.g. 2, 5, 10-12") })
        } }, confirmButton = { TextButton(onClick = {
            try {
                val indexes = com.blw.documentreader.pdf.parsePageSelection(rangeText, pages.size)
                val copies = indexes.map { pages[it] }
                pages.clear(); pages.addAll(copies)
                selected.clear(); showRange = false
            } catch (e: Exception) { vm.report(e.message ?: "Invalid page selection") }
        }) { DialogActionLabel("Keep pages", Icons.Default.ContentCut) } }, dismissButton = { TextButton(onClick = { showRange = false }) { DialogActionLabel("Cancel", Icons.Default.Close) } })
    if (warning) WReaderAlertDialog(onDismissRequest = { warning = false }, title = { WReaderDialogTitle("Save new PDF?") },
        text = { Text("The original files stay unchanged. Page changes can invalidate digital signatures and may discard form fields, bookmarks, annotations, tags, layers or attachments. This engine cannot guarantee their preservation. Continue only if that is acceptable.") },
        confirmButton = { TextButton(onClick = { warning = false; onSave() }) { DialogActionLabel("Continue", Icons.Default.ArrowForward) } },
        dismissButton = { TextButton(onClick = { warning = false }) { DialogActionLabel("Cancel", Icons.Default.Close) } })
}

@Composable
private fun ToolAction(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String,
                       onClick: () -> Unit, enabled: Boolean = true) {
    Column(
        modifier = Modifier.widthIn(min = 48.dp),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        IconButton(onClick = onClick, enabled = enabled, modifier = Modifier.size(44.dp)) {
            Icon(icon, contentDescription = label, modifier = Modifier.size(21.dp))
        }
        Text(label, fontSize = 10.sp, maxLines = 1,
            color = if (enabled) MaterialTheme.colorScheme.onSurface
                else MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun PdfPageTile(page: ToolPage, index: Int, selected: Boolean, onClick: () -> Unit) {
    val bmp by produceState<Bitmap?>(null, page.file.path, page.originalIndex) {
        value = try { thumbnail(page.file, page.originalIndex) } catch (_: Exception) { null }
    }
    Card(onClick = onClick, border = androidx.compose.foundation.BorderStroke(
        if (selected) 2.dp else 1.dp,
        if (selected) BrandBlue else MaterialTheme.colorScheme.outlineVariant),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
        Box(Modifier.fillMaxWidth().height(126.dp), contentAlignment = Alignment.Center) {
            if (bmp != null) Image(bmp!!.asImageBitmap(), "Page ${index + 1}",
                Modifier.fillMaxSize().padding(6.dp).graphicsLayer { rotationZ = page.rotation.toFloat() },
                contentScale = ContentScale.Fit)
            else Icon(Icons.Default.PictureAsPdf, null, tint = PdfRed)
            if (selected) Icon(Icons.Default.CheckCircle, "Selected", tint = BrandBlue,
                modifier = Modifier.align(Alignment.TopEnd).padding(5.dp))
        }
        Text("${index + 1}", modifier = Modifier.fillMaxWidth().padding(bottom = 7.dp),
            textAlign = androidx.compose.ui.text.style.TextAlign.Center,
            style = MaterialTheme.typography.labelSmall)
    }
}

@Composable
private fun SettingsAction(icon: androidx.compose.ui.graphics.vector.ImageVector,
                           title: String, onClick: () -> Unit) {
    val paired = compactLandscape() && LocalConfiguration.current.screenWidthDp >= 560 && LocalDensity.current.fontScale <= 1.3f
    Row(Modifier.fillMaxWidth(if (paired) .5f else 1f).heightIn(min = if (paired) 40.dp else 32.dp)
        .clip(androidx.compose.foundation.shape.RoundedCornerShape(9.dp))
        .clickable(onClick = onClick).padding(horizontal = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(icon, null, modifier = Modifier.size(18.dp),
            tint = MaterialTheme.colorScheme.primary)
        Text(title, fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurface,
            modifier = Modifier.weight(1f))
        Icon(Icons.Default.ChevronRight, null, modifier = Modifier.size(16.dp),
            tint = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
fun SettingsScreen(vm: MainViewModel, removeAds: () -> Unit, restore: () -> Unit,
                   price: String, adFree: Boolean, privacy: () -> Unit,
                   privacyOptions: () -> Unit, feedback: () -> Unit, checkUpdates: () -> Unit, rateApp: () -> Unit,
                   billingAvailable: Boolean = com.blw.documentreader.BuildConfig.BILLING_ENABLED,
                   purchaseBusy: Boolean = false, purchasePending: Boolean = false) {
    val context = LocalContext.current
    var retentionInput by rememberSaveable { mutableStateOf<String?>(null) }
    var clearDialog by remember { mutableStateOf(false) }
    var analytics by remember { mutableStateOf(Usage.enabled(context)) }
    var usageDialog by remember { mutableStateOf(false) }
    var usageError by remember { mutableStateOf(false) }
    if (usageDialog) WReaderAlertDialog(onDismissRequest = { usageDialog = false },
        title = { WReaderDialogTitle("Usage analytics") },
        text = { Column {
            Text("Help improve W Reader. Google Analytics for Firebase measures visits, return visits, file types opened, PDF exports, signatures, print requests, purchase steps and error codes. Google may process an app instance ID, device information, approximate region and app interactions.")
            Spacer(Modifier.height(8.dp))
            Text("We do not send file names, contents, search text or signatures. Purchase diagnostics exclude account and payment details. No sign-in is required. You can change this anytime. Ad choices are separate.")
            if (usageError) Text("Could not change analytics. Please retry.", color = MaterialTheme.colorScheme.error)
        } },
        confirmButton = { Button(onClick = {
            if (Usage.setEnabled(context, !analytics)) { analytics = !analytics; usageDialog = false }
            else usageError = true
        }) { Text(if (analytics) "Turn off" else "Turn on") } },
        dismissButton = { TextButton(onClick = { usageDialog = false }) { Text("Cancel") } })
    val compact = compactLandscape()
    val closedTest = !billingAvailable
    val priceLoading = price.contains("Loading", ignoreCase = true)
    val priceAvailable = !closedTest && !priceLoading && price.isNotBlank() &&
        !price.contains("unavailable", ignoreCase = true)
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp),
        verticalArrangement = Arrangement.Top) {
        Row(verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(9.dp)) {
            Icon(Icons.Default.Palette, null, modifier = Modifier.size(19.dp),
                tint = MaterialTheme.colorScheme.primary)
            Text("Appearance", fontSize = 15.sp, fontWeight = FontWeight.Bold)
        }
        SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
            listOf("System", "Light", "Dark").forEachIndexed { index, label ->
                SegmentedButton(selected = vm.appearance == label,
                    onClick = { vm.updateAppearance(label) },
                    shape = SegmentedButtonDefaults.itemShape(index, 3),
                    icon = { Icon(when (label) {
                        "Light" -> Icons.Default.LightMode
                        "Dark" -> Icons.Default.DarkMode
                        else -> Icons.Default.SettingsBrightness
                    }, null, Modifier.size(18.dp)) }) {
                    Text(label, fontSize = 12.sp)
                }
            }
        }
        HorizontalDivider()
        Row(Modifier.fillMaxWidth().heightIn(min = 44.dp),
            verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Default.BookmarkBorder, null, modifier = Modifier.size(20.dp),
                tint = MaterialTheme.colorScheme.primary)
            Spacer(Modifier.width(10.dp))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text("Remember reading position", fontSize = 13.sp,
                    fontWeight = FontWeight.Medium)
                Text("Continue where you stopped", fontSize = 11.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Switch(checked = vm.remember, onCheckedChange = vm::updateRemember)
        }
        HorizontalDivider()
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(if (compact) 0.dp else 1.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(9.dp)) {
                Icon(Icons.Default.Diamond, null, Modifier.size(19.dp), tint = Color(0xFFE5B530))
                Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
                    Text("Ads & purchase", fontSize = 15.sp, lineHeight = 19.sp, fontWeight = FontWeight.Bold)
                    if (!adFree) Text(if (!com.blw.documentreader.BuildConfig.MONETIZATION_ENABLED) "Closed test · Ads and purchases are disabled"
                        else "Remove banner ads for good",
                        fontSize = 11.sp, lineHeight = 15.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            if (closedTest) Text("Ad-free purchase available after testing", fontSize = 11.sp,
                modifier = Modifier.padding(start = 28.dp), color = MaterialTheme.colorScheme.onSurfaceVariant)
            else {
                val busy = !adFree && !purchasePending && (priceLoading || purchaseBusy)
                val enabled = !adFree && !purchasePending && !busy
                val subtitle = when {
                    adFree -> "Lifetime active"
                    purchasePending -> "Waiting for Google Play confirmation. No need to buy again."
                    purchaseBusy -> "Checking with Google Play…"
                    priceLoading -> "Checking Play Store price…"
                    priceAvailable -> "$price · One payment"
                    else -> "Tap Retry to check Google Play"
                }
                val action = when {
                    adFree -> "Active"
                    purchasePending -> "Pending"
                    busy -> "Checking…"
                    priceAvailable -> "Buy"
                    else -> "Retry"
                }
                val offer: @Composable () -> Unit = {
                    Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
                        Text("Ad-free Lifetime", fontSize = 14.sp, lineHeight = 18.sp, fontWeight = FontWeight.SemiBold)
                        Text(subtitle, fontSize = 11.sp, lineHeight = 15.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
                // The entire row is one accessible action. The visual button has no second click handler.
                val purchase: @Composable () -> Unit = {
                    val foreground = if (enabled) Color.White else MaterialTheme.colorScheme.onSurfaceVariant
                    Row(Modifier.heightIn(min = 48.dp)
                        .background(if (enabled) BrandBlue else MaterialTheme.colorScheme.surfaceVariant,
                            androidx.compose.foundation.shape.RoundedCornerShape(12.dp))
                        .padding(horizontal = 14.dp, vertical = 4.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        Icon(when {
                            adFree -> Icons.Default.CheckCircle
                            purchasePending || busy -> Icons.Default.Schedule
                            priceAvailable -> Icons.Default.Diamond
                            else -> Icons.Default.Refresh
                        }, null, tint = if (enabled && priceAvailable) Color(0xFFFFD768) else foreground,
                            modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(6.dp))
                        Text(action, color = foreground, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                    }
                }
                BoxWithConstraints(Modifier.fillMaxWidth()
                    .clickable(enabled = enabled, role = Role.Button, onClick = removeAds)
                    .padding(start = 28.dp)) {
                    if (maxWidth < 230.dp || LocalDensity.current.fontScale > 1.3f) {
                        Column(verticalArrangement = Arrangement.spacedBy(3.dp)) { offer(); purchase() }
                    } else Row(verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(9.dp)) {
                        Box(Modifier.weight(1f)) { offer() }; purchase()
                    }
                }
                HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
                Row(Modifier.fillMaxWidth().heightIn(min = 36.dp).clickable(onClick = restore),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
                    Icon(Icons.Default.Restore, null, Modifier.size(19.dp), tint = MaterialTheme.colorScheme.primary)
                    Text("Restore Purchase", fontSize = 13.sp, modifier = Modifier.weight(1f))
                    Icon(Icons.Default.ChevronRight, null, Modifier.size(16.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
        HorizontalDivider()
        Row(verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(9.dp)) {
            Icon(Icons.Default.Tune, null, modifier = Modifier.size(19.dp),
                tint = MaterialTheme.colorScheme.primary)
            Text("Data & help", fontSize = 15.sp, fontWeight = FontWeight.Bold)
        }
        val duration = if (vm.recentDays == 1) "1 day" else "${vm.recentDays} days"
        FlowRow(Modifier.fillMaxWidth(), maxItemsInEachRow = 2) {
            SettingsAction(Icons.Default.Schedule, "Keep Recent files · $duration", {
                retentionInput = vm.recentDays.toString()
            })
            SettingsAction(Icons.Default.History, "Clear Recent History", { clearDialog = true })
            SettingsAction(Icons.Default.SystemUpdate, "Check for updates", checkUpdates)
            SettingsAction(Icons.Default.StarRate, "Rate app", rateApp)
            SettingsAction(Icons.Default.Share, "Share app", {
                val share = Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_SUBJECT, "W Reader")
                    putExtra(Intent.EXTRA_TEXT, "W Reader · https://play.google.com/store/apps/details?id=com.blw.wreader")
                }
                try {
                    context.startActivity(Intent.createChooser(share, "Share W Reader"))
                } catch (_: ActivityNotFoundException) {
                    vm.report("No app is available to share the link.")
                }
            })
            SettingsAction(Icons.Default.HelpOutline, "Help & Feedback", feedback)
            SettingsAction(Icons.Default.Shield, "Privacy Policy", privacy)
            SettingsAction(Icons.Default.Analytics, "Usage analytics · " + if (analytics) "On" else "Off", { usageError = false; usageDialog = true })
            if (com.blw.documentreader.BuildConfig.MONETIZATION_ENABLED) SettingsAction(Icons.Default.Security, "Ad privacy options", privacyOptions)
        }
        HorizontalDivider()
        Text("W Reader ${com.blw.documentreader.BuildConfig.VERSION_NAME} · English", fontSize = 11.sp,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.align(Alignment.CenterHorizontally).padding(vertical = 4.dp))
    }
    retentionInput?.let { input ->
        val days = input.toIntOrNull()?.takeIf { it in DocumentEntry.RECENT_DAYS_RANGE }
        WReaderAlertDialog(onDismissRequest = { retentionInput = null },
            title = { WReaderDialogTitle("Keep Recent files") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Enter 1–30 days after the last time you open a file. Temporary copies expire with history. Save files to Library to keep them.")
                    OutlinedTextField(value = input, onValueChange = { retentionInput = it },
                        label = { Text("Days (1–30)") }, singleLine = true,
                        keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(
                            keyboardType = androidx.compose.ui.text.input.KeyboardType.Number))
                }
            },
            confirmButton = {
                TextButton(enabled = days != null, onClick = {
                    days?.let(vm::updateRecentDays)
                    retentionInput = null
                }) { Text("Save") }
            },
            dismissButton = { TextButton(onClick = { retentionInput = null }) { Text("Cancel") } })
    }
    if (clearDialog) WReaderAlertDialog(onDismissRequest = { clearDialog = false },
        title = { WReaderDialogTitle("Clear recent history?") },
        text = { Text("This clears history and removes temporary attachment copies. Save attachments to Library first if you need them. Originals and saved files are kept.") },
        confirmButton = { TextButton(onClick = { vm.clearRecent(); clearDialog = false }) { DialogActionLabel("Clear", Icons.Default.Clear) } },
        dismissButton = { TextButton(onClick = { clearDialog = false }) { DialogActionLabel("Cancel", Icons.Default.Close) } })
}
