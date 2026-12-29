const CHILD_IDENTIFIER_KEYS = new Set([
  "childid",
  "childuid",
  "childprofileid",
]);

/**
 * How a child did in an activity. Operational logs are kept without the
 * parent's opt-in, so these belong only in consented analytics (ADR 0028).
 */
const LEARNING_RESULT_KEYS = new Set([
  "score",
  "streak",
  "durationseconds",
  "modulenumber",
  "requestedmodulenumber",
  "freetiercapped",
]);

/** Removes child identifiers from structured logs and analytics payloads. */
export function redactChildIdentifiers(value: unknown): unknown {
  return redactKeys(value, CHILD_IDENTIFIER_KEYS);
}

/** Removes child identifiers and learning results from operational logs. */
export function redactOperationalLog(value: unknown): unknown {
  return redactKeys(
    value,
    new Set([...CHILD_IDENTIFIER_KEYS, ...LEARNING_RESULT_KEYS]),
  );
}

function redactKeys(value: unknown, keys: ReadonlySet<string>): unknown {
  if (Array.isArray(value)) {
    return value.map((item) => redactKeys(item, keys));
  }
  if (typeof value !== "object" || value === null || value instanceof Date) {
    return value;
  }

  return Object.fromEntries(
    Object.entries(value).flatMap(([key, nestedValue]) => {
      const normalizedKey = key.toLowerCase().replace(/[_-]/g, "");
      return keys.has(normalizedKey)
        ? []
        : [[key, redactKeys(nestedValue, keys)]];
    }),
  );
}
