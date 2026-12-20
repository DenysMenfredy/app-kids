import assert from "node:assert/strict";
import { describe, it } from "node:test";

import {
  dailyReminderDedupeKey,
  dailyReminderQueueDocId,
  dailyReminderRetryDelayMs,
  eligibleReminderWindow,
  isMissionStatusActive,
  isQuietHours,
  localDateTimeToUtc,
  MISSION_QUEUE_MAX_ATTEMPTS,
  missionQueueClaimDecision,
  reminderWindowForDate,
} from "./daily_missions";

const SAO_PAULO = "America/Sao_Paulo"; // UTC-3, no DST since 2019
const MANAUS = "America/Manaus"; // UTC-4

describe("daily mission status", () => {
  it("allows reminders only for pending or in-progress missions", () => {
    assert.equal(isMissionStatusActive("pending"), true);
    assert.equal(isMissionStatusActive("in_progress"), true);
    assert.equal(isMissionStatusActive("completed"), false);
    assert.equal(isMissionStatusActive("expired"), false);
    assert.equal(isMissionStatusActive(undefined), false);
  });
});

describe("quiet hours", () => {
  it("treats 21:00 through 06:59 local time as quiet", () => {
    assert.equal(isQuietHours(21 * 60), true);
    assert.equal(isQuietHours(23 * 60 + 59), true);
    assert.equal(isQuietHours(0), true);
    assert.equal(isQuietHours(6 * 60 + 59), true);
    assert.equal(isQuietHours(7 * 60), false);
    assert.equal(isQuietHours(18 * 60), false);
    assert.equal(isQuietHours(20 * 60 + 59), false);
  });
});

describe("eligible reminder window", () => {
  it("keeps a normal preferred window unchanged", () => {
    assert.deepEqual(eligibleReminderWindow("18:00"), {
      startMinute: 18 * 60,
      endMinute: 19 * 60,
    });
  });

  it("clips the end of a window that crosses into quiet hours", () => {
    assert.deepEqual(eligibleReminderWindow("20:30"), {
      startMinute: 20 * 60 + 30,
      endMinute: 21 * 60,
    });
    assert.deepEqual(eligibleReminderWindow("20:59"), {
      startMinute: 20 * 60 + 59,
      endMinute: 21 * 60,
    });
  });

  it("defers a window starting in quiet hours when its tail still fits", () => {
    assert.deepEqual(eligibleReminderWindow("06:30"), {
      startMinute: 7 * 60,
      endMinute: 7 * 60 + 30,
    });
    assert.deepEqual(eligibleReminderWindow("06:01"), {
      startMinute: 7 * 60,
      endMinute: 7 * 60 + 1,
    });
  });

  it("returns null when the whole window is inside quiet hours or invalid", () => {
    assert.equal(eligibleReminderWindow("21:00"), null);
    assert.equal(eligibleReminderWindow("22:00"), null);
    assert.equal(eligibleReminderWindow("23:30"), null);
    assert.equal(eligibleReminderWindow("00:00"), null);
    assert.equal(eligibleReminderWindow("06:00"), null);
    assert.equal(eligibleReminderWindow("soon"), null);
  });
});

describe("local time conversion", () => {
  it("converts São Paulo wall clock to UTC", () => {
    assert.equal(
      localDateTimeToUtc("2026-12-19", 18 * 60, SAO_PAULO)?.toISOString(),
      "2026-12-19T21:00:00.000Z",
    );
    assert.equal(
      localDateTimeToUtc("2026-12-19", 23 * 60 + 30, SAO_PAULO)?.toISOString(),
      "2026-12-20T02:30:00.000Z",
    );
  });

  it("converts Manaus wall clock to UTC (UTC-4)", () => {
    assert.equal(
      localDateTimeToUtc("2026-12-19", 18 * 60, MANAUS)?.toISOString(),
      "2026-12-19T22:00:00.000Z",
    );
  });

  it("rejects invalid dates, minutes and timezones", () => {
    assert.equal(localDateTimeToUtc("2026-02-30", 18 * 60, SAO_PAULO), null);
    assert.equal(localDateTimeToUtc("2026-12-19", 1440, SAO_PAULO), null);
    assert.equal(localDateTimeToUtc("2026-12-19", 18 * 60, "Mars/Olympus"), null);
  });
});

describe("reminder window for a local date", () => {
  it("returns the UTC window for a normal preference", () => {
    const window = reminderWindowForDate("2026-12-19", "18:00", SAO_PAULO);
    assert.equal(window?.start.toISOString(), "2026-12-19T21:00:00.000Z");
    assert.equal(window?.end.toISOString(), "2026-12-19T22:00:00.000Z");
  });

  it("returns null when quiet hours leave no window", () => {
    assert.equal(reminderWindowForDate("2026-12-19", "22:00", SAO_PAULO), null);
  });

  it("uses the parent's timezone date, not UTC", () => {
    // 23:30 local in São Paulo is already the next UTC day.
    const window = reminderWindowForDate("2026-12-19", "23:00", SAO_PAULO);
    assert.equal(window, null); // entirely inside quiet hours
    const manaus = reminderWindowForDate("2026-12-19", "20:00", MANAUS);
    assert.equal(manaus?.start.toISOString(), "2026-12-20T00:00:00.000Z");
  });
});

describe("reminder queue keys and retry policy", () => {
  it("deduplicates by parent/type/day and keeps the legacy notification key", () => {
    assert.equal(
      dailyReminderQueueDocId("uid_a", "2026-12-19"),
      "daily_reminder_uid_a_2026-12-19",
    );
    assert.equal(dailyReminderDedupeKey("2026-12-19"), "daily_reminder_2026-12-19");
  });

  it("backs off exponentially with a cap", () => {
    assert.equal(dailyReminderRetryDelayMs(1), 5 * 60_000);
    assert.equal(dailyReminderRetryDelayMs(2), 10 * 60_000);
    assert.equal(dailyReminderRetryDelayMs(3), 20 * 60_000);
    assert.equal(dailyReminderRetryDelayMs(9), 20 * 60_000);
  });
});

describe("queue claim decision", () => {
  const now = Date.UTC(2026, 11, 19, 21, 0, 0);

  it("claims pending and retry jobs once due", () => {
    assert.equal(
      missionQueueClaimDecision({
        status: "pending",
        nextAttemptAt: new Date(now - 1),
        attempts: 0,
      }, now),
      "claim",
    );
    assert.equal(
      missionQueueClaimDecision({
        status: "retry",
        nextAttemptAt: new Date(now),
        attempts: 1,
      }, now),
      "claim",
    );
    assert.equal(
      missionQueueClaimDecision({ status: "pending", attempts: 0 }, now),
      "claim",
    );
  });

  it("skips jobs scheduled for the future, terminal jobs or a live lease", () => {
    assert.equal(
      missionQueueClaimDecision({
        status: "pending",
        nextAttemptAt: new Date(now + 60_000),
      }, now),
      "skip",
    );
    for (const status of ["accepted", "suppressed", "expired"]) {
      assert.equal(missionQueueClaimDecision({ status }, now), "skip");
    }
    assert.equal(
      missionQueueClaimDecision({
        status: "processing",
        nextAttemptAt: new Date(now - 1),
        leaseUntil: new Date(now + 60_000),
        attempts: 1,
      }, now),
      "skip",
    );
    assert.equal(
      missionQueueClaimDecision({
        status: "processing",
        nextAttemptAt: new Date(now - 1),
        leaseUntil: new Date(now - 1),
        attempts: 1,
      }, now),
      "claim",
    );
  });

  it("expires jobs that exhausted their attempts instead of resending", () => {
    assert.equal(
      missionQueueClaimDecision({
        status: "retry",
        nextAttemptAt: new Date(now - 1),
        attempts: MISSION_QUEUE_MAX_ATTEMPTS,
      }, now),
      "expire",
    );
  });

  it("treats unknown statuses as invalid", () => {
    assert.equal(
      missionQueueClaimDecision({ status: "mystery", attempts: 0 }, now),
      "invalid",
    );
  });
});
