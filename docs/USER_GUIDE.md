# Monetra — User Guide

Welcome to **Monetra**, your fast, privacy-first app for tracking personal spending across global currencies (`USD`, `EUR`, `GBP`, `INR`, `AED`, `SGD`, `AUD`, `CAD`, `JPY`, `CHF`) and splitting bills with friends from **one unified ledger**.

---

## 1. Getting Started

### Step 1: Sign in
Choose **Continue with Google** or **Continue with email**. To register with a password, choose **Create an account**, enter your email and password, then choose **Send verification link**. Open the Firebase email, return to Monetra and tap **I’ve verified my email**. To recover your password, choose **Forgot password?** and request a reset link. Check your inbox and Spam folder for both types of links. After setting your new password, return to sign in.

If you joined with Google, sign in with Google and choose **Account & Settings → Set a password** to use email sign-in with the same expenses and username.

### Step 2: Pick Your Permanent `@username`
On your very first login, you'll land on **Choose Username**:
1. Enter a unique lowercase handle (`3–20` characters using only letters `a–z`, numbers `0–9`, and underscores `_`, such as `ayush_01`).
2. Check the live preview (`Friends will see you as: @ayush_01`).
3. Tap **Save & Continue**.

> **Important:** Your `@username` is **permanent** once claimed so your friends' split ledgers stay consistent. If you accidentally picked the wrong Google account before saving, tap the **Switch account** icon in the top-right corner.

### Step 3: Startup Guide & First-Entry Interactive Button Tour
After claiming your `@username`:
1. The **Startup Tour** introduces Monetra's Bunny Assistant, personal/split ledger, AI receipt scanner, and budget tools.
   Tap **Customize Bunny** (sliders) in the guide or AI Coach to pick Auto, Classic, Headset or Crown and adjust speaking speed. Auto follows the guide step. Voice, speed and appearance are saved on this device.
2. When you first enter the Home Dashboard, an **Interactive Button Tour** highlights **every main control on screen** (`Guide & Settings`, `Personal | Split & Search`, `Spend Chart & AI Insights`, `Add Expense/Split`, `AI & Voice`, `Budget & Stats`, and the `Bottom Navigation Dock & Quick Menu`) with optional voice explanations.
3. You can replay either walkthrough anytime from **Quick Menu (`Grid icon`) > More tools > Interactive Button Tour** or **Settings > Help & Legal**.

---

## 2. Personal vs. Split Mode & Display Currency

Unlike apps where personal expenses and shared bills live in separate silos, Monetra keeps **everything in one synced ledger**, formatted in the display currency of your choice (**Settings > Appearance > Display Currency**):

### How the Top Toggle Works
Use the segmented toggle at the top of the home screen to switch between:

- **Personal Mode (`Personal`)**
  - Displays **Your Total Spend** across every expense you are part of.
  - Solo expenses count 100% toward your total.
  - Shared splits automatically count **only your share**!  
    *Example:* If you pay `$100.00` (or `₹100.00`) for lunch and split it `50/50` with a friend, your **Personal** tab counts `$50.00` (`₹50.00`)—your actual cost.

- **Split Mode (`Split`)**
  - Displays every shared bill (`Total ... • paid by ...`) and calculates your overall net position:
    - **Overall You Get** *(green)*: Friends owe you more than you owe them.
    - **Overall You Owe** *(red)*: You owe more across active splits.
    - **All Settled** *(grey)*: Everyone is squared up!
  - Tap any row in either tab to view details, attach/view receipts, edit shares, or delete the expense. *(Note: Editing or deleting a shared split updates it in real time for all participants.)*

---

## 3. Splitting Bills & Auto-Friending Friends

### Adding a Friend (Privacy-First Lookup)
Strangers never appear in public search lists in Monetra.
1. In **Add Expense** (with **Split** selected), tap **Add Friend** to open **Add Friend to Split**.
2. **Existing Friends:** Start typing a friend's `@username`, display name, or email to filter instantly.
3. **Someone New (First Split):**
   - Type their **exact complete email address** (for example, `rahul@gmail.com`).
   - Tap **Find "rahul@gmail.com"** (they must have signed in to Monetra at least once).
   - Tap their card to add them to the split.
4. **Automatic Mutual Friending:** As soon as you save that first shared split, you and your split partners are **automatically added to each other's friend lists**—no friend requests needed! Next time, they show up immediately in autocomplete.

### Choosing Who Paid & How to Split
Inside the **Split** section:
- **Paid By:** Tap the chip for whoever actually paid the merchant (**You** or any friend in the split).
- **Split Method:** Switch cleanly between three math-exact modes (calculated to the paisa):
  1. **`Parts` (`pt`):** Defaults to `1:1:1` equal sharing. Change weights (like `2` parts for someone who ordered extra) and the app divides proportionally, automatically adjusting any 1-paisa rounding remainder so totals always match.
  2. **`%`:** Assign percentage shares that total `100%`. A live banner warns if you are under or over `100%`.
  3. **`₹ Exact`:** Type exact rupee amounts per person (`₹`). The status banner confirms when the assigned shares match the bill total (`Split matches ₹...`).
- **Reset equal:** Tap **Reset equal** anytime to rebalance everyone evenly in the selected mode.

### Settling Up Balances
1. Open the **Split** tab (or a friend's balance summary) to see who owes whom.
2. Tap **Settle Up** (or record a settlement entry) after paying via cash or directly through your UPI app.
3. Recording the settlement updates your net balance back toward **All Settled** for both you and your friend.

> **Reminder:** Monetra tracks informal IOUs and balances only—real-money settlements between friends occur directly outside the app (such as cash, bank transfer, or direct peer-to-peer UPI) and are not held or transmitted by the app.

---

## 4. AI Quick Entry & Smart AI Tools

Tap the **AI Sparkle button (`Quick AI Entry`)** on the home screen to log faster using AI. Monetra tries Google Gemini first and can use Groq if Gemini is unavailable.

### 4.1 Natural-Language Sentence Entry
Type a casual sentence describing what happened, such as:
- *"Paid 100 for lunch split with Rahul"*
- *"Auto ride 80"*
- *"DMart groceries 1450"*

Tap **Extract Details**. Monetra extracts the title, INR amount, category (`Food`, `Travel`, `Shopping`, `Bills`, `Entertainment`, or `Other`), split status, and matches mentioned names/`@usernames` against your known friends.

### 4.2 Receipt & Bill Photo Scan
1. Tap **Upload Bill Photo** (from Gallery or Camera).
2. The app resizes and compresses the image on-device so scans are fast even on mobile data.
3. Monetra reads the grand total, merchant/title, and category **while simultaneously attaching the receipt photo** to your expense draft—so you never need to pick the same photo twice!

### 4.3 Always Review on `Confirm AI Expense`
Whether AI extracts every field or leaves an uncertain field blank, **Monetra never saves blindly**. It always opens **Confirm AI Expense** so you can:
- Verify the INR amount, title, and category
- Confirm who paid and review exact participant shares
- Tap **Confirm & Add Expense** only when everything looks right

### 4.4 Itemized Bill Splitting & AI Financial Insights
- **Itemized Bill Splitting:** On long restaurant or grocery receipts, use itemized scanning/entry to assign individual line items (plus shared tax, service charge, or discounts) to specific people before computing each person's exact `₹` share.
- **AI Financial Insights & Spending Coach:** View category trends (Food vs. Travel vs. Bills), monthly personal-share summaries, and practical budgeting tips tailored to your ledger. *(AI insights are informational aids only and not licensed financial or tax advice.)*

> **Privacy Reminder:** Never type or upload sensitive identity or banking documents (Aadhaar, PAN, passport, driving license, ATM/credit cards, or bank passbooks) into AI prompts or receipt uploads.

---

## 5. Home-Screen Widgets, Quick Tools & Daily Reminders

### 5.1 Android Home-Screen Widget (`4×3` Resizable)
Add the **Monetra** widget from your Android launcher's widget picker:
- **Live Totals at a Glance:** Shows **Personal spend**, a color-coded Split status pill (**You get** / **You owe** / **All settled**), and a **Refresh** icon.
- **Scrollable Recent Feed:** Scroll your 25 most recent expenses right from your home screen; tap any row to open the full app.
- **Instant Quick-Add Overlay:** Tap **Personal** or **Split** on the widget to launch a floating quick-add sheet **directly over your home screen** without waiting for the full app to load! Pick an amount, short title, category chip, and (in Split mode) tap friend chips for an instant equal split.

### 5.2 Quick Settings Tile (`Quick Expense`)
1. Swipe down twice from the top of your Android screen to open **Quick Settings**.
2. Tap the **Edit (pencil)** icon and drag **Quick Expense** into your active tiles.
3. Now, from *any* app or screen, swipe down and tap **Quick Expense** to pop open the Quick Add overlay in one tap.

### 5.3 App Icon Shortcuts
Long-press the **Monetra** icon on your launcher to jump straight to:
- **Add Personal** (`Add Personal Expense`)
- **Add Split** (`Add Split Expense`)

### 5.4 Daily Evening Expense Reminder
After sign-in (and granting notification permission on Android 13+ / iOS), Monetra schedules a gentle **9:00 PM** local reminder (`Log today's expenses`). Tapping the notification opens **Add Expense** directly so you can capture spends before bed. You can adjust or mute reminders in your device's notification settings or in-app Settings.

---

### Report an AI response

Select **Report response** below a spending summary or answer. Remove private details from the text and choose **Send report**. Monetra receives the edited text and your account ID for review. Your original question is not attached separately.

## 6. Free access

Monetra is free. AI features share up to 15 server requests per day. Each day you can use up to 8 quick entries, 4 bill scans and 3 coach or itemized split requests. The server accepts up to 6 AI requests per minute. A Groq retry counts as part of the same request. Manual expense entry is available without AI.

## 7. Troubleshooting & Privacy Controls

### Common Troubleshooting
- **Can't find a friend by email:** Ask them to open Monetra and complete **Continue with Google** (and `@username` setup) once first, and verify exact spelling with no extra spaces.
- **Widget says "Please sign in inside Monetra first" or shows old numbers:** Open the main app to ensure you are signed in, then tap the **Refresh** button on the top-right of the widget.
- **AI missed a field or hit a quota limit:** Fill in any blank fields manually on **Confirm AI Expense**. If you see a rate-limit cooldown, wait for the timer reset or continue logging manually—manual entry is always unlimited!
- **Receipt upload failed or timed out:** Ensure the image is under `5 MB`, check your internet connection, or try picking from gallery after cropping. Note that even if receipt upload fails during an AI scan, your extracted expense draft is still preserved so you don't lose your work.
- **Not receiving 9:00 PM reminders:** Check **Android Settings > Apps > Monetra > Notifications** (ensure permission is allowed) and disable aggressive battery optimization if your OEM pauses background alarms.

### Your Privacy Controls
- **Remove a Receipt:** Open the expense, tap the `×` icon next to the receipt preview, and tap **Save Changes**.
- **Export Your Data:** Open **Settings / Profile > Privacy & Data > Export Ledger** to download a copy of your expenses and splits.
- **Delete Your Account:** Open **Settings / Profile > Privacy & Account > Delete Account** to permanently erase your profile and personal records (or contact ayushgohil7899@gmail.com).

Need help? Email ayushgohil7899@gmail.com. Never send passwords or account links.

## Share a payment receipt on Android

After a successful payment, tap **Share receipt** in your UPI app and choose **Monetra**. You can also share a screenshot from Photos. Share an image up to 3 MB or payment text. PDF statements are not supported.

Check the merchant, amount, date and category. Correct any field or choose **Edit or Split with Friends** for the full editor. Tap **Confirm & add** to save a personal expense. Closing the sheet without confirming discards the draft.

Monetra reads common INR payment messages locally. If needed, you can allow AI to read other messages or images, or choose **Enter Details**. To reset this choice, open **Settings > Share to Track > Ask before AI scans**.


## Android home screen

Long-press the home screen, open Widgets, and find Monetra. The dashboard shows recent entries. Bunny balance shows your personal total in a square. Bunny shortcuts gives you Personal and Split buttons without displaying amounts. Choose the shortcut bar if you prefer to keep balances off your home screen.
