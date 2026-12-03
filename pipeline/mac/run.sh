#!/bin/sh
# Pulls registrations from the official VAHAN dashboard and pushes them to GitHub.
# The launch agent runs this at 08:00 and 20:30 and every hour as a catch-up, and this script does nothing if a pull
# succeeded in the last 11 hours. Safe to run by hand; `run.sh --force` ignores that check.
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:$HOME/miniforge3/bin:/opt/homebrew/bin:/usr/local/bin"
REPO="${VAHAN_REPO:-$HOME/vahan-nse-tracker}"
LOG="$HOME/Library/Logs/vahan-nse-tracker.log"
STAMP="$HOME/.vahan-nse-tracker-last-ok"
mkdir -p "$HOME/Library/Logs"

if [ "$1" != "--force" ] && [ -f "$STAMP" ]; then
  age=$(( $(date +%s) - $(stat -f %m "$STAMP") ))
  [ "$age" -lt 39600 ] && exit 0
fi

{
  echo "=== $(date '+%Y-%m-%d %H:%M:%S')"
  # a Mac that has just woken may not have a network yet: wait up to 5 minutes
  i=0
  until curl -sS -m 8 -o /dev/null https://github.com 2>/dev/null; do
    i=$((i + 1))
    if [ "$i" -ge 20 ]; then echo "no network after 5 minutes; will retry at the next hourly check"; exit 1; fi
    sleep 15
  done
  cd "$REPO" || { echo "repo not found at $REPO"; exit 1; }
  git pull -q --rebase || { echo "git pull failed"; exit 1; }
  ok=0
  for attempt in 1 2 3; do
    if /usr/bin/python3 pipeline/refresh.py portal && /usr/bin/python3 pipeline/refresh.py publish --only registrations; then ok=1; break; fi
    echo "portal pull failed (attempt $attempt)"; sleep 60
  done
  if [ "$ok" -ne 1 ]; then echo "portal unreachable; leaving the previous data in place"; exit 1; fi
  git add data/registrations.json data/status.json pipeline/data/registrations.json
  if git diff --cached --quiet; then
    echo "no change"
  else
    git commit -q -m "Registrations from VAHAN $(date -u '+%Y-%m-%d %H:%M') UTC"
    git push -q || { git pull -q --rebase && git push -q; } || { echo "git push failed"; exit 1; }
    echo "pushed"
  fi
  touch "$STAMP"
} >> "$LOG" 2>&1
