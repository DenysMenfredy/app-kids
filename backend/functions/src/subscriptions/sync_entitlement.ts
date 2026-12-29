import { FieldValue, Timestamp } from "firebase-admin/firestore";
import { onDocumentWritten } from "firebase-functions/v2/firestore";

import { deriveEntitlement } from "../domain/entitlement";
import { parseSubscriptionRecord } from "../domain/subscription";
import { isAccountDeletionBlocked } from "../lib/deletion";
import { db, paths, PREMIUM_ENTITLEMENT_ID } from "../lib/firestore";
import { log, logError } from "../lib/logger";

/**
 * Recomputes the user's entitlement whenever any of their subscription
 * documents changes (spec §7: subscription ≠ entitlement; §16: entitlement
 * changes are backend-only). Single writer for entitlement state.
 */
export const syncEntitlement = onDocumentWritten(
  "users/{uid}/subscriptions/{subscriptionId}",
  async (event) => {
    const uid = event.params.uid;
    await syncEntitlementForUser(uid);
  },
);

/** Derives the entitlement from the user's best current subscription. */
export async function syncEntitlementForUser(uid: string): Promise<void> {
  if (await isAccountDeletionBlocked(db(), uid)) {
    log("subscriptions", "entitlement_sync_skipped_after_deletion", {});
    return;
  }
  const snapshot = await db().collection(paths.subscriptions(uid)).get();
  const now = new Date();

  const subscriptions = snapshot.docs.flatMap((doc) => {
    const subscription = parseSubscriptionRecord(doc.data());
    if (subscription) return [subscription];
    // Grants nothing, but someone may have paid: surface it as an error.
    logError("subscriptions", "subscription_record_invalid", {
      uid,
      subscriptionId: doc.id,
    });
    return [];
  });

  // Best = the granting subscription with the latest period end.
  const best = subscriptions
    .map((sub) => ({ sub, ent: deriveEntitlement(sub, now) }))
    .filter(({ ent }) => ent.active)
    .sort(
      (a, b) =>
        (b.ent.validUntil?.getTime() ?? 0) - (a.ent.validUntil?.getTime() ?? 0),
    )[0];

  const entitlement = best?.ent ?? deriveEntitlement(null, now);

  await db()
    .collection(paths.entitlements(uid))
    .doc(PREMIUM_ENTITLEMENT_ID)
    .set({
      active: entitlement.active,
      source: entitlement.source,
      plan: entitlement.plan,
      features: entitlement.features,
      validFrom: entitlement.validFrom
        ? Timestamp.fromDate(entitlement.validFrom)
        : null,
      validUntil: entitlement.validUntil
        ? Timestamp.fromDate(entitlement.validUntil)
        : null,
      updatedAt: FieldValue.serverTimestamp(),
    });

  log("subscriptions", "entitlement_synced", {
    uid,
    active: entitlement.active,
    plan: entitlement.plan,
  });
}
