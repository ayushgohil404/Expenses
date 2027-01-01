# Monetra free launch on Vercel

For automatic deployment from GitHub, use the repository root and the `free-launch` production branch with default project overrides. Vercel assembles the site from hosting/runtime and public assets without installing Flutter. After Flutter changes run ./tool/build_web.sh and include the refreshed hosting/runtime in your commit. Add montera-sand.vercel.app to Firebase Authentication authorized domains. Follow steps 2–6 below.

For standalone deployment, the deployment folder is `hosting/`. It includes a compiled Flutter web app in `public/` and Node functions in `api/`. Upload only the contents of the prepared archive to a new repository or deploy from the prepared folder. The compiled public directory is generated and ignored in the Flutter repository.

## First deployment

1. Extract Monetra-Vercel.zip. Create a Vercel project from that folder using the Other framework preset. Alternatively, from the extracted folder use `npx vercel` for a preview and `npx vercel --prod` for production. Use the included vercel.json, package.json and lockfile. No Flutter SDK is needed on Vercel.
2. In Vercel project settings, add the server environment variables below and redeploy. Keep production credentials out of public files, Flutter dart-defines, chat and Git. Use separate test credentials for previews.
3. In Firebase Authentication settings, add the production hostname without https:// or a path to Authorized domains. Confirm Google and Email/Password are enabled for expensestracker-8ec7e.
4. Review and test the repository's firestore.rules and firestore.indexes.json against your existing configuration before publishing. Verified email is required. Leave _serverLimits inaccessible to client reads and writes. Check existing password accounts for verification before changing live rules. The local deployment package does not publish Firebase rules.
5. Test signup from a mailbox you control. Check delivery and spam folders. Open the Firebase verification link, then test Forgot password and set a new password. Sign out and sign in again. Verify Google sign-in, expense save and reload, AI, and deletion using a disposable test account. Check Firebase Authentication and Firestore after deletion.
6. Create a separate Play review account through this signup screen once. Complete verification and onboarding and add fictional data. Reviewers use the email and password in Play Console App access. No paid account is needed.

## Vercel environment variables

| Name | Value |
| --- | --- |
| FIREBASE_SERVICE_ACCOUNT_JSON | Entire JSON for a dedicated server identity in expensestracker-8ec7e with Firebase Authentication user management and Firestore data access. Use a least-privilege identity. This is separate from the web Firebase configuration. |
| MONETRA_SERVER_SECRET | For AI request counters, use a unique random secret at least 32 characters long. Generate locally with openssl rand -hex 32. Keep it stable across instances. |
| GEMINI_API_KEY | Optional server-only key. Ignored unless the approval setting below is enabled. |
| GEMINI_PRIVATE_DATA_APPROVED | Leave unset for unpaid Gemini. Set to true only after verifying provider terms, audience, regions and data handling. This is an operator confirmation, not an automatic verification. |
| GROQ_API_KEY | Server-only key. Groq handles extraction directly when Gemini is disabled. Review provider terms and enable Zero Data Retention before handling private inputs. Set it in the intended Vercel environment before deploying. Never use a Flutter dart-define. |
| GROQ_MODEL | Optional Groq model with vision and JSON mode. Defaults to `qwen/qwen3.8-27b`. |

The app uses one server reservation per request across both providers. Older clients without Groq consent cannot use cloud extraction while Gemini is disabled. Verify the production domain points to this branch before testing Android, which uses that domain by default.

## Public URLs

- / opens the Flutter app
- /privacy/ serves the privacy policy
- /terms/ serves terms
- /account-deletion/ provides an email request path independent of login. Monitor the support mailbox and handle these requests manually after ownership verification.

Review the policy text, retention practices, service providers, publisher identity and dates before publication. These draft pages use Ayush Gohil, Surat, Gujarat, India. No verified legal business identity has been assumed for chatlyweb.

## Rebuilding

Run flutter pub get and ./tool/build_web.sh from the Flutter repository, then python3 tool/package_web.py. The script updates the generated public mirror. Edit the Markdown files in docs to update policy pages. Run npm ci and node --test server/verification.test.js inside hosting for simulated service tests.

Web uses same-origin endpoints. Android defaults to https://montera-sand.vercel.app. To override this use flutter run --dart-define=MONETRA_API_ORIGIN=https://YOUR-PRODUCTION-HOST. Supply only the public origin. Do not include server secrets. The free build uses Vercel for AI and in-app account deletion. Firebase Authentication sends verification and reset links. Firebase Cloud Functions are not required for these two endpoints. Existing Firebase trigger workflows such as automatic friend synchronization are separate and need validation on Spark. AI calls consume up to 15 server requests per user per UTC day including retries. Image inputs are capped at 3 MB. Device widgets and incoming Android Shares are Android features.

No deployment, email delivery, reviewer account, live user deletion, or Firebase settings change is performed by packaging the web build.
