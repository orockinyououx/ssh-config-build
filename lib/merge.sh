#!/usr/bin/env bash
# shellcheck shell=bash
#
# Helpers for bin/ssh-config-build. This file is sourced, not executed.
# The manifest is intentionally flat: a single "include_order" array of
# paths. That keeps the reader dependency free while the file stays valid
# JSON for anything else that wants to consume it.

SSH_BUILD_MARKER="# composed by ssh-config-build - edit the fragments, not this file"

die() {
  printf 'ssh-config-build: %s\n' "$*" >&2
  exit 2
}

warn() {
  printf 'ssh-config-build: warning: %s\n' "$*" >&2
}

read_include_order() {
  local manifest="$1"
  [ -f "$manifest" ] || die "manifest not found: $manifest"
  awk '
    /"include_order"/ { inside = 1; next }
    inside && /\]/     { inside = 0; next }
    inside {
      line = $0
      gsub(/[",]/, "", line)
      sub(/^[ \t]+/, "", line)
      sub(/[ \t]+$/, "", line)
      if (line != "") print line
    }
  ' "$manifest"
}

check_fragment_path() {
  local path="$1"
  case "$path" in
    "") die "empty fragment path in manifest" ;;
    /*) die "fragment paths must be relative: $path" ;;
    *..*) die "fragment paths must not contain ..: $path" ;;
  esac
  case "$path" in
    *[!A-Za-z0-9._/-]*) die "unsupported character in fragment path: $path" ;;
  esac
  case "$path" in
    */) die "fragment path points at a directory: $path" ;;
  esac
  return 0
}

resolve_fragment() {
  local root="$1" path="$2" full
  check_fragment_path "$path"
  full="$root/$path"
  [ -f "$full" ] || die "fragment missing: $path"
  printf '%s\n' "$full"
}

duplicate_hosts() {
  awk '
    /^[Hh]ost[ \t]+/ {
      for (i = 2; i <= NF; i++) {
        if ($i ~ /[*?]/) continue
        if (seen[$i]++) print $i
      }
    }
  ' "$1" | sort -u
}

check_conflicts() {
  local rendered="$1" strict="$2" dupes
  dupes="$(duplicate_hosts "$rendered")"
  [ -n "$dupes" ] || return 0
  warn "duplicate host patterns: $(printf '%s' "$dupes" | tr '\n' ' ')"
  [ "$strict" = "1" ] && return 3
  return 0
}

list_fragments() {
  local root="$1" manifest="$2" path
  while IFS= read -r path; do
    check_fragment_path "$path"
    if [ -f "$root/$path" ]; then
      printf 'ok      %s\n' "$path"
    else
      printf 'missing %s\n' "$path"
    fi
  done < <(read_include_order "$manifest")
}

render_config() {
  local root="$1" manifest="$2" out="$3" strict="$4"
  local -a paths=()
  local path full tmp rc=0

  while IFS= read -r path; do
    paths+=("$path")
  done < <(read_include_order "$manifest")
  [ "${#paths[@]}" -gt 0 ] || die "manifest lists no fragments"

  tmp="$(mktemp "${TMPDIR:-/tmp}/ssh-config-build.XXXXXX")"
  {
    printf '%s\n' "$SSH_BUILD_MARKER"
    printf '# fragments: %d\n\n' "${#paths[@]}"
    for path in "${paths[@]}"; do
      full="$(resolve_fragment "$root" "$path")"
      printf '# ---- %s ----\n' "$path"
      cat "$full"
      printf '\n'
    done
  } > "$tmp"

  check_conflicts "$tmp" "$strict" || rc=$?
  if [ "$rc" -ne 0 ]; then
    rm -f "$tmp"
    exit "$rc"
  fi

  if [ "$out" = "-" ]; then
    cat "$tmp"
    rm -f "$tmp"
  else
    mv "$tmp" "$out"
    printf 'wrote %s (%d fragments)\n' "$out" "${#paths[@]}" >&2
  fi
}
