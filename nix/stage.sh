# Compare the same fields on both Docker storage drivers. Image IDs can differ.
matches_archive() {
  local tag=$1 digest=$2 actual
  shift 2
  actual=$("$@" docker image inspect "$tag" 2>/dev/null | "$IMAGE_IDENTITY") || return 1
  [[ $actual == "$digest" ]]
}

stage_image() {
  local tag=$1 archive=$2 digest=$3 on_worker=$4
  [[ ${DRY_RUN:-0} != 1 ]] || return 0
  if ! matches_archive "$tag" "$digest"; then
    docker load < "$archive"
    matches_archive "$tag" "$digest" || die "unexpected image after loading $tag on the head"
  fi
  if [[ $on_worker == 1 ]] && ! matches_archive "$tag" "$digest" worker 1; then
    worker 1 docker load < "$archive"
    matches_archive "$tag" "$digest" worker 1 || die "unexpected image after loading $tag on the worker"
  fi
}
