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
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread
import kotlin.math.abs
import kotlin.math.sqrt

class ColorCardWidgetProvider : AppWidgetProvider() {

    companion object {
        const val TAG = "ColorCardWidget"
        const val ACTION_COPY_COLOR = "link.moely.mobile.action.COPY_COLOR"
        const val EXTRA_COLOR_HEX = "extra_color_hex"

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
        }
        super.onReceive(context, intent)
    }

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        Log.i(TAG, "onUpdate triggered for ${appWidgetIds.size} widgets: ${appWidgetIds.joinToString()}")
        if (appWidgetIds.isEmpty()) return

        val pendingResult = goAsync()
        val remaining = AtomicInteger(appWidgetIds.size)

        for (appWidgetId in appWidgetIds) {
            updateAppWidget(context, appWidgetManager, appWidgetId) {
                if (remaining.decrementAndGet() == 0) {
                    Log.i(TAG, "All color card widgets updated.")
                    pendingResult?.finish()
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
        val views = RemoteViews(context.packageName, R.layout.widget_color_card)

        // Set default intent to open app
        val defaultIntent = Intent(context, MainActivity::class.java)
        val defaultPI = PendingIntent.getActivity(
            context, appWidgetId * 10, defaultIntent,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT else PendingIntent.FLAG_UPDATE_CURRENT
        )
        views.setOnClickPendingIntent(R.id.color_card_thumb, defaultPI)

        // Render fallback default swatches first to avoid empty/black state
        renderSwatches(context, views, appWidgetId, DEFAULT_PALETTE)
        views.setTextViewText(R.id.color_card_author, "画师: 同步中...")
        appWidgetManager.updateAppWidget(appWidgetId, views)

        thread {
            try {
                // 1. Try local cached wallpaper first
                var cached = WidgetCacheManager.getAndPopCachedImage(context, isLandscape = true)
                if (cached == null) {
                    cached = WidgetCacheManager.getAndPopCachedImage(context, isLandscape = false)
                }

                if (cached != null) {
                    val bitmap = BitmapFactory.decodeFile(cached.localPath)
                    if (bitmap != null) {
                        applyPaletteData(context, appWidgetManager, appWidgetId, views, bitmap, cached.author, cached.id)
                        onComplete()
                        return@thread
                    }
                }

                // 2. Fetch from network index.json
                Log.i(TAG, "Fetching image for color extraction from network index.json...")
                val url = URL("https://www.moely.link/index.json")
                val conn = url.openConnection() as HttpURLConnection
                conn.connectTimeout = 8000
                conn.readTimeout = 8000
                conn.requestMethod = "GET"
                conn.setRequestProperty("User-Agent", getUserAgent(context))

                if (conn.responseCode == HttpURLConnection.HTTP_OK) {
                    val reader = BufferedReader(InputStreamReader(conn.inputStream))
                    val jsonStr = reader.readText()
                    reader.close()

                    val jsonArray = JSONArray(jsonStr)
                    if (jsonArray.length() > 0) {
                        val randomIndex = (0 until jsonArray.length()).random()
                        val item = jsonArray.getJSONObject(randomIndex)
                        val id = item.optString("id", "")
                        val author = item.optString("author", "未知画师")
                        val imageUrl = item.optString("url", "")

                        if (imageUrl.isNotEmpty()) {
                            val imgConn = URL(imageUrl).openConnection() as HttpURLConnection
                            imgConn.connectTimeout = 8000
                            imgConn.readTimeout = 8000
                            imgConn.setRequestProperty("User-Agent", getUserAgent(context))
                            val imgBytes = imgConn.inputStream.readBytes()
                            imgConn.inputStream.close()

                            val networkBitmap = BitmapFactory.decodeByteArray(imgBytes, 0, imgBytes.size)
                            if (networkBitmap != null) {
                                applyPaletteData(context, appWidgetManager, appWidgetId, views, networkBitmap, author, id)
                                onComplete()
                                return@thread
                            }
                        }
                    }
                }
            } catch (e: Exception) {
                Log.e(TAG, "Error updating color card widget", e)
            } finally {
                onComplete()
            }
        }
    }

    private fun applyPaletteData(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        views: RemoteViews,
        bitmap: Bitmap,
        author: String,
        imageId: String
    ) {
        // Set rounded thumbnail
        val thumb = createRoundedBitmap(bitmap, 48, 48, 8f)
        views.setImageViewBitmap(R.id.color_card_thumb, thumb)
        views.setTextViewText(R.id.color_card_author, "画师: $author")

        // Set thumbnail click deep link
        if (imageId.isNotEmpty()) {
            val clickIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                data = Uri.parse("moely://img/$imageId")
            }
            val clickPI = PendingIntent.getActivity(
                context, appWidgetId * 10 + 1, clickIntent,
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT else PendingIntent.FLAG_UPDATE_CURRENT
            )
            views.setOnClickPendingIntent(R.id.color_card_thumb, clickPI)
        }

        // Extract 5 dominant colors
        val palette = extractColors(bitmap, 5)
        val hexList = if (palette.size >= 5) {
            palette.map { String.format("#%06X", (0xFFFFFF and it)) }
        } else {
            DEFAULT_PALETTE
        }

        renderSwatches(context, views, appWidgetId, hexList)
        appWidgetManager.updateAppWidget(appWidgetId, views)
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
            val swatchBitmap = createSwatchBitmap(colorInt, 80, 50, 6f)

            views.setImageViewBitmap(blockIds[i], swatchBitmap)

            // Setup click to copy broadcast
            val copyIntent = Intent(context, ColorCardWidgetProvider::class.java).apply {
                action = ACTION_COPY_COLOR
                putExtra(EXTRA_COLOR_HEX, hex)
            }
            val copyPI = PendingIntent.getBroadcast(
                context,
                appWidgetId * 100 + i,
                copyIntent,
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT else PendingIntent.FLAG_UPDATE_CURRENT
            )
            views.setOnClickPendingIntent(blockIds[i], copyPI)
        }
    }

    private fun createSwatchBitmap(color: Int, width: Int, height: Int, radiusDp: Float): Bitmap {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            style = Paint.Style.FILL
        }
        val rect = RectF(0f, 0f, width.toFloat(), height.toFloat())
        canvas.drawRoundRect(rect, radiusDp, radiusDp, paint)
        return bitmap
    }

    private fun createRoundedBitmap(src: Bitmap, width: Int, height: Int, cornerRadius: Float): Bitmap {
        val scaled = Bitmap.createScaledBitmap(src, width, height, true)
        val output = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(output)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        val rect = RectF(0f, 0f, width.toFloat(), height.toFloat())
        canvas.drawRoundRect(rect, cornerRadius, cornerRadius, paint)
        paint.xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC_IN)
        canvas.drawBitmap(scaled, 0f, 0f, paint)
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
