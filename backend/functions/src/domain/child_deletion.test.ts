import assert from "node:assert/strict";
import { describe, it } from "node:test";

import {
  childDeletionIds,
  childDeletionNextAttemptMs,
  parseChildDeletionRequest,
} from "./child_deletion";

describe("child-deletion request input", () => {
  it("accepts one bounded child ID", () => {
    assert.deepEqual(parseChildDeletionRequest({ childId: "abc_1-2" }), { childId: "abc_1-2" });
  });

  it("rejects malformed IDs and client-supplied state", () => {
    for (const value of [
      null, [], {}, { childId: "" }, { childId: "a/b" }, { childId: 1 },
      { childId: "x".repeat(65) }, { childId: "ok", uid: "attacker" },
    ]) {
      assert.equal(parseChildDeletionRequest(value), null);
    }
  });
});

describe("legacy copies of the same child", () => {
  const migration = { legacyId: "primary", newChildId: "new1" };

  it("deletes both copies from either side", () => {
    assert.deepEqual(childDeletionIds("new1", migration).sort(), ["new1", "primary"]);
    assert.deepEqual(childDeletionIds("primary", migration).sort(), ["new1", "primary"]);
  });

  it("leaves siblings and malformed mappings alone", () => {
    assert.deepEqual(childDeletionIds("sibling", migration), ["sibling"]);
    assert.deepEqual(childDeletionIds("primary", null), ["primary"]);
    assert.deepEqual(childDeletionIds("primary", { legacyId: "primary" }), ["primary"]);
  });
});

it("backs off between attempts", () => {
  assert.equal(childDeletionNextAttemptMs(1, 0), 5 * 60_000);
  assert.equal(childDeletionNextAttemptMs(2, 0), 10 * 60_000);
});
