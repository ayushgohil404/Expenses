import * as crypto from "crypto";
import { initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { runWith } from "firebase-functions/v1";
import { defineSecret } from "firebase-functions/params";
import { onDocumentWritten } from "firebase-functions/v2/firestore";
import { HttpsError, onCall, onRequest } from "firebase-functions/v2/https";

initializeApp();
const db = getFirestore();

const upiWebhookSecret = defineSecret("UPI_WEBHOOK_HMAC_SECRET");
const geminiApiKeySecret = defineSecret("GEMINI_API_KEY");
const playServiceAccountSecret = defineSecret("PLAY_SERVICE_ACCOUNT_JSON");

const PLAY_PACKAGE_NAME = "com.ayush.expenses";

const PLAN_PRICES_PAISE: Record<string, { amountPaise: number; durationDays: number | null; cycle: string }> = {
  pro_monthly: { amountPaise: 4900, durationDays: 30, cycle: "monthly" },
  pro_yearly: { amountPaise: 39900, durationDays: 365, cycle: "yearly" },
  pro_lifetime: { amountPaise: 99900, durationDays: null, cycle: "lifetime" },
};

const STORE_SKU_TO_PLAN: Record<string, { planId: string; amountPaise: number; durationDays: number | null; cycle: string; isSubscription: boolean }> = {
  monetra_pro_monthly: { planId: "pro_monthly", amountPaise: 4900, durationDays: 30, cycle: "monthly", isSubscription: true },
  monetra_pro_yearly: { planId: "pro_yearly", amountPaise: 39900, durationDays: 365, cycle: "yearly", isSubscription: true },
  monetra_pro_lifetime: { planId: "pro_lifetime", amountPaise: 99900, durationDays: null, cycle: "lifetime", isSubscription: false },
};

/**
 * Automatically updates mutual `friendUids` arrays on both participants' user
 * docs whenever a shared split expense is created or updated, keeping `users/{uid}`
 * strictly owner-write-only on the client.
 */
export const syncSplitFriends = onDocumentWritten(
  "expenses/{expenseId}",
  async (event) => {
    const data = event.data?.after.data();
    if (!data || data.isSplit !== true) return;

    const participants = Array.isArray(data.participantIds)
      ? Array.from(
          new Set(
            data.participantIds
              .filter((v): v is string => typeof v === "string")
              .map((v) => v.trim())
              .filter((v) => v.length > 0)
          )
        )
      : [];

    if (participants.length < 2) return;

    // A historical split may refer to a deleted account. Never recreate it.
    await db.runTransaction(async (tx) => {
      const profiles = await tx.getAll(...participants.map(uid => db.collection("users").doc(uid)));
      const active = profiles.filter(doc => doc.exists);
      for (const doc of active) {
        const peers = active.filter(other => other.id !== doc.id).map(other => other.id);
        if (peers.length) tx.update(doc.ref, { friendUids: FieldValue.arrayUnion(...peers) });
      }
    });
  }
);

/**
 * Rate-limited callable lookup by exact email or @username without exposing
 * `list` access on the `users` collection.
 */
export const lookupUserByHandleOrEmail = onCall(
  { enforceAppCheck: false },
  async (request) => {
    const callerUid = request.auth?.uid;
    if (!callerUid) {
      throw new HttpsError("unauthenticated", "Sign in required.");
    }

    const raw = typeof request.data?.query === "string" ? request.data.query.trim().toLowerCase() : "";
    if (!raw) {
      throw new HttpsError("invalid-argument", "Provide an email or @username.");
    }

    await enforceServerRateLimit(callerUid, "friendEmailLookup", 30);

    if (raw.includes("@") && /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(raw)) {
      const snap = await db
        .collection("users")
        .where("email", "==", raw)
        .limit(1)
        .get();
      if (snap.empty) return null;
      const doc = snap.docs[0];
      const d = doc.data();
      return {
        uid: doc.id,
        displayName: d.displayName ?? "User",
        username: d.username ?? null,
        email: d.email ?? raw,
        upiId: d.upiId ?? null,
      };
    }

    const handle = raw.replace(/^@/, "");
    if (!/^[a-z0-9_]{3,20}$/.test(handle)) return null;
    const unameDoc = await db.collection("usernames").doc(handle).get();
    if (!unameDoc.exists) return null;
    const uid = unameDoc.data()?.uid as string | undefined;
    if (!uid) return null;
    const userDoc = await db.collection("users").doc(uid).get();
    if (!userDoc.exists) return null;
    const u = userDoc.data()!;
    return {
      uid: userDoc.id,
      displayName: u.displayName ?? "User",
      username: u.username ?? handle,
      email: "",
      upiId: u.upiId ?? null,
    };
  }
);

/**
 * Webhook endpoint for Direct NPCI UPI verification (bank SMS forwarder, merchant
 * UPI notification bridge, or UPI aggregator webhook).
 *
 * Expects header `x-upi-signature` = HMAC-SHA256 hex of raw JSON body using
 * `UPI_WEBHOOK_HMAC_SECRET`, and JSON body:
 *   { "orderId": "EXP...", "utr": "123456789012", "amountPaise": 4900, "status": "SUCCESS" }
 */
export const verifyUpiWebhook = onRequest(
  { secrets: [upiWebhookSecret] },
  async (req, res) => {
    if (req.method !== "POST") {
      res.status(405).json({ error: "Method Not Allowed" });
      return;
    }

    const secret = upiWebhookSecret.value();
    const sig = req.header("x-upi-signature") ?? "";
    const rawBody = req.rawBody ? req.rawBody.toString("utf8") : JSON.stringify(req.body ?? {});

    if (!secret) {
      res.status(503).json({ error: "Webhook secret not configured" });
      return;
    }

    const expectedSig = crypto
      .createHmac("sha256", secret)
      .update(rawBody)
      .digest("hex");

    const sigBuf = Buffer.from(sig, "utf8");
    const expectedBuf = Buffer.from(expectedSig, "utf8");
    if (
      sigBuf.length !== expectedBuf.length ||
      !crypto.timingSafeEqual(sigBuf, expectedBuf)
    ) {
      res.status(401).json({ error: "Invalid signature" });
      return;
    }

    const { orderId, utr, amountPaise, status } = req.body ?? {};
    if (
      typeof orderId !== "string" ||
      typeof utr !== "string" ||
      !/^\d{12}$/.test(utr.trim()) ||
      typeof amountPaise !== "number"
    ) {
      res.status(400).json({ error: "Invalid payload" });
      return;
    }

    if (String(status).toUpperCase() !== "SUCCESS") {
      await db.collection("paymentOrders").doc(orderId).set(
        {
          status: "rejected",
          rejectionReason: `Payment status: ${String(status)}`,
          updatedAt: Date.now(),
          serverUpdatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
      res.status(200).json({ ok: true, state: "rejected" });
      return;
    }

    try {
      const result = await db.runTransaction(async (tx) => {
        const orderRef = db.collection("paymentOrders").doc(orderId);
        const orderSnap = await tx.get(orderRef);
        if (!orderSnap.exists) {
          throw new Error("Order not found");
        }
        const order = orderSnap.data()!;
        const planMeta = PLAN_PRICES_PAISE[String(order.planId)];
        if (!planMeta || order.amountPaise !== amountPaise || planMeta.amountPaise !== amountPaise) {
          throw new Error("Amount mismatch");
        }

        const utrRef = db.collection("utrLocks").doc(utr.trim());
        const utrSnap = await tx.get(utrRef);
        if (utrSnap.exists && utrSnap.data()?.orderId !== orderId) {
          throw new Error("UTR already claimed");
        }

        if (order.status === "verified") {
          return { alreadyVerified: true };
        }

        const nowMs = Date.now();
        const expiresAtMs =
          planMeta.durationDays === null
            ? null
            : nowMs + planMeta.durationDays * 86_400_000;

        tx.set(
          utrRef,
          {
            utr: utr.trim(),
            orderId,
            uid: order.uid,
            amountPaise,
            verifiedAt: FieldValue.serverTimestamp(),
          },
          { merge: true }
        );

        tx.set(
          orderRef,
          {
            status: "verified",
            utr: utr.trim(),
            verifiedAt: nowMs,
            updatedAt: nowMs,
            serverUpdatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true }
        );

        tx.set(
          db.collection("users").doc(String(order.uid)),
          {
            planTier: "pro",
            planCycle: planMeta.cycle,
            planExpiresAt: expiresAtMs,
          },
          { merge: true }
        );

        return { alreadyVerified: false };
      });

      res.status(200).json({ ok: true, ...result });
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : "Verification error";
      res.status(400).json({ error: msg });
    }
  }
);

/**
 * Optional server-side Gemini proxy so production builds can avoid embedding
 * `GEMINI_API_KEY` in the client binary, with atomic server rate limiting.
 */
export const aiGenerateProxy = onCall(
  { secrets: [geminiApiKeySecret] },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "Sign in required.");
    }

    const userDoc = await db.collection("users").doc(uid).get();
    const userData = userDoc.data() ?? {};
    const isPro =
      userData.planTier === "pro" &&
      (userData.planExpiresAt == null || userData.planExpiresAt > Date.now());

    const dailyLimit = isPro ? 120 : 15;
    await enforceServerRateLimit(uid, "aiProxyTotal", dailyLimit);

    const apiKey = geminiApiKeySecret.value();
    if (!apiKey) {
      throw new HttpsError("failed-precondition", "Server Gemini secret missing.");
    }

    const model =
      typeof request.data?.model === "string" && request.data.model.trim().length > 0
        ? request.data.model.trim()
        : "gemini-3.5-flash-lite";
    if (!["gemini-3.5-flash-lite", "gemini-flash-lite-latest", "gemini-3.5-flash"].includes(model)) {
      throw new HttpsError("invalid-argument", "Unsupported model.");
    }
    const payload = request.data?.payload;
    if (!payload || typeof payload !== "object") {
      throw new HttpsError("invalid-argument", "Missing Gemini request payload.");
    }

    const resp = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "x-goog-api-key": apiKey,
        },
        body: JSON.stringify(payload),
      }
    );

    const json = await resp.json();
    if (!resp.ok) {
      throw new HttpsError(
        resp.status === 429 ? "resource-exhausted" : resp.status === 404 ? "not-found" : "internal",
        json?.error?.message ?? `Gemini error ${resp.status}`
      );
    }
    return json;
  }
);

async function enforceServerRateLimit(
  uid: string,
  actionKey: string,
  dailyLimit: number
): Promise<void> {
  const dayKey = new Date().toISOString().slice(0, 10);
  const docRef = db
    .collection("users")
    .doc(uid)
    .collection("rateLimits")
    .doc(dayKey);

  await db.runTransaction(async (tx) => {
    const snap = await tx.get(docRef);
    const current = Number(snap.data()?.[actionKey] ?? 0);
    if (current >= dailyLimit) {
      throw new HttpsError(
        "resource-exhausted",
        `Daily server rate limit reached (${dailyLimit}/day).`
      );
    }
    tx.set(
      docRef,
      {
        [actionKey]: current + 1,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
  });
}

async function getPlayDeveloperAccessToken(serviceAccountRaw: string): Promise<string> {
  const creds = JSON.parse(serviceAccountRaw) as {
    client_email?: string;
    private_key?: string;
    token_uri?: string;
  };
  if (!creds.client_email || !creds.private_key) {
    throw new Error("Invalid PLAY_SERVICE_ACCOUNT_JSON secret");
  }

  const now = Math.floor(Date.now() / 1000);
  const headerB64 = Buffer.from(
    JSON.stringify({ alg: "RS256", typ: "JWT" })
  ).toString("base64url");
  const claimB64 = Buffer.from(
    JSON.stringify({
      iss: creds.client_email,
      scope: "https://www.googleapis.com/auth/androidpublisher",
      aud: creds.token_uri ?? "https://oauth2.googleapis.com/token",
      iat: now,
      exp: now + 3600,
    })
  ).toString("base64url");

  const signer = crypto.createSign("RSA-SHA256");
  signer.update(`${headerB64}.${claimB64}`);
  const signatureB64 = signer.sign(creds.private_key).toString("base64url");
  const assertion = `${headerB64}.${claimB64}.${signatureB64}`;

  const tokenResp = await fetch(
    creds.token_uri ?? "https://oauth2.googleapis.com/token",
    {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
        assertion,
      }),
    }
  );
  const tokenJson = (await tokenResp.json()) as { access_token?: string; error_description?: string };
  if (!tokenResp.ok || !tokenJson.access_token) {
    throw new Error(tokenJson.error_description ?? "Failed to authenticate Play Developer API");
  }
  return tokenJson.access_token;
}

/**
 * Verifies a Google Play Billing purchase token server-side via Google Play
 * Developer API v3 (`androidpublisher`) before unlocking Pro entitlement.
 *
 * Requires Firebase Auth ID token in `Authorization: Bearer <token>` and secret
 * `PLAY_SERVICE_ACCOUNT_JSON` (Service Account JSON with Android Publisher API
 * Order Financial Data / Orders permissions in Play Console).
 */
export const verifyGooglePlayPurchase = onRequest(
  { secrets: [playServiceAccountSecret] },
  async (req, res) => {
    if (req.method !== "POST") {
      res.status(405).json({ error: "Method Not Allowed" });
      return;
    }

    const authHeader = req.header("authorization") ?? "";
    const match = /^Bearer\s+(.+)$/i.exec(authHeader);
    if (!match) {
      res.status(401).json({ error: "Missing Firebase Auth bearer token." });
      return;
    }

    let uid: string;
    try {
      const decoded = await getAuth().verifyIdToken(match[1]);
      uid = decoded.uid;
    } catch {
      res.status(401).json({ error: "Invalid Firebase Auth token." });
      return;
    }

    const { productId, purchaseToken, purchaseId } = req.body ?? {};
    if (
      typeof productId !== "string" ||
      typeof purchaseToken !== "string" ||
      purchaseToken.trim().length < 8
    ) {
      res.status(400).json({ error: "Invalid Play purchase payload." });
      return;
    }

    const skuMeta = STORE_SKU_TO_PLAN[productId.trim()];
    if (!skuMeta) {
      res.status(400).json({ error: `Unsupported Play SKU: ${productId}` });
      return;
    }

    const serviceAccountRaw = playServiceAccountSecret.value();
    const isEmulator = process.env.FUNCTIONS_EMULATOR === "true";
    if (!serviceAccountRaw && !isEmulator) {
      res.status(503).json({
        error: "PLAY_SERVICE_ACCOUNT_JSON secret not configured for Play receipt verification.",
      });
      return;
    }

    let expiresAtMs: number | null =
      skuMeta.durationDays === null
        ? null
        : Date.now() + skuMeta.durationDays * 86_400_000;

    if (serviceAccountRaw) {
      try {
        const accessToken = await getPlayDeveloperAccessToken(serviceAccountRaw);
        const encodedToken = encodeURIComponent(purchaseToken.trim());

        if (skuMeta.isSubscription) {
          const subResp = await fetch(
            `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${PLAY_PACKAGE_NAME}/purchases/subscriptionsv2/tokens/${encodedToken}`,
            { headers: { Authorization: `Bearer ${accessToken}` } }
          );
          const subJson = (await subResp.json()) as {
            subscriptionState?: string;
            acknowledgementState?: string;
            lineItems?: Array<{ productId?: string; expiryTime?: string }>;
            error?: { message?: string };
          };
          if (!subResp.ok) {
            res.status(400).json({
              error: subJson.error?.message ?? "Google Play subscription verification failed.",
            });
            return;
          }

          const state = subJson.subscriptionState ?? "";
          if (
            state !== "SUBSCRIPTION_STATE_ACTIVE" &&
            state !== "SUBSCRIPTION_STATE_IN_GRACE_PERIOD"
          ) {
            res.status(400).json({ error: `Subscription not active (${state}).` });
            return;
          }

          const item = subJson.lineItems?.find((li) => li.productId === productId.trim()) ?? subJson.lineItems?.[0];
          if (item?.expiryTime) {
            const parsedExpiry = Date.parse(item.expiryTime);
            if (!Number.isNaN(parsedExpiry)) {
              expiresAtMs = parsedExpiry;
            }
          }

          if (subJson.acknowledgementState === "ACKNOWLEDGEMENT_STATE_PENDING") {
            await fetch(
              `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${PLAY_PACKAGE_NAME}/purchases/subscriptions/${encodeURIComponent(productId.trim())}/tokens/${encodedToken}:acknowledge`,
              {
                method: "POST",
                headers: {
                  Authorization: `Bearer ${accessToken}`,
                  "Content-Type": "application/json",
                },
                body: JSON.stringify({ developerPayload: uid }),
              }
            );
          }
        } else {
          const prodResp = await fetch(
            `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${PLAY_PACKAGE_NAME}/purchases/products/${encodeURIComponent(productId.trim())}/tokens/${encodedToken}`,
            { headers: { Authorization: `Bearer ${accessToken}` } }
          );
          const prodJson = (await prodResp.json()) as {
            purchaseState?: number;
            acknowledgementState?: number;
            error?: { message?: string };
          };
          if (!prodResp.ok || prodJson.purchaseState !== 0) {
            res.status(400).json({
              error: prodJson.error?.message ?? "Google Play one-time product is not purchased.",
            });
            return;
          }
          if (prodJson.acknowledgementState === 0) {
            await fetch(
              `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${PLAY_PACKAGE_NAME}/purchases/products/${encodeURIComponent(productId.trim())}/tokens/${encodedToken}:acknowledge`,
              {
                method: "POST",
                headers: {
                  Authorization: `Bearer ${accessToken}`,
                  "Content-Type": "application/json",
                },
                body: JSON.stringify({ developerPayload: uid }),
              }
            );
          }
        }
      } catch (err: unknown) {
        const msg = err instanceof Error ? err.message : "Play verification error";
        res.status(502).json({ error: msg });
        return;
      }
    }

    const tokenHash = crypto.createHash("sha256").update(purchaseToken.trim()).digest("hex");
    const orderId =
      typeof purchaseId === "string" && purchaseId.trim().length > 0
        ? `GP_${purchaseId.trim().replace(/[^a-zA-Z0-9_-]/g, "_").slice(0, 48)}`
        : `GP_${tokenHash.slice(0, 20)}`;

    try {
      await db.runTransaction(async (tx) => {
        const lockRef = db.collection("playPurchaseLocks").doc(tokenHash);
        const lockSnap = await tx.get(lockRef);
        if (lockSnap.exists && lockSnap.data()?.uid !== uid) {
          throw new Error("Play purchase token is already linked to another account.");
        }

        const nowMs = Date.now();
        tx.set(
          lockRef,
          {
            uid,
            productId: productId.trim(),
            orderId,
            verifiedAt: FieldValue.serverTimestamp(),
          },
          { merge: true }
        );

        tx.set(
          db.collection("paymentOrders").doc(orderId),
          {
            orderId,
            uid,
            planId: skuMeta.planId,
            cycle: skuMeta.cycle,
            amountPaise: skuMeta.amountPaise,
            payeeVpa: "google_play@billing",
            payeeName: "Google Play Store",
            transactionNote: `Google Play ${productId.trim()}`,
            status: "verified",
            upiAppUsed: "Google Play",
            verifiedAt: nowMs,
            createdAt: nowMs,
            updatedAt: nowMs,
            serverUpdatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true }
        );

        tx.set(
          db.collection("users").doc(uid),
          {
            planTier: "pro",
            planCycle: skuMeta.cycle,
            planExpiresAt: expiresAtMs,
          },
          { merge: true }
        );
      });

      res.status(200).json({ ok: true, orderId, cycle: skuMeta.cycle });
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : "Failed to persist entitlement";
      res.status(409).json({ error: msg });
    }
  }
);


// Auth deletion is the confirmation boundary. Cleanup must run on the server
// because the deleted account can no longer authorize Firestore requests.
export const cleanupDeletedAccount = runWith({ failurePolicy: true, timeoutSeconds: 540 })
  .auth.user().onDelete(async ({ uid }) => {
    const users = db.collection("users");
    const queries = [
      db.collection("expenses").where("participantIds", "==", [uid]),
      db.collection("friendLinks").where("uids", "array-contains", uid),
      db.collection("usernames").where("uid", "==", uid),
      db.collection("emailLookup").where("uid", "==", uid),
    ];
    for (const query of queries) {
      while (true) {
        const page = await query.limit(200).get();
        if (page.empty) break;
        const batch = db.batch();
        for (const doc of page.docs) {
          // A reused handle or email must survive retries and concurrent writes.
          batch.delete(doc.ref, { lastUpdateTime: doc.updateTime });
        }
        await batch.commit();
      }
    }
    while (true) {
      const friends = await users.where("friendUids", "array-contains", uid).limit(200).get();
      if (friends.empty) break;
      const batch = db.batch();
      for (const friend of friends.docs) {
        batch.update(friend.ref, { friendUids: FieldValue.arrayRemove(uid) });
      }
      await batch.commit();
    }
    await db.collection("users_public").doc(uid).delete();
    await db.recursiveDelete(users.doc(uid));
  });
