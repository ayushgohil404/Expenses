# Monetra · Google Play launch review

**Hold submission pending account classification and release setup.** This checklist applies to `free-launch`, package `com.ayush.expenses`. The Pro integration remains on `main`.

## Account type

Google requires an organization for apps offering financial products or services. Its definition includes money management and personalized advice. The requirement does not turn on whether an app charges for access. The current AI Coach prompt asks for saving tips tailored to the user's ledger and prioritizes repayments. The app also offers budget pacing, financial calculators and a handoff to external UPI apps with payment details. Treat this version as requiring an organization unless Google confirms otherwise. Google has not issued a decision on this app.

[Play Console requirements](https://support.google.com/googleplay/android-developer/answer/10788890) · [Financial services](https://support.google.com/googleplay/android-developer/answer/9876821)

### Draft for Play Console Help

> I am Ayush Gohil, an individual developer in India. I am evaluating Monetra (com.ayush.expenses) for my personal developer account. The free app records expenses, imports user-shared receipt images or text, calculates informal group balances and displays spending totals. Users can record a settlement manually. It does not hold funds, issue credit, execute trades or operate a bank account.
>
> The current version also offers AI-generated saving suggestions based on spending, repayment priorities, daily budget guidance, EMI, SIP and tax calculators, and an option to open an external UPI app with an amount and recipient. Does this require an organization account? If I remove those features and keep only record keeping, arithmetic splits, receipt transcription and historical summaries, would the reduced version qualify for a personal account? Which Financial features declaration options should I select for that reduced version?

Send this from Play Console Help while signed into the developer account. Keep the reply with the review records. This document does not send a request.

## If pursuing a records-only version

These are proposed product changes, not a Google exemption or a mandatory list. Keep the existing design and mascot.

- Replace AI Coach with historical totals and category comparisons. Remove advice generation and repayment recommendations from the service, suggested questions, prompts and narration. Keep extraction of user-supplied records separate.
- Remove safe-to-spend guidance, budget targets, EMI, SIP, savings and tax planners from all routes, shortcuts, widgets and tutorials. Keep factual views of past expenses.
- Keep Android Share to Track as inbound import with review before saving. Remove outbound payment links, recipient UPI IDs, payment requests and the UPI intent query. Keep manual marking of a past settlement.
- Retest all entry points, including old app data. Update listing copy, screenshots, disclosures and declarations to match the actual release. If Google still requires an organization, wait for verification.

## Release checks

1. Run `flutter analyze`, `flutter test` and `node --test hosting/server/*.test.js`. From android run `./gradlew :app:processReleaseMainManifest :app:lintVitalRelease`. From the repository root run `python3 tool/play_preflight.py`. It checks local inputs only.
2. Confirm whether this package already has an upload key. Back up the correct key and configure ignored `android/key.properties` with storeFile, storePassword, keyAlias and keyPassword. Do not commit secrets. Confirm the version code is unused. Register the Play app-signing certificate SHA-1 for Google sign-in in Firebase and test an installation delivered by Play. [Signing](https://developer.android.com/studio/publish/app-signing) · [Certificate fingerprints](https://developers.google.com/android/guides/client-auth)
3. Check which provider contract applies before processing real receipts, names or ledger data. Google prohibits personal, confidential and sensitive data on unpaid Gemini services. Use suitable terms and data controls for both providers or disable cloud processing of these inputs. A consent dialog alone does not change provider terms. [Gemini terms](https://ai.google.dev/gemini-api/terms)
4. Deploy the matching website and API together. Verify the production privacy page names both providers and explains reports. Test a redacted AI report with a disposable identity. Review pending Firestore collection group `aiReports` regularly, restrict administration to authorized staff, investigate reports and improve filtering. Verify account deletion removes the test report. [Google Play AI policy](https://support.google.com/googleplay/android-developer/answer/13985936)
5. Check [privacy](https://montera-sand.vercel.app/privacy/), [deletion](https://montera-sand.vercel.app/account-deletion/) and [support](https://montera-sand.vercel.app/support/) without login. Test in-app deletion on a disposable account and document how hosted receipt files, shared bills, backups and logs are handled. Verify that deletion requests for associated files can be fulfilled. [Deletion policy](https://support.google.com/googleplay/android-developer/answer/13327111)
6. Complete App content including financial features, Data safety, age audience, content rating, ads and App access. The current coach is relevant to Financial advice. Ask about Other for tracking and about the UPI handoff. Do not declare no financial features solely because the app is free. Review account identifiers, email, user names, financial information, shared receipt images, audio transcription, optional receipt storage, reports, analytics and every SDK against actual collection and sharing. [Financial declaration](https://support.google.com/googleplay/android-developer/answer/13849271) · [Data safety](https://support.google.com/googleplay/android-developer/answer/10787469)
7. Complete any identity and device checks in Play Console. For personal accounts created after 13 November 2023, at least 12 testers must stay opted in continuously for 14 days before applying for production access. Collect actual feedback and record fixes. [Testing requirements](https://support.google.com/googleplay/android-developer/answer/14151465)

## Reviewer access

Prepare a dedicated verified email/password account with fictional entries and split partners. Finish onboarding. Test a clean install without inbox access. Enter credentials only in Play Console App access. Do not use the owner account or a Firebase UID. [App access instructions](https://support.google.com/googleplay/android-developer/answer/15748846)

> Choose Continue with email. Enter the supplied email and password, then tap Sign in. Open Personal to see sample expenses or Split to inspect group balances. To try receipt import, share a sample receipt from Android to Monetra, review the draft and confirm. Open Account & Settings for the user guide, export and deletion controls. No purchase is needed.
