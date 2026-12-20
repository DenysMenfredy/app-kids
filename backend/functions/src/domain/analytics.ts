import { consentAllowsPurpose } from "./consent";

/**
 * Server analytics is opt-in per parent consent (ADR 0020 / ADR 0028).
 * Missing, outdated or purpose-disabled consent fails closed; an account
 * with any deletion tombstone must not emit analytics either.
 */
export function serverEventAllowed(
  consentRecord: Record<string, unknown> | null | undefined,
  deletionExists: boolean,
  uid: string,
): boolean {
  if (deletionExists) return false;
  return consentAllowsPurpose(consentRecord, uid, "analytics");
}
