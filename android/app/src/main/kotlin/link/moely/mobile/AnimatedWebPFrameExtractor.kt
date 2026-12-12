package link.moely.mobile

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.util.Log
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.charset.StandardCharsets

/**
 * Extracts downsampled animation frames from bundled Animated WebP pet assets
 * so AppWidget RemoteViews can play smooth sprite animations inside a ViewFlipper
 * without violating Binder IPC transaction size limits.
 */
object AnimatedWebPFrameExtractor {

    private const val TAG = "MoelyWidget"
    private const val CACHE_DIR_NAME = "pet_widget_frames"
    private const val READY_MARKER = "v1.ready"
    private val cacheLock = Any()

    private data class AnmfChunk(
        val x: Int,
        val y: Int,
        val width: Int,
        val height: Int,
        val flags: Int,
        val subOffset: Int,
        val subLength: Int
    )

    fun extractWidgetFrames(
        context: Context,
        assetPath: String,
        maxFrames: Int = 8,
        targetSizePx: Int = 112
    ): List<Bitmap> {
        val normalizedPath = resolveAssetCandidates(assetPath).firstOrNull { assetExists(context, it) }
            ?: return emptyList()
        val cacheKey = normalizedPath
            .removePrefix("flutter_assets/")
            .replace(Regex("[^a-zA-Z0-9_]"), "_")
        val cacheDir = File(File(context.filesDir, CACHE_DIR_NAME), cacheKey)

        synchronized(cacheLock) {
            val cached = loadFromDiskCache(cacheDir)
            if (cached.isNotEmpty()) {
                return cached
            }

            val rawBytes = try {
                context.assets.open(normalizedPath).use { it.readBytes() }
            } catch (e: Exception) {
                Log.w(TAG, "[AnimatedWebPFrameExtractor] Failed reading asset $normalizedPath: ${e.message}")
                return emptyList()
            }

            val frames = if (normalizedPath.endsWith(".webp", ignoreCase = true)) {
                decodeAnimatedWebP(rawBytes, maxFrames, targetSizePx)
            } else {
                decodeSingleFallback(rawBytes, targetSizePx)
            }

            if (frames.isNotEmpty()) {
                saveToDiskCache(cacheDir, frames)
            }
            return frames
        }
    }

    private fun resolveAssetCandidates(assetPath: String): List<String> {
        val candidates = mutableListOf<String>()
        if (assetPath.isNotEmpty()) {
            if (!assetPath.startsWith("flutter_assets/")) {
                candidates.add("flutter_assets/$assetPath")
            }
            candidates.add(assetPath)
        }
        candidates.add("flutter_assets/assets/pet/capoo/play.webp")
        candidates.add("assets/pet/capoo/play.webp")
        return candidates
    }

    private fun assetExists(context: Context, path: String): Boolean {
        return try {
            context.assets.open(path).use { true }
        } catch (_: Exception) {
            false
        }
    }

    private fun loadFromDiskCache(cacheDir: File): List<Bitmap> {
        val marker = File(cacheDir, READY_MARKER)
        if (!marker.exists()) return emptyList()
        val files = cacheDir.listFiles { file ->
            file.isFile && file.name.startsWith("frame_") && file.name.endsWith(".png")
        }?.sortedBy { file ->
            file.name.removePrefix("frame_").removeSuffix(".png").toIntOrNull() ?: Int.MAX_VALUE
        } ?: return emptyList()

        if (files.isEmpty()) return emptyList()
        val bitmaps = mutableListOf<Bitmap>()
        for (file in files) {
            val bmp = BitmapFactory.decodeFile(file.absolutePath)
            if (bmp != null) {
                bitmaps.add(bmp)
            } else {
                bitmaps.forEach { it.recycle() }
                return emptyList()
            }
        }
        return bitmaps
    }

    private fun saveToDiskCache(cacheDir: File, frames: List<Bitmap>) {
        try {
            if (!cacheDir.exists()) {
                cacheDir.mkdirs()
            }
            val marker = File(cacheDir, READY_MARKER)
            if (marker.exists()) {
                marker.delete()
            }
            cacheDir.listFiles()?.forEach { file ->
                if (file.isFile && file.name.startsWith("frame_")) {
                    file.delete()
                }
            }
            frames.forEachIndexed { index, bitmap ->
                val outFile = File(cacheDir, "frame_$index.png")
                FileOutputStream(outFile).use { fos ->
                    bitmap.compress(Bitmap.CompressFormat.PNG, 100, fos)
                }
            }
            marker.writeText("${frames.size}")
        } catch (e: Exception) {
            Log.w(TAG, "[AnimatedWebPFrameExtractor] Failed saving cache to ${cacheDir.absolutePath}: ${e.message}")
        }
    }

    private fun decodeSingleFallback(rawBytes: ByteArray, targetSizePx: Int): List<Bitmap> {
        val opts = BitmapFactory.Options().apply { inPreferredConfig = Bitmap.Config.ARGB_8888 }
        val bmp = BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, opts) ?: return emptyList()
        val scaled = scaleToFit(bmp, targetSizePx)
        if (scaled !== bmp) {
            bmp.recycle()
        }
        return listOf(scaled)
    }

    private fun decodeAnimatedWebP(
        data: ByteArray,
        maxFrames: Int,
        targetSizePx: Int
    ): List<Bitmap> {
        if (data.size < 12) return emptyList()
        val buffer = ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN)
        val riffTag = buffer.readTag()
        buffer.int // file size
        val webpTag = buffer.readTag()
        if (riffTag != "RIFF" || webpTag != "WEBP") {
            return decodeSingleFallback(data, targetSizePx)
        }

        var canvasWidth = 0
        var canvasHeight = 0
        val anmfChunks = mutableListOf<AnmfChunk>()

        while (buffer.remaining() >= 8) {
            val tag = buffer.readTag()
            val chunkSize = buffer.int
            if (chunkSize < 0) break
            val payloadStart = buffer.position()
            val paddedSize = if (chunkSize % 2 != 0) chunkSize + 1 else chunkSize
            if (payloadStart + chunkSize > data.size) break

            when (tag) {
                "VP8X" -> {
                    if (chunkSize >= 10) {
                        buffer.int // flags
                        canvasWidth = buffer.read24BitInt() + 1
                        canvasHeight = buffer.read24BitInt() + 1
                    }
                }
                "ANMF" -> {
                    if (chunkSize > 16) {
                        val frameX = buffer.read24BitInt() * 2
                        val frameY = buffer.read24BitInt() * 2
                        val frameW = buffer.read24BitInt() + 1
                        val frameH = buffer.read24BitInt() + 1
                        buffer.read24BitInt() // durationMs
                        val flags = buffer.get().toInt() and 0xFF
                        val subOffset = buffer.position()
                        val subLength = chunkSize - 16
                        anmfChunks.add(AnmfChunk(frameX, frameY, frameW, frameH, flags, subOffset, subLength))
                    }
                }
            }

            val nextPos = payloadStart + paddedSize
            if (nextPos > data.size) break
            buffer.position(nextPos)
        }

        if (anmfChunks.isEmpty() || canvasWidth <= 0 || canvasHeight <= 0) {
            return decodeSingleFallback(data, targetSizePx)
        }

        val totalFrames = anmfChunks.size
        val snapshotIndices = if (totalFrames <= maxFrames) {
            (0 until totalFrames).toSet()
        } else {
            (0 until maxFrames).map { (it * totalFrames) / maxFrames }.toSet()
        }
        val lastRequiredFrame = snapshotIndices.maxOrNull() ?: 0

        val resultFrames = mutableListOf<Bitmap>()
        val canvasBitmap = Bitmap.createBitmap(canvasWidth, canvasHeight, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(canvasBitmap)
        val srcPaint = Paint().apply {
            xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC)
            isFilterBitmap = false
        }
        val overPaint = Paint().apply {
            isFilterBitmap = false
        }
        val clearPaint = Paint().apply {
            xfermode = PorterDuffXfermode(PorterDuff.Mode.CLEAR)
        }
        val decodeOpts = BitmapFactory.Options().apply {
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }

        try {
            for (i in 0..lastRequiredFrame) {
                val frame = anmfChunks[i]
                val standaloneBytes = buildStandaloneWebP(
                    data = data,
                    subOffset = frame.subOffset,
                    subLength = frame.subLength,
                    width = frame.width,
                    height = frame.height
                )
                val frameBitmap = BitmapFactory.decodeByteArray(standaloneBytes, 0, standaloneBytes.size, decodeOpts)
                if (frameBitmap != null) {
                    val doNotBlend = (frame.flags and 0x02) != 0
                    canvas.drawBitmap(
                        frameBitmap,
                        frame.x.toFloat(),
                        frame.y.toFloat(),
                        if (doNotBlend) srcPaint else overPaint
                    )
                    frameBitmap.recycle()
                }

                if (i in snapshotIndices) {
                    resultFrames.add(scaleToFit(canvasBitmap, targetSizePx))
                }

                val disposeToBg = (frame.flags and 0x01) != 0
                if (disposeToBg) {
                    canvas.drawRect(
                        frame.x.toFloat(),
                        frame.y.toFloat(),
                        (frame.x + frame.width).toFloat(),
                        (frame.y + frame.height).toFloat(),
                        clearPaint
                    )
                }
            }
        } catch (e: Exception) {
            Log.w(TAG, "[AnimatedWebPFrameExtractor] Error compositing WebP frames: ${e.message}")
        } finally {
            canvasBitmap.recycle()
        }

        return if (resultFrames.isNotEmpty()) resultFrames else decodeSingleFallback(data, targetSizePx)
    }

    private fun buildStandaloneWebP(
        data: ByteArray,
        subOffset: Int,
        subLength: Int,
        width: Int,
        height: Int
    ): ByteArray {
        val hasAlphaChunk = containsSubChunk(data, subOffset, subLength, "ALPH")
        val paddedSubLen = if (subLength % 2 != 0) subLength + 1 else subLength
        val out = ByteArrayOutputStream(24 + paddedSubLen)

        out.write("RIFF".toByteArray(StandardCharsets.US_ASCII))
        val riffPayloadSize = if (hasAlphaChunk) {
            4 + 18 + paddedSubLen // WEBP + VP8X(18) + payload
        } else {
            4 + paddedSubLen // WEBP + payload
        }
        out.write(riffPayloadSize.toLEByteArray())
        out.write("WEBP".toByteArray(StandardCharsets.US_ASCII))

        if (hasAlphaChunk) {
            out.write("VP8X".toByteArray(StandardCharsets.US_ASCII))
            out.write(10.toLEByteArray())
            // Bit 4 (0x10) indicates Alpha channel presence in VP8X flags.
            out.write(byteArrayOf(0x10, 0x00, 0x00, 0x00))
            out.write((width - 1).toLE24BitArray())
            out.write((height - 1).toLE24BitArray())
        }

        out.write(data, subOffset, subLength)
        if (subLength % 2 != 0) {
            out.write(0)
        }
        return out.toByteArray()
    }

    private fun containsSubChunk(data: ByteArray, start: Int, length: Int, targetTag: String): Boolean {
        var pos = start
        val end = start + length
        while (pos + 8 <= end && pos + 8 <= data.size) {
            val tag = String(data, pos, 4, StandardCharsets.US_ASCII)
            if (tag == targetTag) return true
            val sz = ByteBuffer.wrap(data, pos + 4, 4).order(ByteOrder.LITTLE_ENDIAN).int
            if (sz < 0) break
            val padded = if (sz % 2 != 0) sz + 1 else sz
            pos += 8 + padded
        }
        return false
    }

    private fun scaleToFit(src: Bitmap, maxDim: Int): Bitmap {
        if (src.width <= 0 || src.height <= 0) return src
        val scale = minOf(maxDim.toFloat() / src.width, maxDim.toFloat() / src.height)
        val outW = maxOf(1, (src.width * scale).toInt())
        val outH = maxOf(1, (src.height * scale).toInt())
        return Bitmap.createScaledBitmap(src, outW, outH, true)
    }

    private fun ByteBuffer.readTag(): String {
        val bytes = ByteArray(4)
        get(bytes)
        return String(bytes, StandardCharsets.US_ASCII)
    }

    private fun ByteBuffer.read24BitInt(): Int {
        val b1 = get().toInt() and 0xFF
        val b2 = get().toInt() and 0xFF
        val b3 = get().toInt() and 0xFF
        return b1 or (b2 shl 8) or (b3 shl 16)
    }

    private fun Int.toLEByteArray(): ByteArray {
        return ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(this).array()
    }

    private fun Int.toLE24BitArray(): ByteArray {
        return byteArrayOf(
            (this and 0xFF).toByte(),
            ((this shr 8) and 0xFF).toByte(),
            ((this shr 16) and 0xFF).toByte()
        )
    }
}
