package link.moely.mobile

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.*
import android.net.Uri
import android.os.Build
import android.util.Log
import android.widget.RemoteViews
import android.widget.Toast
import org.json.JSONArray
import java.io.BufferedReader
import java.io.File
import java.io.FileOutputStream
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread
import kotlin.math.sqrt

class ColorCardWidgetProvider : AppWidgetProvider() {

    companion object {
        const val TAG = "ColorCardWidget"
        const val ACTION_COPY_COLOR = "link.moely.mobile.action.COPY_COLOR"
        const val EXTRA_COLOR_HEX = "extra_color_hex"

        private const val PREFS_NAME = "color_card_widget_prefs"
        private const val KEY_AUTHOR = "last_author"
        private const val KEY_IMAGE_ID = "last_image_id"
        private const val KEY_PALETTE = "last_palette"
        private const val THUMB_CACHE_FILE = "color_card_thumb.png"

        // Default anime harmonious color palette for fallback
        private val DEFAULT_PALETTE = listOf(
            "#FF7675", // Soft Coral
            "#74B9FF", // Sky Blue
            "#55EFC4", // Mint Green
            "#FDCB6E", // Warm Amber
            "#A29BFE"  // Lavender Purple
        )
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ACTION_COPY_COLOR) {
            val hex = intent.getStringExtra(EXTRA_COLOR_HEX)
            if (!hex.isNullOrEmpty()) {
                try {
                    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                    val clip = ClipData.newPlainText("Moely Color", hex)
                    clipboard.setPrimaryClip(clip)
                    Toast.makeText(context, "已复制色值: $hex", Toast.LENGTH_SHORT).show()
                    Log.i(TAG, "Copied color to clipboard: $hex")
                } catch (e: Exception) {
                    Log.e(TAG, "Failed to copy color to clipboard", e)
                }
            }
            return
        }
        super.onReceive(context, intent)
    }

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        Log.i(TAG, "onUpdate triggered for ${appWidgetIds.size} widgets: ${appWidgetIds.joinToString()}")
        if (appWidgetIds.isEmpty()) return

        val finishBroadcast = finishGoAsyncWithWatchdog(goAsync())
        val remaining = AtomicInteger(appWidgetIds.size)

        for (appWidgetId in appWidgetIds) {
            updateAppWidget(context, appWidgetManager, appWidgetId) {
                if (remaining.decrementAndGet() == 0) {
                    Log.i(TAG, "All color card widgets updated.")
                    finishBroadcast()
                }
            }
        }
    }

    private fun updateAppWidget(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        onComplete: () -> Unit
    ) {
        // 1. Immediately push cached snapshot or default placeholder so card is always visible
        renderInitialSnapshot(context, appWidgetManager, appWidgetId)

        // 2. Fetch fresh illustration & extract palette in background
        thread(name = "ColorCardUpdate_$appWidgetId") {
            try {
                if (tryUpdateFromNetwork(context, appWidgetManager, appWidgetId)) {
                    return@thread
                }

                // Offline fallback: read an existing cached image file without consuming DailyImage queue
                val offlineBmp = loadAnyExistingWidgetCacheBitmap(context)
                if (offlineBmp != null) {
                    try {
                        applyPaletteData(
                            context = context,
                            appWidgetManager = appWidgetManager,
                            appWidgetId = appWidgetId,
                            bitmap = offlineBmp,
                            author = "本地精选",
                            imageId = ""
                        )
                    } finally {
                        offlineBmp.recycle()
                    }
                }
            } catch (e: Exception) {
                Log.e(TAG, "Error updating color card widget", e)
            } finally {
                onComplete()
            }
        }
    }

    private fun renderInitialSnapshot(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int
    ) {
        val views = RemoteViews(context.packageName, R.layout.widget_color_card)
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val savedAuthor = prefs.getString(KEY_AUTHOR, null)
        val savedId = prefs.getString(KEY_IMAGE_ID, "") ?: ""
        val savedPalette = prefs.getString(KEY_PALETTE, null)
            ?.split(",")
            ?.filter { it.startsWith("#") }
            ?.takeIf { it.size >= 5 }
            ?: DEFAULT_PALETTE

        val thumbFile = File(context.filesDir, THUMB_CACHE_FILE)
        val cachedThumb = if (thumbFile.exists() && thumbFile.length() > 0) {
            BitmapFactory.decodeFile(thumbFile.absolutePath)
        } else {
            null
        }

        if (cachedThumb != null) {
            views.setImageViewBitmap(R.id.color_card_thumb, cachedThumb)
        } else {
            views.setImageViewResource(R.id.color_card_thumb, R.drawable.widget_color_thumb_placeholder)
        }

        views.setTextViewText(
            R.id.color_card_author,
            if (!savedAuthor.isNullOrEmpty()) "画师: $savedAuthor" else "画师: 同步中..."
        )
        bindOpenIntent(context, views, appWidgetId, savedId)
        renderSwatches(context, views, appWidgetId, savedPalette)
        appWidgetManager.updateAppWidget(appWidgetId, views)
    }

    private fun tryUpdateFromNetwork(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int
    ): Boolean {
        var conn: HttpURLConnection? = null
        try {
            Log.i(TAG, "Fetching image for color extraction from network index.json...")
            val url = URL("https://www.moely.link/index.json")
            conn = (url.openConnection() as HttpURLConnection).apply {
                connectTimeout = 3500
                readTimeout = 4500
                requestMethod = "GET"
                setRequestProperty("User-Agent", getUserAgent(context))
            }

            if (conn.responseCode != HttpURLConnection.HTTP_OK) {
                Log.w(TAG, "index.json returned HTTP ${conn.responseCode}")
                return false
            }

            val jsonStr = BufferedReader(InputStreamReader(conn.inputStream)).use { it.readText() }
            val jsonArray = JSONArray(jsonStr)
            if (jsonArray.length() == 0) return false

            val candidateIndices = (0 until jsonArray.length()).shuffled().take(3)
            for (idx in candidateIndices) {
                val item = jsonArray.getJSONObject(idx)
                val id = item.optString("id", "")
                val author = item.optString("user").ifEmpty { item.optString("author", "未知画师") }
                val imageUrl = item.optString("urls").ifEmpty { item.optString("url", "") }
                if (imageUrl.isEmpty()) continue

                val networkBitmap = downloadSampledBitmap(context, imageUrl, 320)
                if (networkBitmap != null) {
                    try {
                        applyPaletteData(
                            context = context,
                            appWidgetManager = appWidgetManager,
                            appWidgetId = appWidgetId,
                            bitmap = networkBitmap,
                            author = author,
                            imageId = id
                        )
                    } finally {
                        networkBitmap.recycle()
                    }
                    return true
                }
            }
        } catch (e: Exception) {
            Log.e(TAG, "Network update failed for ColorCardWidget", e)
        } finally {
            conn?.disconnect()
        }
        return false
    }

    private fun downloadSampledBitmap(context: Context, imageUrl: String, maxSize: Int): Bitmap? {
        var imgConn: HttpURLConnection? = null
        return try {
            imgConn = (URL(imageUrl).openConnection() as HttpURLConnection).apply {
                connectTimeout = 3500
                readTimeout = 4500
                setRequestProperty("User-Agent", getUserAgent(context))
                setRequestProperty("Accept", "image/webp,image/apng,image/*,*/*;q=0.8")
            }
            if (imgConn.responseCode != HttpURLConnection.HTTP_OK) return null
            val bytes = imgConn.inputStream.use { it.readBytes() }
            decodeSampledBitmapFromBytes(bytes, maxSize)
        } catch (e: Exception) {
            Log.w(TAG, "Failed downloading image $imageUrl: ${e.message}")
            null
        } finally {
            imgConn?.disconnect()
        }
    }

    private fun loadAnyExistingWidgetCacheBitmap(context: Context): Bitmap? {
        val cacheDir = File(context.filesDir, "widget_cache")
        if (!cacheDir.exists()) return null
        val files = cacheDir.listFiles { f -> f.isFile && f.length() > 0 } ?: return null
        val randomFile = files.randomOrNull() ?: return null
        return try {
            val bytes = randomFile.readBytes()
            decodeSampledBitmapFromBytes(bytes, 320)
        } catch (_: Exception) {
            null
        }
    }

    private fun decodeSampledBitmapFromBytes(bytes: ByteArray, maxDim: Int): Bitmap? {
        val boundsOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, boundsOpts)
        var sampleSize = 1
        while (boundsOpts.outWidth / sampleSize > maxDim * 2 ||
            boundsOpts.outHeight / sampleSize > maxDim * 2
        ) {
            sampleSize *= 2
        }
        val decodeOpts = BitmapFactory.Options().apply {
            inSampleSize = sampleSize
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, decodeOpts)
    }

    private fun applyPaletteData(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        bitmap: Bitmap,
        author: String,
        imageId: String
    ) {
        val views = RemoteViews(context.packageName, R.layout.widget_color_card)

        // Set high-DPI rounded thumbnail
        val thumb = createRoundedBitmap(bitmap, 144, 144, 24f)
        views.setImageViewBitmap(R.id.color_card_thumb, thumb)
        views.setTextViewText(R.id.color_card_author, "画师: $author")

        bindOpenIntent(context, views, appWidgetId, imageId)

        // Extract 5 dominant colors
        val palette = extractColors(bitmap, 5)
        val hexList = if (palette.size >= 5) {
            palette.map { String.format("#%06X", (0xFFFFFF and it)) }
        } else {
            DEFAULT_PALETTE
        }

        renderSwatches(context, views, appWidgetId, hexList)
        saveSnapshot(context, thumb, author, imageId, hexList)

        appWidgetManager.updateAppWidget(appWidgetId, views)
        Log.i(TAG, "Updated ColorCardWidget id=$appWidgetId author=$author palette=$hexList")
    }

    private fun bindOpenIntent(
        context: Context,
        views: RemoteViews,
        appWidgetId: Int,
        imageId: String
    ) {
        val clickIntent = if (imageId.isNotEmpty()) {
            Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                data = Uri.parse("moely://img/$imageId")
            }
        } else {
            Intent(context, MainActivity::class.java)
        }
        val clickPI = PendingIntent.getActivity(
            context,
            appWidgetId * 10 + 1,
            clickIntent,
            pendingIntentFlags()
        )
        views.setOnClickPendingIntent(R.id.color_card_thumb, clickPI)
        views.setOnClickPendingIntent(R.id.color_card_header, clickPI)
    }

    private fun saveSnapshot(
        context: Context,
        thumb: Bitmap,
        author: String,
        imageId: String,
        hexList: List<String>
    ) {
        try {
            val thumbFile = File(context.filesDir, THUMB_CACHE_FILE)
            FileOutputStream(thumbFile).use { fos ->
                thumb.compress(Bitmap.CompressFormat.PNG, 95, fos)
            }
            context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
                .putString(KEY_AUTHOR, author)
                .putString(KEY_IMAGE_ID, imageId)
                .putString(KEY_PALETTE, hexList.joinToString(","))
                .apply()
        } catch (e: Exception) {
            Log.w(TAG, "Failed saving color card snapshot: ${e.message}")
        }
    }

    private fun renderSwatches(
        context: Context,
        views: RemoteViews,
        appWidgetId: Int,
        hexList: List<String>
    ) {
        val blockIds = intArrayOf(
            R.id.color_block_1,
            R.id.color_block_2,
            R.id.color_block_3,
            R.id.color_block_4,
            R.id.color_block_5
        )

        for (i in 0 until 5) {
            val hex = hexList.getOrElse(i) { DEFAULT_PALETTE[i] }
            val colorInt = Color.parseColor(hex)
            val swatchBitmap = createSwatchBitmap(colorInt, 120, 64, 12f)

            views.setImageViewBitmap(blockIds[i], swatchBitmap)

            val copyIntent = Intent(context, ColorCardWidgetProvider::class.java).apply {
                action = ACTION_COPY_COLOR
                putExtra(EXTRA_COLOR_HEX, hex)
            }
            val copyPI = PendingIntent.getBroadcast(
                context,
                appWidgetId * 100 + i,
                copyIntent,
                pendingIntentFlags()
            )
            views.setOnClickPendingIntent(blockIds[i], copyPI)
        }
    }

    private fun pendingIntentFlags(): Int {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
    }

    private fun createSwatchBitmap(color: Int, width: Int, height: Int, radiusPx: Float): Bitmap {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            style = Paint.Style.FILL
        }
        val rect = RectF(0f, 0f, width.toFloat(), height.toFloat())
        canvas.drawRoundRect(rect, radiusPx, radiusPx, paint)
        return bitmap
    }

    private fun createRoundedBitmap(src: Bitmap, width: Int, height: Int, cornerRadius: Float): Bitmap {
        // Center-crop square before scaling so non-square artworks don't squish
        val side = minOf(src.width, src.height)
        val xOffset = (src.width - side) / 2
        val yOffset = (src.height - side) / 2
        val cropped = Bitmap.createBitmap(src, xOffset, yOffset, side, side)
        val scaled = Bitmap.createScaledBitmap(cropped, width, height, true)
        if (cropped !== src && cropped !== scaled) {
            cropped.recycle()
        }

        val output = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(output)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        val rect = RectF(0f, 0f, width.toFloat(), height.toFloat())
        canvas.drawRoundRect(rect, cornerRadius, cornerRadius, paint)
        paint.xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC_IN)
        canvas.drawBitmap(scaled, 0f, 0f, paint)
        if (scaled !== src) {
            scaled.recycle()
        }
        return output
    }

    /**
     * Efficient, dependency-free color quantizer to extract distinct dominant colors from image.
     */
    private fun extractColors(bitmap: Bitmap, count: Int): List<Int> {
        val sampleSize = 48
        val scaled = Bitmap.createScaledBitmap(bitmap, sampleSize, sampleSize, false)
        val pixels = IntArray(sampleSize * sampleSize)
        scaled.getPixels(pixels, 0, sampleSize, 0, 0, sampleSize, sampleSize)
        if (scaled !== bitmap) {
            scaled.recycle()
        }

        // Count frequency of quantized colors (5 bits per channel)
        val colorCounts = mutableMapOf<Int, Int>()
        for (p in pixels) {
            val a = Color.alpha(p)
            if (a < 128) continue
            val r = (Color.red(p) shr 3) shl 3
            val g = (Color.green(p) shr 3) shl 3
            val b = (Color.blue(p) shr 3) shl 3
            // Exclude extreme white / extreme black
            val brightness = (r + g + b) / 3
            if (brightness < 20 || brightness > 240) continue

            val quantized = Color.rgb(r, g, b)
            colorCounts[quantized] = (colorCounts[quantized] ?: 0) + 1
        }

        // Sort by occurrence
        val sortedColors = colorCounts.entries.sortedByDescending { it.value }.map { it.key }

        // Pick distinct colors (distance threshold)
        val result = mutableListOf<Int>()
        for (color in sortedColors) {
            if (result.size >= count) break
            var isDistinct = true
            for (selected in result) {
                if (colorDistance(color, selected) < 45.0) {
                    isDistinct = false
                    break
                }
            }
            if (isDistinct) {
                result.add(color)
            }
        }

        // Fill remaining if needed
        var fillIndex = 0
        while (result.size < count && fillIndex < sortedColors.size) {
            val candidate = sortedColors[fillIndex]
            if (!result.contains(candidate)) {
                result.add(candidate)
            }
            fillIndex++
        }

        return result
    }

    private fun colorDistance(c1: Int, c2: Int): Double {
        val rDiff = Color.red(c1) - Color.red(c2)
        val gDiff = Color.green(c1) - Color.green(c2)
        val bDiff = Color.blue(c1) - Color.blue(c2)
        return sqrt((rDiff * rDiff + gDiff * gDiff + bDiff * bDiff).toDouble())
    }
}
