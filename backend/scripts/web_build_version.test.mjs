import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, beforeEach, describe, it } from "node:test";

import { buildVersion, stampBuild, stampedVersion } from "./web_build_version.mjs";

const realServiceWorker = readFileSync(
  new URL("../../lele/web/sw.js", import.meta.url),
  "utf8",
);
let dir;

beforeEach(() => {
  dir = mkdtempSync(join(tmpdir(), "lele-web-"));
  mkdirSync(join(dir, "assets"));
  writeFileSync(join(dir, "sw.js"), realServiceWorker);
  writeFileSync(join(dir, "main.dart.js"), "v1");
  writeFileSync(join(dir, "assets/font.ttf"), "font");
});
afterEach(() => rmSync(dir, { recursive: true, force: true }));

describe("service worker build version", () => {
  it("stamps the real sw.js and changes nothing else in it", () => {
    const version = stampBuild(dir);
    assert.match(version, /^lele-web-[0-9a-f]{16}$/);
    assert.equal(stampedVersion(dir), version);
    const strip = (source) => source.replace(/^const SW_VERSION = .*$/m, "");
    assert.equal(
      strip(readFileSync(join(dir, "sw.js"), "utf8")),
      strip(realServiceWorker),
    );
  });

  it("is stable for the same content", () => {
    const version = stampBuild(dir);
    assert.equal(stampBuild(dir), version);
    writeFileSync(join(dir, ".last_build_id"), "ignored");
    assert.equal(buildVersion(dir), version);
  });

  it("changes when the app, an asset or the worker logic changes", () => {
    const seen = new Set([stampBuild(dir)]);
    writeFileSync(join(dir, "main.dart.js"), "v2");
    seen.add(stampBuild(dir));
    writeFileSync(join(dir, "assets/font.ttf"), "font2");
    seen.add(stampBuild(dir));
    writeFileSync(join(dir, "sw.js"), `${readFileSync(join(dir, "sw.js"), "utf8")}\n// x`);
    seen.add(stampBuild(dir));
    assert.equal(seen.size, 4);
  });
});
