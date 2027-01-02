# Upload Monetra to Google Play

Use the signed **Monetra 1.0.2, version code 3** AAB for the current free edition. The package is **com.ayush.expenses** and the Android target is **API 36**. Use a higher version code if 3 has already been uploaded.

## 1. Confirm access and the live backend

1. Sign in to your Play Console account. Complete developer identity, contact and device verification wherever Play prompts for them.
2. Ask Play support whether this version qualifies for your personal account. Describe personal expense records, arithmetic splits, recorded settlements, factual spending summaries, and CSV import. There's no subscription, outgoing payment or personalized financial advice in this release. Use Play's answer for the financial declaration. [Developer account requirements](https://support.google.com/googleplay/android-developer/answer/10788890) · [Financial features declaration](https://support.google.com/googleplay/android-developer/answer/13849271)
3. Confirm Vercel production is deploying free-launch to https://montera-sand.vercel.app. Verify sign-in, deletion, reporting and the published legal URLs. Confirm Groq and its data controls for real inputs. Gemini for private data stays off unless its applicable terms and configuration have been verified. [Deployment setup](VERCEL.md)

## 2. Create the app and complete the listing

Under **All apps → Create app**, use these values. Open your existing listing if it already exists.

| Field | Value |
| --- | --- |
| App name | Monetra: Expense Tracker |
| Default language | English (United States) |
| App or game | App |
| Free or paid | Free |
| Package name | com.ayush.expenses, detected from the bundle |
| Short description | Log expenses, split bills and see where your money went. |
| Category | Finance is the closest functional category. Follow Play's response on personal-account eligibility. |
| Store contact email | ayushgohil7899@gmail.com |
| Store website | https://montera-sand.vercel.app/ |
| Contact phone | Leave blank if optional, or enter a support number you control. The developer account's verification fields are separate. |

Open **Grow users → Store presence → Main store listing**. Paste the full description from the launch package's STORE-LISTING.txt. Upload the 512 × 512 app icon and the 1024 × 500 feature graphic in their own fields. Upload the five numbered PNGs under **Phone screenshots**. Use the individual images for the listing. [Set up your app](https://support.google.com/googleplay/android-developer/answer/9859152) · [Preview assets](https://support.google.com/googleplay/android-developer/answer/9866151)

## 3. Complete App content

| Card | What to enter |
| --- | --- |
| Privacy policy | https://montera-sand.vercel.app/privacy/ |
| Account deletion | The app supports account creation and deletion. Add https://montera-sand.vercel.app/account-deletion/ and test the in-app flow with a disposable account. |
| Ads | No for this build, provided you haven't added ads through another integration. |
| App access | Some functionality is restricted by sign-in. Use a verified reviewer email and reusable password. Complete onboarding and prefill fictional data. |
| Content rating | Supply your contact email. Describe the app and private interaction accurately, including user-entered bill descriptions shared with selected partners. The questionnaire assigns the rating. |
| Target audience | Choose the age groups you actually intend to support. If the app is for adults only, select 18 and over and verify your provider terms match your audience. |
| Financial features | Declare according to Play's classification. Describe record keeping, arithmetic splits and manual settlement records. A free price alone does not determine the answer. |
| Data safety | Confirm collection and sharing for Firebase accounts and ledger records, reports, optional receipt processing, and device speech recognition. CSV rows are parsed locally. If the user asks for AI suggestions, selected column labels are sent to the configured provider. Confirm processor treatment, encryption, retention and deletion against your live services. |
| Other declarations | Answer each card shown in your Console from the release and your actual setup. |

[Reviewer access](https://support.google.com/googleplay/android-developer/answer/15748846) · [Data safety](https://support.google.com/googleplay/android-developer/answer/10787469) · [Account deletion](https://support.google.com/googleplay/android-developer/answer/13327111)

### Reviewer instructions to paste

> Choose Continue with email and sign in with the supplied account. Email verification and onboarding are complete. Open Personal to view expenses, Split to view shared bills, and Spending Insights for historical totals. Under Account & Settings, open Import expenses to preview a sample CSV. Use Personal to import personal rows or Split to review a bill and select its payer and split partners before saving. For unfamiliar headings, Suggest columns with AI is optional and asks for confirmation. No purchase is required.

Enter the real reviewer credentials in Play Console only. Test a clean login using that account before review.

## 4. Upload the signed bundle and test

1. Open **Testing → Internal testing → Create release**. Enable Play App Signing if prompted. Upload the signed **Monetra-1.0.2-3-signed.aab**. Check the package and version shown. Use your existing upload key for this and future builds.
2. Use release notes such as the following. **CSV imports can now suggest column matches with AI and open bills for split review. Review participants and shares before saving.**
3. Open **App integrity → App signing**. Copy the SHA-1 from the **App signing key certificate** into Firebase project expensestracker-8ec7e, Android app com.ayush.expenses. Use a build installed by Play to test Google login. [Signing](https://developer.android.com/studio/publish/app-signing) · [Firebase client certificate guidance](https://developers.google.com/android/guides/client-auth)
4. Test fresh install, email and Google login, password reset, expense and split saving, receipt sharing, CSV import, optional AI consent, reports and account deletion. Check the Play pre-launch report.
5. If your personal account was created after November 13, 2023, open **Closed testing**, publish the tested bundle there, and keep at least **12 testers opted in continuously for 14 days**. Document feedback and fixes, then apply for production access. [Personal account testing requirements](https://support.google.com/googleplay/android-developer/answer/14151465)
6. After Play confirms account eligibility and enables production access, open **Production → Create release**. Select your intended regions, promote the tested build, review the declarations and submit. [Roll out a release](https://support.google.com/googleplay/android-developer/answer/9859348)
