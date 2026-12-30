import { deletionRetryDelayMs } from "./deletion_worker";

/**
 * Collections under `users/{uid}` whose documents name their child in a
 * `childId` field. Everything else a child owns is keyed by the child ID.
 */
export const CHILD_ID_FIELD_COLLECTIONS = [
  "sessions",
  "activityAttempts",
  "learningProgress",
  "childCreationRequests",
] as const;

/** Collections under `users/{uid}` holding one document named after the child. */
export const CHILD_KEYED_COLLECTIONS = [
  "gamification",
  "assessmentResults",
] as const;

/** Accepts exactly one bounded child ID and nothing else from the client. */
export function parseChildDeletionRequest(value: unknown): { childId: string } | null {
  if (typeof value !== "object" || value === null || Array.isArray(value)) return null;
  const data = value as Record<string, unknown>;
  if (Object.keys(data).length !== 1 || typeof data.childId !== "string") return null;
  return /^[A-Za-z0-9_-]{1,64}$/.test(data.childId) ? { childId: data.childId } : null;
}

/**
 * The profile documents that are the same child. The legacy migration (ADR
 * 0024) keeps `primary` beside its copy, and the app hides one of them:
 * deleting only the visible one would bring the other back.
 */
export function childDeletionIds(
  childId: string,
  migration: Record<string, unknown> | null | undefined,
): string[] {
  const legacyId = migration?.legacyId;
  const newChildId = migration?.newChildId;
  if (typeof legacyId !== "string" || !legacyId ||
      typeof newChildId !== "string" || !newChildId) {
    return [childId];
  }
  return childId === legacyId || childId === newChildId
    ? [...new Set([childId, legacyId, newChildId])]
    : [childId];
}

/** When the sweep may try again, given how many attempts already ran. */
export function childDeletionNextAttemptMs(attempts: number, nowMillis: number): number {
  return nowMillis + deletionRetryDelayMs(attempts);
}
