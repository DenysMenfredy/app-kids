import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { join, resolve } from "node:path";
import { describe, it } from "node:test";
import { CallableRequest, HttpsError, onCall } from "firebase-functions/v2/https";

import {
  callableOptions,
  EMULATOR_WEB_ORIGINS,
  parseWebAllowedOrigins,
  requireVerifiedParentEmail,
} from "./guards";

function requestFor(provider: string, emailVerified: boolean): CallableRequest {
  return {
    auth: {
      uid: "parent_uid",
      token: {
        firebase: { sign_in_provider: provider },
        email_verified: emailVerified,
      },
    },
  } as unknown as CallableRequest;
}

async function withEnv<T>(
  values: Record<string, string | undefined>,
  fn: () => Promise<T> | T,
): Promise<T> {
  const previous = new Map<string, string | undefined>();
  for (const [key, value] of Object.entries(values)) {
    previous.set(key, process.env[key]);
    if (value === undefined) delete process.env[key];
    else process.env[key] = value;
  }
  try {
    return await fn();
  } finally {
    for (const [key, value] of previous) {
      if (value === undefined) delete process.env[key];
      else process.env[key] = value;
    }
  }
}

async function withCallableServer(
  fn: (url: string) => Promise<void>,
): Promise<void> {
  const callable = onCall(callableOptions(), async () => ({ ok: true }));
  const server = createServer((req, res) => {
    const request = req as typeof req & {
      header: (name: string) => string | undefined;
      body?: unknown;
    };
    request.header = (name) => {
      const value = req.headers[name.toLowerCase()];
      return Array.isArray(value) ? value[0] : value;
    };
    const chunks: Buffer[] = [];
    req.on("data", (chunk: Buffer) => chunks.push(chunk));
    req.on("end", () => {
      const raw = Buffer.concat(chunks).toString("utf8");
      request.body = raw ? JSON.parse(raw) : {};
      const response = res as typeof res & {
        status: (code: number) => typeof response;
        send: (payload: unknown) => typeof response;
      };
      response.status = (code) => {
        res.statusCode = code;
        return response;
      };
      response.send = (payload) => {
        res.setHeader("Content-Type", "application/json");
        res.end(JSON.stringify(payload));
        return response;
      };
      void callable(
        request as unknown as Parameters<typeof callable>[0],
        response as unknown as Parameters<typeof callable>[1],
      );
    });
  });
  await new Promise<void>((resolveListen, reject) => {
    server.once("error", reject);
    server.listen(0, "127.0.0.1", () => resolveListen());
  });
  const address = server.address() as AddressInfo;
  try {
    await fn(`http://127.0.0.1:${address.port}/`);
  } finally {
    await new Promise<void>((resolveClose) =>
      server.close(() => resolveClose()),
    );
  }
}

function callableSourceFiles(): string[] {
  const sourceRoot = resolve(__dirname, "../../src");
  const files: string[] = [];
  const walk = (dir: string): void => {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      const full = join(dir, entry.name);
      if (entry.isDirectory()) walk(full);
      else if (entry.name.endsWith(".ts") && !entry.name.endsWith(".test.ts")) {
        files.push(full);
      }
    }
  };
  walk(sourceRoot);
  return files;
}

describe("requireVerifiedParentEmail", () => {
  it("rejects unverified email/password accounts", () => {
    assert.throws(
      () => requireVerifiedParentEmail(requestFor("password", false)),
      (error: unknown) =>
        error instanceof HttpsError && error.code === "failed-precondition",
    );
  });

  it("allows verified email/password accounts", () => {
    assert.doesNotThrow(() =>
      requireVerifiedParentEmail(requestFor("password", true)),
    );
  });

  it("does not add a verification step to Google or Apple sign-in", () => {
    assert.doesNotThrow(() =>
      requireVerifiedParentEmail(requestFor("google.com", false)),
    );
    assert.doesNotThrow(() =>
      requireVerifiedParentEmail(requestFor("apple.com", false)),
    );
  });
});

describe("parseWebAllowedOrigins", () => {
  it("parses trimmed exact origins and removes duplicates", () => {
    assert.deepEqual(
      parseWebAllowedOrigins(
        " https://app.example.test , https://admin.example.test/ , https://app.example.test ",
        { emulator: false },
      ),
      ["https://app.example.test", "https://admin.example.test"],
    );
  });

  it("rejects wildcards, malformed origins, credentials and paths", () => {
    for (const raw of [
      "*",
      "https://*.example.test",
      "https://app.example.test/*",
      "not-a-url",
      "https://user:pass@app.example.test",
      "https://app.example.test/path",
      "https://app.example.test?x=1",
      "https://app.example.test#fragment",
      "ftp://app.example.test",
    ]) {
      assert.throws(
        () => parseWebAllowedOrigins(raw, { emulator: false }),
        `expected rejection for ${raw}`,
      );
    }
  });

  it("requires https outside the emulator", () => {
    assert.throws(
      () => parseWebAllowedOrigins("http://localhost:5000", { emulator: false }),
      /https/,
    );
  });

  it("adds local Hosting origins only while emulating Functions", () => {
    assert.deepEqual(
      parseWebAllowedOrigins("https://app.example.test", { emulator: true }),
      ["https://app.example.test", ...EMULATOR_WEB_ORIGINS],
    );
    assert.deepEqual(parseWebAllowedOrigins("", { emulator: false }), []);
  });
});

describe("callableOptions", () => {
  it("keeps App Check enforced and CORS allowlisted outside the emulator", async () => {
    await withEnv(
      {
        WEB_ALLOWED_ORIGINS: "https://app.example.test",
        FUNCTIONS_EMULATOR: undefined,
      },
      () => {
        const options = callableOptions();
        assert.equal(options.enforceAppCheck, true);
        assert.deepEqual(options.cors, ["https://app.example.test"]);
      },
    );
  });

  it("allows local origins only with FUNCTIONS_EMULATOR=true", async () => {
    await withEnv(
      { WEB_ALLOWED_ORIGINS: undefined, FUNCTIONS_EMULATOR: "true" },
      () => {
        const options = callableOptions();
        assert.equal(options.enforceAppCheck, false);
        assert.deepEqual(options.cors, [...EMULATOR_WEB_ORIGINS]);
      },
    );
  });

  it("does not let an individual callable override CORS or App Check", async () => {
    await withEnv(
      {
        WEB_ALLOWED_ORIGINS: "https://app.example.test",
        FUNCTIONS_EMULATOR: undefined,
      },
      () => {
        const options = callableOptions({
          cors: true,
          enforceAppCheck: false,
          secrets: ["STRIPE_TEST"],
        });
        assert.equal(options.enforceAppCheck, true);
        assert.deepEqual(options.cors, ["https://app.example.test"]);
        assert.deepEqual(options.secrets, ["STRIPE_TEST"]);
      },
    );
  });

  it("answers CORS preflight for allowed origins and denies others", async () => {
    await withEnv(
      {
        WEB_ALLOWED_ORIGINS:
          "https://app.example.test,https://admin.example.test",
        FUNCTIONS_EMULATOR: undefined,
      },
      async () => {
        await withCallableServer(async (url) => {
          const preflight = await fetch(url, {
            method: "OPTIONS",
            headers: {
              Origin: "https://app.example.test",
              "Access-Control-Request-Method": "POST",
              "Access-Control-Request-Headers": "content-type",
            },
          });
          assert.equal(preflight.status, 204);
          assert.equal(
            preflight.headers.get("access-control-allow-origin"),
            "https://app.example.test",
          );

          const denied = await fetch(url, {
            method: "OPTIONS",
            headers: {
              Origin: "https://evil.example.test",
              "Access-Control-Request-Method": "POST",
              "Access-Control-Request-Headers": "content-type",
            },
          });
          assert.equal(denied.headers.get("access-control-allow-origin"), null);

          const call = await fetch(url, {
            method: "POST",
            headers: {
              Origin: "https://app.example.test",
              "Content-Type": "application/json",
            },
            body: JSON.stringify({ data: {} }),
          });
          assert.equal(call.status, 401);
          assert.equal(
            call.headers.get("access-control-allow-origin"),
            "https://app.example.test",
          );

          const deniedCall = await fetch(url, {
            method: "POST",
            headers: {
              Origin: "https://evil.example.test",
              "Content-Type": "application/json",
            },
            body: JSON.stringify({ data: {} }),
          });
          assert.equal(deniedCall.headers.get("access-control-allow-origin"), null);
        });
      },
    );
  });

  it("permits local Hosting preflight only in the emulator", async () => {
    await withEnv(
      { WEB_ALLOWED_ORIGINS: undefined, FUNCTIONS_EMULATOR: "true" },
      async () => {
        await withCallableServer(async (url) => {
          const allowed = await fetch(url, {
            method: "OPTIONS",
            headers: {
              Origin: "http://localhost:5000",
              "Access-Control-Request-Method": "POST",
            },
          });
          assert.equal(
            allowed.headers.get("access-control-allow-origin"),
            "http://localhost:5000",
          );
          const denied = await fetch(url, {
            method: "OPTIONS",
            headers: {
              Origin: "http://localhost:6000",
              "Access-Control-Request-Method": "POST",
            },
          });
          assert.equal(denied.headers.get("access-control-allow-origin"), null);
        });
      },
    );
  });
});

describe("callable source guards", () => {
  it("routes every callable through callableOptions and requires auth", () => {
    const files = callableSourceFiles().filter((file) =>
      readFileSync(file, "utf8").includes("onCall("),
    );
    const callSites = files.reduce(
      (count, file) =>
        count + (readFileSync(file, "utf8").match(/\bonCall\(/g)?.length ?? 0),
      0,
    );
    assert.ok(callSites >= 19, `expected all callables, found ${callSites}`);
    for (const file of files) {
      const source = readFileSync(file, "utf8");
      assert.match(
        source,
        /onCall\(\s*callableOptions\(/,
        `${file} must use callableOptions()`,
      );
      assert.doesNotMatch(
        source,
        /onCall\(\s*\{/,
        `${file} must not pass raw options to onCall()`,
      );
      assert.match(
        source,
        /\b(requireAuth|requireRole)\s*\(/,
        `${file} must require an authenticated caller`,
      );
    }
  });
});
