import { onCall } from "firebase-functions/v2/https";
import { requireNoPendingDeletion } from "../lib/deletion";
import { callableOptions, requireAuth } from "../lib/guards";
import { registerInstallation, unregisterInstallation } from "./device_registration";

export const registerDevice = onCall(callableOptions(), async (request) => {
  const uid = requireAuth(request);
  await requireNoPendingDeletion(uid);
  await registerInstallation(uid, request.data ?? {});
  return { ok: true };
});

export const unregisterDevice = onCall(callableOptions(), async (request) => {
  const uid = requireAuth(request);
  await requireNoPendingDeletion(uid);
  await unregisterInstallation(uid, request.data ?? {});
  return { ok: true };
});
