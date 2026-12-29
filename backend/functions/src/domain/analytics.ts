import { consentAllowsPurpose } from "./consent";

/**
 * Server usage events are opt-in through the `usageData` purpose (ADR 0028).
 * Missing, outdated or purpose-disabled consent fails closed; an account
 * with any deletion tombstone must not emit analytics either.
 */
export function serverEventAllowed(
  consentRecord: Record<string, unknown> | null | undefined,
  deletionExists: boolean,
  uid: string,
): boolean {
  if (deletionExists) return false;
  return consentAllowsPurpose(consentRecord, uid, "usageData");
}
