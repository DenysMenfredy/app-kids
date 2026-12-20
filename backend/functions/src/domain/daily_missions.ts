/**
 * Daily mission and reminder queue policy (T18, ADR 0027).
 *
 * A mission is one eligible lesson per child and local calendar day. The
 * reminder queue holds at most one job per parent/day/type and is queried by
 * due time instead of sweeping all parents. Quiet hours are a server policy:
 * no reminder is sent between 21:00 and 06:59 in the parent's local timezone.
 * D07 retention is not decided here; terminal queue rows are minimal and
 * contain no child names or tokens.
 */

import {
  localMinutesOfDay,
  parsePreferredTime,
  REMINDER_WINDOW_MINUTES,
} from "./reminders";
import { localDateIso } from "./time";

export const DAILY_MISSION_SCHEMA_VERSION = 1;
export type DailyMissionStatus =
  | "pending"
  | "in_progress"
  | "completed"
  | "expired";
export const DAILY_MISSION_STATUSES: readonly DailyMissionStatus[] = [
  "pending",
  "in_progress",
  "completed",
  "expired",
];

export const QUIET_HOURS_START_MINUTE = 21 * 60;
export const QUIET_HOURS_END_MINUTE = 7 * 60;

export const DAILY_REMINDER_QUEUE_TYPE = "daily_reminder";
export const MISSION_QUEUE_LEASE_MS = 2 * 60 * 1000;
export const MISSION_QUEUE_MAX_ATTEMPTS = 3;
export const MISSION_QUEUE_BASE_RETRY_MS = 5 * 60 * 1000;
export const MISSION_QUEUE_MAX_RETRY_MS = 20 * 60 * 1000;
export const MISSION_QUEUE_PAGE_SIZE = 50;
export const MISSION_QUEUE_MAX_PAGES = 5;

export type ReminderQueueStatus =
  | "pending"
  | "retry"
  | "processing"
  | "accepted"
  | "suppressed"
  | "expired";
export const REMINDER_QUEUE_ACTIVE_STATUSES: readonly ReminderQueueStatus[] = [
  "pending",
  "retry",
  "processing",
];
export const REMINDER_QUEUE_TERMINAL_STATUSES: readonly ReminderQueueStatus[] = [
  "accepted",
  "suppressed",
  "expired",
];

export interface EligibleReminderWindow {
  startMinute: number;
  endMinute: number;
}

export function isMissionStatusActive(status: unknown): boolean {
  return status === "pending" || status === "in_progress";
}

export function isQuietHours(localMinutes: number): boolean {
  const minute = ((Math.floor(localMinutes) % 1440) + 1440) % 1440;
  return (
    minute >= QUIET_HOURS_START_MINUTE || minute < QUIET_HOURS_END_MINUTE
  );
}

/**
 * The preferred-time window clipped to the same local day and to the quiet
 * hours boundary. A preference entirely inside quiet hours yields null: no
 * reminder is sent that day rather than silently moving it to an unwanted
 * time. A window that starts during quiet hours (e.g. 06:30) is deferred to
 * 07:00 when its tail still fits before the window end.
 */
export function eligibleReminderWindow(
  preferredTime: string,
): EligibleReminderWindow | null {
  const preferred = parsePreferredTime(preferredTime);
  if (preferred === null) return null;
  const startMinute = Math.max(preferred, QUIET_HOURS_END_MINUTE);
  const endMinute = Math.min(
    preferred + REMINDER_WINDOW_MINUTES,
    QUIET_HOURS_START_MINUTE,
  );
  if (startMinute >= endMinute) return null;
  return { startMinute, endMinute };
}

export interface ReminderTimeWindow {
  start: Date;
  end: Date;
}

/** Converts a local calendar date + wall-clock minutes to a UTC instant. */
export function localDateTimeToUtc(
  localDate: string,
  minutesOfDay: number,
  timezone: string,
): Date | null {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(localDate)) return null;
  if (!Number.isInteger(minutesOfDay) ||
      minutesOfDay < 0 || minutesOfDay >= 1440) {
    return null;
  }
  const [year, month, day] = localDate.split("-").map(Number);
  const hour = Math.floor(minutesOfDay / 60);
  const minute = minutesOfDay % 60;
  const utcGuess = Date.UTC(year, month - 1, day, hour, minute);
  if (Number.isNaN(utcGuess)) return null;
  const probe = new Date(utcGuess);
  if (
    probe.getUTCFullYear() !== year ||
    probe.getUTCMonth() !== month - 1 ||
    probe.getUTCDate() !== day
  ) {
    return null;
  }

  let instant = utcGuess;
  for (let attempt = 0; attempt < 3; attempt++) {
    const offset = timezoneOffsetMillis(new Date(instant), timezone);
    if (offset === null) return null;
    const next = utcGuess - offset;
    if (next === instant) break;
    instant = next;
  }

  // Reject nonexistent local times (DST gaps) and invalid timezones.
  const result = new Date(instant);
  try {
    if (localDateIso(result, timezone) !== localDate) return null;
    if (localMinutesOfDay(result, timezone) !== minutesOfDay) return null;
  } catch {
    return null;
  }
  return result;
}

function timezoneOffsetMillis(date: Date, timezone: string): number | null {
  try {
    const formatter = new Intl.DateTimeFormat("en-US", {
      timeZone: timezone,
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit",
      hourCycle: "h23",
    });
    const parts = formatter.formatToParts(date);
    const value = (type: string) =>
      Number(parts.find((part) => part.type === type)?.value ?? NaN);
    const asUtc = Date.UTC(
      value("year"),
      value("month") - 1,
      value("day"),
      value("hour"),
      value("minute"),
      value("second"),
    );
    if (!Number.isFinite(asUtc)) return null;
    return asUtc - Math.floor(date.getTime() / 1000) * 1000;
  } catch {
    return null;
  }
}

/** UTC send window for a local date; null when quiet hours leave no slot. */
export function reminderWindowForDate(
  localDate: string,
  preferredTime: string,
  timezone: string,
): ReminderTimeWindow | null {
  const eligible = eligibleReminderWindow(preferredTime);
  if (!eligible) return null;
  const start = localDateTimeToUtc(
    localDate,
    eligible.startMinute,
    timezone,
  );
  const end = localDateTimeToUtc(localDate, eligible.endMinute, timezone);
  if (!start || !end || end.getTime() <= start.getTime()) return null;
  return { start, end };
}

export function dailyReminderQueueDocId(
  uid: string,
  localDate: string,
): string {
  return `${DAILY_REMINDER_QUEUE_TYPE}_${uid}_${localDate}`;
}

/** Stable parent/type/day key shared with the legacy notification document. */
export function dailyReminderDedupeKey(localDate: string): string {
  return `${DAILY_REMINDER_QUEUE_TYPE}_${localDate}`;
}

export function dailyReminderRetryDelayMs(attempts: number): number {
  const exponent = Math.max(1, Math.floor(attempts)) - 1;
  return Math.min(
    MISSION_QUEUE_BASE_RETRY_MS * 2 ** exponent,
    MISSION_QUEUE_MAX_RETRY_MS,
  );
}

export type QueueClaimDecision = "claim" | "skip" | "expire" | "invalid";

function timestampMillis(value: unknown): number | null {
  if (value instanceof Date) return value.getTime();
  if (typeof value === "number" && Number.isFinite(value)) return value;
  if (value && typeof value === "object") {
    const toMillis = (value as { toMillis?: unknown }).toMillis;
    if (typeof toMillis === "function") {
      const result = toMillis.call(value);
      return typeof result === "number" && Number.isFinite(result)
        ? result
        : null;
    }
  }
  return null;
}

/**
 * A pending/retry job is claimable when due. A processing job is resumable
 * only after its lease expires; exhausted attempts are expired, not resent.
 */
export function missionQueueClaimDecision(
  record: Record<string, unknown> | null | undefined,
  nowMillis: number,
): QueueClaimDecision {
  if (!record) return "skip";
  const status = record.status;
  if (
    status === "accepted" ||
    status === "suppressed" ||
    status === "expired"
  ) {
    return "skip";
  }
  if (status !== "pending" && status !== "retry" && status !== "processing") {
    return "invalid";
  }
  const nextAttempt = timestampMillis(record.nextAttemptAt);
  if (nextAttempt !== null && nextAttempt > nowMillis) return "skip";

  if (status === "processing") {
    const lease = timestampMillis(record.leaseUntil);
    if (lease !== null && lease > nowMillis) return "skip";
  }
  if (Number(record.attempts ?? 0) >= MISSION_QUEUE_MAX_ATTEMPTS) {
    return "expire";
  }
  return "claim";
}
