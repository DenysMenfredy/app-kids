import assert from "node:assert/strict";
import { describe, it } from "node:test";

import { CURRENT_CONSENT_TEXT_VERSION } from "./consent";
import { serverEventAllowed } from "./analytics";

const uid = "parent_uid";
const current = {
  schemaVersion: 1,
  textVersion: CURRENT_CONSENT_TEXT_VERSION,
  purposes: { notifications: true, marketing: false, analytics: true },
  origin: "parent_app",
  uid,
  acceptedAt: new Date(),
  updatedAt: new Date(),
};

describe("server analytics consent gate", () => {
  it("allows only current consent with analytics explicitly true", () => {
    assert.equal(serverEventAllowed(current, false, uid), true);
    assert.equal(serverEventAllowed({
      ...current,
      purposes: { ...current.purposes, analytics: false },
    }, false, uid), false);
    assert.equal(serverEventAllowed(null, false, uid), false);
    assert.equal(serverEventAllowed({
      ...current,
      textVersion: "old-version",
    }, false, uid), false);
    assert.equal(serverEventAllowed({
      ...current,
      purposes: { notifications: true, marketing: true, analytics: false },
    }, false, uid), false);
  });

  it("never emits after a deletion tombstone exists", () => {
    assert.equal(serverEventAllowed(current, true, uid), false);
  });
});
