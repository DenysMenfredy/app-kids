#!/usr/bin/env node
/**
 * Merge public Firebase Web App metadata into an existing environment config.
 *
 * The three checked-in `config/firebase.<env>.json` files are Android-only
 * until the console Web Apps are authorized/registered. This tool validates a
 * small public JSON payload from the console, preserves every existing
 * Android/iOS field, and only writes with `--apply` (dry-run by default).
 *
 * Accepted public keys (all strings):
 *   FIREBASE_WEB_APP_ID, FIREBASE_WEB_API_KEY, FIREBASE_AUTH_DOMAIN,
 *   APP_CHECK_RECAPTCHA_SITE_KEY, optionally GOOGLE_WEB_CLIENT_ID.
 * Unknown/secret/placeholder fields are rejected. No value is printed.
 *
 * Usage (from lele/):
 *   node tool/merge_web_firebase_config.mjs \
 *     --environment=staging --input=/path/to/web-public.json --verify
 *   node tool/merge_web_firebase_config.mjs \
 *     --environment=staging --input=/path/to/web-public.json --apply --verify
 */
import { spawnSync } from "node:child_process";
import {
  mkdtempSync,
  readFileSync,
  renameSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

export const PROJECTS = {
  dev: "letrando-dev-app",
  staging: "letrando-staging-app",
  production: "letrando-production",
};

export const REQUIRED_WEB_KEYS = [
  "FIREBASE_WEB_APP_ID",
  "FIREBASE_WEB_API_KEY",
  "FIREBASE_AUTH_DOMAIN",
  "APP_CHECK_RECAPTCHA_SITE_KEY",
];
export const OPTIONAL_WEB_KEY = "GOOGLE_WEB_CLIENT_ID";
export const WEB_KEYS = [...REQUIRED_WEB_KEYS, OPTIONAL_WEB_KEY];

const toolDir = dirname(fileURLToPath(import.meta.url));
const leleRoot = resolve(toolDir, "..");

function invalid(message) {
  throw new Error(message);
}

function isPlainObject(value) {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function containsPlaceholder(value) {
  const upper = value.toUpperCase();
  return [
    "REPLACE",
    "PLACEHOLDER",
    "CHANGE_ME",
    "CHANGE-ME",
    "YOUR_",
    "TODO",
  ].some((marker) => upper.includes(marker));
}

/** Validates only the public input payload before touching any target file. */
export function validateWebInput(input, environment) {
  if (!Object.hasOwn(PROJECTS, environment)) {
    invalid("Use --environment=dev, staging ou production.");
  }
  if (!isPlainObject(input)) {
    invalid("O JSON público web deve ser um objeto.");
  }

  const normalized = {};
  for (const [key, raw] of Object.entries(input)) {
    if (!WEB_KEYS.includes(key)) {
      if (
        /PRIVATE|SECRET|PASSWORD|SERVICE_ACCOUNT|STRIPE|CREDENTIAL|TOKEN/i.test(
          key,
        )
      ) {
        invalid(`Campo sensível não é permitido no JSON público web: ${key}`);
      }
      invalid(`Campo desconhecido no JSON público web: ${key}`);
    }
    if (typeof raw !== "string" || raw.trim() === "") {
      invalid(`Campo público web ausente ou vazio: ${key}`);
    }
    const value = raw.trim();
    if (
      containsPlaceholder(value) ||
      /-----BEGIN|PRIVATE KEY/i.test(value)
    ) {
      invalid(`Placeholder/segredo não permitido no campo público web: ${key}`);
    }
    normalized[key] = value;
  }

  for (const key of REQUIRED_WEB_KEYS) {
    if (!(key in normalized)) {
      invalid(`Campo público web obrigatório ausente: ${key}`);
    }
  }
  return normalized;
}

function validateTargetConfig(target, environment) {
  if (!Object.hasOwn(PROJECTS, environment)) {
    invalid("Use --environment=dev, staging ou production.");
  }
  if (!isPlainObject(target)) {
    invalid("O config de ambiente existente não é um objeto JSON.");
  }
  if (target.APP_ENV !== environment) {
    invalid("APP_ENV do config não corresponde ao ambiente informado.");
  }
  if (target.FIREBASE_PROJECT_ID !== PROJECTS[environment]) {
    invalid("FIREBASE_PROJECT_ID do config não corresponde ao ambiente.");
  }
  const sender = String(target.FIREBASE_MESSAGING_SENDER_ID ?? "");
  if (!/^[0-9]{6,20}$/.test(sender)) {
    invalid("FIREBASE_MESSAGING_SENDER_ID ausente ou inválido no config.");
  }
  return sender;
}

function validateWebFields(web, target, environment) {
  const sender = String(target.FIREBASE_MESSAGING_SENDER_ID);
  const projectId = PROJECTS[environment];
  if (
    !new RegExp(`^1:${sender}:web:[A-Za-z0-9]+$`).test(
      web.FIREBASE_WEB_APP_ID,
    )
  ) {
    invalid(
      "FIREBASE_WEB_APP_ID não corresponde ao projeto/ambiente (esperado 1:<project_number>:web:<id>).",
    );
  }
  if (!/^AIza[A-Za-z0-9_-]{35}$/.test(web.FIREBASE_WEB_API_KEY)) {
    invalid("FIREBASE_WEB_API_KEY ausente ou inválida.");
  }
  if (web.FIREBASE_AUTH_DOMAIN !== `${projectId}.firebaseapp.com`) {
    invalid("FIREBASE_AUTH_DOMAIN deve ser o domínio padrão do projeto.");
  }
  if (!/^[A-Za-z0-9_-]{20,}$/.test(web.APP_CHECK_RECAPTCHA_SITE_KEY)) {
    invalid("APP_CHECK_RECAPTCHA_SITE_KEY pública ausente ou inválida.");
  }
  if (
    OPTIONAL_WEB_KEY in web &&
    !new RegExp(
      `^${sender}-[a-zA-Z0-9_-]+\\.apps\\.googleusercontent\\.com$`,
    ).test(web[OPTIONAL_WEB_KEY])
  ) {
    invalid(
      "GOOGLE_WEB_CLIENT_ID não corresponde ao projeto (project number divergente).",
    );
  }
}

/** Validates and merges in memory; returns `{ merged, changed, writtenKeys }`. */
export function mergeWebConfig(
  target,
  input,
  environment,
  { replaceWeb = false } = {},
) {
  validateTargetConfig(target, environment);
  const web = validateWebInput(input, environment);
  validateWebFields(web, target, environment);

  if (
    OPTIONAL_WEB_KEY in web &&
    OPTIONAL_WEB_KEY in target &&
    target[OPTIONAL_WEB_KEY] !== web[OPTIONAL_WEB_KEY]
  ) {
    invalid(
      "GOOGLE_WEB_CLIENT_ID existente diverge do informado; revise o OAuth do ambiente em vez de sobrescrever.",
    );
  }

  const alreadyComplete = REQUIRED_WEB_KEYS.every(
    (key) => target[key] === web[key],
  ) &&
    (!(OPTIONAL_WEB_KEY in web) ||
      target[OPTIONAL_WEB_KEY] === web[OPTIONAL_WEB_KEY]);
  if (alreadyComplete) {
    return {
      merged: target,
      changed: false,
      writtenKeys: [],
    };
  }

  const hasAnyWebField = WEB_KEYS.some((key) => key in target);
  if (hasAnyWebField && !replaceWeb) {
    invalid(
      "O config já contém campos web diferentes; revise e use --replace-web para substituí-los.",
    );
  }

  const merged = { ...target };
  for (const key of REQUIRED_WEB_KEYS) merged[key] = web[key];
  if (OPTIONAL_WEB_KEY in web) merged[OPTIONAL_WEB_KEY] = web[OPTIONAL_WEB_KEY];
  return {
    merged,
    changed: true,
    writtenKeys: [
      ...REQUIRED_WEB_KEYS,
      ...(OPTIONAL_WEB_KEY in web ? [OPTIONAL_WEB_KEY] : []),
    ],
  };
}

function verifyWithDart(merged, environment) {
  const tempDir = mkdtempSync(join(tmpdir(), "letrando-web-config-"));
  const tempConfig = join(tempDir, `firebase.${environment}.json`);
  try {
    writeFileSync(tempConfig, `${JSON.stringify(merged, null, 2)}\n`);
    const args = [
      "tool/verify_firebase_config.dart",
      `--config=${tempConfig}`,
      "--platform=web",
      `--environment=${environment}`,
    ];
    if (environment !== "dev") args.push("--release");
    const result = spawnSync("dart", args, {
      cwd: leleRoot,
      stdio: "inherit",
    });
    if (result.error) {
      invalid(`Não foi possível executar o validador Dart: ${result.error.message}`);
    }
    if (result.status !== 0) {
      invalid("O validador Dart rejeitou a configuração web proposta.");
    }
  } finally {
    rmSync(tempDir, { recursive: true, force: true });
  }
}

function parseCli(argv) {
  const options = {
    environment: "",
    input: "",
    config: "",
    apply: false,
    replaceWeb: false,
    verify: false,
  };
  for (const arg of argv) {
    if (arg === "--apply") options.apply = true;
    else if (arg === "--replace-web") options.replaceWeb = true;
    else if (arg === "--verify") options.verify = true;
    else if (arg.startsWith("--environment=")) {
      options.environment = arg.slice("--environment=".length);
    } else if (arg.startsWith("--input=")) {
      options.input = arg.slice("--input=".length);
    } else if (arg.startsWith("--config=")) {
      options.config = arg.slice("--config=".length);
    } else {
      invalid(`Argumento não reconhecido: ${arg}`);
    }
  }
  if (!options.environment) invalid("Informe --environment=dev|staging|production.");
  if (!options.input) invalid("Informe --input=<arquivo.json>.");
  return options;
}

function readJson(path, label) {
  if (!path) invalid(`${label} ausente.`);
  let source;
  try {
    source = readFileSync(path, "utf8");
  } catch {
    invalid(`${label} não pôde ser lido: ${path}`);
  }
  try {
    return JSON.parse(source);
  } catch {
    invalid(`${label} não é um JSON válido.`);
  }
}

function main() {
  try {
    const options = parseCli(process.argv.slice(2));
    const inputPath = resolve(process.cwd(), options.input);
    const configPath = options.config
      ? resolve(process.cwd(), options.config)
      : resolve(leleRoot, "config", `firebase.${options.environment}.json`);
    const input = readJson(inputPath, "JSON público web");
    const target = readJson(configPath, "Config do ambiente");
    const { merged, changed, writtenKeys } = mergeWebConfig(
      target,
      input,
      options.environment,
      { replaceWeb: options.replaceWeb },
    );

    if (options.verify) verifyWithDart(merged, options.environment);

    if (!changed) {
      console.log(
        `Config web de ${options.environment} já está atualizado; nenhum arquivo alterado.`,
      );
      return;
    }
    if (!options.apply) {
      console.log(
        `Config web válido para ${options.environment}. Nenhum arquivo alterado (use --apply para gravar): ${writtenKeys.join(", ")}.`,
      );
      return;
    }

    const tempPath = `${configPath}.tmp-${process.pid}`;
    writeFileSync(tempPath, `${JSON.stringify(merged, null, 2)}\n`);
    renameSync(tempPath, configPath);
    console.log(
      `Config atualizado para ${options.environment} (campos: ${writtenKeys.join(", ")}); valores não foram impressos.`,
    );
  } catch (error) {
    console.error(
      `Firebase web config: ${error instanceof Error ? error.message : "falha desconhecida"}`,
    );
    process.exitCode = 1;
  }
}

const scriptPath = fileURLToPath(import.meta.url);
if (process.argv[1] && resolve(process.argv[1]) === scriptPath) {
  main();
}
