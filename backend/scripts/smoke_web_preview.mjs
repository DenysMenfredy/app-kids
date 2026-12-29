#!/usr/bin/env node
/**
 * Headless Chrome smoke test for the Flutter web app served by the local
 * Firebase Hosting emulator. No cloud access, no deploy, no secrets.
 *
 * Usage:
 *   node backend/scripts/smoke_web_preview.mjs [url] [screenshot.png] [timeoutMs]
 *
 * It fails if the app does not render a Flutter canvas, if the screenshot is
 * blank, or if the browser reports CSP violations, uncaught exceptions, or
 * console/log errors. Requires Chrome/Chromium and Node 22+ (built-in
 * WebSocket).
 */
import { spawn, spawnSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const url = process.argv[2] ?? "http://127.0.0.1:5000/";
const screenshotPath = process.argv[3] ?? join(tmpdir(), "letrando-web-smoke.png");
const timeoutMs = Number(process.argv[4] ?? 25000);
const cspPattern =
  /Content Security Policy|Refused to (?:load|connect|execute|apply|run)|CompileError|violates the following Content Security Policy/i;

function findChrome() {
  if (process.env.CHROME_BIN) return process.env.CHROME_BIN;
  for (const candidate of [
    "google-chrome",
    "google-chrome-stable",
    "chromium",
    "chromium-browser",
    "chrome",
  ]) {
    const probe = spawnSync(candidate, ["--version"], { encoding: "utf8" });
    if (probe.status === 0) return candidate;
  }
  throw new Error(
    "Chrome/Chromium não encontrado (defina CHROME_BIN ou instale google-chrome)",
  );
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const chromeBin = findChrome();
const profileDir = mkdtempSync(join(tmpdir(), "letrando-web-smoke-"));
const chrome = spawn(
  chromeBin,
  [
    "--headless=new",
    "--no-sandbox",
    "--disable-gpu",
    "--disable-dev-shm-usage",
    "--hide-scrollbars",
    "--window-size=1280,900",
    "--remote-debugging-port=0",
    `--user-data-dir=${profileDir}`,
    "--no-first-run",
    "--no-default-browser-check",
    "about:blank",
  ],
  { stdio: ["ignore", "pipe", "pipe"] },
);

let chromeStderr = "";
chrome.stderr.setEncoding("utf8");
chrome.stderr.on("data", (chunk) => {
  chromeStderr += chunk;
});

let ws;
let exitCode = 1;
let summary;
try {
  const devtoolsUrl = await new Promise((resolve, reject) => {
    const timer = setTimeout(
      () => reject(new Error(`DevTools não iniciou: ${chromeStderr.slice(-500)}`)),
      10000,
    );
    const check = () => {
      const match = chromeStderr.match(/DevTools listening on (ws:\/\/[^\s]+)/);
      if (match) {
        clearTimeout(timer);
        resolve(match[1]);
      }
    };
    chrome.stderr.on("data", check);
    check();
  });

  const devtools = new URL(devtoolsUrl);
  const endpoint = `http://${devtools.host}`;
  const targets = await (
    await fetch(`${endpoint}/json/list`)
  ).json();
  const page = targets.find((target) => target.type === "page");
  if (!page) throw new Error("Nenhuma aba do Chrome encontrada");

  ws = new WebSocket(page.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => {
    ws.addEventListener("open", resolve, { once: true });
    ws.addEventListener("error", () => reject(new Error("Falha no WebSocket do DevTools")), {
      once: true,
    });
  });

  let nextId = 0;
  const pending = new Map();
  const cspViolations = [];
  const exceptions = [];
  const consoleErrors = [];
  const logErrors = [];

  const recordCsp = (source, text) => {
    if (cspPattern.test(text)) {
      cspViolations.push(`${source}: ${text}`);
      return true;
    }
    return false;
  };

  ws.addEventListener("message", (event) => {
    const message = JSON.parse(event.data);
    if (message.id) {
      const resolver = pending.get(message.id);
      if (resolver) {
        pending.delete(message.id);
        resolver(message);
      }
      return;
    }
    if (message.method === "Runtime.consoleAPICalled") {
      const text = (message.params.args ?? [])
        .map((arg) => arg.value ?? arg.description ?? "")
        .join(" ");
      if (recordCsp("console", text)) return;
      if (message.params.type === "error") consoleErrors.push(text);
    } else if (message.method === "Runtime.exceptionThrown") {
      const details = message.params.exceptionDetails;
      const text =
        details.exception?.description ??
        `${details.text} (${details.url ?? "?"}:${details.lineNumber ?? "?"})`;
      exceptions.push(text);
    } else if (message.method === "Log.entryAdded") {
      const entry = message.params.entry;
      if (entry.level === "error") {
        if (!recordCsp("log", entry.text)) logErrors.push(entry.text);
      } else {
        recordCsp("log", entry.text);
      }
    }
  });

  const send = (method, params = {}) =>
    new Promise((resolve, reject) => {
      const id = ++nextId;
      pending.set(id, (message) => {
        if (message.error) reject(new Error(`${method}: ${message.error.message}`));
        else resolve(message.result);
      });
      ws.send(JSON.stringify({ id, method, params }));
    });

  await send("Runtime.enable");
  await send("Log.enable");
  await send("Page.enable");
  await send("Network.enable");
  await send("Page.navigate", { url });

  const readState = async () => {
    const result = await send("Runtime.evaluate", {
      expression: `(() => {
        const glass = document.querySelector("flt-glass-pane");
        const root = glass && glass.shadowRoot;
        const canvases = root
          ? Array.from(root.querySelectorAll("canvas")).map((canvas) => [canvas.width, canvas.height])
          : [];
        return {
          title: document.title,
          flutterView: !!document.querySelector("flutter-view"),
          sceneHost: !!(root && root.querySelector("flt-scene-host")),
          canvases,
        };
      })()`,
      returnByValue: true,
    });
    return result.result?.value ?? {};
  };

  const deadline = Date.now() + timeoutMs;
  let state = {};
  while (Date.now() < deadline) {
    state = await readState();
    if (
      state.flutterView &&
      state.sceneHost &&
      (state.canvases ?? []).some(([width, height]) => width > 0 && height > 0)
    ) {
      break;
    }
    await sleep(250);
  }
  const rendered =
    state.flutterView &&
    state.sceneHost &&
    (state.canvases ?? []).some(([width, height]) => width > 0 && height > 0);

  if (rendered) await sleep(1500);

  const shot = await send("Page.captureScreenshot", { format: "png" });
  const screenshot = Buffer.from(shot.data, "base64");
  writeFileSync(screenshotPath, screenshot);

  const problems = [...cspViolations, ...exceptions, ...consoleErrors, ...logErrors];
  if (!rendered) problems.push(`Flutter não renderizou em ${timeoutMs}ms`);
  if (screenshot.length < 10000) {
    problems.push(`screenshot suspeito de tela branca (${screenshot.length} bytes)`);
  }

  summary = {
    ok: problems.length === 0,
    url,
    title: state.title ?? "",
    canvases: state.canvases ?? [],
    screenshot: screenshotPath,
    screenshotBytes: screenshot.length,
    cspViolations: cspViolations.length,
    exceptions: exceptions.length,
    consoleErrors: consoleErrors.length,
    logErrors: logErrors.length,
  };
  if (problems.length > 0) summary.problems = problems;
  exitCode = problems.length === 0 ? 0 : 1;
} catch (error) {
  summary = {
    ok: false,
    url,
    error: error instanceof Error ? error.message : String(error),
  };
  exitCode = 1;
} finally {
  try {
    ws?.close();
  } catch {}
  chrome.kill("SIGTERM");
  await sleep(300);
  if (chrome.exitCode === null) chrome.kill("SIGKILL");
  try {
    rmSync(profileDir, { recursive: true, force: true });
  } catch {}
}

console.log(JSON.stringify(summary, null, 2));
process.exit(exitCode);
