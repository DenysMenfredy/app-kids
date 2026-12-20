import { onDocumentUpdated } from "firebase-functions/v2/firestore";

import { DEFAULT_PREFERENCES_ID } from "../lib/firestore";
import { logError } from "../lib/logger";
import { rescheduleDailyReminderQueue } from "./daily_missions";

/**
 * Recomputes today's reminder queue job when the parent changes preferred
 * time or timezone. The job is indexed by due time; without this trigger a
 * job created for the old schedule would not wake up at the new hour.
 */
export const onNotificationPreferencesUpdated = onDocumentUpdated(
  "users/{uid}/notificationPreferences/{preferenceId}",
  async (event) => {
    if (event.params.preferenceId !== DEFAULT_PREFERENCES_ID) return;
    try {
      await rescheduleDailyReminderQueue(event.params.uid);
    } catch (error) {
      logError("notifications", "reminder_reschedule_failed", {
        errorCode: error instanceof Error ? error.name : "unknown",
      });
    }
  },
);
