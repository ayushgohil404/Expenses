# Monetra Google Play rehearsal

**Hold submission.** The review covered an Android emulator smoke test, Flutter tests, app configuration and source inspection. No app bundle was produced, no production account was modified, and no purchase or deployment was made. Tests using fakes cannot establish that Play Console, Firebase or OAuth are configured.

## Publisher and app access

Use an organization account for this version. Google requires organizations for financial services and includes personalized money-management advice in that category. Monetra's AI Coach asks for individualized saving and budgeting recommendations in `lib/services/ai_expense_service.dart`. This is my application of Google's rule to the current features. Google has not classified this specific app. Complete the financial features declaration, including for closed testing. [Play Console requirements](https://support.google.com/googleplay/android-developer/answer/10788890) · [Financial services](https://support.google.com/googleplay/android-developer/answer/9876821) · [Financial features declaration](https://support.google.com/googleplay/android-developer/answer/13849271)

1. Enable Email/Password in Firebase Authentication for the exact project used by the review build. Create a dedicated reviewer identity using an address you control. Keep Google sign-in available to other users.
2. Complete the profile and handle once, then seed only fictional personal expenses, bills and splits with sandbox peers. Provide supported server-side Pro access so reviewers can exercise paid features without spending. Verify the account can be reused regardless of location without inbox access, a personal phone, or staff action.
3. Enter the actual email and password only in Play Console’s **App access** fields. A Firebase UID and a Monetra handle are insufficient. Keep the account usable during subsequent reviews. Use a different disposable account for deletion testing. [Google review access instructions](https://support.google.com/googleplay/android-developer/answer/15748846)
4. From a clean installation, verify the English directions below with that account before submitting. If the guide was completed already, confirm it can be replayed.

> Tap Continue with email. Enter the email and password supplied in App access, then tap Sign in. Open the grid menu and choose Interactive Button Tour for a walkthrough. Open AI Coach for insights. To try receipt import, use Android Share on a sample receipt image and select Monetra. Inspect the draft before saving. A purchase is unnecessary with the supplied demo account.

## Test evidence

The focused Flutter run passed **46 tests** across login and error handling, username setup, onboarding, tour replay, home, expense editing, AI screens, settings, subscriptions, restoration, direct checkout and calculator screens. These tests use simulated views and fake services. The Play-only checkout visibility test also passed in a separate run with `--dart-define=PLAY_STORE_ONLY=true`. Use the following command to repeat them.

```sh
flutter test --no-pub test/widget_test.dart test/auth_onboarding_verify_test.dart test/services/store_billing_service_test.dart test/services/upi_payment_service_test.dart test/monetra_global_and_tour_test.dart test/aboutmoney_features_test.dart
```

### Android smoke test

I installed an ARM64 debug APK with `PLAY_STORE_ONLY=true` on a disposable copy of the HearthTest emulator running Android API 37 with 16 KB memory pages. No physical device was attached.

| Check | Observed result |
| --- | --- |
| Fresh install and cold start | Reached the signed-out Monetra screen. Both Google and email options appeared. |
| Email sign-in | The sheet opened. Empty submission showed separate email and password errors. Cancel returned to login. No reviewer credentials were available for authenticated testing. |
| Privacy, Terms, User Guide | All three opened from login. The tested APK showed placeholder publisher details, Google-only instructions and a literal `$1` in a Guide heading. Verify updated copy and status bar contrast in the next APK. |
| Android sharing | Android resolved both PNG and plain text share intents to Monetra. A synthetic payment text delivered while the app was open stayed behind login. Authenticated draft and save behavior still need a device check. |
| Widget | Android registered `ExpenseTrackerWidgetProvider`. The [signed-out widget](screenshots/play-review/widget.png) hides balances. [Split quick add](screenshots/play-review/split.png) opened with Split selected and offered sign-in. Signed-in data refresh still needs device testing. |

### Additional QA

The layout sweep covered 18 screens on a small phone, a phone using 2× text, landscape and a tablet. All 72 renders passed the final overflow, tap-target and semantic label checks. The interaction suite covers navigation, category filters, expense saves, recurring bills, budget edits and mascot frames. These checks use simulated views and callbacks. Repeat the live flows with the dedicated review account before publishing.

### Source changes reviewed during the rehearsal

- The login and legal screens now specify status bar contrast. The guide preserves inline code and the account instructions mention both sign-in methods. Publisher placeholders remain open.
- Receipt sharing queues successive shares. Tests cover drafts, edits and cancellation. The AI tests simulate a provider response, so a real payment screenshot still needs a staging test.


- `cleanupDeletedAccount` now handles Firestore cleanup on the server after Firebase Auth deletion. The client handles recent-login failures. This depends on deploying and monitoring the function for the target Firebase project.
- Pro narration no longer advertises UPI for the digital upgrade. The plan page now discloses shared daily AI request ceilings of 15 for Free and 120 for Pro, plus individual limits.
- The receipt sheet attempts local text parsing first. If it needs an AI scan, it now offers a disclosure and a manual alternative before the first cloud transfer for that account on the device. Verify both paths in staging.

## Before submission

- **Account deletion.** Settings offers a confirmation dialog. The initial `AuthService.deleteAccount` implementation deleted the Firebase Auth identity before reading and deleting protected Firestore records. That can strand a profile, handle, email mapping and solo expenses. Verify the final implementation with a disposable staging user, a stale session, retries and more than one batch of expenses. Confirm deletion or disclosed retention of uploaded receipts, shared splits, friend links, payment records, preferences, reminders and widget data. Provide a working deletion request page usable without reinstalling. [User data requirements](https://support.google.com/googleplay/android-developer/answer/10144311)
- **Store listing and privacy.** Replace placeholder dates, owner, address, email and URLs in the privacy policy and terms. Publish the policy and deletion page, and exercise both while signed out. Reconcile the Data safety form with Firebase identifiers, email sign-in, expense and payment records, uploaded receipt images, Gemini processing, microphone dictation and optional cloud storage. Confirm the receipt disclosure matches the deployed data flow, and check microphone and optional cloud processing disclosures against the final SDK configuration.
- **Billing.** Use the Play-only flavor flag `--dart-define=PLAY_STORE_ONLY=true`. Confirm all Pro buttons and spoken prompts match Google Play checkout and actual quotas. Distinguish peer settlements from digital subscription purchases. Verify prices, cancellation, renewal, refund, pending payment, entitlement updates and restore with license testers on an installed Play test track. [Payments policy](https://support.google.com/googleplay/android-developer/answer/10281818)
- **Device permissions.** The source manifest requests network access, notifications, boot completion, microphone and Play billing. Its share intents accept an image or text without requesting SMS or broad photo-library access. Validate denied microphone permission, denied notifications, local reminder opt-out and recovery. Check the final merged manifest again after any SDK updates.
- **End-to-end acceptance.** On at least one physical Android device, test signed-in cold and warm receipt shares from UPI apps with sample data. Verify payee, amount, category and date, correction, cancel without a write, one confirmed write, duplicate share handling and home-widget refresh. Test sign-out and switching users with the widget present. Verify no previous ledger or pending receipt appears under another account.
