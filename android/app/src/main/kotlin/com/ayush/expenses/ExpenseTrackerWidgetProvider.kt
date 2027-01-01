package com.ayush.expenses

import android.app.ActivityOptions
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import androidx.core.content.ContextCompat
import com.google.firebase.FirebaseApp
import com.google.firebase.auth.FirebaseAuth
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * Android home-screen widget with:
 * - Monetra cobalt palette with compact and expanded layouts
 * - Scrollable recent-expenses list (`ListView` backed by `ExpenseWidgetListService`)
 * - Quick-add "Personal" and "Split" buttons opening `QuickAddExpenseActivity`
 *   directly over the home screen without launching Flutter.
 */
open class ExpenseTrackerWidgetProvider : HomeWidgetProvider() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ACTION_REFRESH_WIDGET) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, ExpenseTrackerWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            refreshSmall(context)
            if (ids.isNotEmpty()) {
                onUpdate(context, manager, ids, HomeWidgetPlugin.getData(context))
            } else if (manager.getAppWidgetIds(ComponentName(context, BunnyBalanceProvider::class.java)).isNotEmpty()) {
                // A standalone square has no collection adapter to reload the totals.
                val pending = goAsync()
                val app = context.applicationContext
                kotlin.concurrent.thread(name = "MonetraWidgetSync") {
                    val source = ExpenseRemoteViewsFactory(app)
                    try {
                        source.onCreate()
                        source.onDataSetChanged()
                    } finally {
                        source.onDestroy()
                        pending.finish()
                    }
                }
            }
            return
        }
        super.onReceive(context, intent)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        onUpdate(context, appWidgetManager, intArrayOf(appWidgetId))
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val uid = signedInUid(context)
        val snapshot = WidgetSnapshot.read(widgetData, uid)
        val personalTotal = snapshot?.let { it.money.format(it.personal) } ?: "—"
        val splitStatus = snapshot?.let { it.money.splitSummary(it.split) }
            ?: context.getString(if (uid == null) R.string.widget_sign_in else R.string.widget_syncing)
        val dynamicInsight = snapshot?.insight?.takeIf { it.isNotBlank() }
            ?: context.getString(R.string.widget_default_insight)
        val splitNetPaise = snapshot?.split ?: 0L

        val statusBgRes = if (splitNetPaise < 0L) {
            R.drawable.widget_status_pill_negative
        } else {
            R.drawable.widget_status_pill_positive
        }
        val statusTextColorRes = if (splitNetPaise < 0L) {
            R.color.widget_status_negative_text
        } else {
            R.color.widget_status_positive_text
        }

        val openAppIntent = HomeWidgetLaunchIntent.getActivity(
            context,
            MainActivity::class.java,
        )
        val addExpenseIntent = buildQuickAddPendingIntent(
            context = context,
            requestCode = REQUEST_ADD_PERSONAL,
            isSplit = false,
        )
        val addSplitIntent = buildQuickAddPendingIntent(
            context = context,
            requestCode = REQUEST_ADD_SPLIT,
            isSplit = true,
        )
        val refreshIntent = PendingIntent.getBroadcast(
            context,
            REQUEST_REFRESH,
            Intent(context, ExpenseTrackerWidgetProvider::class.java).apply {
                action = ACTION_REFRESH_WIDGET
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        appWidgetIds.forEach { widgetId ->
            if (this is BunnyBalanceProvider || this is BunnyBarProvider) {
                val square = this is BunnyBalanceProvider
                val layout = if (square) R.layout.bunny_balance else R.layout.bunny_bar
                val widget = RemoteViews(context.packageName, layout).apply {
                    setOnClickPendingIntent(R.id.widget_container, openAppIntent)
                    if (square) {
                        setTextViewText(R.id.widget_personal_total, snapshot?.let {
                            it.money.format(it.personal, compact = true)
                        } ?: splitStatus)
                    } else {
                        setOnClickPendingIntent(R.id.widget_btn_add_expense, if (uid == null) openAppIntent else addExpenseIntent)
                        setOnClickPendingIntent(R.id.widget_btn_add_split, if (uid == null) openAppIntent else addSplitIntent)
                    }
                }
                appWidgetManager.updateAppWidget(widgetId, widget)
                return@forEach
            }
            val options = appWidgetManager.getAppWidgetOptions(widgetId)
            val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 200)
            val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 300)
            val scale = context.resources.configuration.fontScale
            val compact = height < 208 * scale.coerceAtLeast(1f)
            val narrow = width < 286 * scale.coerceAtLeast(1f)
            val adapterIntent = Intent(context, ExpenseWidgetListService::class.java).apply {
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
                // A signed-out launcher must never reuse a previous account’s row cache.
                data = Uri.Builder().scheme("monetra-widget").authority("rows")
                    .appendPath(widgetId.toString()).appendPath(snapshot?.uid?.hashCode().toString()).build()
            }

            val views = RemoteViews(context.packageName, R.layout.expense_tracker_widget).apply {
                setViewVisibility(R.id.widget_dynamic_insight, if (compact || snapshot == null) View.GONE else View.VISIBLE)
                setViewVisibility(R.id.widget_header_icon, if (narrow) View.GONE else View.VISIBLE)
                setViewVisibility(R.id.widget_add_icon, if (narrow) View.GONE else View.VISIBLE)
                setViewVisibility(R.id.widget_split_icon, if (narrow) View.GONE else View.VISIBLE)
                setViewVisibility(R.id.widget_expense_list, if (snapshot == null) View.GONE else View.VISIBLE)
                val emptyLabel = when {
                    uid == null -> R.string.widget_insight_signed_out
                    snapshot == null -> R.string.widget_open_app
                    else -> R.string.widget_empty
                }
                setTextViewText(R.id.widget_empty_view, context.getString(emptyLabel))
                setTextViewText(R.id.widget_personal_total, personalTotal)
                setTextViewText(R.id.widget_split_status, splitStatus)
                setTextViewText(R.id.widget_dynamic_insight, dynamicInsight)
                setInt(R.id.widget_split_status, "setBackgroundResource", statusBgRes)
                setTextColor(
                    R.id.widget_split_status,
                    ContextCompat.getColor(context, statusTextColorRes),
                )

                @Suppress("DEPRECATION")
                setRemoteAdapter(R.id.widget_expense_list, adapterIntent)
                setEmptyView(R.id.widget_expense_list, R.id.widget_empty_view)
                setPendingIntentTemplate(R.id.widget_expense_list, openAppIntent)

                setOnClickPendingIntent(R.id.widget_container, openAppIntent)
                setOnClickPendingIntent(R.id.widget_btn_refresh, refreshIntent)
                setOnClickPendingIntent(R.id.widget_btn_add_expense, addExpenseIntent)
                setOnClickPendingIntent(R.id.widget_btn_add_split, addSplitIntent)
            }

            appWidgetManager.updateAppWidget(widgetId, views)
            @Suppress("DEPRECATION")
            appWidgetManager.notifyAppWidgetViewDataChanged(widgetId, R.id.widget_expense_list)
        }
    }

    private fun buildQuickAddPendingIntent(
        context: Context,
        requestCode: Int,
        isSplit: Boolean,
    ): PendingIntent {
        val intent = Intent(context, QuickAddExpenseActivity::class.java).apply {
            action = if (isSplit) {
                QuickAddExpenseActivity.ACTION_QUICK_ADD_SPLIT
            } else {
                QuickAddExpenseActivity.ACTION_QUICK_ADD_PERSONAL
            }
            putExtra(QuickAddExpenseActivity.EXTRA_IS_SPLIT, isSplit)
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS,
            )
        }

        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE

        if (Build.VERSION.SDK_INT < 34) {
            return PendingIntent.getActivity(context, requestCode, intent, flags)
        }

        val options = ActivityOptions.makeBasic().apply {
            if (Build.VERSION.SDK_INT >= 35) {
                setPendingIntentCreatorBackgroundActivityStartMode(
                    ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED,
                )
            } else {
                @Suppress("DEPRECATION")
                pendingIntentBackgroundActivityStartMode =
                    ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED
            }
        }

        return PendingIntent.getActivity(context, requestCode, intent, flags, options.toBundle())
    }

    private fun signedInUid(context: Context): String? {
        return try {
            if (FirebaseApp.getApps(context).isEmpty()) {
                FirebaseApp.initializeApp(context)
            }
            FirebaseAuth.getInstance().currentUser?.uid
        } catch (_: Exception) {
            null
        }
    }

    companion object {
        fun refreshSmall(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            listOf(BunnyBalanceProvider(), BunnyBarProvider()).forEach { provider ->
                val ids = manager.getAppWidgetIds(ComponentName(context, provider.javaClass))
                if (ids.isNotEmpty()) provider.onUpdate(context, manager, ids)
            }
        }

        const val ACTION_REFRESH_WIDGET = "com.ayush.expenses.ACTION_REFRESH_WIDGET"
        private const val REQUEST_ADD_PERSONAL = 102
        private const val REQUEST_ADD_SPLIT = 103
        private const val REQUEST_REFRESH = 104
    }
}

class BunnyBalanceProvider : ExpenseTrackerWidgetProvider()
class BunnyBarProvider : ExpenseTrackerWidgetProvider()
