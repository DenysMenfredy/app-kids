#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Uso: tool/verify_android_release.sh --aab=<arquivo.aab> --apk=<arquivo.apk>

Valida que o AAB e o APK de release:
- existem e não estão vazios;
- o AAB tem assinatura JAR válida (jarsigner);
- o APK tem assinatura válida (apksigner);
- o pacote, versionName e versionCode do APK batem com pubspec.yaml e
  com o applicationId br.com.lele.lele;
- imprime as permissões efetivas do APK para auditoria.

Não faz upload, deploy nem usa credenciais. Exige JDK e Android build-tools.
EOF
}

fail() {
  echo "Release Android: $*" >&2
  exit 1
}

aab=""
apk=""
for arg in "$@"; do
  case "$arg" in
    --aab=*) aab="${arg#*=}" ;;
    --apk=*) apk="${arg#*=}" ;;
    -h|--help) usage; exit 0 ;;
    *) fail "argumento desconhecido: $arg" ;;
  esac
done
[ -n "$aab" ] && [ -n "$apk" ] || { usage >&2; exit 2; }

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
project_dir="$(cd "$script_dir/.." && pwd)"
cd "$project_dir"

[ -s "$aab" ] || fail "AAB ausente ou vazio: $aab"
[ -s "$apk" ] || fail "APK ausente ou vazio: $apk"
unzip -t "$aab" >/dev/null || fail "AAB não é um arquivo zip íntegro: $aab"

command -v jarsigner >/dev/null 2>&1 || fail "jarsigner não encontrado no PATH (instale um JDK)."
# Upload keys are self-signed by design, so jarsigner prints long certificate
# and AAB-signing warnings even on success. Keep them out of CI logs and check
# only that the JAR signature itself verified.
if ! aab_verify="$(jarsigner -verify "$aab" 2>&1)"; then
  printf '%s\n' "$aab_verify" | tail -n 5 >&2
  fail "assinatura do AAB inválida."
fi
if ! grep -q "jar verified" <<<"$aab_verify"; then
  fail "AAB não está assinado."
fi

find_build_tool() {
  local tool="$1"
  if command -v "$tool" >/dev/null 2>&1; then
    command -v "$tool"
    return 0
  fi
  local root found
  for root in "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" "$HOME/Android/Sdk"; do
    [ -n "$root" ] && [ -d "$root/build-tools" ] || continue
    found="$(find "$root/build-tools" -maxdepth 2 -type f -name "$tool" 2>/dev/null | sort -V | tail -n 1)"
    if [ -n "$found" ]; then
      printf '%s\n' "$found"
      return 0
    fi
  done
  return 1
}

aapt2="$(find_build_tool aapt2)" || fail "aapt2 não encontrado no Android SDK."
apksigner="$(find_build_tool apksigner)" || fail "apksigner não encontrado no Android SDK."

signer_info="$("$apksigner" verify --print-certs "$apk" 2>&1)" || {
  printf '%s\n' "$signer_info" >&2
  fail "assinatura do APK inválida."
}

version_line="$(sed -n 's/^version:[[:space:]]*//p' pubspec.yaml | head -n 1)"
case "$version_line" in
  *+*) ;;
  *) fail "pubspec.yaml sem version: MAJOR.MINOR.PATCH+BUILD (encontrado: ${version_line:-vazio})." ;;
esac
expected_name="${version_line%%+*}"
expected_code="${version_line##*+}"

badging="$("$aapt2" dump badging "$apk" 2>&1)" || {
  printf '%s\n' "$badging" >&2
  fail "não foi possível ler o badging do APK."
}
package_line="$(printf '%s\n' "$badging" | grep -m1 '^package:')"
[ -n "$package_line" ] || fail "APK sem linha package: no badging."
package_fields="$(printf '%s\n' "$package_line" | sed -n "s/^package: name='\([^']*\)' versionCode='\([^']*\)' versionName='\([^']*\)'.*/\1\t\2\t\3/p")"
IFS=$'\t' read -r actual_package actual_code actual_name <<<"$package_fields"
[ -n "$actual_package" ] && [ -n "$actual_code" ] && [ -n "$actual_name" ] || fail "não foi possível interpretar package/versão no badging do APK."
[ "$actual_package" = "br.com.lele.lele" ] || fail "applicationId inesperado: $actual_package"
[ "$actual_name" = "$expected_name" ] || fail "versionName do APK ($actual_name) difere de pubspec.yaml ($expected_name)."
[ "$actual_code" = "$expected_code" ] || fail "versionCode do APK ($actual_code) difere de pubspec.yaml ($expected_code)."

permissions="$("$aapt2" dump permissions "$apk" 2>&1)" || {
  printf '%s\n' "$permissions" >&2
  fail "não foi possível ler as permissões do APK."
}
permission_count="$(printf '%s\n' "$permissions" | grep -c "uses-permission:" || true)"

echo "AAB assinado e íntegro: $aab"
echo "APK assinado: package=$actual_package versionName=$actual_name versionCode=$actual_code"
echo "Permissões efetivas do APK ($permission_count):"
printf '%s\n' "$permissions" | sed -n "s/.*uses-permission: name='\([^']*\)'.*/ - \1/p"
printf '%s\n' "$signer_info" | grep -m1 "Signer #1 certificate SHA-256 digest" || true
