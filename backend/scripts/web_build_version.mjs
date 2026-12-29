#!/usr/bin/env node
/**
 * Derives the service worker version from the web build contents.
 *
 * sw.js serves main.dart.js cache-first, and browsers only install a new
 * worker when sw.js itself changes. A version bumped by hand would leave
 * returning visitors on an old build whenever someone forgot, so the deployed
 * version is a hash of everything Hosting publishes.
 *
 * Usage (after `flutter build web`, before verifying or deploying):
 *   node backend/scripts/web_build_version.mjs [path/to/build/web]
 */
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";

const VERSION_PATTERN = /^const SW_VERSION = '([^']+)';$/m;

function publishedFiles(dir) {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    // firebase.json does not publish dotfiles such as .last_build_id.
    if (entry.name.startsWith(".")) return [];
    const path = resolve(dir, entry.name);
    return entry.isDirectory() ? publishedFiles(path) : [path];
  });
}

/** Version already written in the build's sw.js. */
export function stampedVersion(buildDir) {
  const source = readFileSync(resolve(buildDir, "sw.js"), "utf8");
  const version = VERSION_PATTERN.exec(source)?.[1];
  assert.ok(version, "sw.js sem a linha SW_VERSION esperada");
  return version;
}

/** Hash of every published file; sw.js counts without its own version. */
export function buildVersion(buildDir) {
  const hash = createHash("sha256");
  const files = publishedFiles(buildDir)
    .map((path) => [relative(buildDir, path).split(sep).join("/"), path])
    .sort(([a], [b]) => (a < b ? -1 : 1));
  for (const [name, path] of files) {
    let content = readFileSync(path);
    if (name === "sw.js") {
      content = content.toString("utf8").replace(VERSION_PATTERN, "");
    }
    const digest = createHash("sha256").update(content).digest("hex");
    hash.update(`${name}\0${digest}\n`);
  }
  return `lele-web-${hash.digest("hex").slice(0, 16)}`;
}

export function stampBuild(buildDir) {
  stampedVersion(buildDir);
  const version = buildVersion(buildDir);
  const path = resolve(buildDir, "sw.js");
  const source = readFileSync(path, "utf8");
  writeFileSync(
    path,
    source.replace(VERSION_PATTERN, `const SW_VERSION = '${version}';`),
  );
  return version;
}

const scriptPath = fileURLToPath(import.meta.url);
if (process.argv[1] && resolve(process.argv[1]) === scriptPath) {
  const buildDir = resolve(
    process.argv[2] ?? resolve(dirname(scriptPath), "../../lele/build/web"),
  );
  console.log(`SW_VERSION=${stampBuild(buildDir)}`);
}
