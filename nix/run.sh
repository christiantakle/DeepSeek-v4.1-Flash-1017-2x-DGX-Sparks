#!/usr/bin/env bash
# Called from the flake with its two immutable image archives.
set -euo pipefail
action=$1
shift
case "$action:$#:${1:-}" in
  prepare:0:|serve:0:|serve:1:restart|stage:0:) ;;
  *) echo 'Usage: nix run .#prepare | nix run .#serve [-- restart] | nix run .#stage' >&2; exit 2 ;;
esac
source ./scripts/config.sh
source ./scripts/nodes.sh
source ./nix/stage.sh
check_workers
send_helper=0
if [[ $action != prepare && $VISION == 1 && $VISION_ON_WORKER != 0 ]]; then
  send_helper=1
fi
stage_image "$IMAGE" "$RANK_ARCHIVE" "$(<"$RANK_ID")" 1
stage_image "$PYTHON_IMAGE" "$HELPER_ARCHIVE" "$(<"$HELPER_ID")" "$send_helper"
case "$action" in
  prepare) [[ ${DRY_RUN:-0} == 1 ]] || exec bash ./scripts/prepare.sh ;;
  serve) exec bash ./start.sh "$@" ;;
  stage) printf 'Serving %s on both nodes. Python %s on head (worker=%s).\n' "$IMAGE" "$PYTHON_IMAGE" "$send_helper" ;;
esac
