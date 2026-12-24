#!/usr/bin/env bash
# Exercise launcher routing without Nix, Docker or SSH.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/nix" "$tmp/scripts"
cp nix/run.sh "$tmp/nix/"
cd "$tmp"
printf 'echo "prepare $*"\n' > scripts/prepare.sh
printf 'echo "serve $*"\n' > start.sh
printf 'check_workers() { :; }\n' > scripts/nodes.sh
printf 'stage_image() { echo "$1 $4"; }\n' > nix/stage.sh
cat > scripts/config.sh <<'CONFIG'
IMAGE=rank PYTHON_IMAGE=helper
RANK_ARCHIVE=r HELPER_ARCHIVE=h RANK_ID=rid HELPER_ID=hid
CONFIG
echo rank > rid
echo helper > hid

check() {
  local expected=$1 vision=$2 placement=$3 actual
  shift 3
  actual=$(VISION=$vision VISION_ON_WORKER=$placement DRY_RUN=0 bash nix/run.sh "$@")
  [[ $actual == "rank 1
helper $expected
$1 ${2:-}" ]] || { echo "Unexpected routing for $* ($vision/$placement): $actual" >&2; exit 1; }
}

check 0 1 1 prepare
check 0 1 0 serve
check 1 1 auto serve
check 1 1 1 serve restart
check 0 0 1 serve
if bash nix/run.sh serve bogus 2>/dev/null; then exit 1; fi
