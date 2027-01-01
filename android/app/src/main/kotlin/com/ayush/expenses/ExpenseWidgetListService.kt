package com.ayush.expenses

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import androidx.core.content.ContextCompat
import com.google.android.gms.tasks.Tasks
import com.google.firebase.FirebaseApp
import com.google.firebase.Timestamp
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.Source
import es.antonborri.home_widget.HomeWidgetPlugin
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.concurrent.TimeUnit
import kotlin.math.abs

/**
 * Provides the scrollable recent-expenses list inside the Android home-screen widget.
 * Reads directly from Firestore (with cache fallback) using the exact `Expense` schema.
 */
class ExpenseWidgetListService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory {
        return ExpenseRemoteViewsFactory(applicationContext)
    }
}

internal class ExpenseRemoteViewsFactory(
    private val context: Context,
) : RemoteViewsService.RemoteViewsFactory {

    private data class WidgetExpenseRow(
        val id: String,
        val title: String,
        val subtitle: String,
        val category: String,
        val displayAmountPaise: Long,
        val splitNetPaise: Long,
        val isSplit: Boolean,
    )

    private val rows = mutableListOf<WidgetExpenseRow>()

    override fun onCreate() {
        if (FirebaseApp.getApps(context).isEmpty()) {
            FirebaseApp.initializeApp(context)
        }
    }

    private var ownerUid: String? = null
    private var money = WidgetMoney()

    override fun onDataSetChanged() {
        val uid = FirebaseAuth.getInstance().currentUser?.uid
        if (ownerUid != uid) {
            rows.clear()
            ownerUid = uid
        }
        if (uid == null) return
        val prefs = HomeWidgetPlugin.getData(context)
        if (WidgetSnapshot.read(prefs, uid) == null) {
            rows.clear()
            return
        }

        val db = FirebaseFirestore.getInstance()
        val query = db.collection("expenses").whereArrayContains("participantIds", uid)

        val snapshot = try {
            Tasks.await(query.get(Source.DEFAULT), 3, TimeUnit.SECONDS)
        } catch (_: Exception) {
            try {
                Tasks.await(query.get(Source.CACHE), 3, TimeUnit.SECONDS)
            } catch (_: Exception) {
                return
            }
        }

        var personalTotalPaise = 0L
        var splitNetTotalPaise = 0L
        var todaySpendPaise = 0L
        val categoryTotalsPaise = mutableMapOf<String, Long>()
        val (todayStart, tomorrowStart) = todayTimeRangeMillis()
        val rowDateFormat = SimpleDateFormat("MMM d", Locale.US)

        val parsed = snapshot.documents.mapNotNull { doc ->
            val data = doc.data ?: return@mapNotNull null
            val title = (data["title"] as? String)?.trim().takeUnless { it.isNullOrEmpty() } ?: "Untitled"
            val totalPaise = toLong(data["totalPaise"])
            val category = (data["category"] as? String)?.trim()?.lowercase(Locale.ROOT)
                ?.takeIf { it.isNotEmpty() } ?: "other"
            val createdAt = toLong(data["createdAt"])
            val isSplit = data["isSplit"] as? Boolean ?: false
            val isSettlement = data["isSettlement"] as? Boolean ?: false
            val paidByUid = data["paidByUid"] as? String ?: ""

            @Suppress("UNCHECKED_CAST")
            val sharesMap = data["shares"] as? Map<String, Any?> ?: emptyMap()
            val mySharePaise = toLong(sharesMap[uid])

            if (!isSettlement) {
                personalTotalPaise += mySharePaise
                if (mySharePaise > 0L) {
                    categoryTotalsPaise[category] = (categoryTotalsPaise[category] ?: 0L) + mySharePaise
                    if (createdAt in todayStart until tomorrowStart) {
                        todaySpendPaise += mySharePaise
                    }
                }
            }

            val netForDoc = if (isSplit) {
                if (paidByUid == uid) totalPaise - mySharePaise else -mySharePaise
            } else {
                0L
            }
            splitNetTotalPaise += netForDoc

            val catLabel = categoryDisplayLabel(category)
            val modeLabel = if (isSplit) "Split" else "Personal"
            val dateLabel = if (createdAt > 0L) rowDateFormat.format(Date(createdAt)) else ""
            val subtitle = if (dateLabel.isNotEmpty()) {
                "$catLabel • $modeLabel • $dateLabel"
            } else {
                "$catLabel • $modeLabel"
            }

            Pair(
                createdAt,
                WidgetExpenseRow(
                    id = doc.id,
                    title = title,
                    subtitle = subtitle,
                    category = category,
                    displayAmountPaise = mySharePaise,
                    splitNetPaise = netForDoc,
                    isSplit = isSplit,
                ),
            )
        }
            .sortedByDescending { it.first }
            .take(25)
            .map { it.second }

        if (FirebaseAuth.getInstance().currentUser?.uid != uid) {
            rows.clear()
            return
        }
        money = WidgetSnapshot.read(prefs, uid)?.money ?: run {
            rows.clear()
            return
        }
        rows.clear()
        rows.addAll(parsed)

        // Compute dynamic insight summary (top spending category + today's spend + sync timestamp).
        val topCategory = categoryTotalsPaise.entries
            .filter { it.value > 0L }
            .sortedWith(
                compareByDescending<Map.Entry<String, Long>> { it.value }
                    .thenBy { it.key },
            )
            .firstOrNull()
        val syncTime = SimpleDateFormat("h:mm a", Locale.US).format(Date())
        val todaySpendText = money.format(todaySpendPaise, compact = true)
        val dynamicInsight = if (topCategory != null) {
            "Today $todaySpendText · Top ${categoryDisplayLabel(topCategory.key)} · $syncTime"
        } else {
            "Today $todaySpendText · $syncTime"
        }

        val splitSummary = money.splitSummary(splitNetTotalPaise)
        WidgetSnapshot(uid, money, personalTotalPaise, splitNetTotalPaise, dynamicInsight).save(prefs)

        ExpenseTrackerWidgetProvider.refreshSmall(context)

        // Partially update header totals, status pill & insight strip without resetting the ListView.
        val manager = AppWidgetManager.getInstance(context)
        val component = ComponentName(context, ExpenseTrackerWidgetProvider::class.java)
        val ids = manager.getAppWidgetIds(component)
        if (ids.isNotEmpty()) {
            val statusBg = if (splitNetTotalPaise < 0L) {
                R.drawable.widget_status_pill_negative
            } else {
                R.drawable.widget_status_pill_positive
            }
            val statusFg = if (splitNetTotalPaise < 0L) {
                R.color.widget_status_negative_text
            } else {
                R.color.widget_status_positive_text
            }
            val headerViews = RemoteViews(context.packageName, R.layout.expense_tracker_widget).apply {
                setTextViewText(R.id.widget_personal_total, money.format(personalTotalPaise))
                setTextViewText(R.id.widget_split_status, splitSummary)
                setInt(R.id.widget_split_status, "setBackgroundResource", statusBg)
                setTextColor(R.id.widget_split_status, ContextCompat.getColor(context, statusFg))
                setTextViewText(R.id.widget_dynamic_insight, dynamicInsight)
            }
            manager.partiallyUpdateAppWidget(ids, headerViews)
        }
    }

    override fun onDestroy() {
        rows.clear()
    }

    override fun getCount(): Int = rows.size

    override fun getViewAt(position: Int): RemoteViews? {
        if (position !in rows.indices || FirebaseAuth.getInstance().currentUser?.uid != ownerUid) return null
        val row = rows[position]

        val (badgeBg, badgeFg, letter) = categoryStyle(row.category)

        return RemoteViews(context.packageName, R.layout.expense_widget_item).apply {
            setTextViewText(R.id.widget_item_badge, letter)
            setInt(R.id.widget_item_badge, "setBackgroundResource", badgeBg)
            setTextColor(R.id.widget_item_badge, ContextCompat.getColor(context, badgeFg))

            setTextViewText(R.id.widget_item_title, row.title)
            setTextViewText(R.id.widget_item_subtitle, row.subtitle)
            setTextViewText(R.id.widget_item_amount, money.format(row.displayAmountPaise))

            if (row.isSplit && row.splitNetPaise != 0L) {
                setViewVisibility(R.id.widget_item_net, View.VISIBLE)
                val netLabel = if (row.splitNetPaise > 0L) {
                    "+${money.format(row.splitNetPaise)}"
                } else {
                    "-${money.format(abs(row.splitNetPaise))}"
                }
                val netColor = if (row.splitNetPaise > 0L) {
                    R.color.widget_status_positive_text
                } else {
                    R.color.widget_status_negative_text
                }
                setTextViewText(R.id.widget_item_net, netLabel)
                setTextColor(R.id.widget_item_net, ContextCompat.getColor(context, netColor))
            } else {
                setViewVisibility(R.id.widget_item_net, View.GONE)
            }

            // Clicking any row opens the main app via the ListView PendingIntent template.
            setOnClickFillInIntent(R.id.widget_item_root, Intent())
        }
    }

    override fun getLoadingView(): RemoteViews? = null

    override fun getViewTypeCount(): Int = 1

    override fun getItemId(position: Int): Long = position.toLong()

    override fun hasStableIds(): Boolean = false

    private fun categoryStyle(category: String): Triple<Int, Int, String> {
        return when (category) {
            "food" -> Triple(R.drawable.cat_badge_food, R.color.cat_food_fg, "F")
            "travel" -> Triple(R.drawable.cat_badge_travel, R.color.cat_travel_fg, "T")
            "shopping" -> Triple(R.drawable.cat_badge_shopping, R.color.cat_shopping_fg, "S")
            "bills" -> Triple(R.drawable.cat_badge_bills, R.color.cat_bills_fg, "B")
            "entertainment" -> Triple(R.drawable.cat_badge_entertainment, R.color.cat_entertainment_fg, "E")
            else -> Triple(R.drawable.cat_badge_other, R.color.cat_other_fg, "O")
        }
    }

    private fun toLong(raw: Any?): Long = when (raw) {
        is Long -> raw
        is Int -> raw.toLong()
        is Double -> raw.toLong()
        is Number -> raw.toLong()
        is Timestamp -> raw.toDate().time
        else -> 0L
    }

    private fun todayTimeRangeMillis(): Pair<Long, Long> {
        val cal = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        val start = cal.timeInMillis
        cal.add(Calendar.DAY_OF_YEAR, 1)
        val end = cal.timeInMillis
        return start to end
    }

    private fun categoryDisplayLabel(category: String): String {
        return when (category) {
            "food" -> "Food"
            "travel" -> "Travel"
            "shopping" -> "Shopping"
            "bills" -> "Bills"
            "entertainment" -> "Entertainment"
            "other" -> "Other"
            else -> category.replaceFirstChar {
                if (it.isLowerCase()) it.titlecase(Locale.US) else it.toString()
            }
        }
    }
}
