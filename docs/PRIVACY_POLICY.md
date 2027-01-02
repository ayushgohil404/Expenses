# Privacy Policy

Monetra is a free expense tracker operated by Ayush Gohil in Surat, Gujarat, India. Contact ayushgohil7899@gmail.com about privacy, corrections or deletion. Updated 1 January 2027.

## Account and verification

Firebase Authentication handles Google sign-in, email addresses, passwords, verification links and password resets. Monetra uses your email, account ID, display name and username to identify your account and connect you with split partners. The Monetra website and app send your password directly to Firebase Authentication. Our servers use account identifiers and network information to limit automated requests.

## Expenses and sharing

Firebase stores ledger entries, amounts, categories, dates, participants, balances and profile details, including legacy profile information such as previously stored UPI IDs. People who know your email or username can look up your profile. Split participants can see shared entries and relevant profile details. Changes to shared expenses affect everyone involved. Keep sensitive details out of titles and notes. Android widgets may show expense details on your home screen.

## Expense imports

Monetra reads the chosen CSV or JSON export on your device. Confirmed personal expenses sync to Firebase. Bills you review and save as splits are visible to the participants you select. If you choose AI column suggestions, the selected column labels go through Vercel to the configured AI provider. You can hide labels before sending. Monetra keeps the import file and transaction rows on your device until you save records.

## Receipts and AI

Common UPI text can be read locally. For shared receipts that need AI, we ask permission before sending the text or image for scanning. Reset that choice in Settings under Share to Track. Shared images may be cached temporarily. Review each draft before saving.

Quick entry and itemized scans ask before sending your note or selected receipt through Vercel to Groq or Google Gemini. If Gemini fails, the same request may be sent to Groq. Input may contain personal names or payment details. Remove private information before submitting. The app matches partners locally without adding the full friend list to the extraction prompt. Spending Insights and typed questions about your ledger are calculated locally.

Scanning does not automatically attach a photo. If receipt hosting is configured and you choose to upload a photo, Cloudinary hosts it. Anyone with the link can view the uploaded file.

## Reports and blocking

If you report a response, we receive the text you review before submitting. If you report a person or bill, we receive the record identifier and the reason you select. Monetra stores these reports under your account in Firestore with the submission time, type and status so we can investigate abuse. They are removed when your account is deleted. Reports are not sent to the extraction providers.

Blocked partner IDs are stored locally per signed-in account. The app hides these partners and related bills on that device. Shared records remain available to other participants and on other devices.

## Device permissions

Speech recognition may process audio on your device or through its speech provider. The app receives transcribed text. Your device reads narration aloud. You can mute narration or decline microphone access. Camera and photo access support receipt selection. Notifications support optional reminders on compatible devices. Preferences and cached data can remain on your device until cleared.

## Hosting and retention

Vercel hosts the website and API. Google Firebase provides sign-in and cloud storage. These providers may process technical logs and data outside your country. We do not sell your personal information. Cloud ledger records remain available while your account is active unless deleted earlier.

## Your choices

Use Settings to export your ledger or delete your account. You can also email ayushgohil7899@gmail.com from your registered email with the subject Delete Monetra account. We may verify ownership before proceeding. Deletion removes your sign-in, profile, lookup records and personal expenses. Shared bills remain available to other participants. Uploaded files, service logs and backups may remain separately. Contact us to request removal of an uploaded file. Clear local app or browser storage to remove cached preferences.
