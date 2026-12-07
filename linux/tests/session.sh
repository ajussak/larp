#!/usr/bin/env bash
# Tests linux/session.sh's gamescope command and card budget (--print-command) and
# run.sh's LARP_CARD_BUDGET: no gamescope, Steam, Wine or GPU needed.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd -P)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAILS=0

check() {  # check <name> <expected> <actual>
  if [[ "$2" == "$3" ]]; then
    printf 'ok   %s\n' "$1"
  else
    printf 'FAIL %s: expected "%s", got "%s"\n' "$1" "$2" "$3"
    FAILS=$((FAILS + 1))
  fi
}

session() {  # session [NAME=value...] -- [session.sh arguments]: its --print-command output
  local -a vars=()
  while [[ $# -gt 0 && "$1" != -- ]]; do vars+=("$1"); shift; done
  shift
  env -i HOME="$WORK" PATH="$PATH" LARP_LINUX_CONFIG=/dev/null LARP_HOME="$WORK/home" "${vars[@]}" \
    "$REPO_ROOT/linux/session.sh" --print-command "$@"
}
line() {  # line <prefix>: the first line of stdin that starts with it, without it
  sed -n "s/^$1//p" | head -n 1
}

S="$REPO_ROOT/linux"
out="$(session --)"
check 'default command' "--backend drm --force-grab-cursor --force-composition -- $S/run.sh --no-tail" \
  "$(line 'gamescope ' <<< "$out")"
check 'no budget by default' '' "$(line 'LARP_CARD_BUDGET=' <<< "$out")"

out="$(session LARP_CARD_BUDGET=4800 --)"
check "desktop's budget kept when the session names none" 4800 "$(line 'LARP_CARD_BUDGET=' <<< "$out")"
out="$(session LARP_CARD_BUDGET=4800 LARP_SESSION_CARD_BUDGET=5600 --)"
check "session's budget wins" 5600 "$(line 'LARP_CARD_BUDGET=' <<< "$out")"
out="$(session LARP_CARD_BUDGET=4800 LARP_SESSION_CARD_BUDGET=none --)"
check 'none: no budget' '' "$(line 'LARP_CARD_BUDGET=' <<< "$out")"

out="$(session LARP_SESSION_SCANOUT=1 LARP_SESSION_WIDTH=2560 LARP_SESSION_HEIGHT=1440 LARP_SESSION_REFRESH=60 \
  'LARP_SESSION_GAMESCOPE=--adaptive-sync --hdr-enabled' -- /games/x.exe -- --console series-s)"
check 'settings and run.sh arguments' \
  "--backend drm --force-grab-cursor -W 2560 -H 1440 -r 60 --adaptive-sync --hdr-enabled -- $S/run.sh --no-tail /games/x.exe -- --console series-s" \
  "$(line 'gamescope ' <<< "$out")"

entry="$("$REPO_ROOT/linux/session.sh" --desktop-entry)"
check 'desktop entry runs session.sh' "Exec=$S/session.sh" "$(grep '^Exec=' <<< "$entry")"

# run.sh: LARP_CARD_BUDGET checked, and shown by --print-env.
mkdir -p "$WORK/game" "$WORK/proton/files/lib/wine/vkd3d-proton/x86_64-windows" "$WORK/repo/linux" \
  "$WORK/repo/target/x86_64-pc-windows-msvc/release"
: > "$WORK/game/game_scarlett_master.exe"
: > "$WORK/proton/proton"
: > "$WORK/repo/target/x86_64-pc-windows-msvc/release/larp.exe"
cp "$REPO_ROOT"/linux/*.sh "$WORK/repo/linux/"
print_env() {
  env -i HOME="$WORK" PATH="$PATH" LARP_LINUX_CONFIG=/dev/null LARP_HOME="$WORK/home" LARP_PRELOAD_THREADS=8 \
    PROTONPATH="$WORK/proton" "$@" "$WORK/repo/linux/run.sh" --print-env --gpu amd "$WORK/game" 2>&1
}
check 'run.sh: budget shown' 5600 "$(print_env LARP_CARD_BUDGET=5600 | sed -n 's/^LARP_CARD_BUDGET:[[:space:]]*//p')"
check 'run.sh: a budget not in MB refused' refused \
  "$(print_env LARP_CARD_BUDGET=5.6G >/dev/null && echo ran || echo refused)"

if [[ "$FAILS" -ne 0 ]]; then
  printf '%d failed\n' "$FAILS"
  exit 1
fi
printf 'all passed\n'
