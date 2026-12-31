# Terms and Conditions

**Effective Date:** `[DD Month YYYY]`  
**Last Updated:** `[DD Month YYYY]`  
**App Name:** Monetra  
**Operated By:** Ayush Gohil  
**Registered Location:** `[City, State, India]`  
**Support & Billing Contact:** ayushgohil7899@gmail.com

---

## 1. Acceptance of Terms

Welcome to **Monetra** (the "App"), operated by Ayush Gohil ("we", "our", or "us"). By downloading, signing in to, or using the App, you agree to be bound by these Terms and Conditions ("Terms") and our **Privacy Policy**.

If you do not agree to these Terms, please do not use the App.

### Eligibility
You must be at least 18 years old and legally competent to enter into a binding contract under the Indian Contract Act, 1872 (or using the App with verifiable consent and supervision of a parent or legal guardian where permitted by law).

---

## 2. Accounts, Sign-In & Permanent `@username`

1. **Authentication:** Sign in with Google or an existing Firebase email and password account. Keep your credentials and signed-in devices secure.
2. **Permanent `@username`:** On first login, you must reserve a unique lowercase handle (`3–20` characters containing only `a–z`, `0–9`, and `_`).
   - Once claimed, your `@username` is locked to your account to keep split records consistent across participants and cannot normally be renamed without deleting your account.
   - You must not claim handles that impersonate another person/brand or contain offensive, abusive, or misleading words. We reserve the right to reclaim handles that violate these rules.
3. **Friend Lookup & Auto-Friending:** To protect user privacy, Monetra does not offer a public user directory. Adding someone new to a split requires entering their **exact complete email address**. Saving a shared split with 2 or more participants automatically adds those participants to each other's friend list for future splits.

---

## 3. Ledger, Split & Settlement Disclaimer (Not a Bank, NBFC, or Escrow)

> **IMPORTANT FINANCIAL DISCLAIMER:**  
> **Monetra is a personal bookkeeping and informal group IOU/ledger tool only.**
>
> - The App records user-entered personal expenses, split ratios (`Parts`, `%`, `Exact`), net balances (`Overall You Get` / `Overall You Owe`), and settlement markers strictly for informational tracking.
> - **Ayush Gohil and Monetra are NOT a bank, Non-Banking Financial Company (NBFC), Payment Aggregator, Payment System Provider (PSP), money transmitter, escrow service, or debt collection agency.**
> - We do not hold, pool, custody, guarantee, or transfer funds between users. Any real-money settlement between split participants (whether via cash, bank transfer, or peer-to-peer UPI) happens directly between those individuals outside our control.
> - Shared splits allow participants to view, edit, or delete records they participate in. You are solely responsible for resolving interpersonal expense disagreements with your split partners.

---

## 4. AI Extraction & Insights Accuracy Disclaimer

> **IMPORTANT AI DISCLAIMER — VERIFY BEFORE SAVING:**  
> **Monetra uses Google Gemini AI to assist with natural-language quick entry, receipt/bill photo scanning, itemized bill splitting, and optional spending insights/coaching.**
>
> - AI extraction is assistive only and **can make mistakes** (including misreading handwritten totals, taxes, discounts, service charges, dates, categories, or friend names).
> - **You MUST review and verify all AI-extracted amounts, titles, categories, payers, and split calculations on the confirmation screen (`Confirm AI Expense`) before saving.**
> - **Ayush Gohil is not liable for accounting errors, miscalculated splits, or financial losses resulting from unverified AI-extracted values.**
> - AI spending insights, budget nudges, and coach tips are general informational summaries of your own entered data and **do NOT constitute licensed financial, investment, tax, legal, or accounting advice**.

---

## 5. Acceptable Use & Fair-Use Rate Limits

### 5.1 Prohibited Conduct
You agree NOT to:
- Attempt to scrape, enumerate, or probe user email addresses or `@username` records using automated scripts or repeated exact-email searches.
- Bypass, tamper with, or reverse-engineer Firebase App Check, Firestore security rules, API quotas, or client binaries.
- Upload illegal, defamatory, sexually explicit, copyrighted, malicious, or non-receipt content (including sensitive government IDs like Aadhaar/PAN or payment card photos) to Cloudinary or Gemini AI.
- Submit fabricated, altered, expired, duplicate, or someone else's 12-digit UPI UTR / payment confirmation screenshot to claim Pro access.
- Use the App for commercial money laundering, unlawful lending, or fraudulent invoicing.

### 5.2 Fair-Use Quotas & Rate Limits
To maintain reliability and prevent automated abuse, we enforce fair-use rate limits across both Free and Pro tiers:

| Feature Area | Purpose of Rate Limit | Fair-Use Enforcement |
| :--- | :--- | :--- |
| **AI Quick Entry, Bill Scans & Insights** | Protects Gemini AI compute quotas and app responsiveness | Daily/monthly request caps per user tier; max input length and `5 MB` image cap |
| **Receipt Uploads (Cloudinary)** | Prevents storage abuse and excessive bandwidth use | Compressed image resize (`1280px`), `5 MB` max file size, and reasonable daily/total upload quotas |
| **Exact-Email Friend Lookup** | Prevents email harvesting/enumeration | Per-minute and daily lookup throttling for non-friend searches |
| **Pro Payment / UTR Verification** | Prevents brute-force or replay attacks | Strict cooldowns and lockout on repeated invalid/duplicate UTR submissions |

Current tier limits are displayed inside the App before upgrade. Exceeding fair-use limits may temporarily throttle requests (`HTTP 429` / cooldown timer), and persistent abuse may result in account suspension.

---

## 6. Free Plan vs. Pro Paid Plan

### 6.1 Free Plan
The **Free Plan** includes core personal and group expense management:
- Google Sign-In, permanent `@username`, unified Personal & Split ledger (`Parts`, `%`, `₹ Exact`).
- Exact-email friend lookup and mutual auto-friending.
- Local daily reminders and Android home-screen widget / Quick Add shortcuts.
- Starter fair-use allowance for AI Quick Entry, receipt uploads, and data export.

### 6.2 Pro Paid Plan
**Monetra Pro** unlocks expanded productivity and AI capabilities as shown in the App's Plan & Upgrade screen, which may include:
- Higher fair-use quotas for AI Quick Entry and receipt/bill photo scans.
- Itemized bill splitting and AI financial insights / spending coach tools.
- Extended receipt attachment limits and priority support.

Exact pricing in your local store currency or INR (including applicable regional taxes/GST/VAT, if any), billing duration (monthly, annual, or lifetime pass), and active inclusions are clearly displayed in-app before you initiate payment. We reserve the right to update Pro plan pricing or features for future purchases with prior notice; active paid periods already granted will remain honored through their paid term.

---

## 7. Google Play Billing & Direct NPCI UPI Checkout

### 7.1 Google Play Billing (Android)
When you purchase or subscribe through **Google Play Billing**:
1. **Available SKUs:** Monthly auto-renewing subscription (`monetra_pro_monthly`), Annual auto-renewing subscription (`monetra_pro_yearly`), and Lifetime one-time non-consumable unlock (`monetra_pro_lifetime`).
2. **Auto-Renewal & Cancellation:** Subscriptions renew automatically through Google Play at the end of each billing cycle unless cancelled in **Google Play Store > Payments & subscriptions** at least 24 hours before renewal. Deleting your in-app account does not cancel an active Google Play subscription.
3. **Restore Purchases:** Tap **Restore Purchases** on the Pro Plan screen after reinstalling or switching Android devices signed into the same Google Play account.

### 7.2 Direct NPCI UPI Payment Flow (Where Enabled)

Where Monetra offers Direct NPCI UPI payment (in India / INR) for Pro upgrades:

1. **Direct UPI Transfer:** We use Direct NPCI UPI Deep Links (`upi://pay`) and Dynamic UPI QR codes so you pay directly from your UPI app (`Google Pay`, `PhonePe`, `Paytm`, `BHIM`, etc.) to `[your-vpa@bank]`. (Your bank's standard daily UPI transaction limits still apply.)
2. **12-Digit UTR Verification:**
   - Each Pro upgrade generates a unique order reference (`tr`) and exact payable amount (`am`) in INR.
   - After completing the UPI transfer in your PSP/bank app, you submit the **12-digit NPCI Unique Transaction Reference (UTR)** (and/or verification details where requested) inside the App so our backend can reconcile and activate your Pro entitlement.
   - Each 12-digit UTR can be used **only once** for its matching order amount and payee.
3. **No Auto-Debit Mandates Unless Explicitly Enabled:**
   - One-time UPI deep-link and dynamic QR payments **do NOT create recurring auto-debit mandates or UPI AutoPay subscriptions**.
   - You will **never** be automatically charged upon expiry of a Pro pass via UPI deep link. Recurring UPI AutoPay or store billing—if ever offered as a separate option—requires your explicit consent and separate authorization inside your UPI app or app store billing sheet.
4. **App Store Channels:** When distributed through Google Play or the Apple App Store, in-app digital purchases may follow the respective store's local billing policies where mandated.

---

## 8. Refunds, Cancellations & Billing Disputes

1. **Cancellation:** Because Direct UPI Pro passes do not auto-debit, you do not need to cancel a recurring UPI mandate—your Pro access simply expires at the end of the paid period unless you choose to renew. (If you ever subscribed via Google Play or Apple In-App Purchase, cancel directly in Play Store / Apple ID subscription settings before renewal.)
2. **Refund Eligibility:** Refunds are generally available for:
   - **Verified Duplicate Payments:** You were debited twice for the same Pro order/period.
   - **Failed Activation After Verified Debit:** Money was successfully settled to `[your-vpa@bank]` with a valid 12-digit UTR, and Pro access was not activated within `[24–48 hours]` despite verification.
   - **Technical Non-Delivery:** Persistent platform-side failure preventing core Pro features after purchase, where support cannot resolve the issue within `[7 days]`.
3. **Non-Refundable Cases:** Change of mind after substantial Pro usage, expired Pro passes, or accounts terminated for submitting fraudulent/forged UTRs or violating Section 5.
4. **How to Raise a Dispute or Refund Request:** Email ayushgohil7899@gmail.com within `[7 days]` of the transaction with:
   - Your registered Google email and `@username`
   - Payment Order ID (`tr`) and **12-digit UTR**
   - Date, INR amount, and UPI app transaction receipt screenshot
   - Verified refunds are returned to the original UPI source/bank account within `[5–10 business days]`, subject to banking rails.

---

## 9. Intellectual Property

All App code, UI designs, trademarks, logos, documentation, and original assets are owned by Ayush Gohil or its licensors. You retain ownership of the expense descriptions and receipt photos you upload, while granting us a limited, non-exclusive license to store, compress, transmit, and process them strictly to provide App functionality to you and your split participants.

---

## 10. Service Availability & Modifications

Monetra depends on third-party infrastructure (Google Firebase, Google Play Billing, Google Gemini AI, Cloudinary, NPCI UPI apps in India, and mobile OS services). While we strive for high availability, we do not guarantee uninterrupted or error-free uptime and may temporarily suspend features for maintenance, security patching, or quota management.

---

## 11. Limitation of Liability

To the maximum extent permitted under applicable law:
- The App is provided on an **"AS IS" and "AS AVAILABLE"** basis without warranties of uninterrupted accuracy or fitness for any regulated accounting/tax filing purpose.
- Ayush Gohil shall not be liable for indirect, incidental, consequential, or special damages, loss of profits, interpersonal split disputes, or bank/network outages.
- Our total aggregate liability for any claim arising out of a paid Pro plan shall not exceed the fees actually paid by you to Ayush Gohil for the App in the `[3 months / 12 months]` immediately preceding the event giving rise to the claim (or the minimum statutory limit for Free users where allowed by law).

---

## 12. Termination

You may stop using the App and delete your account anytime via **Settings > Privacy & Account > Delete Account** (or by writing to ayushgohil7899@gmail.com). We may suspend or terminate access if you violate these Terms, abuse rate limits, commit UTR payment fraud, or compromise system security.

---

## 13. Governing Law & Dispute Resolution

These Terms are governed by and construed in accordance with the **laws of India**, without regard to conflict-of-law principles. Subject to applicable consumer protection laws, courts located in **`[City, State, India]`** shall have exclusive jurisdiction over disputes arising under these Terms.

---

## 14. Contact & Grievance Redressal

For customer support, billing disputes, refund requests, or legal notices:

- **Developer / Entity:** Ayush Gohil
- **Support & Disputes Email:** ayushgohil7899@gmail.com
- **Address:** `[Street Address / Office, City, State, PIN Code, India]`
- **Merchant VPA (for official Pro checkout reference only):** `[your-vpa@bank]`
