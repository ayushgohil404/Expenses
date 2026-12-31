package com.ayush.expenses

import android.app.Activity
import android.content.Intent
import android.graphics.Typeface
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.Editable
import android.text.InputFilter
import android.text.TextWatcher
import android.transition.ChangeBounds
import android.transition.Fade
import android.transition.TransitionManager
import android.transition.TransitionSet
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.view.animation.DecelerateInterpolator
import android.view.animation.OvershootInterpolator
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.core.content.ContextCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import com.google.firebase.FirebaseApp
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.FirebaseFirestore
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import java.util.Locale

/**
 * Lightweight translucent floating dialog shown directly over the home screen
 * when tapping "Personal" or "Split" on the Monetra widget.
 *
 * Writes directly to Firestore using the exact same schema as `lib/models/expense.dart`
 * and updates the home-screen widget totals immediately — without launching Flutter.
 */
class QuickAddExpenseActivity : Activity() {

    private data class CategoryOption(val key: String, val label: String)
    private data class FriendOption(val uid: String, val label: String)

    private val categories = listOf(
        CategoryOption("food", "Food"),
        CategoryOption("travel", "Travel"),
        CategoryOption("shopping", "Shopping"),
        CategoryOption("bills", "Bills"),
        CategoryOption("entertainment", "Entertainment"),
        CategoryOption("other", "Other"),
    )

    private var isSplit = false
    private var selectedCategoryKey = "food"
    private var isSaving = false
    private var money = WidgetMoney()
    private var currentUid: String? = null
    private val friends = mutableListOf<FriendOption>()
    private val selectedFriendUids = linkedSetOf<String>()
    private var friendsLoaded = false

    private lateinit var quickAddCard: LinearLayout
    private lateinit var titleView: TextView
    private lateinit var headerIcon: ImageView
    private lateinit var modePersonalBtn: TextView
    private lateinit var modeSplitBtn: TextView
    private lateinit var signedOutBox: LinearLayout
    private lateinit var formContainer: LinearLayout
    private lateinit var amountInput: EditText
    private lateinit var titleInput: EditText
    private lateinit var categoriesRow: LinearLayout
    private lateinit var splitSection: LinearLayout
    private lateinit var friendsRow: LinearLayout
    private lateinit var splitSummary: TextView
    private lateinit var errorText: TextView
    private lateinit var saveBtn: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // Ensure FirebaseApp is initialized even on a cold widget tap.
        if (FirebaseApp.getApps(this).isEmpty()) {
            FirebaseApp.initializeApp(this)
        }

        isSplit = savedInstanceState?.getBoolean(STATE_IS_SPLIT) ?: when (intent?.action) {
            ACTION_QUICK_ADD_SPLIT -> true
            ACTION_QUICK_ADD_PERSONAL -> false
            else -> intent?.getBooleanExtra(EXTRA_IS_SPLIT, false) ?: false
        }
        selectedCategoryKey = savedInstanceState?.getString(STATE_CATEGORY) ?: "food"
        savedInstanceState?.getStringArrayList(STATE_SELECTED_FRIENDS)?.let {
            selectedFriendUids.clear()
            selectedFriendUids.addAll(it)
        }

        setContentView(R.layout.activity_quick_add_expense)
        window.setLayout(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
        )
        window.setSoftInputMode(
            WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE or
                WindowManager.LayoutParams.SOFT_INPUT_STATE_VISIBLE,
        )

        bindViews()
        applyKeyboardInsets()
        val user = FirebaseAuth.getInstance().currentUser
        currentUid = user?.uid
        val snapshot = WidgetSnapshot.read(HomeWidgetPlugin.getData(this), currentUid)
        if (user != null && snapshot == null) {
            // Let Flutter resolve onboarding and currency before the first purchase.
            openInMonetra()
            return
        }
        money = snapshot?.money ?: WidgetMoney()
        findViewById<TextView>(R.id.quick_add_symbol).text = money.symbol
        amountInput.contentDescription = "Amount in ${money.symbol}"
        if (money.digits == 0) {
            amountInput.inputType = android.text.InputType.TYPE_CLASS_NUMBER
            amountInput.hint = "0"
        }
        setupDecimalFilter()
        renderCategoryChips()
        // Resolve the account before rendering. Direct Split launches must show friends immediately.
        setupModeUi(animate = false)
        if (user == null) {
            signedOutBox.visibility = View.VISIBLE
            formContainer.visibility = View.GONE
            window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_HIDDEN)
        } else {
            signedOutBox.visibility = View.GONE
            formContainer.visibility = View.VISIBLE
            amountInput.requestFocus()
            if (isSplit) {
                loadFriendsIfNeeded(user.uid)
            }
        }

        if (savedInstanceState == null) {
            animateCardEntrance()
        }
    }

    override fun onDestroy() {
        quickAddCard.animate().cancel()
        saveBtn.animate().cancel()
        super.onDestroy()
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putBoolean(STATE_IS_SPLIT, isSplit)
        outState.putString(STATE_CATEGORY, selectedCategoryKey)
        outState.putStringArrayList(STATE_SELECTED_FRIENDS, ArrayList(selectedFriendUids))
    }

    private fun openInMonetra() {
        startActivity(Intent(this, MainActivity::class.java).apply {
            action = HomeWidgetLaunchIntent.HOME_WIDGET_LAUNCH_ACTION
            data = Uri.parse(if (isSplit) "expensetracker://add-split" else "expensetracker://add-expense")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        })
        finish()
    }

    private fun bindViews() {
        val scrim = findViewById<FrameLayout>(R.id.quick_add_scrim)
        val closeBtn = findViewById<ImageView>(R.id.quick_add_close)
        val openAppBtn = findViewById<TextView>(R.id.quick_add_open_app_btn)

        quickAddCard = findViewById(R.id.quick_add_card)
        titleView = findViewById(R.id.quick_add_title)
        headerIcon = findViewById(R.id.quick_add_header_icon)
        modePersonalBtn = findViewById(R.id.quick_add_mode_personal)
        modeSplitBtn = findViewById(R.id.quick_add_mode_split)
        signedOutBox = findViewById(R.id.quick_add_signed_out_box)
        formContainer = findViewById(R.id.quick_add_form_container)
        amountInput = findViewById(R.id.quick_add_amount)
        titleInput = findViewById(R.id.quick_add_title_input)
        categoriesRow = findViewById(R.id.quick_add_categories_row)
        splitSection = findViewById(R.id.quick_add_split_section)
        friendsRow = findViewById(R.id.quick_add_friends_row)
        splitSummary = findViewById(R.id.quick_add_split_summary)
        errorText = findViewById(R.id.quick_add_error)
        saveBtn = findViewById(R.id.quick_add_save_btn)

        // Tap outside card or close button dismisses back to the home screen.
        scrim.setOnClickListener { finish() }
        closeBtn.setOnClickListener { finish() }

        openAppBtn.setOnClickListener { openInMonetra() }

        modePersonalBtn.setOnClickListener {
            animateTapBounce(it)
            if (isSplit && !isSaving) {
                isSplit = false
                clearError()
                setupModeUi(animate = true)
            }
        }

        modeSplitBtn.setOnClickListener {
            animateTapBounce(it)
            if (!isSplit && !isSaving) {
                isSplit = true
                clearError()
                setupModeUi(animate = true)
                currentUid?.let { uid -> loadFriendsIfNeeded(uid) }
            }
        }

        amountInput.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) = Unit
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) = Unit
            override fun afterTextChanged(s: Editable?) {
                clearError()
                updateSplitSummary()
            }
        })

        titleInput.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) = Unit
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) = Unit
            override fun afterTextChanged(s: Editable?) {
                clearError()
            }
        })

        saveBtn.setOnClickListener {
            animateTapBounce(it)
            saveExpense()
        }
    }

    private fun animateCardEntrance() {
        quickAddCard.alpha = 0f
        quickAddCard.scaleX = 0.94f
        quickAddCard.scaleY = 0.94f
        quickAddCard.translationY = dp(28).toFloat()
        quickAddCard.post {
            if (isFinishing || isDestroyed) return@post
            quickAddCard.pivotX = quickAddCard.width * 0.5f
            quickAddCard.pivotY = quickAddCard.height * 0.55f
            quickAddCard.animate()
                .alpha(1f)
                .scaleX(1f)
                .scaleY(1f)
                .translationY(0f)
                .setDuration(260L)
                .setInterpolator(OvershootInterpolator(1.08f))
                .start()
        }
    }

    private fun animateTapBounce(view: View) {
        view.animate().cancel()
        view.scaleX = 0.92f
        view.scaleY = 0.92f
        view.animate()
            .scaleX(1f)
            .scaleY(1f)
            .setDuration(220L)
            .setInterpolator(OvershootInterpolator(2.2f))
            .start()
    }

    private fun beginFormTransition() {
        if (!formContainer.isLaidOut) return
        val transition = TransitionSet().apply {
            ordering = TransitionSet.ORDERING_TOGETHER
            addTransition(Fade(Fade.OUT).apply { duration = 120L })
            addTransition(ChangeBounds().apply { duration = 220L })
            addTransition(
                Fade(Fade.IN).apply {
                    startDelay = 50L
                    duration = 180L
                },
            )
            interpolator = DecelerateInterpolator(1.4f)
        }
        TransitionManager.beginDelayedTransition(formContainer, transition)
    }

    private fun applyKeyboardInsets() {
        val scrim = findViewById<FrameLayout>(R.id.quick_add_scrim)
        val baseH = dp(16)
        val baseV = dp(24)
        ViewCompat.setOnApplyWindowInsetsListener(scrim) { view, insets ->
            val sysBars = insets.getInsets(WindowInsetsCompat.Type.systemBars())
            val ime = insets.getInsets(WindowInsetsCompat.Type.ime())
            val bottom = maxOf(sysBars.bottom, ime.bottom) + baseV
            view.setPadding(
                sysBars.left + baseH,
                sysBars.top + baseV,
                sysBars.right + baseH,
                bottom,
            )
            insets
        }
    }

    private fun setupDecimalFilter() {
        val pattern = if (money.digits == 0) {
            Regex("[0-9]{0,8}")
        } else {
            Regex("[0-9]{0,8}([.][0-9]{0,2})?")
        }
        amountInput.filters = arrayOf(
            InputFilter { source, start, end, dest, dstart, dend ->
                val candidate = StringBuilder(dest)
                    .replace(dstart, dend, source.subSequence(start, end).toString())
                    .toString()
                if (candidate.isEmpty() || pattern.matches(candidate)) null else ""
            },
        )
    }

    private fun setupModeUi(animate: Boolean = false) {
        if (animate && currentUid != null) {
            beginFormTransition()
        }

        titleView.text = getString(
            if (isSplit) R.string.quick_add_title_split else R.string.quick_add_title_personal,
        )
        headerIcon.setImageResource(
            if (isSplit) R.drawable.ic_widget_group_add else R.drawable.ic_widget_wallet,
        )

        styleTogglePill(modePersonalBtn, selected = !isSplit)
        styleTogglePill(modeSplitBtn, selected = isSplit)

        splitSection.visibility = if (isSplit && currentUid != null) View.VISIBLE else View.GONE
        saveBtn.text = if (isSaving) {
            getString(R.string.quick_add_saving)
        } else if (isSplit) {
            "Save Split Expense"
        } else {
            "Save Personal Expense"
        }

        if (isSplit) {
            if (friendsRow.childCount == 0) {
                renderFriendChips()
            } else {
                updateFriendChipStyles()
            }
            updateSplitSummary()
        }
    }

    private fun styleTogglePill(view: TextView, selected: Boolean) {
        view.isSelected = selected
        view.setBackgroundResource(
            if (selected) R.drawable.quick_add_chip_selected_bg
            else R.drawable.quick_add_chip_unselected_bg,
        )
        view.setTextColor(
            ContextCompat.getColor(
                this,
                if (selected) R.color.widget_on_primary else R.color.widget_on_tonal,
            ),
        )
    }

    private fun renderCategoryChips() {
        categoriesRow.removeAllViews()
        categories.forEachIndexed { index, option ->
            val selected = option.key == selectedCategoryKey
            val chip = createChip(
                text = option.label,
                selected = selected,
                marginEnd = if (index < categories.lastIndex) dp(8) else 0,
                tagValue = option.key,
            ) { clickedView ->
                animateTapBounce(clickedView)
                if (selectedCategoryKey != option.key) {
                    selectedCategoryKey = option.key
                    updateCategoryChipStyles()
                }
            }
            categoriesRow.addView(chip)
        }
    }

    private fun updateCategoryChipStyles() {
        for (i in 0 until categoriesRow.childCount) {
            val chip = categoriesRow.getChildAt(i) as? TextView ?: continue
            val key = chip.tag as? String ?: continue
            applyChipStyle(chip, selected = key == selectedCategoryKey)
        }
    }

    private fun loadFriendsIfNeeded(uid: String) {
        if (friendsLoaded) return
        friendsLoaded = true
        splitSummary.text = "Loading friends…"

        val db = FirebaseFirestore.getInstance()
        db.collection("users").document(uid).get()
            .addOnSuccessListener { userDoc ->
                if (isFinishing || isDestroyed) return@addOnSuccessListener
                val rawIds = userDoc.get("friendUids") as? List<*> ?: emptyList<Any>()
                val friendUids = rawIds.filterIsInstance<String>()
                    .map { it.trim() }
                    .filter { it.isNotEmpty() && it != uid }
                    .distinct()

                if (friendUids.isEmpty()) {
                    if (isSplit) beginFormTransition()
                    renderFriendChips()
                    updateSplitSummary()
                    return@addOnSuccessListener
                }

                // Firestore `whereIn` accepts up to 30 document IDs — load in chunks of 10.
                val loaded = mutableListOf<FriendOption>()
                var pending = (friendUids.size + 9) / 10
                friendUids.chunked(10).forEach { chunk ->
                    db.collection("users_public")
                        .whereIn(com.google.firebase.firestore.FieldPath.documentId(), chunk)
                        .get()
                        .addOnSuccessListener { snap ->
                            snap.documents.forEach { doc ->
                                val username = doc.getString("username")?.trim()
                                val displayName = doc.getString("displayName")?.trim()
                                val email = doc.getString("email")?.trim()
                                val label = when {
                                    !username.isNullOrEmpty() -> "@$username"
                                    !displayName.isNullOrEmpty() -> displayName
                                    !email.isNullOrEmpty() -> email
                                    else -> "Friend"
                                }
                                loaded.add(FriendOption(doc.id, label))
                            }
                        }
                        .addOnCompleteListener {
                            pending--
                            if (pending == 0 && !isFinishing && !isDestroyed) {
                                friends.clear()
                                friends.addAll(loaded.sortedBy { it.label.lowercase(Locale.ROOT) })
                                if (isSplit) beginFormTransition()
                                renderFriendChips()
                                updateSplitSummary()
                            }
                        }
                }
            }
            .addOnFailureListener {
                friendsLoaded = false
                if (!isFinishing && !isDestroyed) {
                    updateSplitSummary()
                }
            }
    }

    private fun renderFriendChips() {
        friendsRow.removeAllViews()
        if (friends.isEmpty()) {
            val hint = TextView(this).apply {
                text = "Add friends in Monetra to split a bill."
                setTextColor(ContextCompat.getColor(this@QuickAddExpenseActivity, R.color.widget_text_secondary))
                textSize = 12f
                setPadding(0, dp(4), 0, dp(4))
            }
            friendsRow.addView(hint)
            return
        }

        friends.forEachIndexed { index, friend ->
            val selected = selectedFriendUids.contains(friend.uid)
            val chip = createChip(
                text = friend.label,
                selected = selected,
                marginEnd = if (index < friends.lastIndex) dp(8) else 0,
                tagValue = friend.uid,
            ) { clickedView ->
                animateTapBounce(clickedView)
                if (selectedFriendUids.contains(friend.uid)) {
                    selectedFriendUids.remove(friend.uid)
                } else {
                    selectedFriendUids.add(friend.uid)
                }
                updateFriendChipStyles()
                updateSplitSummary()
            }
            friendsRow.addView(chip)
        }
    }

    private fun updateFriendChipStyles() {
        for (i in 0 until friendsRow.childCount) {
            val chip = friendsRow.getChildAt(i) as? TextView ?: continue
            val uid = chip.tag as? String ?: continue
            applyChipStyle(chip, selected = selectedFriendUids.contains(uid))
        }
    }

    private fun createChip(
        text: String,
        selected: Boolean,
        marginEnd: Int,
        tagValue: String,
        onClick: (View) -> Unit,
    ): TextView {
        return TextView(this).apply {
            this.text = text
            this.tag = tagValue
            textSize = 13f
            minHeight = dp(48)
            minWidth = dp(48)
            gravity = Gravity.CENTER
            isClickable = true
            isFocusable = true
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply {
                this.marginEnd = marginEnd
            }
            applyChipStyle(this, selected)
            setOnClickListener { onClick(it) }
        }
    }

    private fun applyChipStyle(chip: TextView, selected: Boolean) {
        chip.isSelected = selected
        chip.typeface = Typeface.create(
            Typeface.DEFAULT,
            if (selected) Typeface.BOLD else Typeface.NORMAL,
        )
        chip.setBackgroundResource(
            if (selected) R.drawable.quick_add_chip_selected_bg
            else R.drawable.quick_add_chip_unselected_bg,
        )
        chip.setTextColor(
            ContextCompat.getColor(
                this,
                if (selected) R.color.widget_on_primary else R.color.widget_on_tonal,
            ),
        )
        chip.setPadding(dp(14), dp(8), dp(14), dp(8))
    }

    private fun parseTotalPaise(): Long? {
        val raw = amountInput.text?.toString()?.trim().orEmpty()
        if (raw.isEmpty()) return null
        val dotIndex = raw.indexOf('.')
        val wholeStr = if (dotIndex >= 0) raw.substring(0, dotIndex) else raw
        val fracStr = if (dotIndex >= 0) raw.substring(dotIndex + 1) else ""
        if (wholeStr.isEmpty() && fracStr.isEmpty()) return null
        val whole = if (wholeStr.isEmpty()) 0L else (wholeStr.toLongOrNull() ?: return null)
        val paddedFrac = fracStr.padEnd(2, '0').take(2)
        val paisePart = if (paddedFrac.isEmpty()) 0L else (paddedFrac.toLongOrNull() ?: return null)
        if (whole > 99_999_999L) return null
        val total = whole * 100L + paisePart
        return if (total > 0L) total else null
    }

    private fun updateSplitSummary() {
        if (!isSplit) return
        val count = 1 + selectedFriendUids.size
        val totalPaise = parseTotalPaise()
        splitSummary.text = when {
            count == 1 -> "Select a friend to share this bill"
            totalPaise != null && totalPaise % count != 0L ->
                "Your share ${money.format(totalPaise / count + 1)} · $count people"
            totalPaise != null -> "Split equally among $count (${money.format(totalPaise / count)} each) • Paid by you"
            else -> "Split equally among $count • Paid by you"
        }
    }

    private fun saveExpense() {
        if (isSaving) return
        val uid = currentUid ?: return

        val totalPaise = parseTotalPaise()
        if (totalPaise == null || totalPaise <= 0L) {
            showError("Enter an amount above ${money.format(0L)}.")
            amountInput.requestFocus()
            return
        }

        val title = titleInput.text?.toString()?.trim().orEmpty()
        if (title.isEmpty()) {
            showError("Enter a short title (e.g., Lunch, Cab).")
            titleInput.requestFocus()
            return
        }

        if (FirebaseAuth.getInstance().currentUser?.uid != uid) {
            showError("Account changed. Reopen Quick Add.")
            return
        }
        if (isSplit && selectedFriendUids.isEmpty()) {
            showError("Choose at least one friend, or select Personal.")
            return
        }
        if (isSplit && selectedFriendUids.size > 49) {
            showError("Choose up to 49 friends.")
            return
        }
        if (isSplit && !friends.map { it.uid }.containsAll(selectedFriendUids)) {
            showError("Check your selected friends and try again.")
            return
        }

        val participantIds = if (isSplit) {
            buildList {
                add(uid)
                addAll(selectedFriendUids)
            }.distinct()
        } else {
            listOf(uid)
        }

        // Equal-parts integer paise distribution with remainder assigned to first participants.
        val count = participantIds.size.toLong()
        val baseShare = totalPaise / count
        val remainder = totalPaise % count
        val shares = LinkedHashMap<String, Long>(participantIds.size)
        participantIds.forEachIndexed { index, participantUid ->
            shares[participantUid] = baseShare + if (index < remainder) 1L else 0L
        }

        isSaving = true
        clearError()
        saveBtn.isEnabled = false
        saveBtn.text = getString(R.string.quick_add_saving)

        val db = FirebaseFirestore.getInstance()
        val docRef = db.collection("expenses").document()

        val splitInputs = if (isSplit) {
            participantIds.associateWith { 1.0 }
        } else {
            null
        }

        val payload = hashMapOf<String, Any?>(
            "id" to docRef.id,
            "title" to title,
            "totalPaise" to totalPaise,
            "category" to selectedCategoryKey,
            "createdAt" to System.currentTimeMillis(),
            "receiptUrl" to null,
            "isSplit" to isSplit,
            "paidByUid" to uid,
            "splitMode" to if (isSplit) "parts" else null,
            "participantIds" to participantIds,
            "shares" to shares,
            "splitInputs" to splitInputs,
            "isSettlement" to false,
            "createdByUid" to uid,
            "updatedAt" to FieldValue.serverTimestamp(),
        )

        val mainHandler = Handler(Looper.getMainLooper())
        val pendingSync = Runnable {
            if (isFinishing || isDestroyed) return@Runnable
            refreshWidget()
            Toast.makeText(applicationContext, "Waiting to sync. Check Monetra for updates.", Toast.LENGTH_LONG).show()
            finish()
        }
        mainHandler.postDelayed(pendingSync, 2200L)
        docRef.set(payload).addOnCompleteListener { result ->
            mainHandler.removeCallbacks(pendingSync)
            // Re-query the ledger instead of adding again if Flutter already synced the write.
            refreshWidget()
            if (isFinishing || isDestroyed) return@addOnCompleteListener
            if (result.isSuccessful) {
                Toast.makeText(applicationContext, "Saved · ${money.format(totalPaise)}", Toast.LENGTH_SHORT).show()
                finish()
            } else {
                isSaving = false
                saveBtn.isEnabled = true
                setupModeUi()
                showError("Could not save. Check your connection and try again.")
            }
        }
    }

    private fun refreshWidget() {
        val intent = Intent(this, ExpenseTrackerWidgetProvider::class.java).apply {
            action = ExpenseTrackerWidgetProvider.ACTION_REFRESH_WIDGET
        }
        sendBroadcast(intent)
    }

    private fun showError(message: String) {
        if (errorText.visibility != View.VISIBLE) {
            beginFormTransition()
        }
        errorText.text = message
        errorText.visibility = View.VISIBLE
    }

    private fun clearError() {
        if (errorText.visibility == View.VISIBLE) {
            beginFormTransition()
            errorText.visibility = View.GONE
        }
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()

    companion object {
        const val EXTRA_IS_SPLIT = "extra_is_split"
        const val ACTION_QUICK_ADD_PERSONAL = "com.ayush.expenses.ACTION_QUICK_ADD_PERSONAL"
        const val ACTION_QUICK_ADD_SPLIT = "com.ayush.expenses.ACTION_QUICK_ADD_SPLIT"
        private const val STATE_IS_SPLIT = "state_is_split"
        private const val STATE_CATEGORY = "state_category"
        private const val STATE_SELECTED_FRIENDS = "state_selected_friends"
    }
}
