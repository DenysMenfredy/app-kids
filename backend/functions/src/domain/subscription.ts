/**
 * Subscription domain model (spec §7, §9).
 *
 * A subscription is the commercial/payment relationship with a provider.
 * It is deliberately provider-agnostic: Stripe today, App Store / Google
 * Play later. It is NOT the authorization to use Premium — that is the
 * entitlement (see entitlement.ts).
 */

export type PaymentProviderId = "stripe" | "apple_app_store" | "google_play";

export type SubscriptionStatus =
  | "active"
  | "trialing"
  | "past_due"
  | "canceled"
  | "expired";

export interface Subscription {
  provider: PaymentProviderId;
  providerCustomerId: string;
  providerSubscriptionId: string;
  planId: string;
  status: SubscriptionStatus;
  currency: "BRL";
  amountCents: number;
  interval: "month" | "quarter" | "year";
  currentPeriodStart: Date;
  currentPeriodEnd: Date;
  cancelAtPeriodEnd: boolean;
}

/**
 * Maps a Stripe subscription status onto the domain status. Unknown or
 * terminal-failure statuses map to "expired" so entitlement derivation
 * fails safely (spec §20: premium authorization fails safely).
 */
export function fromStripeStatus(stripeStatus: string): SubscriptionStatus {
  switch (stripeStatus) {
    case "active":
      return "active";
    case "trialing":
      return "trialing";
    case "past_due":
      return "past_due";
    case "canceled":
      return "canceled";
    case "incomplete":
    case "incomplete_expired":
    case "unpaid":
    case "paused":
      return "expired";
    default:
      return "expired";
  }
}

const PROVIDERS: readonly PaymentProviderId[] = [
  "stripe",
  "apple_app_store",
  "google_play",
];

const STATUSES: readonly SubscriptionStatus[] = [
  "active",
  "trialing",
  "past_due",
  "canceled",
  "expired",
];

/** Reads a Date or a Firestore Timestamp without depending on the SDK. */
function toDate(value: unknown): Date | null {
  const candidate =
    value && typeof (value as { toDate?: unknown }).toDate === "function"
      ? (value as { toDate: () => unknown }).toDate()
      : value;
  return candidate instanceof Date && !Number.isNaN(candidate.getTime())
    ? candidate
    : null;
}

/**
 * Reads a stored subscription record. Returns null when a field that the
 * entitlement depends on is missing or malformed: such a record proves no paid
 * period, so it must grant nothing, and it must not stop the user's other
 * subscriptions from being evaluated (ADR 0002).
 */
export function parseSubscriptionRecord(
  data: Record<string, unknown>,
): Subscription | null {
  const provider = PROVIDERS.find((known) => known === data.provider);
  const status = STATUSES.find((known) => known === data.status);
  const currentPeriodStart = toDate(data.currentPeriodStart);
  const currentPeriodEnd = toDate(data.currentPeriodEnd);
  if (
    !provider ||
    !status ||
    typeof data.planId !== "string" ||
    data.planId === "" ||
    !currentPeriodStart ||
    !currentPeriodEnd
  ) {
    return null;
  }
  return {
    ...(data as unknown as Subscription),
    provider,
    status,
    planId: data.planId,
    currentPeriodStart,
    currentPeriodEnd,
  };
}
