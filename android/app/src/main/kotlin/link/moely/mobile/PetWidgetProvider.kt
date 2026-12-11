package link.moely.mobile

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.util.Log
import android.view.View
import android.widget.RemoteViews

class PetWidgetProvider : AppWidgetProvider() {

    companion object {
        private const val TAG = "MoelyWidget"
        private const val PREFS_NAME = "FlutterSharedPreferences"

        private val ANIM_LAYOUT_MAP = mapOf(
            "capoo_play" to R.layout.widget_pet_anim_capoo_play,
            "capoo_work" to R.layout.widget_pet_anim_capoo_work,
            "capoo_sleep" to R.layout.widget_pet_anim_capoo_sleep,
            "capoo_eating" to R.layout.widget_pet_anim_capoo_eating,
            "capoo_hungry" to R.layout.widget_pet_anim_capoo_hungry,
            "siamese_play" to R.layout.widget_pet_anim_siamese_play,
            "siamese_work" to R.layout.widget_pet_anim_siamese_work,
            "siamese_sleep" to R.layout.widget_pet_anim_siamese_sleep,
            "siamese_eating" to R.layout.widget_pet_anim_siamese_eating,
            "siamese_hungry" to R.layout.widget_pet_anim_siamese_hungry,
            "salary_play" to R.layout.widget_pet_anim_salary_play,
            "salary_work" to R.layout.widget_pet_anim_salary_work,
            "salary_sleep" to R.layout.widget_pet_anim_salary_sleep,
            "salary_eating" to R.layout.widget_pet_anim_salary_eating,
            "salary_hungry" to R.layout.widget_pet_anim_salary_hungry,
            "shuitun_play" to R.layout.widget_pet_anim_shuitun_play,
            "shuitun_work" to R.layout.widget_pet_anim_shuitun_work,
            "shuitun_sleep" to R.layout.widget_pet_anim_shuitun_sleep,
            "shuitun_eating" to R.layout.widget_pet_anim_shuitun_eating,
            "shuitun_hungry" to R.layout.widget_pet_anim_shuitun_hungry,
            "shengnv_play" to R.layout.widget_pet_anim_shengnv_play,
            "shengnv_work" to R.layout.widget_pet_anim_shengnv_work,
            "shengnv_sleep" to R.layout.widget_pet_anim_shengnv_sleep,
            "shengnv_eating" to R.layout.widget_pet_anim_shengnv_eating,
            "shengnv_hungry" to R.layout.widget_pet_anim_shengnv_hungry
        )
    }

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        Log.i(TAG, "[PetWidgetProvider] onUpdate triggered. widgetIds count=${appWidgetIds.size}: ${appWidgetIds.joinToString()}")
        if (appWidgetIds.isEmpty()) return

        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val assetPath = prefs.getString("flutter.pet_asset_path", "assets/pet/capoo/play.webp")
            ?: "assets/pet/capoo/play.webp"
        val bubbleText = prefs.getString("flutter.pet_bubble_text", "你好呀，今天又是美好的一天！")
            ?: "你好呀，今天又是美好的一天！"
        val animKey = resolveAnimKey(assetPath)
        val animLayoutId = ANIM_LAYOUT_MAP[animKey] ?: R.layout.widget_pet_anim_capoo_play

        for (appWidgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_pet)
            views.setViewVisibility(R.id.pet_content, View.VISIBLE)
            views.setTextViewText(R.id.pet_bubble_text, bubbleText)

            views.removeAllViews(R.id.pet_anim_container)
            views.addView(R.id.pet_anim_container, RemoteViews(context.packageName, animLayoutId))
            views.setViewVisibility(R.id.pet_anim_container, View.VISIBLE)
            views.setViewVisibility(R.id.pet_image, View.GONE)
            views.setViewVisibility(R.id.pet_emoji, View.GONE)

            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                data = Uri.parse("moely://kanban")
            }
            val openManorPI = PendingIntent.getActivity(
                context,
                appWidgetId * 100 + 20,
                launchIntent,
                pendingIntentFlags()
            )
            views.setOnClickPendingIntent(R.id.pet_content, openManorPI)

            appWidgetManager.updateAppWidget(appWidgetId, views)
            Log.i(TAG, "[PetWidgetProvider] Updated widgetId=$appWidgetId with animKey=$animKey")
        }
    }

    private fun resolveAnimKey(assetPath: String): String {
        val match = Regex("assets/pet/([^/]+)/([^/.]+)\\.webp").find(assetPath)
        if (match != null) {
            val skin = match.groupValues[1]
            val state = match.groupValues[2]
            val candidate = "${skin}_$state"
            if (ANIM_LAYOUT_MAP.containsKey(candidate)) {
                return candidate
            }
            val playCandidate = "${skin}_play"
            if (ANIM_LAYOUT_MAP.containsKey(playCandidate)) {
                return playCandidate
            }
        }
        return "capoo_play"
    }

    private fun pendingIntentFlags(): Int {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
    }
}
