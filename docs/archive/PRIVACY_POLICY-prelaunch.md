# Privacy Policy

**Effective Date:** `[DD Month YYYY]`  
**Last Updated:** `[DD Month YYYY]`  
**App Name:** Monetra  
**Data Fiduciary / Developer:** Ayush Gohil  
**Registered Location:** `[City, State, India]`  
**Support & Privacy Contact:** ayushgohil7899@gmail.com

---

## 1. Overview

Ayush Gohil ("we", "our", or "us") builds and operates the **Monetra** mobile application (the "App") to help individuals worldwide track personal expenses in their preferred currency (`USD`, `EUR`, `GBP`, `INR`, `AED`, `SGD`, `AUD`, `CAD`, `JPY`, `CHF`) and split shared bills with friends.

This Privacy Policy explains what personal data we collect, why we process it, which third-party service providers help us deliver App features, how long we keep data, and how you can exercise your privacy rights worldwide—including under the **EU/UK General Data Protection Regulation (GDPR)**, the **California Consumer Privacy Act (CCPA/CPRA)**, India's **Digital Personal Data Protection (DPDP) Act, 2023**, **Google Play Data Safety** standards, and **Apple App Store** privacy requirements.

By signing in to and using Monetra, you acknowledge the practices described in this Privacy Policy and consent to the processing of your personal data strictly for the purposes stated below.

---

## 2. Data We Collect

**Bunny voice and appearance.** The app stores your mascot, narration speed and mute preferences on this device. When you choose dictation, the device’s speech recognition service processes microphone audio and may use its provider’s servers. Monetra receives the transcript. Text submitted for AI features goes through Firebase to Gemini in release builds. The device’s speech synthesizer reads guidance and AI replies aloud. Mute Bunny if you prefer to read these privately.

We follow data minimization principles and collect only the information needed to run your personal ledger, shared splits, optional AI assistance, receipt backups, and Pro plan verification.

### 2.1 Account & Profile Information
Firebase Authentication handles Google and email/password sign-in. The app passes email credentials to Firebase for authentication and does not store your password in your expense profile. Your profile includes the following fields.
- **Firebase User ID (`uid`)**: A unique internal account identifier.
- **Email Address (`email`)**: Stored in normalized lowercase to identify your account and allow new split partners to locate you strictly by exact email match.
- **Display Name (`displayName`)**: Your Google profile name (or email prefix if none is provided) shown to your split friends.

We request only the Google email/profile scope required for authentication. We **never** access your Google password, Gmail messages, Google Drive, or Google Contacts.

### 2.2 Permanent Handle (`@username`) & Friend Connections
- **`@username`**: On first login, you choose a unique lowercase handle (`3–20` characters using letters, numbers, or underscores). This handle is locked in our directory so friends you have already split with can find and tag you quickly.
- **Friend List (`friendUids`)**: A list of user IDs of people with whom you have participated in a shared split. Strangers are never browsable in public search; someone new can only be added by typing their **exact complete email address**.

### 2.3 Expense Records, Split Balances & Receipts
- **Ledger Entries**: Expense title, amount in minor units for your selected display currency, category (`Food`, `Travel`, `Shopping`, `Bills`, `Entertainment`, `Other`), timestamps (`createdAt`, `updatedAt`), split mode (`Parts`, `%`, or `Exact`), payer UID, participant UIDs, per-participant shares, net split balances, and settlement records.
- **Optional Receipt Photos (`receiptUrl`)**: If you choose to attach or scan a bill photo, the image is resized and compressed on your device before upload, and its HTTPS URL is linked to that expense record.

### 2.4 Pro Plan Payment Order & Store Verification References
If you upgrade to **Monetra Pro**:
- **Via Google Play Billing:** Google Play handles payment card/UPI billing inside Play Store's billing sheet. We store the subscription SKU (`monetra_pro_monthly`, `monetra_pro_yearly`, or `monetra_pro_lifetime`), internal verification order reference, and Play purchase token hash solely to verify active Pro entitlement and prevent replay across accounts.
- **Via Direct NPCI UPI:** We store an internal **Payment Order Reference (`tr`)**, selected plan tier, payable INR amount, order status, and timestamps, plus the **12-digit NPCI Unique Transaction Reference (UTR)** you submit solely for order reconciliation, activation, and duplicate/fraud prevention.
- **What we NEVER collect or store:** We **never** collect, access, or store your bank account login credentials, net-banking passwords, UPI PINs, OTPs, CVVs, or debit/credit card numbers. All payments occur inside Google Play Billing or your chosen UPI application (`Google Pay`, `PhonePe`, `Paytm`, or `BHIM`).

### 2.5 Device Preferences & Local Widget Cache
- **Reminder Preferences**: On-device local notification scheduling settings (by default, a daily 9:00 PM IST reminder to log expenses).
- **Home-Screen Widget Cache**: Lightweight summary figures (your Personal spend total, Split net balance text, and recent expense list cache) stored locally in platform widget storage (`SharedPreferences` on Android / App Group `UserDefaults` on iOS) so your home-screen widget stays responsive.

### 2.6 Rate-Limiting & Security Logs
To protect the App and its users from abuse, spam, brute-force account lookups, and unauthorized API consumption, we process:
- Per-user quota and rate-limit counters (for AI scans, receipt uploads, exact-email friend lookups, and UTR verification submissions).
- App integrity attestation tokens (via Firebase App Check) and minimal security/error logs (event timestamps, action type, status/error codes, and UID-scoped request counts).

---

**Android receipt sharing.** Monetra reads common outgoing UPI messages on the device. If you allow AI scanning, other shared messages or receipt images may be sent through Firebase to Gemini with participant context for draft extraction. Change this preference in Settings under Share to Track. Monetra temporarily caches shared images for review and attempts to remove the copy when the review closes. A draft is saved only after confirmation.

## 3. How We Use Your Data

We process your data solely to:
1. Authenticate you securely and maintain your `@username` identity.
2. Sync your unified Personal and Split expense ledger in real time across your devices and split participants.
3. Enable privacy-preserving friend lookup (exact email only) and mutual auto-friending when you save a shared split.
4. Parse natural-language expense prompts, bill photos, itemized splits, and optional spending insights when you invoke AI tools.
5. Store and display optional receipt images attached to your expenses.
6. Deliver on-device daily reminders and update your home-screen widget / Quick Add shortcuts.
7. Verify Pro Plan UPI payments via order references and 12-digit UTR checks, enforce fair-use rate limits, prevent fraud, and comply with applicable Indian laws.

We **do not** sell your personal data, **do not** rent your expense history to advertisers or data brokers, and **do not** show third-party behavioral ads.

---

## 4. Third-Party Processors & Service Providers

We rely on trusted infrastructure providers acting as data processors strictly on our instructions:

| Processor | Purpose in Monetra | Data Processed |
| :--- | :--- | :--- |
| **Google Sign-In & Firebase Authentication** (Google LLC) | Google or email/password login, identity verification, and session tokens | Google `uid`, email address, display name |
| **Cloud Firestore** (Google LLC) | Encrypted cloud database storing user profiles, username locks, expense/split ledgers, rate-limit counters, and Pro order/UTR verification records | Profile fields, `@username`, `friendUids`, expense records, payment order & UTR references |
| **Google Gemini AI / Firebase AI Logic** (Google LLC) | Extracts structured draft fields (title, INR amount, category, split hints) from sentences, bill photos, itemized receipts, financial insight requests, or payment verification screenshots | User-submitted text prompt, selected bill/receipt image bytes, and known friend display names/`@username` labels for participant matching |
| **Cloudinary** (Cloudinary Ltd.) | Optional cloud image hosting for expense receipts | Compressed receipt image (`JPG`/`PNG`/`WebP`, max 5 MB) returning a secure HTTPS `receiptUrl` |
| **Local Notifications (`flutter_local_notifications` & `timezone`)** | Schedules local daily expense reminders on your device | Local time preference (e.g., 9:00 PM `Asia/Kolkata`); processed entirely on-device |
| **Native Home-Screen Widgets (`home_widget`, Android AppWidget / QS Tile / Shortcuts)** | Displays Personal spend, Split net status, recent items, and enables Quick Add from your home screen | Locally cached summary totals and authenticated Firestore queries when signed in |
| **Direct NPCI UPI App Intents & Dynamic QR** | Launches your chosen UPI app (`upi://pay`) or displays a dynamic QR for Pro upgrades or voluntary settlements | Payee VPA, payee name, order reference (`tr`), amount (`am`), currency (`INR`). **No bank logins, UPI PINs, or card numbers ever touch our servers.** |

### Important Guidance on AI & Receipt Uploads
When using **Quick AI Entry**, **Bill Scanning**, **Itemized Splitting**, or **Receipt Upload**:
- **Do NOT upload sensitive identity or banking documents**, including Aadhaar cards, PAN cards, passports, voter IDs, driving licenses, debit/credit card photos, CVVs, net-banking screenshots containing account credentials, or confidential medical/legal records.
- Crop receipts to exclude sensitive personal details where possible.
- Always review AI-extracted fields on the confirmation screen before saving.

---

## 5. Data Sharing & Visibility Between Users

- **Solo Personal Expenses:** Visible only to you.
- **Shared Split Expenses:** Visible to all participants included in that split (`participantIds`). Any participant listed on a shared split can view the expense title, amount, category, payer, shares, and attached receipt URL (`receiptUrl`).
- **Friend Discovery:** Only users already in your `friendUids` list appear in your autocomplete suggestions. Other users can find your profile only if they enter your **exact complete email address**.
- **Legal Disclosures:** We may disclose information if required by a valid court order, statutory notice, or lawful regulatory/law enforcement request under applicable law.

---

## 6. Data Retention

We keep personal data only as long as necessary for the purpose collected:
- **Account & Ledger Data:** Retained while your account remains active so your expense history and split balances remain available.
- **Deleted Expenses & Receipts:** When you delete a solo expense, it is removed from Firestore immediately. When you delete a shared split, it is removed for all participants. Removing a receipt clears its link from Firestore (cached CDN copies at Cloudinary expire or are purged according to scheduled cleanup).
- **Rate-Limit & Security Logs:** Temporary abuse-prevention counters and security logs are retained only for short operational windows (typically `30–90 days`) unless needed to investigate active fraud or abuse.
- **Payment Order & Tax Records:** Pro Plan payment order records, 12-digit UTR verification logs, and invoicing metadata are retained for statutory accounting, tax, and audit compliance periods required under Indian law (typically up to `8 years` where tax/financial record laws apply).

---

## 7. Security Practices

We implement technical and organizational safeguards aligned with industry standards and Section 8(5) of the DPDP Act, 2023:
- **Encryption in Transit:** All communication with Firebase Auth, Cloud Firestore, Gemini AI, and Cloudinary uses HTTPS/TLS encryption.
- **Access Control:** Firestore Security Rules restrict expense access strictly to `participantIds` and protect profile and payment verification documents from unauthorized reads or writes.
- **App Integrity & Anti-Abuse:** Firebase App Check attestation and server-side rate limiting guard AI and database endpoints against automated abuse.
- **Device Security:** Please lock your mobile device with a PIN, passcode, or biometrics, because signed-in home-screen widgets and Quick Add shortcuts can display recent totals and create entries from an unlocked device.

---

## 8. Your Rights & Account Deletion

### 8.1 Data Export & In-App Controls
You can manage your data directly inside the App:
- **Edit or Delete Expenses:** Update or remove individual expenses or attached receipts anytime.
- **Export Your Data:** Request or generate an export of your personal expense and split history in machine-readable format (JSON/CSV) from your Privacy & Data settings (or by contacting ayushgohil7899@gmail.com).
- **Notification Controls:** Enable, reschedule, or disable daily reminders through App settings or your device's system notification settings.

### 8.2 Account Deletion (In-App & Web)
You may permanently delete your account at any time:
- **In-App Path:** Open **Settings / Profile > Privacy & Account > Delete Account** and confirm permanent deletion.
- **Web Path (if you uninstalled the App):** Submit a deletion request at `[https://yourdomain.com/account-deletion]` or email ayushgohil7899@gmail.com from your registered email address with the subject `Account Deletion Request`.

**What happens when you delete your account:**
- Your `users/{uid}` profile (email, display name, `@username`, friend links), personal solo expenses, and device reminder preferences are permanently deleted or irreversibly erased within `[30 days]` (typically immediately for active database records).
- Shared split records involving other users may either have your personal identifiers anonymized (to preserve accurate financial math for remaining participants) or be deleted where no other participant relies on them.
- Any Pro Plan payment orders/UTR records required by tax or fraud-prevention laws are retained solely in restricted compliance storage and never used for product features.
- Note: Deleting your account does **not** automatically cancel any external store-managed subscription (if ever enabled on Google Play or Apple App Store); manage store subscriptions directly in your Google Play or Apple ID settings.

### 8.3 Rights Under India's DPDP Act, 2023
If you are in India, you are a **Data Principal** with the following rights under the Digital Personal Data Protection Act, 2023:
1. **Right to Access Information (Section 11):** Obtain a summary of your personal data being processed, the processing activities undertaken, and the identities of processors with whom data is shared.
2. **Right to Correction, Completion, Updating & Erasure (Section 12):** Request correction of inaccurate data (note: `@username` locks are permanent for ledger integrity unless you delete your account) or erasure of personal data no longer needed for its purpose.
3. **Right to Withdraw Consent (Section 6):** Withdraw consent at any time via account deletion or disabling optional permissions (camera, photos, notifications). Withdrawal does not affect processing already performed lawfully prior to withdrawal.
4. **Right of Grievance Redressal (Section 13):** Raise privacy complaints with our Grievance Officer using the contact details below before escalating to the Data Protection Board of India (DPBI).
5. **Right to Nominate (Section 14):** Nominate another individual to exercise your DPDP rights in the event of your death or incapacity by writing to ayushgohil7899@gmail.com.

### 8.4 Global Privacy Rights (EU/UK GDPR & California CCPA/CPRA)
If you reside in the EEA, United Kingdom, or California (USA):
- **Right to Know, Access & Portability:** Export your ledger anytime in JSON format from Settings or email ayushgohil7899@gmail.com.
- **Right to Deletion:** Delete your account in-app or via web request to erase your profile, personal expenses, and stored preferences.
- **No Sale or Cross-Context Sharing:** Monetra never sells or rents your personal information and never shares ledger data with ad networks or data brokers.
- **International Transfers:** Cloud infrastructure runs on Google Firebase and Google Cloud regions governed by Standard Contractual Clauses (SCCs) or equivalent safeguards.

---

## 9. Google Play Data Safety & App Store Summary

For transparency across mobile app stores:
- **Data Collected:** Name, Email Address, User ID (`uid` / `@username`), User-Entered Financial Records (expenses, splits, optional Pro store/payment verification references), Optional Photos (receipt images), and Security/Rate-Limit Diagnostics.
- **Data Shared:** Monetra does **not** share user data with third-party advertisers or data brokers. Data is transmitted only to essential service processors listed in Section 4 and to split participants you explicitly include.
- **Encryption in Transit:** Yes (HTTPS/TLS).
- **Deletion Available:** Yes (in-app and via web/support request).

---

## 10. Children's Privacy

Monetra is not intended for children under the age of 18 (under India's DPDP Act, 2023) or under 13–16 (or the applicable digital consent age in your country) without verifiable parental or legal guardian consent. We do not knowingly collect personal data from minors without such consent. If you believe a minor has provided personal data without consent, contact ayushgohil7899@gmail.com so we can promptly delete it.

---

## 11. Changes to This Privacy Policy

We may update this Privacy Policy as we add features or respond to legal and regulatory updates. When we make material changes, we will update the "Last Updated" date above and provide notice inside the App.

---

## 12. Grievance Officer & Contact Details

In accordance with India's Information Technology Act / DPDP Act, 2023, you may contact our Grievance Officer / Privacy Team for any privacy questions, data access/export requests, or complaints:

- **Entity / Developer Name:** Ayush Gohil
- **Grievance Officer:** `[Grievance Officer Name]`
- **Email:** ayushgohil7899@gmail.com
- **Address:** `[Street Address / Office, City, State, PIN Code, India]`
- **Privacy Policy URL:** `[https://yourdomain.com/privacy]`
- **Account Deletion URL:** `[https://yourdomain.com/account-deletion]`

We aim to acknowledge privacy grievances within `[48 hours]` and resolve them within `[15–30 days]` or within the timeframe prescribed by applicable Indian law.
