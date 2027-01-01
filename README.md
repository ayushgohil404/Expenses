# Monetra — Global Expense Tracker & Split Ledger

**Current release — free access.** Start with [Vercel and Firebase setup](docs/VERCEL.md). The `free-launch` branch excludes store billing and subscription checkout. The original integration stays on `main`. Android uses the production API, so deploy this branch to Vercel before relying on Groq fallback.

Start with the [launch guide](docs/PLAY_REVIEW.md), [personal-account review](docs/PERSONAL_PLAY_AUDIT.md) and [user guide](docs/USER_GUIDE.md).

## Free edition

This version keeps personal and split records, search, category statistics, recurring bills, Weekly Wrapped, manual settlement records, Android receipt sharing, quick entry, widgets and optional Bunny narration. Spending Insights uses local arithmetic. It does not generate saving recommendations or initiate payments. The app includes reporting and device-local blocking in Sharing controls.

Flutter uses Firebase Authentication and Firestore. The web deployment includes authenticated Vercel routes for extraction, reporting and deletion. Keep Gemini disabled unless its terms and settings are suitable for personal inputs. Confirm provider data controls before launch. Leave optional Cloudinary hosting disabled until storage privacy and removal have been tested. The legacy functions directory is not required for this branch and should not be deployed as part of the free release.

## Getting Started

1. **Install dependencies:**
   ```bash
   flutter pub get
   npm --prefix hosting ci
   ```
2. **Run analysis & tests:**
   ```bash
   flutter analyze
   flutter test
   node --test hosting/server/*.test.js
   ```
3. **Run locally:**
   ```bash
   flutter run
   ```
   This free launch uses Vercel API routes for AI and account deletion. Firebase Authentication handles email verification and password resets. See [Vercel setup](docs/VERCEL.md) for environment variables and the mobile API origin.

4. **Production Release & Security:**
   Use Android Studio’s bundled JDK for Gradle. Java 17 caused a lint crash in firebase_core on this project. The local release build passed with JBR 25.

   Keep GEMINI_API_KEY and GROQ_API_KEY in Vercel server settings. Never put them in Flutter build arguments.
