package link.moely.mobile

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.view.View
import android.widget.RemoteViews

import android.util.Log

class PetWidgetProvider : AppWidgetProvider() {

    companion object {
        private const val TAG = "MoelyWidget"
    }

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        Log.i(TAG, "[PetWidgetProvider] onUpdate triggered. widgetIds count=${appWidgetIds.size}: ${appWidgetIds.joinToString()}")
        for (appWidgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_pet)
            val isUnlocked = isPremiumUnlocked(context)
            Log.i(TAG, "[PetWidgetProvider] widgetId=$appWidgetId, isUnlocked=$isUnlocked")

            if (!isUnlocked) {
                views.setViewVisibility(R.id.lock_overlay, View.VISIBLE)
                views.setViewVisibility(R.id.pet_content, View.GONE)
                
                // Click on lock redirects to Premium screen in main app
                val launchIntent = Intent(context, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK
                    data = Uri.parse("moely://premium")
                }
                val pendingIntent = PendingIntent.getActivity(
                    context, 10, launchIntent,
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT else PendingIntent.FLAG_UPDATE_CURRENT
                )
                views.setOnClickPendingIntent(R.id.lock_overlay, pendingIntent)
            } else {
                views.setViewVisibility(R.id.lock_overlay, View.GONE)
                views.setViewVisibility(R.id.pet_content, View.VISIBLE)
                setupKanbanWidget(context, views)
            }
            appWidgetManager.updateAppWidget(appWidgetId, views)
            Log.i(TAG, "[PetWidgetProvider] Updated widgetId=$appWidgetId")
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        val appWidgetManager = AppWidgetManager.getInstance(context)
        val thisWidget = ComponentName(context, PetWidgetProvider::class.java)
        val views = RemoteViews(context.packageName, R.layout.widget_pet)

        val isUnlocked = isPremiumUnlocked(context)
        if (!isUnlocked) {
            views.setViewVisibility(R.id.lock_overlay, View.VISIBLE)
            views.setViewVisibility(R.id.pet_content, View.GONE)
            
            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                data = Uri.parse("moely://premium")
            }
            val pendingIntent = PendingIntent.getActivity(
                context, 10, launchIntent,
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT else PendingIntent.FLAG_UPDATE_CURRENT
            )
            views.setOnClickPendingIntent(R.id.lock_overlay, pendingIntent)
            
            appWidgetManager.updateAppWidget(thisWidget, views)
            return
        }

        views.setViewVisibility(R.id.lock_overlay, View.GONE)
        views.setViewVisibility(R.id.pet_content, View.VISIBLE)
        setupKanbanWidget(context, views)
        appWidgetManager.updateAppWidget(thisWidget, views)
    }

    private fun isPremiumUnlocked(context: Context): Boolean {
        // Shared premium check matching main app
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        return prefs.getBoolean("flutter.is_premium_unlocked", false)
    }

    private fun loadPetBitmap(context: Context, assetPath: String): Bitmap? {
        val candidates = mutableListOf<String>()
        if (assetPath.isNotEmpty()) {
            if (!assetPath.startsWith("flutter_assets/")) {
                candidates.add("flutter_assets/$assetPath")
            }
            candidates.add(assetPath)
        }
        candidates.add("flutter_assets/assets/pet/capoo/play.webp")
        candidates.add("assets/pet/capoo/play.webp")

        for (path in candidates) {
            try {
                context.assets.open(path).use { inputStream ->
                    val options = BitmapFactory.Options().apply {
                        inPreferredConfig = Bitmap.Config.ARGB_8888
                    }
                    val bitmap = BitmapFactory.decodeStream(inputStream, null, options)
                    if (bitmap != null) {
                        return bitmap
                    }
                }
            } catch (e: Exception) {
                Log.d(TAG, "[PetWidgetProvider] Load asset candidate failed for path=$path: ${e.message}")
            }
        }
        return null
    }

    private fun setupKanbanWidget(context: Context, views: RemoteViews) {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val assetPath = prefs.getString("flutter.pet_asset_path", "assets/pet/capoo/play.webp") ?: "assets/pet/capoo/play.webp"
        val bubbleText = prefs.getString("flutter.pet_bubble_text", "你好呀，今天又是美好的一天！") ?: "你好呀，今天又是美好的一天！"

        views.setTextViewText(R.id.pet_bubble_text, bubbleText)

        val petBitmap = loadPetBitmap(context, assetPath)
        if (petBitmap != null) {
            views.setImageViewBitmap(R.id.pet_image, petBitmap)
            views.setViewVisibility(R.id.pet_image, View.VISIBLE)
            views.setViewVisibility(R.id.pet_emoji, View.GONE)
        } else {
            val emoji = prefs.getString("flutter.pet_emoji", "😸") ?: "😸"
            views.setTextViewText(R.id.pet_emoji, emoji)
            views.setViewVisibility(R.id.pet_image, View.GONE)
            views.setViewVisibility(R.id.pet_emoji, View.VISIBLE)
        }
        
        // Hide the native action buttons to make widget look clean
        views.setViewVisibility(R.id.pet_action_bar, View.GONE)

        // Set pending intent to launch in-app KanbanScreen when clicking anywhere on the pet content
        val launchIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK
            data = Uri.parse("moely://kanban")
        }
        val pendingIntent = PendingIntent.getActivity(
            context, 20, launchIntent,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT else PendingIntent.FLAG_UPDATE_CURRENT
        )
        views.setOnClickPendingIntent(R.id.pet_content, pendingIntent)
    }
}
