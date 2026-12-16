package com.yameentraders.smmartadmin

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Matrix
import android.graphics.Rect
import android.graphics.pdf.PdfRenderer
import android.os.Build
import android.os.ParcelFileDescriptor
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import print.Print
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val channelName = "com.smmart.admin/tvs_printer"
    private val printerExecutor = Executors.newSingleThreadExecutor()
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingPermissionAction: (() -> Unit)? = null
    private val bluetoothPermissionRequest = 7104

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getPairedDevices" -> withBluetoothPermission(result) {
                        runCatching { getPairedDevices() }
                            .onSuccess { result.success(it) }
                            .onFailure { result.error("BLUETOOTH_ERROR", it.message, null) }
                    }
                    "connectPrinter" -> {
                        val address = call.argument<String>("address")
                        if (address.isNullOrBlank()) {
                            result.error("INVALID_ADDRESS", "Printer Bluetooth address is missing.", null)
                        } else {
                            withBluetoothPermission(result) { connectPrinter(address, result) }
                        }
                    }
                    "isConnected" -> printerExecutor.execute {
                        val opened = isPrinterOpenedSafely()
                        Log.d("TVSPrinter", "Connection status requested: $opened")
                        runOnUiThread { result.success(opened) }
                    }
                    "openBluetoothSettings" -> {
                        startActivity(android.content.Intent(android.provider.Settings.ACTION_BLUETOOTH_SETTINGS))
                        result.success(true)
                    }
                    "disconnectPrinter" -> disconnectPrinter(result)
                    "printPdf" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null || bytes.isEmpty()) {
                            result.error("EMPTY_PDF", "The receipt PDF is empty.", null)
                        } else {
                            printPdf(bytes, result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun withBluetoothPermission(result: MethodChannel.Result, action: () -> Unit) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            action()
            return
        }

        val requiredPermissions = arrayOf(
            Manifest.permission.BLUETOOTH_CONNECT,
            Manifest.permission.BLUETOOTH_SCAN
        )
        val missingPermissions = requiredPermissions.filter {
            checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED
        }
        if (missingPermissions.isEmpty()) {
            action()
            return
        }
        if (pendingPermissionResult != null) {
            result.error("PERMISSION_PENDING", "Bluetooth permission request is already in progress.", null)
            return
        }
        pendingPermissionResult = result
        pendingPermissionAction = action
        requestPermissions(missingPermissions.toTypedArray(), bluetoothPermissionRequest)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != bluetoothPermissionRequest) return
        val result = pendingPermissionResult
        val action = pendingPermissionAction
        pendingPermissionResult = null
        pendingPermissionAction = null
        val allGranted = permissions.isNotEmpty() &&
            permissions.indices.all { index ->
                grantResults.getOrNull(index) == PackageManager.PERMISSION_GRANTED
            }
        if (allGranted) {
            action?.invoke()
        } else {
            result?.error("BLUETOOTH_PERMISSION_DENIED", "Allow Nearby devices permission to use the TVS printer.", null)
        }
    }

    private fun isPrinterOpenedSafely(): Boolean {
        return try {
            Print.IsOpened()
        } catch (error: Throwable) {
            Log.w("TVSPrinter", "Print.IsOpened() failed; treating printer as disconnected", error)
            false
        }
    }

    private fun getPairedDevices(): List<Map<String, String>> {
        val adapter = BluetoothAdapter.getDefaultAdapter()
            ?: throw IllegalStateException("This Android device does not support Bluetooth.")
        if (!adapter.isEnabled) throw IllegalStateException("Turn on Bluetooth to find the paired TVS printer.")
        return adapter.bondedDevices
            .map { device ->
                mapOf("name" to (device.name ?: "Bluetooth device"), "address" to device.address)
            }
            .sortedBy { it["name"]?.lowercase() }
    }

    private fun connectPrinter(address: String, result: MethodChannel.Result) {
        printerExecutor.execute {
            try {
                val adapter = BluetoothAdapter.getDefaultAdapter()
                    ?: throw IllegalStateException("This Android device does not support Bluetooth.")
                if (!adapter.isEnabled) throw IllegalStateException("Turn on Bluetooth before connecting.")
                val device = adapter.getRemoteDevice(address)
                Log.i("TVSPrinter", "Connecting to paired printer ${device.address}")
                val status = Print.PortOpen(applicationContext, "Bluetooth,${device.address}")
                Log.i("TVSPrinter", "TVS PortOpen returned status $status")
                if (status == 0) {
                    runOnUiThread { result.success(true) }
                } else {
                    runOnUiThread {
                        result.error("PRINTER_CONNECTION_FAILED", "TVS SDK could not connect to ${device.name ?: device.address} (code $status).", status)
                    }
                }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error("PRINTER_CONNECTION_FAILED", error.message ?: "Could not connect to the TVS printer.", null)
                }
            }
        }
    }

    private fun disconnectPrinter(result: MethodChannel.Result) {
        printerExecutor.execute {
            try {
                val closed = if (isPrinterOpenedSafely()) Print.PortClose() else true
                runOnUiThread { result.success(closed) }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error("PRINTER_DISCONNECT_FAILED", error.message ?: "Could not disconnect the TVS printer.", null)
                }
            }
        }
    }

    private fun printPdf(pdfBytes: ByteArray, result: MethodChannel.Result) {
        printerExecutor.execute {
            val pdfFile = File(cacheDir, "tvs_receipt_${System.currentTimeMillis()}.pdf")
            try {
                if (!isPrinterOpenedSafely()) throw IllegalStateException("TVS printer is not connected. Reconnect the paired printer and try again.")
                Log.i("TVSPrinter", "Starting PDF print; ${pdfBytes.size} bytes")
                FileOutputStream(pdfFile).use { it.write(pdfBytes) }
                val descriptor = ParcelFileDescriptor.open(pdfFile, ParcelFileDescriptor.MODE_READ_ONLY)
                descriptor.use { pfd ->
                    PdfRenderer(pfd).use { renderer ->
                        if (renderer.pageCount == 0) throw IllegalArgumentException("The receipt PDF has no pages.")
                        Log.i("TVSPrinter", "PDF opened; page count ${renderer.pageCount}")
                        for (pageIndex in 0 until renderer.pageCount) {
                            renderer.openPage(pageIndex).use { page -> printPdfPageInStrips(page) }
                        }
                    }
                }
                // Send a one-line feed after the final bitmap as an ordered printer command.
                // The ESC SDK documents PrintBitmap as successful when data is sent, not
                // when the paper has physically finished printing. Feeding before cutting
                // keeps the cut command behind the final bitmap in the printer command stream.
                val feedStatus = Print.PrintAndFeedNLine(1)
                if (feedStatus == -1) {
                    throw IllegalStateException("Receipt data was sent, but the printer could not feed the final blank line (code $feedStatus).")
                }
                Log.i("TVSPrinter", "Final receipt feed sent; requesting partial cut")
                val cutStatus = Print.CutPaper(Print.PARTIAL_CUT.toInt())
                if (cutStatus == -1) {
                    throw IllegalStateException("Receipt printed, but the printer could not cut the paper (code $cutStatus).")
                }
                runOnUiThread { result.success(true) }
            } catch (error: Exception) {
                Log.e("TVSPrinter", "Native PDF printing failed", error)
                runOnUiThread {
                    result.error("PRINTER_PRINT_FAILED", error.message ?: "Could not print the receipt.", null)
                }
            } finally {
                pdfFile.delete()
            }
        }
    }

    private fun printPdfPageInStrips(page: PdfRenderer.Page) {
        // Scan the whole page first, then print only through the final receipt
        // content plus one short blank line. Never stop at the first inked strip:
        // later strips may contain the QR code or footer.
        val targetWidth = 576
        val scale = targetWidth.toFloat() / page.width.toFloat()
        val totalHeight = (page.height * scale).toInt().coerceAtLeast(1)
        val stripHeight = 1024
        var lastContentRow = -1
        var scanTop = 0

        // Pass 1: inspect every strip and retain the lowest non-white pixel
        // found anywhere on the page.
        while (scanTop < totalHeight) {
            val currentHeight = minOf(stripHeight, totalHeight - scanTop)
            val bitmap = renderPdfStrip(
                page = page,
                targetWidth = targetWidth,
                scale = scale,
                top = scanTop,
                height = currentHeight
            )
            try {
                for (y in currentHeight - 1 downTo 0) {
                    var hasInk = false
                    for (x in 0 until targetWidth) {
                        val pixel = bitmap.getPixel(x, y)
                        if (
                            android.graphics.Color.red(pixel) < 250 ||
                            android.graphics.Color.green(pixel) < 250 ||
                            android.graphics.Color.blue(pixel) < 250
                        ) {
                            hasInk = true
                            break
                        }
                    }
                    if (hasInk) {
                        lastContentRow = maxOf(lastContentRow, scanTop + y)
                        break
                    }
                }
            } finally {
                bitmap.recycle()
            }
            // Deliberately scan all strips; do not break after finding ink.
            scanTop += currentHeight
        }

        // Print through the final non-white row only. The one blank line is fed
        // separately after all bitmap strips, immediately before the paper cut.
        // This avoids relying on a pixel-padding estimate for the footer spacing.
        val contentEnd = (lastContentRow + 1).coerceIn(1, totalHeight)
        Log.i(
            "TVSPrinter",
            "Receipt final content row=$lastContentRow; printing $contentEnd/$totalHeight rows"
        )

        // Pass 2: print the complete receipt through its final content row.
        var top = 0
        while (top < contentEnd) {
            val currentHeight = minOf(stripHeight, contentEnd - top)
            val bitmap = renderPdfStrip(
                page = page,
                targetWidth = targetWidth,
                scale = scale,
                top = top,
                height = currentHeight
            )
            try {
                val printStatus = Print.PrintBitmap(bitmap, 0, 0)
                if (printStatus < 0) {
                    throw IllegalStateException(
                        "TVS SDK failed while printing receipt data (code $printStatus)."
                    )
                }
            } finally {
                bitmap.recycle()
            }
            top += currentHeight
        }
    }

    private fun renderPdfStrip(
        page: PdfRenderer.Page,
        targetWidth: Int,
        scale: Float,
        top: Int,
        height: Int
    ): Bitmap {
        val bitmap = Bitmap.createBitmap(
            targetWidth,
            height,
            Bitmap.Config.ARGB_8888
        )
        bitmap.eraseColor(android.graphics.Color.WHITE)
        val matrix = Matrix().apply {
            setScale(scale, scale)
            postTranslate(0f, -top.toFloat())
        }
        page.render(
            bitmap,
            Rect(0, 0, targetWidth, height),
            matrix,
            PdfRenderer.Page.RENDER_MODE_FOR_PRINT
        )
        return bitmap
    }

    override fun onDestroy() {
        printerExecutor.shutdown()
        if (isPrinterOpenedSafely()) {
            try { Print.PortClose() } catch (error: Exception) {
                Log.w("TVSPrinter", "Could not close printer during Activity destruction", error)
            }
        }
        super.onDestroy()
    }
}
