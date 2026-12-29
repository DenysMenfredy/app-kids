#!/usr/bin/env node
/**
 * Static checks for the Flutter web build and Hosting configuration used by
 * the CI web job. No cloud access, no deploy, no secrets.
 *
 * Usage: node backend/scripts/verify_web_build.mjs [path/to/build/web]
 */
import assert from "node:assert/strict";
import { existsSync, readFileSync, statSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

import { buildVersion, stampedVersion } from "./web_build_version.mjs";

const repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const firebaseConfigPath = resolve(repoRoot, "backend/firebase.json");
const buildDir = resolve(process.argv[2] ?? resolve(repoRoot, "lele/build/web"));

function fileSize(path) {
  assert.ok(existsSync(path), `arquivo ausente: ${path}`);
  const stat = statSync(path);
  assert.ok(stat.isFile() && stat.size > 0, `arquivo vazio ou inválido: ${path}`);
  return stat.size;
}

function pngSize(path) {
  const bytes = readFileSync(path);
  assert.ok(
    bytes.length >= 24 &&
      bytes.subarray(0, 8).equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10])),
    `PNG inválido: ${path}`,
  );
  return {
    width: bytes.readUInt32BE(16),
    height: bytes.readUInt32BE(20),
  };
}

function headersFor(config, key) {
  return (config.hosting?.headers ?? [])
    .filter((entry) =>
      (entry.headers ?? []).some((header) => header.key === key),
    )
    .map((entry) => ({
      source: entry.source,
      value: (entry.headers ?? []).find((header) => header.key === key).value,
    }));
}

assert.ok(existsSync(buildDir), `diretório de build ausente: ${buildDir}`);

const essential = [
  "index.html",
  "flutter_bootstrap.js",
  "main.dart.js",
  "favicon.png",
];
const sizes = Object.fromEntries(
  essential.map((name) => [name, fileSize(resolve(buildDir, name))]),
);

const indexHtml = readFileSync(resolve(buildDir, "index.html"), "utf8");
assert.match(
  indexHtml,
  /<script[^>]+src=["']flutter_bootstrap\.js["']/,
  "index.html deve carregar flutter_bootstrap.js",
);
assert.match(
  indexHtml,
  /<link[^>]+rel=["']manifest["'][^>]*>/i,
  "index.html deve declarar o manifest",
);
const manifestHref =
  indexHtml.match(/<link[^>]+rel=["']manifest["'][^>]*href=["']([^"']+)["']/i)?.[1] ??
  "manifest.json";
const manifestPath = resolve(buildDir, manifestHref.replace(/^\/+/, ""));
fileSize(manifestPath);
const manifest = JSON.parse(readFileSync(manifestPath, "utf8"));
for (const field of ["name", "short_name", "start_url", "description"]) {
  assert.equal(
    typeof manifest[field],
    "string",
    `manifest.${field} deve ser texto`,
  );
  assert.ok(manifest[field].trim().length > 0, `manifest.${field} vazio`);
}
assert.equal(manifest.display, "standalone", "manifest.display deve ser standalone");
assert.ok(Array.isArray(manifest.icons) && manifest.icons.length > 0, "manifest.icons vazio");
const declaredSizes = new Set();
let maskable = false;
for (const icon of manifest.icons) {
  assert.ok(icon.src && icon.sizes && icon.type, "ícone do manifest incompleto");
  const iconPath = resolve(buildDir, String(icon.src).replace(/^\/+/, ""));
  fileSize(iconPath);
  const dimensions = pngSize(iconPath);
  const match = /^(\d+)x(\d+)$/.exec(icon.sizes);
  assert.ok(match, `tamanho de ícone inválido: ${icon.sizes}`);
  assert.equal(dimensions.width, Number(match[1]), `largura divergente: ${icon.src}`);
  assert.equal(dimensions.height, Number(match[2]), `altura divergente: ${icon.src}`);
  declaredSizes.add(icon.sizes);
  if (String(icon.purpose ?? "").split(/\s+/).includes("maskable")) maskable = true;
}
assert.ok(declaredSizes.has("192x192"), "manifest precisa de ícone 192x192");
assert.ok(declaredSizes.has("512x512"), "manifest precisa de ícone 512x512");
assert.ok(maskable, "manifest precisa de ícone maskable");

// Public legal pages: Hosting must find them before the SPA rewrite does, and
// the CSP blocks inline scripts, so they carry none.
for (const page of ["termos", "privacidade", "excluir-conta"]) {
  const file = resolve(buildDir, page, "index.html");
  fileSize(file);
  const html = readFileSync(file, "utf8");
  assert.match(html, /<h1>[^<]+<\/h1>/, `página pública sem título: ${page}`);
  assert.ok(html.includes("/legal.css"), `página pública sem estilo: ${page}`);
  assert.doesNotMatch(html, /<script/i, `página pública com script: ${page}`);
}
fileSize(resolve(buildDir, "legal.css"));

const serviceWorkers = ["sw.js", "flutter_service_worker.js", "service_worker.js"];
const serviceWorker = serviceWorkers.find((name) => existsSync(resolve(buildDir, name)));
assert.ok(serviceWorker, "service worker ausente no build web");
const serviceWorkerSize = fileSize(resolve(buildDir, serviceWorker));
assert.equal(
  stampedVersion(buildDir),
  buildVersion(buildDir),
  "SW_VERSION não corresponde ao build; rode node backend/scripts/web_build_version.mjs após flutter build web",
);

const firebase = JSON.parse(readFileSync(firebaseConfigPath, "utf8"));
const hosting = firebase.hosting;
assert.ok(hosting, "firebase.json sem bloco hosting");
assert.equal(
  resolve(dirname(firebaseConfigPath), hosting.public),
  buildDir,
  "hosting.public deve apontar para o build web do lele",
);
assert.ok(
  (hosting.rewrites ?? []).some(
    (rewrite) =>
      rewrite.destination === "/index.html" &&
      ["**", "**/!(*.*)"].includes(rewrite.source),
  ),
  "hosting.rewrites deve ter fallback SPA para /index.html",
);

const csp = headersFor(firebase, "Content-Security-Policy");
assert.ok(csp.length > 0, "CSP ausente no Hosting");
const cspValue = csp[0].value;
for (const directive of [
  "default-src 'self'",
  "frame-ancestors 'none'",
  "object-src 'none'",
  "https://www.gstatic.com",
  "https://www.google.com",
  "https://www.recaptcha.net",
]) {
  assert.ok(cspValue.includes(directive), `CSP sem ${directive}`);
}
const cspDirectives = new Map(
  cspValue
    .split(";")
    .map((part) => part.trim())
    .filter(Boolean)
    .map((part) => {
      const [name, ...tokens] = part.split(/\s+/);
      return [name, tokens];
    }),
);
const scriptSrc = cspDirectives.get("script-src") ?? [];
const connectSrc = cspDirectives.get("connect-src") ?? [];
assert.ok(
  scriptSrc.includes("'wasm-unsafe-eval'"),
  "script-src da CSP deve permitir 'wasm-unsafe-eval' para o CanvasKit (WebAssembly)",
);
assert.ok(
  !scriptSrc.includes("'unsafe-eval'"),
  "script-src da CSP não deve permitir 'unsafe-eval'",
);
assert.ok(
  !scriptSrc.includes("'unsafe-inline'"),
  "script-src da CSP não deve permitir 'unsafe-inline'",
);
assert.ok(
  !scriptSrc.some((token) => token.includes("*")),
  "script-src da CSP não deve usar curinga",
);
assert.ok(
  connectSrc.includes("https://fonts.gstatic.com"),
  "connect-src da CSP deve permitir https://fonts.gstatic.com para as fontes do Flutter",
);

for (const [key, expected] of [
  ["Strict-Transport-Security", /max-age=\d+/],
  ["X-Content-Type-Options", /^nosniff$/i],
  ["Referrer-Policy", /./],
  ["Permissions-Policy", /./],
  ["X-Frame-Options", /^DENY$/i],
]) {
  const values = headersFor(firebase, key);
  assert.ok(values.length > 0, `header de segurança ausente: ${key}`);
  assert.match(values[0].value, expected, `valor inválido para ${key}`);
}

const cacheHeaders = headersFor(firebase, "Cache-Control");
const isNoCache = (value) => /no-cache|no-store/i.test(value);
const globalNoCache = cacheHeaders.some(
  (entry) => entry.source === "**" && isNoCache(entry.value),
);
assert.ok(globalNoCache, "Cache-Control no-cache global (HTML/SPA) ausente");
for (const name of [
  "index.html",
  "manifest.json",
  "manifest.webmanifest",
  "sw.js",
  "flutter_service_worker.js",
  "version.json",
  "flutter_bootstrap.js",
  "main.dart.js",
]) {
  assert.ok(
    cacheHeaders.some(
      (entry) => entry.source.includes(name) && isNoCache(entry.value),
    ),
    `Cache-Control no-cache ausente para ${name}`,
  );
}
// Flutter web outputs such as /assets/**, /canvaskit/** and /icons/** do not
// carry content hashes in their names. Immutable/long max-age there would
// strand returning visitors on stale files after a deploy while the versioned
// service worker handles offline caching explicitly.
const longLivedCache = cacheHeaders.filter(
  (entry) =>
    /immutable/i.test(entry.value) ||
    /(?:max-age|s-maxage)\s*=\s*[1-9]\d*/i.test(entry.value),
);
assert.equal(
  longLivedCache.length,
  0,
  `Cache-Control não pode usar immutable ou max-age longo em arquivos sem hash: ${JSON.stringify(longLivedCache)}`,
);
for (const folder of ["assets", "canvaskit", "icons"]) {
  const entries = cacheHeaders.filter((entry) => entry.source.includes(folder));
  assert.ok(
    entries.every((entry) => isNoCache(entry.value)),
    `Cache-Control de ${folder} deve revalidar (no-cache), sem immutable`,
  );
  assert.ok(
    globalNoCache || entries.some((entry) => isNoCache(entry.value)),
    `Cache-Control no-cache ausente para ${folder}`,
  );
}

console.log(
  JSON.stringify(
    {
      ok: true,
      buildDir,
      essential: sizes,
      manifest: {
        href: manifestHref,
        name: manifest.name,
        display: manifest.display,
        icons: manifest.icons.length,
      },
      serviceWorker: { file: serviceWorker, bytes: serviceWorkerSize, version: stampedVersion(buildDir) },
      hosting: {
        rewrites: hosting.rewrites.length,
        securityHeaders: [
          "Content-Security-Policy",
          "Strict-Transport-Security",
          "X-Content-Type-Options",
          "Referrer-Policy",
          "Permissions-Policy",
          "X-Frame-Options",
        ],
        cacheNoCache: true,
        cacheImmutableAssets: false,
        cacheUnversionedNoCache: true,
      },
    },
    null,
    2,
  ),
);
