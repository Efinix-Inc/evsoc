#!/usr/bin/env bash
# SessionStart hook: keep .claude/skills and .agents/skills in step with the efx-agent-toolkit submodule.
# Uses the first Python 3 that really runs (the Windows Store "python" placeholder does not), else the
# toolkit's efx.cmd / efx.sh, which use Efinity's bundled Python. Never fails the session start.
repo="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}"
cd "$repo" || exit 0
tool=efx-agent-toolkit/tools/sync_skills.py
if [ ! -f "$tool" ]; then
  echo "SYNC SKIPPED: efx-agent-toolkit is empty; run: git submodule update --init"
  exit 0
fi
for py in python3 python py; do
  if command -v "$py" >/dev/null 2>&1 && "$py" -c "import sys; sys.exit(sys.version_info < (3, 6))" >/dev/null 2>&1; then
    "$py" "$tool" --write
    exit 0
  fi
done
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) efx-agent-toolkit/tools/efx.cmd sync_skills.py --write ;;
  *) bash efx-agent-toolkit/tools/efx.sh sync_skills.py --write ;;
esac
exit 0
