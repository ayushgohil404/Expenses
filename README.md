# Monetra — Global Expense Tracker & Split Ledger

**Current release — free access.** Start with [Vercel and Firebase setup](docs/VERCEL.md). Billing and Firebase Functions below are legacy or optional modules.

Cross-platform **Flutter** app for personal expense tracking, group bill splitting, AI-powered receipt scanning, budgeting, and financial coaching, powered by **Firebase**, **Gemini AI**, **Cloudinary**, and **Google Play Billing / Direct NPCI UPI**.

![Monetra UI](docs/screenshots/expenses_ui.png)

---

## Key Features

- **Personal & Split Modes (`HomeScreen`):** Unified multi-currency ledger (`USD`, `EUR`, `GBP`, `INR`, `AED`, `SGD`, `AUD`, `CAD`, `JPY`, `CHF`) with live spend charts, recurring bill detection, and net friend balances.
- **AI Suite (`AiExpenseService`):**
  - Natural-language single & multi-expense extraction (including payer, relative dates, and split ratios)
  - Receipt & bill photo vision scanner (`AiQuickEntrySheet`)
  - Itemized restaurant/grocery line-item receipt splitter (`ItemizedBillSplitScreen`)
  - AI Financial Coach & natural-language ledger Q&A (`AiCoachScreen`)
  - UPI payment screenshot 12-digit UTR extractor
- **Flexible Bill Splitting (`SplitCalculator`):** Equal splits, proportional parts, percentages, and exact custom amounts with integer minor-unit math (zero floating-point drift).
- **Voice Assistant & Interactive Tour:** Hands-free voice dictation + TTS (`VoiceAssistantService`) and a replayable 7-step interactive button tour (`MonetraCoachTourOverlay`).
- **Budget, Weekly Wrapped & Finance Calculators:** Monthly pacing, safe daily allowance, Weekly Wrapped summary, EMI, SIP, Tax (INR), and 50/30/20 budget calculators (`WrappedAndCalculatorsSheet`).
- **Monetra Pro Billing (`StoreBillingService` & `UpiPaymentService`):** Google Play Billing (`in_app_purchase`) worldwide with server-side receipt verification (`verifyGooglePlayPurchase`), plus optional Direct NPCI UPI checkout for INR users.
- **Android Native Integrations:** Home-screen widget (`ExpenseTrackerWidgetProvider`), translucent Quick Add popup (`QuickAddExpenseActivity`), Quick Settings tile (`QuickAddTileService`), and Share-to-Track (`ShareToTrackService`).
- **Real-Time Sync, Auth & Security:** Google Sign-In, Firebase Auth, `@username` onboarding gate, Firestore security rules (`firestore.rules`), rate limiting (`RateLimitService`), and Cloud Functions (`functions/src/index.ts`).

---

## Tech Stack

- **Mobile & Desktop:** Flutter, Dart (`^3.14.3`), `material_ui`
- **Backend & Auth:** Firebase Core, Firebase Auth, Cloud Firestore, Firebase Cloud Functions (TypeScript v2), Google Sign-In
- **AI & Media:** Gemini REST API (`http`) / Cloud Function AI Proxy (`aiGenerateProxy`), Cloudinary unsigned uploads, `image_picker`
- **Payments:** `in_app_purchase` (Google Play Billing), `url_launcher`, `qr_flutter` (Direct NPCI UPI)
- **Device & Voice:** `flutter_local_notifications`, `timezone`, `home_widget`, `flutter_tts`, `speech_to_text`, `shared_preferences`

---

## Project Structure

```text
lib/
├── main.dart               # Bootstrap, Firebase init, auth/username/onboarding gates, shell
├── models/                 # AppUser, Expense, ExpenseDraft, BudgetModels, SubscriptionPlan
├── screens/
│   ├── auth/               # LoginScreen & UsernameSetupScreen
│   ├── billing/            # ProPlanScreen & UpiCheckoutSheet
│   ├── expense/            # AddEditExpenseScreen, AiQuickEntrySheet, ItemizedBillSplitScreen, AiCoachScreen
│   ├── home/               # HomeScreen dashboard, charts, balances, quick actions
│   ├── onboarding/         # Animated OnboardingGuideScreen
│   ├── settings/           # SettingsScreen (currency, theme, reminders, diagnostics, privacy)
│   ├── split/              # FriendPickerSheet
│   └── tools/              # SharedReceiptAutoSheet, WeeklyWrapped & FinanceCalculatorsSheet
├── services/               # Auth, Expense, Friend, AI, Cloudinary, Budget, Billing, UPI, Voice, Notifications, Widget, RateLimit, Health, ShareToTrack
├── theme/                  # Monetra light/dark theme tokens
├── utils/                  # Multi-currency MoneyUtils & SplitCalculator
└── widgets/                # ExpenseTile, SplitInputsSection, MonetraKit, MotionPrimitives, CoachTourOverlay, Analytics
functions/
└── src/index.ts            # Cloud Functions: syncSplitFriends, lookupUserByHandleOrEmail, verifyUpiWebhook, aiGenerateProxy, verifyGooglePlayPurchase
docs/
├── DEPLOYMENT_AND_SECURITY.md
├── PRIVACY_POLICY.md
├── TERMS_AND_CONDITIONS.md
└── USER_GUIDE.md
```

---

## Getting Started

1. **Install dependencies:**
   ```bash
   flutter pub get
   cd functions && npm install && npm run build && cd ..
   ```
2. **Run analysis & tests:**
   ```bash
   flutter analyze
   flutter test
   ```
3. **Run locally:**
   ```bash
   flutter run \
     --dart-define=CLOUDINARY_CLOUD_NAME=your_cloud_name \
     --dart-define=CLOUDINARY_UPLOAD_PRESET=your_unsigned_preset
   ```
   This free launch uses Vercel API routes for AI and account deletion. Firebase Authentication handles email verification and password resets. See [Vercel setup](docs/VERCEL.md) for environment variables and the mobile API origin.

4. **Production Release & Security:**
   Use Android Studio’s bundled JDK for Gradle. Java 17 caused a lint crash in firebase_core on this project. The local release build passed with JBR 25.

   See [`docs/DEPLOYMENT_AND_SECURITY.md`](docs/DEPLOYMENT_AND_SECURITY.md) for Play Store `--dart-define=PLAY_STORE_ONLY=true` builds, Android release signing (`android/key.properties`), Cloud Functions secret setup, and Firestore rules deployment.
