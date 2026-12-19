package com.blw.documentreader.pdf

import android.content.Context
import android.net.Uri
import android.os.Bundle
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.print.PrintAttributes
import android.print.PrintDocumentAdapter
import android.print.PrintDocumentInfo
import android.print.PrintManager
import android.print.PageRange
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

object PdfPrint {
    fun print(context: Context, uri: Uri, fileName: String, finished: () -> Unit = {}) {
        val manager = context.getSystemService(Context.PRINT_SERVICE) as PrintManager
        manager.print("W Reader - $fileName", object : PrintDocumentAdapter() {
            override fun onFinish() { finished() }
            override fun onLayout(oldAttributes: PrintAttributes?, newAttributes: PrintAttributes?,
                cancellationSignal: CancellationSignal, callback: LayoutResultCallback, extras: Bundle?) {
                if (cancellationSignal.isCanceled) { callback.onLayoutCancelled(); return }
                callback.onLayoutFinished(PrintDocumentInfo.Builder(fileName)
                    .setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT).build(), true)
            }
            override fun onWrite(pages: Array<out PageRange>, destination: ParcelFileDescriptor,
                cancellationSignal: CancellationSignal, callback: WriteResultCallback) {
                // The framework invokes onWrite on the main thread. Close both
                // streams on IO before reporting exactly one result on main.
                CoroutineScope(Dispatchers.Main).launch {
                    val success = withContext(Dispatchers.IO) {
                        try {
                            ParcelFileDescriptor.AutoCloseOutputStream(destination).use { output ->
                                cancellationSignal.throwIfCanceled()
                                context.contentResolver.openInputStream(uri)?.use { input ->
                                    val buffer = ByteArray(64 * 1024)
                                    while (true) {
                                        cancellationSignal.throwIfCanceled()
                                        val count = input.read(buffer)
                                        if (count < 0) break
                                        cancellationSignal.throwIfCanceled()
                                        output.write(buffer, 0, count)
                                    }
                                } ?: error("File permission expired")
                            }
                            true
                        } catch (_: Exception) { false }
                    }
                    when {
                        cancellationSignal.isCanceled -> callback.onWriteCancelled()
                        success -> callback.onWriteFinished(arrayOf(PageRange.ALL_PAGES))
                        else -> callback.onWriteFailed("Could not print this file. Check access and try again.")
                    }
                }
            }
        }, null)
        com.blw.documentreader.Usage.printRequested(context)
    }
}
