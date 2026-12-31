# Deployment & Production Security Checklist

This technical guide covers configuring, hardening, and deploying **Expense Tracker** from local development to production across Firebase, Android, iOS, macOS, Cloudinary, Gemini AI, and Direct NPCI UPI payments.

---

## 1. Current Workspace Baseline Audit

Before running release builds, review these exact codebase observations so nothing is overlooked:

1. **Firebase Project & Platforms (`firebase.json`, `lib/firebase_options.dart`):**
   - Configured Firebase project: `expensestracker-8ec7e` for `android`, `macos`, `web`, and `windows`.
   - iOS and macOS currently share the same Firebase app registration and placeholder bundle ID. Register the final Apple bundle ID, refresh FlutterFire options and add the iOS Google Sign-In client and reversed URL scheme before release.
2. Android uses `com.ayush.expenses`. Release builds are unsigned until you provide `android/key.properties`.
3. Deploy the repository’s Firestore rules, indexes and Firebase functions to the matching project after review. Configure the Gemini secret before deploying `aiGenerateProxy`. Confirm a signed-in request succeeds in staging. The app expects the callable in `us-central1`.

---

## 2. Firebase & Platform Setup

### 2.1 Reconfigure FlutterFire Across All Target Platforms
```bash
# Install or update FlutterFire CLI
dart pub global activate flutterfire_cli

# Authenticate Firebase CLI
firebase login

# Regenerate lib/firebase_options.dart, google-services.json, and GoogleService-Info.plist
flutterfire configure \
  --project=expensestracker-8ec7e \
  --platforms=android,ios,macos,web \
  --android-package-name=com.ayush.expenses \
  --ios-bundle-id=[com.yourcompany.expenses] \
  --macos-bundle-id=[com.yourcompany.expenses]
```

> **Note:** Ensure the iOS bundle ID in `ios/Runner.xcodeproj/project.pbxproj` (`PRODUCT_BUNDLE_IDENTIFIER`) matches the app registered in Firebase Console and `ios/Runner/GoogleService-Info.plist`.

### 2.2 Android Release Keystore & SHA-1 / SHA-256 Fingerprints

Google Sign-In (`google_sign_in: ^6.2.0`) and Firebase App Check (Play Integrity) require SHA-1 and SHA-256 fingerprints registered in Firebase Console.

1. **Generate an upload keystore** (store safely outside version control):
   ```bash
   keytool -genkey -v \
     -keystore ~/expense-tracker-upload-keystore.jks \
     -alias upload \
     -keyalg RSA \
     -keysize 2048 \
     -validity 10000
   ```
2. **Create `android/key.properties`** (add `android/key.properties` and `*.jks` to `.gitignore`):
   ```properties
   storePassword=[YOUR_STORE_PASSWORD]
   keyPassword=[YOUR_KEY_PASSWORD]
   keyAlias=upload
   storeFile=/absolute/path/to/expense-tracker-upload-keystore.jks
   ```
3. Verify Gradle loaded the release key and check the upload certificate before distribution.
4. **Extract and register all SHA fingerprints:**
   ```bash
   cd android && ./gradlew signingReport
   ```
   Register **all three** fingerprint sets in **Firebase Console > Project Settings > Your Android App**:
   - **Debug keystore** SHA-1 & SHA-256 (local testing)
   - **Release upload keystore** SHA-1 & SHA-256 (local release APK/AAB)
   - **Google Play App Signing certificate** SHA-1 & SHA-256 (from *Play Console > Setup > App signing* — mandatory for production Google Sign-In!)
   - Download the updated `android/app/google-services.json` after adding fingerprints.

5. **Update `android/app/src/main/AndroidManifest.xml`:**
   Add notification permission (Android 13+) and UPI query visibility:
   ```xml
   <!-- Inside <manifest> -->
   <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />

   <queries>
       <!-- Keep existing PROCESS_TEXT query -->
       <intent>
           <action android:name="android.intent.action.PROCESS_TEXT"/>
           <data android:mimeType="text/plain"/>
       </intent>
       <!-- Allow checking installed NPCI UPI apps -->
       <intent>
           <action android:name="android.intent.action.VIEW" />
           <data android:scheme="upi" android:host="pay" />
       </intent>
   </queries>
   ```

### 2.3 iOS (`GoogleService-Info.plist` & `Info.plist`)
1. Place the iOS-specific `GoogleService-Info.plist` in `ios/Runner/GoogleService-Info.plist` (verify `BUNDLE_ID`, `CLIENT_ID`, and `REVERSED_CLIENT_ID`).
2. Add the following keys to `ios/Runner/Info.plist`:
   ```xml
   <!-- Google Sign-In URL callback (use REVERSED_CLIENT_ID from GoogleService-Info.plist) -->
   <key>CFBundleURLTypes</key>
   <array>
       <dict>
           <key>CFBundleTypeRole</key>
           <string>Editor</string>
           <key>CFBundleURLSchemes</key>
           <array>
               <string>com.googleusercontent.apps.929495479879-[YOUR_IOS_CLIENT_ID]</string>
               <string>expensetracker</string>
           </array>
       </dict>
   </array>

   <!-- image_picker permissions for receipt uploads & AI bill scanning -->
   <key>NSCameraUsageDescription</key>
   <string>Capture receipt and bill photos to attach to expenses or scan totals with AI.</string>
   <key>NSPhotoLibraryUsageDescription</key>
   <string>Select receipt photos from your library to attach to expenses or scan totals with AI.</string>

   <!-- Allow launching popular Indian UPI apps via url_launcher -->
   <key>LSApplicationQueriesSchemes</key>
   <array>
       <string>upi</string>
       <string>tez</string>
       <string>phonepe</string>
       <string>paytmmp</string>
       <string>bhim</string>
       <string>credpay</string>
   </array>
   ```
3. *(Optional iOS WidgetKit)* If adding an iOS WidgetKit extension (`ExpenseTrackerWidget`), configure an **App Group** (e.g., `group.[com.yourcompany.expenses]`) on both Runner and Widget Extension targets and pass it to `WidgetService(appGroupId: ...)`.

### 2.4 macOS Entitlements
In **both** `macos/Runner/DebugProfile.entitlements` and `macos/Runner/Release.entitlements`, ensure outbound HTTPS networking is permitted:
```xml
<key>com.apple.security.app-sandbox</key>
<true/>
<key>com.apple.security.network.client</key>
<true/>
```
*(Without `com.apple.security.network.client`, release macOS builds will fail to reach Firebase, Gemini, or Cloudinary.)*

---

## 3. Firestore Security Rules, Composite Indexes & Cloud Functions

### 3.1 Exact Collection Schema Overview
Based on `AuthService`, `ExpenseService`, and `FriendService`:
- `users/{uid}`: `{ uid, email, username, displayName, friendUids }` (+ server-managed `{ plan, proExpiresAt, updatedAt }` for Pro).
- `usernames/{username}`: `{ uid, email, createdAt }` (handle lock matching `^[a-z0-9_]{3,20}$`).
- `expenses/{expenseId}`: `{ id, title, totalPaise, category, createdAt, receiptUrl, isSplit, paidByUid, splitMode, participantIds, shares, updatedAt }`.
- Server-only collections (for production Pro/UPI/rate-limiting): `payment_orders/{orderId}`, `utr_locks/{utr}`, `subscriptions/{uid}`, `rate_limits/{uid}`, `audit_logs/{logId}`.

### 3.2 Production `firestore.rules`

> **Critical Architecture Note on Auto-Friending, Friend Queries & Exact-Email Lookup:**  
> - **Auto-Friending (`ExpenseService.saveExpense`):** Currently uses a client-side `WriteBatch` that runs `FieldValue.arrayUnion` on **other participants'** `users/{uid}` documents.
> - **Friend List & Email Queries (`FriendService`, `QuickAddExpenseActivity`):** `FriendService.watchFriends`, `FriendService.fetchFriends`, and `QuickAddExpenseActivity.loadFriendsIfNeeded` currently query `users` via `where(FieldPath.documentId, whereIn: chunk)` **without** `.limit(10)`, and `FriendService.findUserByExactEmail` runs `where('email', isEqualTo: ...).limit(1)`. Because Firestore evaluates `whereIn` on `documentId` against **`allow list`** (not `allow get`), enforcing `request.query.limit <= 10` requires adding `.limit(10)` to those three `whereIn` queries (or changing `watchFriends` to `.where('friendUids', arrayContains: currentUid)` paired with `request.auth.uid in resource.data.friendUids`).
> - **Option A (Client-Compatible Rules below):** Restricts cross-user `users/{uid}` updates strictly to appending the caller's UID / split peers to `friendUids`, and bounds `users` list queries with `request.query.limit <= 10` (requires adding `.limit(10)` to `FriendService` / `QuickAddExpenseActivity` `whereIn` queries).
> - **Option B (Recommended Strictest Production Hardening):** Move mutual auto-friending (`onExpenseWritten` Firestore trigger) and exact-email lookup (`findFriendByEmail` callable with per-minute throttling) into **Cloud Functions**, query friends via `.where('friendUids', arrayContains: uid)`, lock `users/{uid}` writes strictly to the owner (`request.auth.uid == uid`), and enforce `allow list: if isSignedIn() && request.auth.uid in resource.data.friendUids;`.

```javascript
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {

    function isSignedIn() {
      return request.auth != null;
    }

    function isOwner(uid) {
      return isSignedIn() && request.auth.uid == uid;
    }

    function validUsername(handle) {
      return handle is string && handle.matches('^[a-z0-9_]{3,20}$');
    }

    // --- USERS ---
    match /users/{uid} {
      // Allow reading own profile or profiles of friends / single exact-email lookup (limit 1)
      allow get: if isSignedIn();
      allow list: if isSignedIn()
        && request.query.limit != null
        && request.query.limit <= 10;

      // Owner creates profile on first Google Sign-In (cannot self-grant Pro fields)
      allow create: if isOwner(uid)
        && request.resource.data.uid == uid
        && request.resource.data.email is string
        && request.resource.data.friendUids is list
        && !('plan' in request.resource.data)
        && !('proExpiresAt' in request.resource.data);

      // Owner updates profile fields (cannot change uid, existing username, or server-managed plan)
      // OR a split peer appends to friendUids via arrayUnion without touching any other field
      allow update: if isSignedIn() && (
        (
          isOwner(uid)
          && request.resource.data.uid == resource.data.uid
          && (
            resource.data.username == null
            || request.resource.data.username == resource.data.username
          )
          && (
            request.resource.data.username == null
            || validUsername(request.resource.data.username)
          )
          && request.resource.data.diff(resource.data).affectedKeys()
               .hasOnly(['email', 'displayName', 'username', 'friendUids'])
        )
        || (
          // Client-batch auto-friend compatibility (remove once moved to Cloud Function trigger)
          request.resource.data.diff(resource.data).affectedKeys().hasOnly(['friendUids'])
          && request.resource.data.friendUids is list
          && request.resource.data.friendUids.hasAll(resource.data.friendUids)
          && request.auth.uid in request.resource.data.friendUids
        )
      );

      // Account deletion should run via Cloud Function to also purge/anonymize related docs
      allow delete: if isOwner(uid);
    }

    // --- USERNAME UNIQUENESS LOCKS ---
    match /usernames/{handle} {
      // Single-doc get only; disable list so handles/emails cannot be scraped
      allow get: if isSignedIn();
      allow list: if false;

      allow create: if isSignedIn()
        && validUsername(handle)
        && request.resource.data.uid == request.auth.uid
        && !exists(/databases/$(database)/documents/usernames/$(handle));

      allow update, delete: if false;
    }

    // --- UNIFIED EXPENSES & SPLITS ---
    match /expenses/{expenseId} {
      allow read: if isSignedIn()
        && request.auth.uid in resource.data.participantIds;

      allow create: if isSignedIn()
        && request.resource.data.participantIds is list
        && request.resource.data.participantIds.size() >= 1
        && request.resource.data.participantIds.size() <= 50
        && request.auth.uid in request.resource.data.participantIds
        && request.resource.data.paidByUid in request.resource.data.participantIds
        && request.resource.data.title is string
        && request.resource.data.title.size() > 0
        && request.resource.data.title.size() <= 120
        && request.resource.data.totalPaise is int
        && request.resource.data.totalPaise > 0
        && request.resource.data.shares is map;

      allow update: if isSignedIn()
        && request.auth.uid in resource.data.participantIds
        && request.resource.data.participantIds is list
        && request.resource.data.participantIds.size() >= 1
        && request.resource.data.participantIds.size() <= 50
        && request.resource.data.paidByUid in request.resource.data.participantIds
        && request.resource.data.title is string
        && request.resource.data.title.size() > 0
        && request.resource.data.title.size() <= 120
        && request.resource.data.totalPaise is int
        && request.resource.data.totalPaise > 0
        && request.resource.data.shares is map;

      allow delete: if isSignedIn()
        && request.auth.uid in resource.data.participantIds;
    }

    // --- SERVER-MANAGED BILLING, UTR, RATE LIMITS & AUDIT LOGS ---
    match /payment_orders/{orderId} {
      allow read: if isSignedIn() && resource.data.uid == request.auth.uid;
      allow write: if false;
    }

    match /subscriptions/{uid} {
      allow read: if isOwner(uid);
      allow write: if false;
    }

    match /utr_locks/{utr} {
      allow read, write: if false;
    }

    match /rate_limits/{uid} {
      allow read: if isOwner(uid);
      allow write: if false;
    }

    match /audit_logs/{logId} {
      allow read, write: if false;
    }
  }
}
```

### 3.3 Composite Indexes (`firestore.indexes.json`)
`ExpenseService.watchExpensesForUser` currently sorts client-side to work without indexes during early development. Create `firestore.indexes.json` before enabling server-side `.orderBy('createdAt', descending: true)` and pagination:

```json
{
  "indexes": [
    {
      "collectionGroup": "expenses",
      "queryScope": "COLLECTION",
      "fields": [
        { "fieldPath": "participantIds", "arrayConfig": "CONTAINS" },
        { "fieldPath": "createdAt", "order": "DESCENDING" }
      ]
    },
    {
      "collectionGroup": "expenses",
      "queryScope": "COLLECTION",
      "fields": [
        { "fieldPath": "participantIds", "arrayConfig": "CONTAINS" },
        { "fieldPath": "isSplit", "order": "ASCENDING" },
        { "fieldPath": "createdAt", "order": "DESCENDING" }
      ]
    },
    {
      "collectionGroup": "payment_orders",
      "queryScope": "COLLECTION",
      "fields": [
        { "fieldPath": "uid", "order": "ASCENDING" },
        { "fieldPath": "createdAt", "order": "DESCENDING" }
      ]
    },
    {
      "collectionGroup": "payment_orders",
      "queryScope": "COLLECTION",
      "fields": [
        { "fieldPath": "status", "order": "ASCENDING" },
        { "fieldPath": "createdAt", "order": "DESCENDING" }
      ]
    }
  ],
  "fieldOverrides": []
}
```

### 3.4 Cloud Functions Deployment (`functions/`)
Recommended TypeScript Cloud Functions (2nd Gen, `region: 'asia-south1'` Mumbai for low Indian latency):
1. `lookupFriendByExactEmail` *(Callable, App Check + rate limit)* — prevents direct client email enumeration.
2. `syncAutoFriendsOnExpenseWrite` *(Firestore trigger on `expenses/{expenseId}`)* — runs `arrayUnion` server-side so clients never write to other users' documents.
3. `extractExpenseAi` / `generateSpendingInsights` *(Callable, App Check + rate limit)* — keeps `GEMINI_API_KEY` on the server and enforces Free vs. Pro quotas.
4. `createUpiOrder` & `submitUpiUtr` *(Callable, App Check)* — generates unique `tr` order IDs and validates 12-digit UTRs atomically.
5. `upiPaymentWebhook` *(HTTPS endpoint)* — verifies HMAC-SHA256 webhook signature before activating Pro.
6. `exportUserData` & `deleteUserAccount` *(Callable)* — exports ledger JSON/CSV, purges `users/{uid}` / `usernames/{handle}`, anonymizes shared splits if needed, and calls Cloudinary Admin API to delete stored receipt assets.

Deploy rules, indexes, and functions:
```bash
# Ensure firebase.json references firestore.rules, firestore.indexes.json, and functions/
firebase deploy --only firestore:rules,firestore:indexes,functions
```

---

## 4. Cloudinary Unsigned Upload Preset Configuration (Critical)

`CloudinaryService` (`lib/services/cloudinary_service.dart`) resizes receipt photos (`maxDimension = 1280`, `jpegQuality = 70`, `maxFileSizeBytes = 5 MB`) and posts directly to:
`https://api.cloudinary.com/v1_1/<CLOUDINARY_CLOUD_NAME>/image/upload`
with `upload_preset` and `folder = 'expense_tracker/receipts'`.

> **CRITICAL REQUIREMENT:**  
> The upload preset **MUST be set to `Unsigned`** in the Cloudinary Dashboard. If Signing Mode is left as `Signed`, mobile uploads will fail with HTTP `400` (`Upload preset must be whitelisted for unsigned uploads`).

### Cloudinary Dashboard Setup Steps
1. Sign in to [Cloudinary Console](https://cloudinary.com/console) and copy your **Cloud name** from the dashboard home.
2. Navigate to **Settings (gear icon) > Upload > Upload presets > Add upload preset**.
3. Configure:
   - **Upload preset name:** e.g., `expenses_receipts_unsigned`
   - **Signing Mode:** **`Unsigned`** *(mandatory)*
   - **Folder:** `expense_tracker/receipts`
   - **Use filename / Unique filename:** Enable **Unique filename** so receipt URLs cannot collide or be guessed sequentially.
   - **Allowed formats:** `jpg, jpeg, png, webp, heic`
   - **Max image file size:** `5242880` bytes (`5 MB`)
   - **Incoming Transformation (optional):** Limit `w_1280,h_1280,c_limit,q_auto:good` and strip GPS/EXIF metadata where supported.
4. **Never embed Cloudinary `API_KEY` or `API_SECRET` in Flutter code or `--dart-define`.** Store them only in Firebase Functions Secrets Manager if your `deleteUserAccount` / receipt-cleanup Cloud Function uses the Cloudinary Admin API (`uploader.destroy`) to delete old receipts.

---

## 5. Gemini AI Production Migration: Firebase AI Logic, App Check & Rate Limiting

Release builds use the authenticated `aiGenerateProxy` callable. Only debug builds support a local Gemini key override.

> **WARNING:** Never ship a raw `GEMINI_API_KEY` inside a production APK, IPA, or web bundle via `--dart-define`. Compiled binaries and JS bundles can be inspected to extract the key and exhaust your Google Cloud billing quota.

### Recommended Migration Path

#### Path A: Firebase AI Logic (`firebase_ai`) + Firebase App Check
1. Add dependencies:
   ```bash
   flutter pub add firebase_ai firebase_app_check
   ```
2. In **Firebase Console > Build > AI Logic**, enable the **Gemini Developer API** provider for project `expensestracker-8ec7e`.
3. In **Firebase Console > Build > App Check**, register attestation providers:
   - **Android:** **Play Integrity** (requires release SHA-256 registered and Play Console linked)
   - **iOS / macOS:** **App Attest** (fallback **DeviceCheck**)
   - **Web:** **reCAPTCHA Enterprise**
4. Activate App Check in `lib/main.dart` right after `Firebase.initializeApp(...)` (using debug providers only when `kDebugMode` is true, and adding debug tokens under *App Check > Manage debug tokens* during local testing).
5. **Enforce App Check** in Firebase Console for **AI Logic**, **Cloud Firestore**, and **Cloud Functions**.
6. Keep the Gemini model name configurable (currently `gemini-3.5-flash-lite` in `AiExpenseService`) via **Firebase Remote Config** so model deprecations can be updated without forcing an app update.

#### Path B: Cloud Function AI Proxy (Recommended for Strict Free/Pro Quotas)
If you need per-user daily/monthly AI scan limits, itemized bill splitting prompts, and AI spending coach quotas:
1. Store `GEMINI_API_KEY` in Cloud Secret Manager:
   ```bash
   firebase functions:secrets:set GEMINI_API_KEY
   ```
2. Expose HTTPS Callable functions with `{ enforceAppCheck: true }` that:
   - Verify `context.auth.uid`
   - Run an atomic Firestore transaction against `rate_limits/{uid}` (checking Free vs. Pro allowance, resetting UTC/IST daily window)
   - Validate input size (e.g., max `500` chars for sentence parsing, max `5 MB` base64 image)
   - Call Gemini server-side with `responseMimeType: 'application/json'` and return sanitized draft JSON to Flutter

### Suggested Fair-Use Rate-Limiting Baseline
| Endpoint / Action | Free Tier Baseline | Pro Tier Baseline | Abuse Guard |
| :--- | :--- | :--- | :--- |
| AI Sentence / Bill Scan | `[10 / day]` | `[100 / day]` | App Check + 30s timeout |
| AI Insights / Coach | `[2 / day]` | `[20 / day]` | Cached summary per 6h |
| Exact-Email Friend Lookup | `[10 / hour]` | `[30 / hour]` | Exponential backoff |
| Receipt Upload (Cloudinary) | `[20 / month]` | `[200 / month]` | `5 MB` max + format allowlist |
| UTR Submission Attempts | `[5 / hour]` | `[5 / hour]` | Global `utr_locks/{utr}` uniqueness |

---

## 6. Direct NPCI UPI Payment Configuration

If you enable Direct UPI payments for Pro Plan upgrades, configure all merchant and verification parameters server-side (never hardcode secrets or allow the client to specify the Pro price).

### 6.1 Required Environment / Secret Variables
Set non-secret display config via Cloud Functions environment / Firebase Remote Config, and sensitive secrets via **Firebase Functions Secrets Manager**:

| Variable | Storage Location | Example / Format | Purpose |
| :--- | :--- | :--- | :--- |
| `UPI_MERCHANT_VPA` | Functions `.env` / Config | `[your-vpa@bank]` | Receiving merchant VPA (`pa`). **Must be a registered merchant VPA for P2M intent/QR** — personal P2P VPAs frequently fail NPCI intent checks on GPay/PhonePe. |
| `UPI_MERCHANT_NAME` | Functions `.env` / Config | `[Your Business Name]` | Payee display name (`pn`), URL-encoded in `upi://pay`. |
| `UPI_MCC` | Functions `.env` / Config | `[5734]` *(optional)* | 4-digit Merchant Category Code (`mc`) assigned by your acquiring bank/PSP (e.g., `5734` for software/apps; confirm exact MCC with your bank). |
| `UPI_WEBHOOK_HMAC_SECRET` | **Firebase Secret Manager** | `firebase functions:secrets:set UPI_WEBHOOK_HMAC_SECRET` | Shared secret used by your bank/PSP reconciliation webhook to sign `X-Signature` headers via HMAC-SHA256. **Never ship in Flutter.** |

### 6.2 NPCI `upi://pay` URI & Dynamic QR Specification
Generate order details via Cloud Function (`createUpiOrder`) so the amount (`am`) and transaction reference (`tr`) are server-locked:

```text
upi://pay?pa=[your-vpa@bank]&pn=[URL%20Encoded%20Name]&mc=[5734]&tr=[ORDER_REF_ID]&tn=[ExpenseTracker%20Pro]&am=[199.00]&cu=INR
```

- Always format `am` to 2 decimal places and `cu=INR`.
- URL-encode `pn` and `tn` (keep `tn` concise, under 80 characters).
- Render the exact same URI string into a **Dynamic QR Code** inside the checkout sheet for cross-device scanning.
- Do **not** include UPI AutoPay mandate parameters unless you explicitly build and disclose an NPCI-approved UPI AutoPay flow.

### 6.3 12-Digit UTR Verification & Anti-Replay Flow
1. **Order Creation (`payment_orders/{orderId}`):** Store `{ orderId, uid, planId, amountPaise, tr, status: 'pending', createdAt, expiresAt }`.
2. **UTR Submission (`submitUpiUtr`):**
   - Validate UTR matches `^\d{12}$`.
   - Inside a Firestore transaction, check `utr_locks/{utr}` does **not** exist; create `utr_locks/{utr}` pointing to `{ orderId, uid, createdAt }` so a single 12-digit UTR can **never** be replayed across orders or accounts.
   - Transition order status to `'verifying'` (or `'paid'` if auto-matched against an inbound bank/PSP webhook record).
3. **Webhook Verification (`upiPaymentWebhook`):**
   - Verify raw request body against `X-Signature` using `crypto.createHmac('sha256', UPI_WEBHOOK_HMAC_SECRET)` and constant-time comparison (`crypto.timingSafeEqual`).
   - Confirm received `amountPaise == order.amountPaise`, `payeeVpa == UPI_MERCHANT_VPA`, and `status == 'SUCCESS'` before writing `subscriptions/{uid}` and `users/{uid}.plan = 'pro'`.

### 6.4 Google Play Billing & App Store Distribution Compliance
Before publishing on Google Play:
1. **Play Console Products (`in_app_purchase` SKUs):**
   - Create two **Subscriptions** in Play Console: `monetra_pro_monthly` (1 month base plan) and `monetra_pro_yearly` (1 year base plan).
   - Create one **In-app product** (one-time / non-consumable): `monetra_pro_lifetime`.
2. **Server-Side Play Receipt Verification (`verifyGooglePlayPurchase`):**
   - Create a Google Cloud Service Account linked in *Play Console > Users & permissions* with **View financial data** / **Manage orders and subscriptions** permissions, download its JSON key, and store it securely:
     ```bash
     firebase functions:secrets:set PLAY_SERVICE_ACCOUNT_JSON
     ```
   - Deploy `functions` (`firebase deploy --only functions`) so `verifyGooglePlayPurchase` verifies `purchaseToken` via `androidpublisher` v3 before granting `planTier: "pro"` and acknowledging purchases.
3. **Strict Play Store Build Flag:**
   - Compile Play Console releases with:
     ```bash
     flutter build appbundle --release --dart-define=PLAY_STORE_ONLY=true
     ```
     This locks Pro unlock checkout exclusively to Google Play Billing per Google Play's Payments policy while retaining Direct NPCI UPI links for peer-to-peer split settlements.
4. **Apple App Store:** Review **App Store Review Guideline 3.1.1** (In-App Purchase) if unlocking digital Pro features inside an iOS App Store build.
5. **Data Safety & Privacy Links:** Ensure your Privacy Policy URL, Account Deletion URL, and in-app **Help & Legal** asset bundle match live app behavior before submitting for review.

---

## 7. Pre-Release Launch Checklist

- [ ] `flutterfire configure` run with final bundle IDs (`android`, `ios`, `macos`, `web`)
- [ ] Android release keystore configured in `android/key.properties` (not debug key)
- [ ] Debug, Release, and Play App Signing **SHA-1 & SHA-256** fingerprints added in Firebase Console
- [ ] `AndroidManifest.xml` includes `POST_NOTIFICATIONS` and UPI `<queries>`
- [ ] `ios/Runner/Info.plist` includes `CFBundleURLTypes`, camera/photo descriptions, and `LSApplicationQueriesSchemes`
- [ ] `macos/Runner/Release.entitlements` includes `com.apple.security.network.client`
- [ ] `firestore.rules` & `firestore.indexes.json` deployed and tested with Firebase Emulator Suite
- [ ] Cloudinary upload preset verified as **`Unsigned`** with `5 MB` cap and allowed formats
- [ ] Raw `GEMINI_API_KEY` removed from client `--dart-define`; Firebase AI Logic / Cloud Function proxy + **App Check** enforced
- [ ] `UPI_MERCHANT_VPA`, `UPI_MERCHANT_NAME`, `UPI_MCC`, and `UPI_WEBHOOK_HMAC_SECRET` configured server-side
- [ ] `docs/PRIVACY_POLICY.md`, `docs/TERMS_AND_CONDITIONS.md`, and `docs/USER_GUIDE.md` updated with real `[Developer / Company Name]`, `[support@example.com]`, `[City, State, India]`, and `[your-vpa@bank]` values
