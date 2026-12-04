package com.pkb.eepy_time

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews

data class EepyTimeWidgetState(
    val status: String,
    val deadlineMs: Long,
    val pausedRemainingSeconds: Int,
    val presetLabel: String
)

class EepyTimeWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        updateAll(context)
    }

    companion object {
        internal const val ACTION_START_TIMER = "com.pkb.eepy_time.widget.START_TIMER"
        internal const val ACTION_EXTEND_TIMER = "com.pkb.eepy_time.widget.EXTEND_TIMER"
        internal const val ACTION_STOP_TIMER = "com.pkb.eepy_time.widget.STOP_TIMER"
        internal const val EXTRA_DURATION_SECONDS = "duration_seconds"

        fun updateAll(context: Context) {
            val appContext = context.applicationContext
            val manager = AppWidgetManager.getInstance(appContext)
            val component = ComponentName(appContext, EepyTimeWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            val state = NativeTimerManager.getWidgetState(appContext)
            ids.forEach { id ->
                updateWidget(appContext, manager, id, state)
            }
        }

        private fun updateWidget(
            context: Context,
            manager: AppWidgetManager,
            appWidgetId: Int,
            state: EepyTimeWidgetState
        ) {
            val views = RemoteViews(context.packageName, R.layout.eepy_time_widget)
            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            val launchPendingIntent = PendingIntent.getActivity(
                context,
                0,
                launchIntent,
                pendingIntentFlags()
            )
            views.setOnClickPendingIntent(R.id.widget_title, launchPendingIntent)

            val isRunning = state.status == "running" && state.deadlineMs > 0L
            val isPaused = state.status == "paused"
            val isActive = isRunning || isPaused
            val isSleeping = state.status == "sleeping"

            views.setTextViewText(
                R.id.widget_status,
                when {
                    isRunning -> state.presetLabel
                    isPaused -> "Dijeda · ${state.presetLabel}"
                    isSleeping -> "Mode tidur aktif"
                    else -> "Pilih durasi untuk memulai"
                }
            )

            when {
                isRunning -> {
                    val remainingMs =
                        (state.deadlineMs - System.currentTimeMillis()).coerceAtLeast(0L)
                    val base = SystemClock.elapsedRealtime() + remainingMs
                    views.setChronometerCountDown(R.id.widget_countdown, true)
                    views.setChronometer(R.id.widget_countdown, base, null, true)
                }
                else -> {
                    views.setChronometerCountDown(R.id.widget_countdown, false)
                    views.setChronometer(
                        R.id.widget_countdown,
                        SystemClock.elapsedRealtime(),
                        null,
                        false
                    )
                    val remainingText = when {
                        isPaused -> formatDuration(state.pausedRemainingSeconds)
                        isSleeping -> "--:--:--"
                        else -> "00:00:00"
                    }
                    views.setTextViewText(R.id.widget_countdown, remainingText)
                }
            }

            views.setViewVisibility(
                R.id.widget_preset_buttons,
                if (!isActive && !isSleeping) View.VISIBLE else View.GONE
            )
            views.setViewVisibility(
                R.id.widget_active_buttons,
                if (isActive) View.VISIBLE else View.GONE
            )
            setBroadcastClick(context, views, R.id.widget_start_15, ACTION_START_TIMER, 900)
            setBroadcastClick(context, views, R.id.widget_start_30, ACTION_START_TIMER, 1_800)
            setBroadcastClick(context, views, R.id.widget_start_60, ACTION_START_TIMER, 3_600)
            setBroadcastClick(context, views, R.id.widget_extend, ACTION_EXTEND_TIMER)
            setBroadcastClick(context, views, R.id.widget_stop, ACTION_STOP_TIMER)

            manager.updateAppWidget(appWidgetId, views)
        }

        private fun setBroadcastClick(
            context: Context,
            views: RemoteViews,
            viewId: Int,
            action: String,
            durationSeconds: Int? = null
        ) {
            val intent = Intent(context, EepyTimeWidgetActionReceiver::class.java).apply {
                this.action = action
                if (durationSeconds != null) {
                    putExtra(EXTRA_DURATION_SECONDS, durationSeconds)
                }
            }
            val requestCode = durationSeconds ?: action.hashCode()
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                requestCode,
                intent,
                pendingIntentFlags()
            )
            views.setOnClickPendingIntent(viewId, pendingIntent)
        }

        private fun pendingIntentFlags(): Int {
            val immutableFlag = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_IMMUTABLE
            } else {
                0
            }
            return PendingIntent.FLAG_UPDATE_CURRENT or immutableFlag
        }

        private fun formatDuration(totalSeconds: Int): String {
            val seconds = totalSeconds.coerceAtLeast(0)
            val hours = seconds / 3_600
            val minutes = (seconds % 3_600) / 60
            val remainder = seconds % 60
            return "%02d:%02d:%02d".format(hours, minutes, remainder)
        }
    }
}

class EepyTimeWidgetActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            EepyTimeWidgetProvider.ACTION_START_TIMER -> {
                val durationSeconds =
                    intent.getIntExtra(EepyTimeWidgetProvider.EXTRA_DURATION_SECONDS, 0)
                val preset = when (durationSeconds) {
                    900 -> "Widget (15 menit)"
                    1_800 -> "Widget (30 menit)"
                    3_600 -> "Widget (60 menit)"
                    else -> null
                }
                if (preset != null) {
                    NativeTimerManager.startTimer(
                        context,
                        deadlineMs = System.currentTimeMillis() + durationSeconds * 1_000L,
                        initialSeconds = durationSeconds,
                        presetLabel = preset,
                        toastEnabled = true
                    )
                }
            }
            EepyTimeWidgetProvider.ACTION_EXTEND_TIMER ->
                NativeTimerManager.extendTimer(context, 600)
            EepyTimeWidgetProvider.ACTION_STOP_TIMER -> NativeTimerManager.stopTimer(context)
        }

        EepyTimeWidgetProvider.updateAll(context)
    }
}
