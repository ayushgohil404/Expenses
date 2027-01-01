# Monetra launch guide

**Release decision — hold submission.** Package `com.ayush.expenses`, branch `free-launch`. Keep the original Pro implementation on `main`. This guide covers Android and its supporting web services. The free branch excludes subscriptions, checkout, payment launches, saving recommendations, budget pacing and finance calculators. It retains factual category summaries, shared balances, receipt transcription, recurring records and optional narration.

## 1. Resolve account eligibility

Google requires organizations for apps providing financial products and services. Its definition covers management of money as well as personalized advice. Even with advice and payment initiation removed, tracking amounts and shared balances may still fall under that definition. No public exemption guarantees personal-account eligibility. [Play Console requirements](https://support.google.com/googleplay/android-developer/answer/10788890) · [Financial services](https://support.google.com/googleplay/android-developer/answer/9876821)

Open Help in Play Console using your developer account. Include screenshots of the actual free build and ask the following question.

> I am Ayush Gohil, an individual developer in India. Can I publish Monetra (com.ayush.expenses) from my personal account? It records user-entered expenses, transcribes receipts shared by users, splits bills arithmetically, shows outstanding balances, records past settlements and displays historical totals. On-device answers summarize existing entries. The app does not recommend financial actions, launch payments, access bank accounts, transfer money, lend, sell investments or charge subscriptions. Does Google classify these remaining features as financial services requiring an organization? Which Financial features declaration options apply, including Other?

Keep the reply with your review records. If Google requires an organization, wait for verification. A different store category, free price or disclaimer does not establish eligibility. Do not submit a misleading declaration. The enquiry has not been sent.

## 2. Prepare the deployment

1. Restore write access to the repository and verify the current branch with `git status -sb`. Push only `free-launch`. Keep secrets, private keys and real reviewer credentials out of Git.
2. Review the changes on a preview deployment first. Set the Vercel production branch to `free-launch` when ready. Use the repository root and check that the web build and API deploy together. Android calls https://montera-sand.vercel.app by default. A branch preview does not change this address.
3. Set FIREBASE_SERVICE_ACCOUNT_JSON and MONETRA_SERVER_SECRET on Vercel. Keep the counter secret consistent. Use a separate test project for non-production data. Verify the live Firebase project, authorized domains, email/password and Google providers, rules and indexes. No OTP or Brevo configuration is needed.
4. Configure GROQ_API_KEY on the server only after checking applicable provider terms and data controls. Enable Zero Data Retention for the processing used here. Never pass server keys to Flutter, record them in release logs or embed them in the app. [Groq data controls](https://console.groq.com/docs/your-data)
5. Leave GEMINI_PRIVATE_DATA_APPROVED unset for unpaid Gemini. In that configuration, the new client goes directly to Groq. Only after checking audience, geographic restrictions, provider contract and permitted inputs should the operator enable Gemini using GEMINI_API_KEY and GEMINI_PRIVATE_DATA_APPROVED=true. Then Gemini runs first, with Groq fallback for service failures. The flag cannot establish compliance by itself. Without an eligible provider, use manual entry and local insights. [Gemini terms](https://ai.google.dev/gemini-api/terms)
6. Keep CLOUDINARY_CLOUD_NAME and CLOUDINARY_UPLOAD_PRESET unset for the first release unless photo access and file deletion have been verified. Optional public-link hosting is separate from extraction. A deleted app record does not itself remove an uploaded file.
7. Verify the production [privacy policy](https://montera-sand.vercel.app/privacy/), [account deletion page](https://montera-sand.vercel.app/account-deletion/), [terms](https://montera-sand.vercel.app/terms/) and [support](https://montera-sand.vercel.app/support/) in a private browser. Confirm the privacy notice names both providers, local spending summaries and sharing reports. Confirm the deletion email button works without sign-in.

## 3. Verify data safety and support

- Inventory Firebase Authentication and Firestore, Vercel, AI providers, speech recognition, local notifications, widgets, optional Cloudinary hosting and any SDKs in the actual release. Check email and account IDs, display names, financial records, shared descriptions, images, audio processing, reports and technical logs. Record each purpose, optionality, encryption, retention and recipients. Check the service-provider exception against actual contracts before classifying transfers. [Data safety guidance](https://support.google.com/googleplay/android-developer/answer/10787469)
- Verify unverified accounts cannot access private data, participants can see only intended bills and nonparticipants cannot read reports. Legacy account fields may remain from other versions. Review any previously published payment IDs before inviting real users.
- Monitor Firestore collection groups `sharingReports` and `aiReports` for pending reports. Restrict access to authorized reviewers. Investigate the record, act on violations, document the decision and review recurring problems. These are private records under the reporter's account. No automatic email alert is configured.
- Blocking filters participants, shared entries and totals on that device. It does not prevent server writes from another user. Verify whether cross-device enforcement is needed for your release. Test repeated harassment, report handling and removal with fictional users. [User-generated content](https://support.google.com/googleplay/android-developer/answer/9876937)
- Test both deletion routes. Confirm verification of the requester, removal of authentication, private and public profile, exact lookups, solo records and submitted reports. Shared records remain for partners and can contain identifiers. Review retention grounds and file removal procedures, backups, service logs and applicable time limits before promising deletion. Monitor ayushgohil7899@gmail.com. [Deletion requirements](https://support.google.com/googleplay/android-developer/answer/13327111)

## 4. Prepare Android signing

1. Complete identity, contact and device verification requested by Play Console. Confirm package ownership and whether this package already has an upload key. Use the existing upload key when applicable. If this is a new listing, create an upload key via Android Studio and back it up privately. [Signing instructions](https://developer.android.com/studio/publish/app-signing)
2. Configure the ignored android/key.properties with storeFile, storePassword, keyAlias and keyPassword. Use an absolute keystore path or a path relative to android/app. Keep credentials out of chat. Confirm the next version code has not been uploaded already.
3. Run `flutter pub get`, `flutter analyze`, `flutter test`, `npm --prefix hosting ci` and `node --test hosting/server/*.test.js`. From android run `./gradlew :app:processReleaseMainManifest :app:compileReleaseKotlin :app:lintVitalRelease`. From the project root run `python3 tool/play_preflight.py`. The checker validates local inputs, not the signing identity.
4. After resolving blockers, create the signed release with `flutter build appbundle --release`. Verify the package, signing certificate, merged permissions, target API, version and native 16 KB compatibility using the actual artifact. [Target API](https://support.google.com/googleplay/android-developer/answer/11926878) · [Page size guidance](https://developer.android.com/guide/practices/page-sizes)
5. In Play Console, register the app signing certificate SHA-1 in Firebase for com.ayush.expenses. Refresh the Firebase configuration if needed. The upload certificate may differ from the Play distribution certificate. Verify OAuth using a Play-delivered install. [Google client authentication](https://developers.google.com/android/guides/client-auth)

## 5. Prepare the listing

Suggested title: **Monetra – Expense Tracker**

Short description: **Record expenses, split bills and review your spending with Bunny.**

Suggested listing copy:

> Track personal purchases and shared bills in one place. Record who paid, divide a bill by parts, percentages or exact amounts, and review everyone’s share. Mark a settlement after paying outside Monetra.
>
> Use Bunny to explore your recorded totals, review categories and see a weekly recap. Add expenses from your home screen and choose whether to receive a daily reminder. You can also share a receipt to Monetra and review the draft before saving.

Use real app screenshots with fictional accounts and amounts. Capture Personal, Split, adding a bill, receipt confirmation, Spending Insights, widgets and permissions. The layout-test images use placeholder fonts and must not be uploaded. Check icon, feature graphic, screenshots and description against the current Console fields.

Complete the ads declaration, audience, content rating, App access, financial features, Data safety, privacy policy and account-deletion URL. Use accurate answers for the deployed build. Ask Google how to classify record keeping under Other. Complete the financial declaration for closed, open and production tracks. [Financial features declaration](https://support.google.com/googleplay/android-developer/answer/13849271)

## 6. Reviewer account

Create and verify a dedicated email/password account. Finish username setup, accept terms, complete onboarding, and seed fictional personal and split records. Use a separate account for deletion tests. Verify repeated sign-in on a fresh install with no access to the mailbox. Enter the actual email and password only in Play Console App access. [Review access](https://support.google.com/googleplay/android-developer/answer/15748846)

> Choose Continue with email. Enter the supplied email and password and tap Sign in. Personal shows the sample expenses. Split shows the shared bills. Open Spending Insights to see historical totals. To try receipt import, share a fictional receipt from Android to Monetra, review the draft and save. Account & Settings contains permission controls, sharing controls, export and account deletion. No purchase is required.

## 7. Device testing and release

- Test clean install, Google and password access to the same UID, verification and password reset in Inbox or Spam. Check offline recovery and returning sessions.
- Deny microphone and notification access, retry, grant in system settings, revoke and return. Verify reminders stay off after denial. Test a reboot and time-zone change. Ensure typing, expense entry and narration still work without microphone access.
- Test a solo bill, a three-person split, an edit, a settlement, search, a weekly recap, voice input and large text. Confirm totals exclude settlement entries. Test dates across a month boundary.
- Try a fictional text receipt, an image up to 3 MB, a larger unsupported file, cancellation and manual entry. Check cloud opt-in, limits and provider downtime. Confirm only one expense is created.
- Check reporting and blocking, unblocking, sign-out, widget clearing, switching accounts, export and deletion. Repeat on a low-width phone and a current Android device. Inspect TalkBack, dark mode, crashes and Play’s pre-launch report.
- Personal accounts created after 13 November 2023 must have at least 12 testers continuously opted into a closed test for at least 14 days before applying for production access. Collect real feedback and document changes. Approval is a separate step. [Testing requirements](https://support.google.com/googleplay/android-developer/answer/14151465)
- After approval, monitor Android vitals, provider failures, reports and deletion requests. Pause distribution for privacy leaks or data loss. Keep a signed, known-good release and a rollback plan.
