# Monetra user guide

Use Monetra to record expenses, check shared bills and review past spending. Monetra does not move money. Record settlements only after a payment has happened elsewhere.

## Sign in and get started

Choose **Continue with Google** or **Continue with email**. To register by email, choose **Create an account**, enter your email and password and select **Send verification link**. Check your inbox and Spam folder. Open the Firebase link, return to Monetra and choose **I’ve verified my email**.

If you forget your password, select **Forgot password?** on the email screen. Request a reset link, check Spam and set a new password from the email. Return to sign in. If you started with Google, sign in with the same Google account and choose **Account & Settings → Set a password** to use both methods with your records.

Choose a permanent username using 3–20 lowercase letters, digits or underscores. Review the sharing terms before confirming. Your display name and handle identify you to split partners. Avoid putting contact information in your name.

Follow Bunny’s introduction. Use the voice controls to mute narration or adjust the speed. Replay the walkthrough from Settings or the interactive button tour from the quick menu.

## Record a personal expense

1. Select **Personal** and tap the add button.
2. Enter an amount and title. Check the category and date.
3. Save and confirm the entry appears in your list. Tap an entry to edit it.

Use search to find records. Open Settings to choose a display currency. Changing the currency changes formatting without converting past amounts.

## Split a bill

1. Start an expense in **Split**. Add partners using their exact email or handle. Make sure you selected the intended people.
2. Select who paid. Use equal parts, weighted parts, percentages totalling 100% or exact amounts adding up to the bill.
3. Check each share before saving. Shared records and edits are visible to the participants. The first split can add partners to your friend list.
4. After a payment outside Monetra, choose **Settle Up**, check the person and amount and choose **Record Settlement**. This changes the recorded balance only.

If you pay ₹600 and split equally with two friends, each share is ₹200. Personal spending includes your ₹200 share. The other ₹400 is the amount owed to you before any settlements.

## Spending Insights

Open **Spending Insights** and choose **Analyze My Spending**. Bunny calculates your share, categories and outstanding balances on your device. Settlements change balances without adding new spending. Figures reflect the entries currently loaded by Monetra, up to 300 records. Hidden bills are excluded.

Try **How much did I spend on food this month?**, **What is my top category?** or **Who owes me money right now?** You can use today, yesterday, this month or last month for spending totals. Questions use supported phrases. They do not generate financial recommendations. Use **Spending Stats** for the category report and **Weekly Wrapped** for a recap.

## Enter a note or scan a receipt

Open **Quick AI Entry**. Type a note such as “Lunch 280 with Sam” or use the microphone. You can also select a receipt from your gallery, take a picture, or scan an itemized bill and assign the items. Review the amount, date, currency, payer and participants. Correct mistakes before saving.

Cloud extraction sends the note or selected image through Vercel to a configured provider, Groq or Google Gemini. Remove identifying details, bank information and private payment references first. Never share passwords or PINs. You can decline and enter the expense manually. A scan does not automatically attach a hosted photo. Where separate attachment uploads are enabled, anyone with the Cloudinary link could see the file.

Daily limits are 8 note extractions, 4 bill scans and 3 itemized scans. The server also limits each user to 15 AI requests a day and 6 a minute. Provider fallback shares one server request. Manual entries and on-device spending questions do not use AI quota.

## Share a receipt from Android

In your payment or gallery app, select **Share** and choose **Monetra**. Send plain text or a JPG, PNG or WebP image up to 3 MB. Common payment messages are read locally. When needed, Monetra asks before using cloud extraction. If you agree, this preference applies to future shares on this device. To reset it, open **Account & Settings → Share to Track → Ask before AI scans**. Check the draft and confirm to save. Cancel if a receipt is duplicated or unclear.

## Permissions and reminders

Microphone access is optional for dictation. You can type instead. Notifications are optional and reminders start off. Turn on the daily reminder in Settings and choose a time. On Android, open **Account & Settings → App permissions** to check or change microphone and notification access. Return to Monetra and retry the feature after granting permission. Use the system photo picker or camera for a selected receipt. Monetra does not require access to your full gallery, SMS or contacts.

## Widgets and shortcuts

Long-press an empty part of your Android home screen, open Widgets and find Monetra. Choose **Monetra** for the summary, **Bunny balance** for a compact total or **Bunny shortcuts** to add expenses without displaying your balance. Anyone who sees your home screen may see a balance widget. You can also add **Quick Expense** from the Quick Settings tile editor.

## Reports, privacy and help

- Below a summary or answer, choose **Report response**. Remove private details before sending the text for review.
- Open **Account & Settings → Sharing controls** to report a shared bill. Open the menu next to a person to report, block or unblock them. Blocking hides that person and related bills on this device, including totals. It does not delete shared data or prevent the other person from recording activity on their own device.
- **Export Data (JSON)** saves a copy of your account records. Keep it private.
- **Delete Account** removes your account and personal records. Confirm your identity if prompted. Shared records can remain for other participants. See the Privacy Policy for retention details.
- For support or a deletion request, email ayushgohil7899@gmail.com. Do not send credentials, verification links or private receipts.

## Import expenses from another app

Export your records as CSV from the other app. In Monetra, open **Account & Settings → Import expenses** and choose the file. On Android, you can also share supported CSV or JSON files directly to Monetra. Review the detected entries and skipped rows, then confirm. The file is parsed on your device. Confirmed personal expenses sync to your Monetra ledger.

A CSV needs Date in YYYY-MM-DD format, Amount in decimal notation, and Title or Description. Comma, semicolon and tab delimiters are supported. Category, Currency and Type are optional. Use Expense or Debit for negative outflows and supply Currency if the file contains mixed currencies. Entries without currency use the currently selected display currency. Import up to 300 rows and 1 MB per file.

You can also restore personal entries from Monetra's JSON export. Shared bills, settlements, income, transfers and hosted attachments are excluded. Monetra skips previously saved import IDs. Separate identical purchases within one export are kept.

### Splitwise and Money Manager

In Splitwise on the web, open a group or friend, then choose **Settings → Export as spreadsheet**. Open the CSV in Monetra and select your column. If your name appears twice, check the column order in the original export before selecting it. Monetra estimates your personal outlay for rows with a single net creditor using the assumption that one person paid the full bill. Review the preview before confirming. Rows with ambiguous balances, payments, totals and currencies other than the selected currency are skipped. The import does not recreate the shared group or carry over amounts owed.

For Realbyte Money Manager, save a spreadsheet as UTF-8 CSV before importing. A Money Manager layout with Account and Income/Expense columns supports month-first dates such as 11/15/2023. Income and transfers are skipped.

If you only have a friend's mobile number, open **Add Friend to Split → Copy invite to send by text** and paste the invite into your messaging app. After they choose a Monetra username, ask them to send it to you. Search for that exact @username or email in Monetra. The app does not import contacts or link an exported phone number to an account.
