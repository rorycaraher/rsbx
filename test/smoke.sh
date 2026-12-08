#!/usr/bin/env bash
# Smoke test: run rsbx --dry-run against stub sbx, gum and fzf, checking the
# non-interactive paths. Usage: test/smoke.sh [BASH], e.g. /bin/bash for
# macOS's bash 3.2.
set -eu
BASH_BIN="${1:-bash}"
RSBX="$(cd "$(dirname "$0")/.." && pwd)/rsbx"
stubs=$(mktemp -d)
trap 'rm -rf "$stubs"' EXIT

for tool in gum fzf; do
  printf '#!/bin/sh\necho "%s $*" >&2\n' "$tool" >"$stubs/$tool"
done
cat >"$stubs/sbx" <<'STUB'
#!/bin/sh
[ "$1 $2" = "ls -q" ] && printf 'claude-a\nclaude-b\n'
exit 0
STUB
chmod +x "$stubs"/*

failures=0
if [ ! -x "$RSBX" ]; then
  echo "FAIL: rsbx is not executable"
  failures=1
fi
# expect STATUS PATTERN ARGS...: rsbx exits STATUS and its output contains PATTERN.
expect() {
  local want="$1" pattern="$2" out status=0
  shift 2
  out=$(PATH="$stubs:$PATH" "$BASH_BIN" "$RSBX" "$@" 2>&1) || status=$?
  if [ "$status" -ne "$want" ] || ! printf '%s' "$out" | grep -Fq -- "$pattern"; then
    printf 'FAIL: rsbx %s (exit %s, want %s, pattern %s)\n%s\n\n' "$*" "$status" "$want" "$pattern" "$out"
    failures=$((failures + 1))
  else
    printf 'ok: rsbx %s\n' "$*"
  fi
}

expect 0 "Usage: rsbx" --help
expect 2 "Usage: rsbx" --bogus
expect 2 "Usage: rsbx" -n claude-a claude-b
expect 0 '$ sbx run --name claude-b' -n claude-b
expect 1 "no sandbox named nope" -n nope
expect 0 "AGENTS.md" -n claude-b
RSBX_AGENT=codex expect 0 '$ sbx run --name claude-b' -n claude-b
RSBX_AGENT='bad agent' expect 1 "RSBX_AGENT must be" -n claude-b

[ "$failures" -eq 0 ] || exit 1
