import { logger } from "firebase-functions/v2";

import { serverEventAllowed } from "../domain/analytics";
import { db, paths } from "../lib/firestore";
import { redactChildIdentifiers } from "../lib/log_sanitizer";

/**
 * Server-side product analytics (spec §17). Events are written as
 * structured Cloud Logging entries under the stable `letrando_event` tag;
 * a logging sink exports them to BigQuery (configured per environment).
 * Client-side events flow through Firebase Analytics in the app.
 *
 * Collection is consent-gated (ADR 0020 / ADR 0028): without current parent
 * consent and explicit `purposes.analytics: true`, or while an account
 * deletion tombstone exists, this is a no-op that writes no event log.
 */
export type ServerEventName =
  | "subscription_started"
  | "subscription_renewed"
  | "subscription_canceled"
  | "payment_failed"
  | "notification_sent"
  | "lesson_completed"
  | "assessment_completed";

export async function trackServerEvent(
  event: ServerEventName,
  uid: string,
  params: Record<string, unknown> = {},
): Promise<boolean> {
  try {
    const firestore = db();
    const [consentSnap, deletionSnap] = await Promise.all([
      firestore.doc(paths.parentConsent(uid)).get(),
      firestore.doc(paths.accountDeletion(uid)).get(),
    ]);
    const consent = consentSnap.exists ? (consentSnap.data() ?? null) : null;
    if (!serverEventAllowed(consent, deletionSnap.exists, uid)) return false;

    logger.info("letrando_event", {
      event,
      uid,
      params: redactChildIdentifiers(params),
      at: new Date().toISOString(),
    });
    return true;
  } catch {
    // Analytics must never break the learning flow or leak identifiers on
    // a failed eligibility read: fail closed with no event.
    return false;
  }
}
