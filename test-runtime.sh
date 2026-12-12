#!/usr/bin/env bash
# Requires three local SIFs built with partitionRuntime, the locked renv
# bootstrap and digest baked into both compatible images. Run on Linux.
set -euo pipefail
if (( $# != 4 )); then
    echo "Usage: bash test-runtime.sh IMAGE COMPATIBLE INCOMPATIBLE LOCKFILE" >&2
    exit 1
fi
wrapper=$(realpath "$(dirname "$0")/apptainermjr")
first=$(realpath "$1")
second=$(realpath "$2")
other=$(realpath "$3")
work=$(mktemp -d)
trap 'chmod -R u+w "$work" && rm -rf -- "$work"' EXIT
mkdir -m 700 "$work/runtime" "$work/project" "$work/second"
cp "$4" "$work/project/renv.lock"
cp "$4" "$work/second/renv.lock"
cd "$work/project"
sha256sum renv.lock > "$work/lock.sha"
sha256sum "$first" "$second" "$other" > "$work/images.sha"
export RENVVV_PROVIDER_PROFILE=none
export APPTAINERENV_http_proxy=http://127.0.0.1:9 APPTAINERENV_https_proxy=http://127.0.0.1:9
export APPTAINERENV_RENV_CONFIG_REPOS_OVERRIDE=file:///offline
run() {
    local image=$1
    shift
    "$wrapper" run -q -d "$(dirname "$image")" -f "$(basename "$image")" --renv-runtime "$work/runtime" -- "$@"
}
check='
    link <- file.path(.libPaths()[1L], "digest")
    stopifnot(nzchar(Sys.readlink(link)), startsWith(normalizePath(link), "/renv/cache/"),
              nchar(digest::digest("warm")) == 32L,
              packageVersion("digest") == renv::lockfile_read("renv.lock")$Packages$digest$Version,
              startsWith(.libPaths()[1L], "/renv/runtime/library/"),
              startsWith(renv::paths$cache()[1L], "/renv/runtime/cache/"))
    cat("RUNTIME:", .libPaths()[1L], normalizePath(link), "\n")
'
restore_and_check() {
    # Keep R startup messages separate from the two paths under test.
    run "$1" bash -ec 'renv-cache-restore "$1" >&2; Rscript -e "$2"' _ "$2" "$check" |
        grep '^RUNTIME:' > "$work/actual"
}
for image in "$first" "$first" "$second"; do
    time restore_and_check "$image" --development
    if [[ ! -f "$work/expected" ]]; then cp "$work/actual" "$work/expected"; fi
    cmp "$work/expected" "$work/actual"
    sha256sum -c "$work/lock.sha"
done
RENVVV_BINARY_POLICY=exact run "$second" renv-cache-restore --development
sha256sum -c "$work/lock.sha"
layout='cat(Sys.getenv("RENV_PATHS_CACHE"), Sys.getenv("RENV_PATHS_LIBRARY_ROOT"))'
[[ $(run "$first" Rscript --no-init-file -e "$layout") != "$(run "$other" Rscript --no-init-file -e "$layout")" ]]
run "$other" Rscript --no-init-file -e 'stopifnot(!file.exists(file.path(renv::paths$library(), "digest")))'
cd "$work/second"
restore_and_check "$first" --restore
[[ $(cut -d" " -f2 "$work/expected") != "$(cut -d" " -f2 "$work/actual")" ]]
[[ $(cut -d" " -f3 "$work/expected") == "$(cut -d" " -f3 "$work/actual")" ]]
sha256sum -c "$work/lock.sha"
sha256sum -c "$work/images.sha"
