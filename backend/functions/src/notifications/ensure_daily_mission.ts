import { onCall } from "firebase-functions/v2/https";
import { HttpsError } from "firebase-functions/v2/https";

import { enforceAppCheck, requireAuth, requireString } from "../lib/guards";
import { requireParentCanCollectChildData } from "../lib/parent_guard";
import {
  ensureDailyMissionForChild,
  readReminderContext,
  serializeDailyMission,
} from "./daily_missions";

/**
 * Returns today's server-owned daily mission for one child, creating it when
 * the child's current lesson is published and accessible. With no eligible
 * lesson the mission is null and no reminder is scheduled.
 */
export const ensureDailyMission = onCall(
  { enforceAppCheck },
  async (request) => {
    const uid = requireAuth(request);
    const childId = requireString(request.data?.childId, "childId", {
      maxLength: 64,
    });
    if (!/^[A-Za-z0-9_-]{1,64}$/.test(childId)) {
      throw new HttpsError("invalid-argument", "Campo inválido: childId");
    }
    await requireParentCanCollectChildData(uid);
    const mission = await ensureDailyMissionForChild(uid, childId);
    const context = await readReminderContext(uid);
    return { mission: serializeDailyMission(mission, context) };
  },
);
