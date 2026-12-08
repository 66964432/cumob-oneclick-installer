#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/cumob-antigravity-test.XXXXXX")"
trap 'rm -rf "$TEST_ROOT"' EXIT
export ANTIGRAVITY_CONFIG_PATH="$TEST_ROOT/agy/config.json"
export CODEX_HOME="$TEST_ROOT/codex" CLAUDE_HOME="$TEST_ROOT/claude"
export PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$ROOT/tests/python-fixture"
export CUMOB_TEST_GEMINI=1 CUMOB_TEST_EXPECTED_KEY="test-claude-free-antigravity-key"
export CUMOB_TEST_REQUESTS="$TEST_ROOT/requests" CUMOB_INSTALL_API_KEY="$CUMOB_TEST_EXPECTED_KEY"
export CUMOB_SKILL_SOURCE_DIR="$TEST_ROOT/skill" CUMOB_BASE_URL=https://api.cumob.cn/v1
node "$ROOT/tests/create-media-fixture.mjs" "$CUMOB_SKILL_SOURCE_DIR"
install() { bash "$ROOT/install.sh" --target antigravity --no-prompt "$@" >"$TEST_ROOT/output" 2>&1; }

bash "$ROOT/install-macos.command" --target antigravity --no-prompt --dry-run </dev/null >"$TEST_ROOT/output"
grep -Fq "Antigravity config target: $ANTIGRAVITY_CONFIG_PATH" "$TEST_ROOT/output"
test ! -e "$ANTIGRAVITY_CONFIG_PATH" && test ! -e "$CUMOB_TEST_REQUESTS"

mkdir -p "$(dirname "$ANTIGRAVITY_CONFIG_PATH")"
printf '%s\n' '{"plugins":{"swarm":{"enabled":false}},"sidecars":{},"userSettings":{"permissionPreset":"preserve"},"gateway":{"additional":true},"models":{"extra":[1,2]}}' > "$ANTIGRAVITY_CONFIG_PATH"
cp "$ANTIGRAVITY_CONFIG_PATH" "$TEST_ROOT/original"
install
grep -Fxq 'https://api.cumob.cn/v1beta/models?pageSize=1000' "$CUMOB_TEST_REQUESTS"
grep -Fxq 'https://api.cumob.cn/v1beta/models?pageSize=1000&pageToken=next' "$CUMOB_TEST_REQUESTS"
grep -Fxq 'https://api.cumob.cn/v1beta/models/gemini-4-argon' "$CUMOB_TEST_REQUESTS"
if grep -Fq "$CUMOB_INSTALL_API_KEY" "$TEST_ROOT/output"; then exit 1; fi
test ! -e "$CODEX_HOME" && test ! -e "$CLAUDE_HOME"
test -f "${ANTIGRAVITY_CONFIG_PATH%/*}/skills/cumob-media-generation/scripts/generate-antigravity.mjs"
python3 - "$TEST_ROOT/original" <<'PY'
import json, os, stat, sys
from pathlib import Path
p = Path(os.environ['ANTIGRAVITY_CONFIG_PATH'])
d = json.loads(p.read_text())
assert d['gateway'] == dict(additional=True, enabled=True, url='https://api.cumob.cn', wireProtocol='genai', apiKey=os.environ['CUMOB_TEST_EXPECTED_KEY'])
assert d['models'] == dict(defaultModelId='gemini-4-argon', extra=[1, 2])
assert d['plugins'] == {'swarm': {'enabled': False}} and d['sidecars'] == {}
assert d['userSettings'] == {'permissionPreset': 'preserve'}
backup, = p.parent.glob('config.cumob-backup-*.json')
assert backup.read_bytes() == Path(sys.argv[1]).read_bytes()
assert all(stat.S_IMODE(f.stat().st_mode) == 0o600 for f in (p, backup))
PY

cp "$ANTIGRAVITY_CONFIG_PATH" "$TEST_ROOT/expected"
CUMOB_INSTALL_API_KEY='' CUMOB_BASE_URL='' install
cmp "$ANTIGRAVITY_CONFIG_PATH" "$TEST_ROOT/expected"
for mode in 401 redirect timeout invalid-json oversize empty wrong-detail; do
  if CUMOB_TEST_MODE="$mode" install; then cat "$TEST_ROOT/output"; exit 1; fi
  if grep -Fq "$CUMOB_INSTALL_API_KEY" "$TEST_ROOT/output"; then exit 1; fi
  cmp "$ANTIGRAVITY_CONFIG_PATH" "$TEST_ROOT/expected"
done
if CUMOB_BASE_URL=https://api.cumob.com CUMOB_INSTALL_API_KEY='' install; then exit 1; fi
cmp "$ANTIGRAVITY_CONFIG_PATH" "$TEST_ROOT/expected"

CUMOB_TEST_MODE=fallback install
grep -Fq '"defaultModelId": "gemini-first-chat"' "$ANTIGRAVITY_CONFIG_PATH"
install
grep -Fq '"defaultModelId": "gemini-first-chat"' "$ANTIGRAVITY_CONFIG_PATH"

printf '%s\n' '{"gateway":{"url":"https://example.invalid"}}' > "$ANTIGRAVITY_CONFIG_PATH"
cp "$ANTIGRAVITY_CONFIG_PATH" "$TEST_ROOT/expected"
if install; then exit 1; fi
cmp "$ANTIGRAVITY_CONFIG_PATH" "$TEST_ROOT/expected"
install --replace-antigravity-gateway

printf '%s\n' '{invalid-json}' > "$ANTIGRAVITY_CONFIG_PATH"
cp "$ANTIGRAVITY_CONFIG_PATH" "$TEST_ROOT/expected"
if install; then exit 1; fi
cmp "$ANTIGRAVITY_CONFIG_PATH" "$TEST_ROOT/expected"
echo 'Antigravity Bash installer tests passed.'
