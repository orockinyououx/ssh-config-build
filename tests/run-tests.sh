#!/usr/bin/env bash
# shellcheck shell=bash
#
# Black-box tests for bin/ssh-config-build. Every case builds its own
# manifest in a temp directory so the repository config stays untouched.

set -uo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
builder="$repo_root/bin/ssh-config-build"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/ssh-config-build-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

pass=0
fail=0

ok() {
  pass=$((pass + 1))
  printf 'ok   %s\n' "$1"
}

not_ok() {
  fail=$((fail + 1))
  printf 'FAIL %s\n' "$1"
}

assert_eq() {
  local label="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then
    ok "$label"
  else
    not_ok "$label"
    printf '  expected: %s\n  actual:   %s\n' "$expected" "$actual"
  fi
}

run_builder() {
  "$builder" "$@" > "$tmp/stdout" 2> "$tmp/stderr"
  return $?
}

make_fixture() {
  local dir="$1"
  mkdir -p "$dir/fragments"
  cat > "$dir/fragments.json" <<'JSON'
{
  "version": 1,
  "include_order": [
    "fragments/00-base.conf",
    "fragments/10-lab.conf"
  ]
}
JSON
  cat > "$dir/fragments/00-base.conf" <<'CONF'
Host *
    ServerAliveInterval 45
    AddKeysToAgent yes
CONF
  cat > "$dir/fragments/10-lab.conf" <<'CONF'
Host lab
    HostName lab.internal
    User dev
CONF
}

fixture="$tmp/fixture"
make_fixture "$fixture"

run_builder --config "$fixture/fragments.json" --root "$fixture"
assert_eq "compose exits zero" "0" "$?"
assert_eq "fragments merge in manifest order" \
  "fragments/00-base.conf fragments/10-lab.conf" \
  "$(grep '^# ----' "$tmp/stdout" | sed 's/^# ---- //; s/ ----$//' | tr '\n' ' ' | sed 's/ $//')"
assert_eq "header names the generator" \
  "# composed by ssh-config-build - edit the fragments, not this file" \
  "$(head -n 1 "$tmp/stdout")"

run_builder --config "$fixture/fragments.json" --root "$fixture" --out "$tmp/out.conf"
assert_eq "write to file exits zero" "0" "$?"
assert_eq "file holds both banners" "2" "$(grep -c '^# ----' "$tmp/out.conf")"

run_builder --config "$fixture/fragments.json" --root "$fixture" --list
assert_eq "list exits zero" "0" "$?"
assert_eq "list shows both fragments" "2" "$(grep -c '^ok ' "$tmp/stdout")"

mkdir -p "$tmp/missing/fragments"
cp "$fixture/fragments/00-base.conf" "$tmp/missing/fragments/"
cat > "$tmp/missing/fragments.json" <<'JSON'
{
  "include_order": [
    "fragments/00-base.conf",
    "fragments/99-gone.conf"
  ]
}
JSON
run_builder --config "$tmp/missing/fragments.json" --root "$tmp/missing"
assert_eq "missing fragment exits 2" "2" "$?"

cat > "$tmp/escape.json" <<'JSON'
{
  "include_order": [
    "../outside.conf"
  ]
}
JSON
run_builder --config "$tmp/escape.json" --root "$fixture"
assert_eq "traversal is rejected with 2" "2" "$?"

mkdir -p "$tmp/dupes/fragments"
cp "$fixture/fragments/00-base.conf" "$tmp/dupes/fragments/"
cp "$fixture/fragments/10-lab.conf" "$tmp/dupes/fragments/"
cp "$fixture/fragments/10-lab.conf" "$tmp/dupes/fragments/20-lab.conf"
cat > "$tmp/dupes/fragments.json" <<'JSON'
{
  "include_order": [
    "fragments/00-base.conf",
    "fragments/10-lab.conf",
    "fragments/20-lab.conf"
  ]
}
JSON
run_builder --config "$tmp/dupes/fragments.json" --root "$tmp/dupes"
assert_eq "duplicate host only warns by default" "0" "$?"
run_builder --config "$tmp/dupes/fragments.json" --root "$tmp/dupes" --strict
assert_eq "strict duplicate exits 3" "3" "$?"

run_builder --list
assert_eq "repository manifest lists two fragments" "2" "$(grep -c '^ok ' "$tmp/stdout")"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
