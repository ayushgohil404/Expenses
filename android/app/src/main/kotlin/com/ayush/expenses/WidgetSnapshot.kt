package com.ayush.expenses

import android.content.SharedPreferences
import org.json.JSONObject
import java.util.Locale
import kotlin.math.abs

/** Mirrors MoneyUtils. All ledger values use hundredths, including JPY. */
internal data class WidgetMoney(
    val symbol: String = "₹",
    val digits: Int = 2,
    val indianGrouping: Boolean = true,
) {
    fun format(minor: Long, compact: Boolean = false): String {
        val amount = abs(minor)
        val whole = amount / 100 + if (digits == 0 && amount % 100 >= 50) 1 else 0
        val text = whole.toString()
        val grouped = if (indianGrouping && text.length > 3) {
            text.dropLast(3).reversed().chunked(2).joinToString(",").reversed() + "," + text.takeLast(3)
        } else {
            text.reversed().chunked(3).joinToString(",").reversed()
        }
        val fraction = if (digits == 0 || (compact && amount % 100 == 0L)) "" else
            String.format(Locale.US, ".%02d", amount % 100)
        return (if (minor < 0) "-" else "") + symbol + grouped + fraction
    }

    fun splitSummary(net: Long): String = when {
        net > 0 -> "You get ${format(net)}"
        net < 0 -> "You owe ${format(-net)}"
        else -> "All settled"
    }
}

/** Never mix a previous account's balances with a newly authenticated session. */
internal data class WidgetSnapshot(
    val uid: String,
    val money: WidgetMoney,
    val personal: Long,
    val split: Long,
    val insight: String = "",
) {
    fun save(prefs: SharedPreferences) {
        val snapshot = JSONObject()
            .put("uid", uid)
            .put("symbol", money.symbol)
            .put("digits", money.digits)
            .put("indianGrouping", money.indianGrouping)
            .put("personal", personal)
            .put("split", split)
            .put("insight", insight)
        prefs.edit().putString(KEY, snapshot.toString()).apply()
    }

    companion object {
        private const val KEY = "monetra_widget_snapshot"

        fun read(prefs: SharedPreferences, uid: String?): WidgetSnapshot? {
            if (uid.isNullOrBlank()) return null
            val raw = prefs.getString(KEY, null) ?: return null
            return runCatching {
                val data = JSONObject(raw)
                if (data.getString("uid") != uid) return null
                WidgetSnapshot(
                    uid,
                    WidgetMoney(data.getString("symbol"), data.getInt("digits"), data.getBoolean("indianGrouping")),
                    data.getLong("personal"),
                    data.getLong("split"),
                    data.optString("insight"),
                )
            }.getOrNull()
        }
    }
}
