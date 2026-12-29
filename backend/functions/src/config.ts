import { defineSecret, defineString } from "firebase-functions/params";

/**
 * Secrets live in Secret Manager (spec §12) — never in source or app code.
 * Set per environment:
 *   firebase functions:secrets:set STRIPE_SECRET_KEY --project dev
 *   firebase functions:secrets:set STRIPE_WEBHOOK_SECRET --project dev
 */
export const stripeSecretKey = defineSecret("STRIPE_SECRET_KEY");
export const stripeWebhookSecret = defineSecret("STRIPE_WEBHOOK_SECRET");

/**
 * Environment-scoped (non-secret) configuration. Each Firebase project
 * (letrando-dev-app / letrando-staging-app / letrando-production) carries its own values, so test
 * and production Stripe data never mix (spec §21).
 */
export const stripePriceFounderMonthly = defineString(
  "STRIPE_PRICE_FOUNDER_MONTHLY",
);
export const stripePriceFounderQuarterly = defineString(
  "STRIPE_PRICE_FOUNDER_QUARTERLY",
);
export const stripePriceFounderAnnual = defineString(
  "STRIPE_PRICE_FOUNDER_ANNUAL",
);

/** Base URL the checkout redirects back to (deep link into the app). */
export const checkoutReturnUrl = defineString("CHECKOUT_RETURN_URL", {
  default: "https://letrando.app/checkout",
});

/** A verified App Check app ID for the web checkout channel. The default disables
 * checkout, including direct calls from the mobile beta. */
export const stripeWebCheckoutAppId = defineString(
  "STRIPE_WEB_CHECKOUT_APP_ID", { default: "disabled" },
);

/**
 * Browser origins allowed to call Functions (comma-separated, exact origins).
 * Public configuration, never a secret; set per Firebase project/environment
 * (for example https://letrando-dev-app.web.app). Wildcards are rejected and
 * deployed environments must use https. Empty denies every browser origin
 * except the local Hosting emulator, which is added only when
 * FUNCTIONS_EMULATOR=true. Resolved at runtime from process.env by
 * callableOptions() in lib/guards.ts.
 */
export const webAllowedOrigins = defineString("WEB_ALLOWED_ORIGINS", {
  default: "",
  description:
    "Origens web permitidas nas callables, separadas por vírgula (sem curinga).",
});
