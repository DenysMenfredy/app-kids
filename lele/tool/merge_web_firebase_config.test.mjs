import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { afterEach, beforeEach, describe, it } from "node:test";
import { fileURLToPath } from "node:url";

import {
  PROJECTS,
  REQUIRED_WEB_KEYS,
  WEB_KEYS,
  mergeWebConfig,
} from "./merge_web_firebase_config.mjs";

const toolDir = dirname(fileURLToPath(import.meta.url));
const toolPath = join(toolDir, "merge_web_firebase_config.mjs");

function publicWeb(env = "staging") {
  const projectId = PROJECTS[env];
  return {
    FIREBASE_WEB_APP_ID: `1:1234567890:web:abcdef1234`,
    // Test-only syntactically valid public metadata, not a real credential.
    FIREBASE_WEB_API_KEY: `AIza${"c".repeat(35)}`,
    FIREBASE_AUTH_DOMAIN: `${projectId}.firebaseapp.com`,
    APP_CHECK_RECAPTCHA_SITE_KEY: `6L${"d".repeat(38)}`,
  };
}

function targetConfig(env = "staging") {
  const projectId = PROJECTS[env];
  return {
    USE_FIREBASE: "true",
    USE_EMULATOR: "false",
    APP_ENV: env,
    FIREBASE_PROJECT_ID: projectId,
    FIREBASE_MESSAGING_SENDER_ID: "1234567890",
    FIREBASE_STORAGE_BUCKET: `${projectId}.firebasestorage.app`,
    FIREBASE_ANDROID_PACKAGE_NAME: "br.com.lele.lele",
    FIREBASE_ANDROID_APP_ID: "1:1234567890:android:abcdef1234",
    FIREBASE_ANDROID_API_KEY: `AIza${"a".repeat(35)}`,
  };
}

describe("public web config merge", () => {
  let dir;
  beforeEach(() => {
    dir = mkdtempSync(join(tmpdir(), "letrando-web-config-test-"));
  });
  afterEach(() => rmSync(dir, { recursive: true, force: true }));

  it("merges web fields while preserving existing Android fields", () => {
    const target = targetConfig();
    const { merged, changed, writtenKeys } = mergeWebConfig(
      target,
      publicWeb(),
      "staging",
    );
    assert.equal(changed, true);
    assert.deepEqual(writtenKeys, REQUIRED_WEB_KEYS);
    assert.equal(merged.FIREBASE_ANDROID_APP_ID, target.FIREBASE_ANDROID_APP_ID);
    assert.equal(merged.FIREBASE_ANDROID_API_KEY, target.FIREBASE_ANDROID_API_KEY);
    assert.equal(merged.FIREBASE_WEB_APP_ID, "1:1234567890:web:abcdef1234");
    assert.equal(merged.FIREBASE_AUTH_DOMAIN, "letrando-staging-app.firebaseapp.com");
    assert.equal("GOOGLE_WEB_CLIENT_ID" in merged, false);
  });

  it("accepts the optional Google web client for the same project", () => {
    const { merged } = mergeWebConfig(
      targetConfig(),
      {
        ...publicWeb(),
        GOOGLE_WEB_CLIENT_ID: "1234567890-web.apps.googleusercontent.com",
      },
      "staging",
    );
    assert.equal(
      merged.GOOGLE_WEB_CLIENT_ID,
      "1234567890-web.apps.googleusercontent.com",
    );
  });

  it("is idempotent and requires --replace-web for changed values", () => {
    const first = mergeWebConfig(targetConfig(), publicWeb(), "staging").merged;
    const again = mergeWebConfig(first, publicWeb(), "staging");
    assert.equal(again.changed, false);
    assert.deepEqual(again.writtenKeys, []);

    const updated = { ...publicWeb(), FIREBASE_WEB_APP_ID: "1:1234567890:web:ffff9999" };
    assert.throws(
      () => mergeWebConfig(first, updated, "staging"),
      /--replace-web/,
    );
    const replaced = mergeWebConfig(first, updated, "staging", {
      replaceWeb: true,
    });
    assert.equal(replaced.changed, true);
    assert.equal(replaced.merged.FIREBASE_WEB_APP_ID, "1:1234567890:web:ffff9999");
  });

  it("rejects unknown, secret and placeholder fields", () => {
    for (const extra of [
      { PRIVATE_KEY: "-----BEGIN PRIVATE KEY-----" },
      { service_account: "{}" },
      { CLIENT_SECRET: "abc" },
      { STRIPE_SECRET_KEY: "sk_test_x" },
      { UNKNOWN_FIELD: "abc" },
    ]) {
      assert.throws(
        () => mergeWebConfig(targetConfig(), { ...publicWeb(), ...extra }, "staging"),
        /não é permitido|desconhecido/,
      );
    }
    for (const marker of [
      "REPLACE_WITH_VALUE_1234567890",
      "PLACEHOLDER_RECAPTCHA_KEY_1234567890",
      "TODO_FILL_ME_1234567890",
    ]) {
      assert.throws(
        () =>
          mergeWebConfig(
            targetConfig(),
            { ...publicWeb(), APP_CHECK_RECAPTCHA_SITE_KEY: marker },
            "staging",
          ),
        /Placeholder/,
      );
    }
  });

  it("validates environment, project, sender and field formats", () => {
    assert.throws(() => mergeWebConfig(targetConfig(), publicWeb(), "test"), /environment/);
    assert.throws(
      () => mergeWebConfig(targetConfig("staging"), publicWeb("staging"), "dev"),
      /APP_ENV/,
    );
    assert.throws(
      () =>
        mergeWebConfig(
          { ...targetConfig("dev"), FIREBASE_PROJECT_ID: PROJECTS.staging },
          publicWeb("dev"),
          "dev",
        ),
      /FIREBASE_PROJECT_ID/,
    );
    const cases = [
      { FIREBASE_WEB_APP_ID: "1:9999999999:web:abcdef1234" },
      { FIREBASE_WEB_APP_ID: "1:1234567890:android:abcdef1234" },
      { FIREBASE_WEB_API_KEY: "short" },
      { FIREBASE_AUTH_DOMAIN: "letrando-production.firebaseapp.com" },
      { FIREBASE_AUTH_DOMAIN: "auth.example.com" },
      { APP_CHECK_RECAPTCHA_SITE_KEY: "curta" },
      { GOOGLE_WEB_CLIENT_ID: "9999999999-web.apps.googleusercontent.com" },
    ];
    for (const change of cases) {
      assert.throws(
        () =>
          mergeWebConfig(
            targetConfig(),
            { ...publicWeb(), ...change },
            "staging",
          ),
        /não corresponde|inválid|deve ser/,
      );
    }
    assert.throws(
      () =>
        mergeWebConfig(
          { ...targetConfig(), GOOGLE_WEB_CLIENT_ID: "1234567890-old.apps.googleusercontent.com" },
          { ...publicWeb(), GOOGLE_WEB_CLIENT_ID: "1234567890-new.apps.googleusercontent.com" },
          "staging",
        ),
      /GOOGLE_WEB_CLIENT_ID/,
    );
  });

  it("CLI defaults to dry-run, applies without printing values, and stays idempotent", () => {
    const configPath = join(dir, "firebase.staging.json");
    const inputPath = join(dir, "web-public.json");
    const target = targetConfig();
    writeFileSync(configPath, `${JSON.stringify(target, null, 2)}\n`);
    writeFileSync(inputPath, `${JSON.stringify(publicWeb(), null, 2)}\n`);

    const dryRun = spawnSync(
      process.execPath,
      [
        toolPath,
        "--environment=staging",
        `--input=${inputPath}`,
        `--config=${configPath}`,
      ],
      { encoding: "utf8" },
    );
    assert.equal(dryRun.status, 0, dryRun.stderr);
    assert.match(dryRun.stdout, /Nenhum arquivo alterado/);
    assert.deepEqual(JSON.parse(readFileSync(configPath, "utf8")), target);

    const apply = spawnSync(
      process.execPath,
      [
        toolPath,
        "--environment=staging",
        `--input=${inputPath}`,
        `--config=${configPath}`,
        "--apply",
      ],
      { encoding: "utf8" },
    );
    assert.equal(apply.status, 0, apply.stderr);
    assert.match(apply.stdout, /Config atualizado/);
    assert.equal(apply.stdout.includes(publicWeb().FIREBASE_WEB_API_KEY), false);
    const written = JSON.parse(readFileSync(configPath, "utf8"));
    assert.equal(written.FIREBASE_WEB_APP_ID, publicWeb().FIREBASE_WEB_APP_ID);
    assert.equal(written.FIREBASE_ANDROID_APP_ID, target.FIREBASE_ANDROID_APP_ID);

    const again = spawnSync(
      process.execPath,
      [
        toolPath,
        "--environment=staging",
        `--input=${inputPath}`,
        `--config=${configPath}`,
        "--apply",
      ],
      { encoding: "utf8" },
    );
    assert.equal(again.status, 0, again.stderr);
    assert.match(again.stdout, /já está atualizado/);
  });

  it("checked-in configs stay Android-only until the console is authorized", () => {
    for (const env of Object.keys(PROJECTS)) {
      const path = resolve(toolDir, "..", "config", `firebase.${env}.json`);
      const onDisk = JSON.parse(readFileSync(path, "utf8"));
      for (const key of [...WEB_KEYS, "FIREBASE_AUTH_DOMAIN"]) {
        assert.equal(
          key in onDisk,
          false,
          `config/firebase.${env}.json não deve ganhar ${key} sem o console autorizado`,
        );
      }
      const input = {
        FIREBASE_WEB_APP_ID: `1:${onDisk.FIREBASE_MESSAGING_SENDER_ID}:web:abcdef1234`,
        FIREBASE_WEB_API_KEY: `AIza${"c".repeat(35)}`,
        FIREBASE_AUTH_DOMAIN: `${onDisk.FIREBASE_PROJECT_ID}.firebaseapp.com`,
        APP_CHECK_RECAPTCHA_SITE_KEY: `6L${"d".repeat(38)}`,
      };
      const { merged } = mergeWebConfig(onDisk, input, env);
      assert.equal(merged.FIREBASE_ANDROID_APP_ID, onDisk.FIREBASE_ANDROID_APP_ID);
      assert.equal(merged.FIREBASE_WEB_APP_ID, input.FIREBASE_WEB_APP_ID);
    }
  });
});
