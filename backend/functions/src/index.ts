import { initializeApp } from "firebase-admin/app";
import { setGlobalOptions } from "firebase-functions/v2";

initializeApp();

// Brazil market: run everything out of São Paulo (spec: Market Brazil).
// 0.5 vCPU per function keeps the 25 Cloud Run (2nd gen) functions at 12.5 vCPU,
// inside the default 20 vCPU per project/region quota; see the deploy runbook
// before raising CPU or adding more 2nd gen functions.
setGlobalOptions({ region: "southamerica-east1", maxInstances: 10, cpu: 0.5 });

// auth/
export { onUserCreated } from "./auth/on_user_created";

// payments/
export { createCheckoutSession } from "./payments/create_checkout_session";
export { createCustomerPortal } from "./payments/create_customer_portal";
export { stripeWebhook } from "./payments/stripe_webhook";

// subscriptions/
export { syncEntitlement } from "./subscriptions/sync_entitlement";

// notifications/
export { registerDevice, unregisterDevice } from "./notifications/register_device";
export { ensureDailyMission } from "./notifications/ensure_daily_mission";
export { sendDailyReminders } from "./notifications/send_daily_reminders";
export { onNotificationPreferencesUpdated } from "./notifications/reminder_reschedule";

// learning/
export { completeLesson } from "./learning/complete_lesson";
export { submitAssessment } from "./learning/submit_assessment";
export { startLessonSession } from "./learning/start_lesson_session";
export { submitActivityAttempt } from "./learning/submit_activity_attempt";
export { updateLessonSession } from "./learning/update_lesson_session";
export { recoverLessonSession } from "./learning/recover_lesson_session";
export { getWeeklyLearningSummary } from "./learning/get_weekly_learning_summary";
export { updateProgress } from "./learning/update_progress";

// profiles/
export { createChildProfile } from "./profiles/create_child_profile";
export { saveBookBookmark } from "./books/save_book_bookmark";

// consent/
export { recordParentConsent } from "./consent/record_parent_consent";

// account/
export { deleteChildProfile } from "./account/delete_child_profile";
export { requestAccountDeletion } from "./account/request_account_deletion";
export { processAccountDeletions } from "./account/deletion_worker";

// admin/
export { manageContent } from "./admin/manage_content";
export { setUserRole } from "./admin/set_user_role";
