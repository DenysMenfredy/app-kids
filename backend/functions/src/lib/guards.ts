import {
  CallableOptions,
  CallableRequest,
  HttpsError,
} from "firebase-functions/v2/https";

import "../config";
import { Role } from "../domain/roles";

/**
 * Authorization guards for callable functions (spec §12: authorize every
 * privileged operation server-side; Admin SDK bypasses Security Rules, so
 * these checks are mandatory in backend code).
 */

function isFunctionsEmulator(): boolean {
  return process.env.FUNCTIONS_EMULATOR === "true";
}

/**
 * Whether callables demand a valid App Check token.
 *
 * App Check attests that the caller is a genuine build of the app (spec
 * §12). The emulator has no app binary to attest and no App Check backend
 * to issue tokens, so enforcement is skipped there — and only there, so
 * every deployed environment still requires it. Authentication and the
 * role checks below are unaffected either way.
 */
export const enforceAppCheck = !isFunctionsEmulator();

/** Local Hosting emulator origins, added only while emulating Functions. */
export const EMULATOR_WEB_ORIGINS = [
  "http://localhost:5000",
  "http://127.0.0.1:5000",
] as const;

/**
 * Parse WEB_ALLOWED_ORIGINS into an exact-origin CORS allowlist.
 *
 * Fails closed: malformed entries and wildcards throw instead of silently
 * opening CORS. Deployed origins must be https, so loopback http origins are
 * only possible through EMULATOR_WEB_ORIGINS when FUNCTIONS_EMULATOR=true.
 */
export function parseWebAllowedOrigins(
  raw: string | undefined,
  { emulator }: { emulator: boolean },
): string[] {
  const allowed = new Set<string>();
  for (const entry of (raw ?? "").split(",")) {
    const trimmed = entry.trim();
    if (!trimmed) continue;
    if (trimmed.includes("*")) {
      throw new Error("WEB_ALLOWED_ORIGINS não aceita curinga (*).");
    }
    let parsed: URL;
    try {
      parsed = new URL(trimmed);
    } catch {
      throw new Error(`Origem inválida em WEB_ALLOWED_ORIGINS: ${trimmed}`);
    }
    if (
      !["http:", "https:"].includes(parsed.protocol) ||
      parsed.username ||
      parsed.password ||
      parsed.pathname !== "/" ||
      parsed.search ||
      parsed.hash
    ) {
      throw new Error(
        `WEB_ALLOWED_ORIGINS deve conter apenas origens (esquema, host e porta): ${trimmed}`,
      );
    }
    if (!emulator && parsed.protocol !== "https:") {
      throw new Error(
        `WEB_ALLOWED_ORIGINS exige https fora do emulador: ${trimmed}`,
      );
    }
    allowed.add(parsed.origin);
  }
  if (emulator) {
    for (const origin of EMULATOR_WEB_ORIGINS) allowed.add(origin);
  }
  return [...allowed];
}

/**
 * Central options for every callable: App Check enforcement plus the CORS
 * origin allowlist. Business options (for example `secrets`) may be passed
 * in, but cannot override these security boundaries.
 */
export function callableOptions(
  extra: CallableOptions = {},
): CallableOptions {
  return {
    ...extra,
    // The defineString param is declared in config.ts; Firebase exposes its
    // resolved value as this environment variable at runtime. Reading it here
    // avoids calling .value() while the CLI loads the deployment manifest.
    cors: parseWebAllowedOrigins(process.env.WEB_ALLOWED_ORIGINS, {
      emulator: isFunctionsEmulator(),
    }),
    enforceAppCheck: !isFunctionsEmulator(),
  };
}

export function requireAuth(request: CallableRequest): string {
  const uid = request.auth?.uid;
  if (!uid) {
    throw new HttpsError("unauthenticated", "Faça login para continuar.");
  }
  return uid;
}

/**
 * Email/password parents must confirm ownership of their address before
 * creating a child profile or starting checkout. Federated Google and Apple
 * sign-ins remain available without a second verification step.
 */
export function requireVerifiedParentEmail(request: CallableRequest): void {
  const provider = request.auth?.token?.firebase?.sign_in_provider;
  const emailVerified = request.auth?.token?.email_verified === true;
  if (provider === "password" && !emailVerified) {
    throw new HttpsError(
      "failed-precondition",
      "Confirme seu e-mail antes de cadastrar um perfil infantil ou iniciar uma assinatura.",
    );
  }
}

export function requireRole(request: CallableRequest, ...roles: Role[]): string {
  const uid = requireAuth(request);
  const role = request.auth?.token?.role as Role | undefined;
  if (!role || !roles.includes(role)) {
    throw new HttpsError(
      "permission-denied",
      "Você não tem permissão para esta operação.",
    );
  }
  return uid;
}

export function requireString(
  value: unknown,
  field: string,
  { maxLength = 500 }: { maxLength?: number } = {},
): string {
  if (typeof value !== "string" || value.length === 0 || value.length > maxLength) {
    throw new HttpsError("invalid-argument", `Campo inválido: ${field}`);
  }
  return value;
}
