package link.moely.mobile

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.util.Log
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread

class GalleryWidgetProvider : AppWidgetProvider() {

    companion object {
        private const val TAG = "MoelyWidget"
        const val ACTION_PREV = "link.moely.mobile.action.GALLERY_PREV"
        const val ACTION_NEXT = "link.moely.mobile.action.GALLERY_NEXT"
        private const val MAX_BITMAP_DIM = 600

        private val requestSequences = ConcurrentHashMap<Int, AtomicInteger>()

        fun parseImageList(raw: String): List<String> {
            val trimmed = raw.trim()
            if (trimmed.isEmpty()) return emptyList()
            if (trimmed.startsWith("[")) {
                try {
                    val arr = JSONArray(trimmed)
                    val list = mutableListOf<String>()
                    for (i in 0 until arr.length()) {
                        val item = arr.optString(i, "").trim()
                        if (item.isNotEmpty()) list.add(item)
                    }
                    return list
                } catch (e: Exception) {
                    Log.w(TAG, "[GalleryWidgetProvider] Failed to parse JSON image list, fallback to comma split: ${e.message}")
                }
            }
            return trimmed.split(",").map { it.trim() }.filter { it.isNotEmpty() }
        }
    }

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        Log.i(TAG, "[GalleryWidgetProvider] onUpdate triggered. widgetIds count=${appWidgetIds.size}: ${appWidgetIds.joinToString()}")
        for (appWidgetId in appWidgetIds) {
            updateWidgetState(context, appWidgetManager, appWidgetId)
        }
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val editor = prefs.edit()
        for (appWidgetId in appWidgetIds) {
            editor.remove("flutter.gallery_images_$appWidgetId")
            editor.remove("flutter.gallery_title_$appWidgetId")
            editor.remove("flutter.gallery_scale_$appWidgetId")
            editor.remove("flutter.gallery_current_index_$appWidgetId")
            editor.remove("flutter.widget_custom_name_$appWidgetId")
            requestSequences.remove(appWidgetId)
        }
        editor.apply()
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        val action = intent.action
        if (action != ACTION_PREV && action != ACTION_NEXT) return

        val appWidgetManager = AppWidgetManager.getInstance(context)
        val appWidgetId = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        if (appWidgetId == AppWidgetManager.INVALID_APPWIDGET_ID) return

        if (!isPremiumUnlocked(context)) {
            updateWidgetState(context, appWidgetManager, appWidgetId)
            return
        }

        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val imagesList = getGalleryImages(context, appWidgetId)
        if (imagesList.isEmpty()) {
            updateWidgetState(context, appWidgetManager, appWidgetId)
            return
        }

        var currentIndex = prefs.getInt("flutter.gallery_current_index_$appWidgetId", 0)
        val pendingResult = goAsync()
        currentIndex = if (action == ACTION_PREV) {
            if (currentIndex - 1 < 0) imagesList.size - 1 else (currentIndex - 1) % imagesList.size
        } else {
            (currentIndex + 1) % imagesList.size
        }
        prefs.edit().putInt("flutter.gallery_current_index_$appWidgetId", currentIndex).apply()
        updateWidgetState(context, appWidgetManager, appWidgetId, pendingResult)
    }

    private fun updateWidgetState(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        pendingResult: BroadcastReceiver.PendingResult? = null
    ) {
        val isUnlocked = isPremiumUnlocked(context)
        val flag = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }

        if (!isUnlocked) {
            val views = RemoteViews(context.packageName, R.layout.widget_gallery)
            views.setViewVisibility(R.id.lock_overlay, View.VISIBLE)
            views.setViewVisibility(R.id.gallery_content, View.GONE)

            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                data = Uri.parse("moely://premium")
            }
            val pendingIntent = PendingIntent.getActivity(context, 20, launchIntent, flag)
            views.setOnClickPendingIntent(R.id.lock_overlay, pendingIntent)
            appWidgetManager.updateAppWidget(appWidgetId, views)
            pendingResult?.finish()
            return
        }

        val scale = getGalleryScale(context, appWidgetId)
        val imagesList = getGalleryImages(context, appWidgetId)
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val rawIndex = prefs.getInt("flutter.gallery_current_index_$appWidgetId", 0)
        val title = getGalleryTitle(context, appWidgetId)

        val configIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK
            data = Uri.parse("moely://widget/gallery/config?widgetId=$appWidgetId")
        }
        val configPI = PendingIntent.getActivity(context, appWidgetId * 10 + 3, configIntent, flag)

        var clickPI: PendingIntent? = null
        val safeIndex = if (imagesList.isNotEmpty()) ((rawIndex % imagesList.size) + imagesList.size) % imagesList.size else 0
        if (imagesList.isNotEmpty()) {
            val imageUrl = imagesList[safeIndex]
            val clickIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                data = Uri.parse("moely://widget/gallery/click?widgetId=$appWidgetId&image=${Uri.encode(imageUrl)}")
            }
            clickPI = PendingIntent.getActivity(context, appWidgetId * 10 + 4, clickIntent, flag)
        }

        val setupBaseViews = { rv: RemoteViews ->
            rv.setViewVisibility(R.id.lock_overlay, View.GONE)
            rv.setViewVisibility(R.id.gallery_content, View.VISIBLE)

            // Show/hide image view depending on scale setting (3 = FIT_CENTER, 6 = CENTER_CROP)
            if (scale == 3) {
                rv.setViewVisibility(R.id.gallery_image_fit, View.VISIBLE)
                rv.setViewVisibility(R.id.gallery_image_crop, View.GONE)
            } else {
                rv.setViewVisibility(R.id.gallery_image_crop, View.VISIBLE)
                rv.setViewVisibility(R.id.gallery_image_fit, View.GONE)
            }

            val navVisibility = if (imagesList.size > 1) View.VISIBLE else View.GONE
            rv.setViewVisibility(R.id.btn_prev, navVisibility)
            rv.setViewVisibility(R.id.btn_next, navVisibility)

            rv.setTextViewText(R.id.gallery_title, title)
            setupButtons(context, rv, appWidgetId)
            rv.setOnClickPendingIntent(R.id.gallery_title, configPI)

            val activeClickPI = clickPI ?: configPI
            rv.setOnClickPendingIntent(R.id.gallery_image_crop, activeClickPI)
            rv.setOnClickPendingIntent(R.id.gallery_image_fit, activeClickPI)
        }

        if (imagesList.isEmpty()) {
            val views = RemoteViews(context.packageName, R.layout.widget_gallery)
            setupBaseViews(views)
            views.setImageViewResource(R.id.gallery_image_crop, 0)
            views.setImageViewResource(R.id.gallery_image_fit, 0)
            views.setTextViewText(R.id.gallery_indicator, "无照片")
            appWidgetManager.updateAppWidget(appWidgetId, views)
            pendingResult?.finish()
            return
        }

        val imageUrl = imagesList[safeIndex]
        val indicatorText = "${safeIndex + 1}/${imagesList.size}"
        val seqCounter = requestSequences.getOrPut(appWidgetId) { AtomicInteger(0) }
        val requestToken = seqCounter.incrementAndGet()

        // Partially update indicator & title without clearing the existing image to avoid flicker
        val partialViews = RemoteViews(context.packageName, R.layout.widget_gallery)
        partialViews.setTextViewText(R.id.gallery_indicator, indicatorText)
        partialViews.setTextViewText(R.id.gallery_title, title)
        appWidgetManager.partiallyUpdateAppWidget(appWidgetId, partialViews)

        thread {
            try {
                val bitmap = if (imageUrl.startsWith("http://") || imageUrl.startsWith("https://")) {
                    decodeSampledBitmapFromUrl(context, imageUrl, MAX_BITMAP_DIM, MAX_BITMAP_DIM)
                } else {
                    decodeSampledBitmapFromFile(imageUrl, MAX_BITMAP_DIM, MAX_BITMAP_DIM)
                }

                // Discard stale result if a newer flip/update request was issued
                if (seqCounter.get() != requestToken) {
                    return@thread
                }

                val threadViews = RemoteViews(context.packageName, R.layout.widget_gallery)
                setupBaseViews(threadViews)

                val activeImageViewId = if (scale == 3) R.id.gallery_image_fit else R.id.gallery_image_crop
                val inactiveImageViewId = if (scale == 3) R.id.gallery_image_crop else R.id.gallery_image_fit
                threadViews.setImageViewResource(inactiveImageViewId, 0)

                if (bitmap != null) {
                    threadViews.setImageViewBitmap(activeImageViewId, bitmap)
                    threadViews.setTextViewText(R.id.gallery_indicator, indicatorText)
                } else {
                    Log.w(TAG, "[GalleryWidgetProvider] Failed to decode image: $imageUrl")
                    threadViews.setImageViewResource(activeImageViewId, 0)
                    threadViews.setTextViewText(R.id.gallery_indicator, "加载失败")
                }
                appWidgetManager.updateAppWidget(appWidgetId, threadViews)
            } catch (t: Throwable) {
                Log.e(TAG, "[GalleryWidgetProvider] Error updating widget $appWidgetId: ${t.message}", t)
                if (seqCounter.get() == requestToken) {
                    try {
                        val threadViews = RemoteViews(context.packageName, R.layout.widget_gallery)
                        setupBaseViews(threadViews)
                        threadViews.setTextViewText(R.id.gallery_indicator, "加载失败")
                        appWidgetManager.updateAppWidget(appWidgetId, threadViews)
                    } catch (ex: Throwable) {
                        ex.printStackTrace()
                    }
                }
            } finally {
                pendingResult?.finish()
            }
        }
    }

    private fun isPremiumUnlocked(context: Context): Boolean {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        return prefs.getBoolean("flutter.is_premium_unlocked", false)
    }

    private fun getGalleryImages(context: Context, appWidgetId: Int): List<String> {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val instanceKey = "flutter.gallery_images_$appWidgetId"
        if (prefs.contains(instanceKey)) {
            return parseImageList(prefs.getString(instanceKey, "") ?: "")
        }
        val globalKey = "flutter.gallery_images"
        if (prefs.contains(globalKey)) {
            return parseImageList(prefs.getString(globalKey, "") ?: "")
        }
        return emptyList()
    }

    private fun getGalleryTitle(context: Context, appWidgetId: Int): String {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        return prefs.getString("flutter.widget_custom_name_$appWidgetId", "")?.takeIf { it.isNotEmpty() }
            ?: prefs.getString("flutter.gallery_title_$appWidgetId", "")?.takeIf { it.isNotEmpty() }
            ?: prefs.getString("flutter.gallery_title", "")?.takeIf { it.isNotEmpty() }
            ?: "自定义画廊"
    }

    private fun getGalleryScale(context: Context, appWidgetId: Int): Int {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val specificScale = prefs.getInt("flutter.gallery_scale_$appWidgetId", -1)
        if (specificScale != -1) return specificScale
        return prefs.getInt("flutter.gallery_scale", 6)
    }

    private fun setupButtons(context: Context, views: RemoteViews, appWidgetId: Int) {
        val flag = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }

        val prevIntent = Intent(context, GalleryWidgetProvider::class.java).apply {
            action = ACTION_PREV
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
        }
        val prevPI = PendingIntent.getBroadcast(context, appWidgetId * 10 + 1, prevIntent, flag)
        views.setOnClickPendingIntent(R.id.btn_prev, prevPI)

        val nextIntent = Intent(context, GalleryWidgetProvider::class.java).apply {
            action = ACTION_NEXT
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
        }
        val nextPI = PendingIntent.getBroadcast(context, appWidgetId * 10 + 2, nextIntent, flag)
        views.setOnClickPendingIntent(R.id.btn_next, nextPI)
    }

    private fun decodeSampledBitmapFromFile(path: String, reqWidth: Int, reqHeight: Int): Bitmap? {
        return try {
            val file = File(path)
            if (!file.exists() || !file.isFile) return null

            val options = BitmapFactory.Options().apply {
                inJustDecodeBounds = true
            }
            BitmapFactory.decodeFile(path, options)
            if (options.outWidth <= 0 || options.outHeight <= 0) return null

            options.inSampleSize = calculateInSampleSize(options, reqWidth, reqHeight)
            options.inJustDecodeBounds = false
            options.inPreferredConfig = Bitmap.Config.RGB_565
            BitmapFactory.decodeFile(path, options)
        } catch (e: Throwable) {
            e.printStackTrace()
            null
        }
    }

    private fun decodeSampledBitmapFromUrl(context: Context, urlString: String, reqWidth: Int, reqHeight: Int): Bitmap? {
        val cacheDir = File(context.cacheDir, "gallery_widget_cache")
        if (!cacheDir.exists()) {
            cacheDir.mkdirs()
        }
        val cacheFile = File(cacheDir, "${sha256(urlString)}.img")
        if (cacheFile.exists() && cacheFile.length() > 0L) {
            val cachedBitmap = decodeSampledBitmapFromFile(cacheFile.absolutePath, reqWidth, reqHeight)
            if (cachedBitmap != null) {
                return cachedBitmap
            }
            cacheFile.delete()
        }

        var connection: HttpURLConnection? = null
        val tempFile = File(cacheDir, "${sha256(urlString)}.tmp")
        try {
            var url = URL(urlString)
            var redirectCount = 0
            val maxRedirects = 5

            while (redirectCount < maxRedirects) {
                connection = url.openConnection() as HttpURLConnection
                connection.connectTimeout = 8000
                connection.readTimeout = 8000
                connection.instanceFollowRedirects = true
                connection.setRequestProperty("User-Agent", getUserAgent(context))
                connection.setRequestProperty("Accept", "image/webp,image/apng,image/*,*/*;q=0.8")

                val status = connection.responseCode
                if (status == HttpURLConnection.HTTP_MOVED_TEMP ||
                    status == HttpURLConnection.HTTP_MOVED_PERM ||
                    status == 307 || status == 308
                ) {
                    var newUrl = connection.getHeaderField("Location")
                    if (newUrl != null) {
                        if (newUrl.startsWith("/")) {
                            newUrl = url.protocol + "://" + url.host + newUrl
                        }
                        url = URL(newUrl)
                        redirectCount++
                        connection.disconnect()
                        continue
                    }
                }
                if (status !in 200..299) {
                    Log.w(TAG, "[GalleryWidgetProvider] HTTP $status for $urlString")
                    connection.disconnect()
                    return null
                }
                break
            }

            val inputStream = connection?.inputStream ?: return null
            inputStream.use { input ->
                FileOutputStream(tempFile).use { output ->
                    input.copyTo(output)
                }
            }
            connection.disconnect()

            if (tempFile.exists() && tempFile.length() > 0L) {
                if (cacheFile.exists()) cacheFile.delete()
                tempFile.renameTo(cacheFile)
                return decodeSampledBitmapFromFile(cacheFile.absolutePath, reqWidth, reqHeight)
            }
            return null
        } catch (t: Throwable) {
            t.printStackTrace()
            connection?.disconnect()
            if (tempFile.exists()) tempFile.delete()
            return null
        }
    }

    private fun sha256(input: String): String {
        val bytes = MessageDigest.getInstance("SHA-256").digest(input.toByteArray(Charsets.UTF_8))
        return bytes.joinToString("") { "%02x".format(it) }
    }

    private fun calculateInSampleSize(options: BitmapFactory.Options, reqWidth: Int, reqHeight: Int): Int {
        val height = options.outHeight
        val width = options.outWidth
        var inSampleSize = 1

        if (height > reqHeight || width > reqWidth) {
            val halfHeight = height / 2
            val halfWidth = width / 2

            while (halfHeight / inSampleSize >= reqHeight && halfWidth / inSampleSize >= reqWidth) {
                inSampleSize *= 2
            }
        }
        return inSampleSize
    }
}
