#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work/test home" PATH="$work:$PATH" USER=
export APPTAINER_CACHE_DIR="$HOME/legacy cache" APPTAINER_CACHEDIR="$HOME/native"
unset APPTAINER_SIF_DIR GITHUB_USER GH_TOKEN GITHUB_TOKEN GITHUB_PAT APPTAINER_DOCKER_USERNAME APPTAINER_DOCKER_PASSWORD
unset R_PACKAGES_MODE APPTAINERENV_R_PACKAGES_MODE SINGULARITYENV_R_PACKAGES_MODE
unset RENV_CACHE_RUNTIME APPTAINERENV_RENV_CACHE_RUNTIME LABEL_KEY LABEL_VALUE PROBE_STATUS MOUNTS
unset CI RENVVV_BINARY_POLICY RENVVV_PROVIDER_PROFILE RENVVV_PROVIDER_URLS
unset APPTAINERENV_{CI,RENVVV_BINARY_POLICY,RENVVV_PROVIDER_PROFILE,RENVVV_PROVIDER_URLS}
mkdir -p "$HOME/Project"
ln -s "$PWD/apptainermjr" "$work/apptainermjr"
for command in pull path run exists rscript; do
    ln -s "$PWD/apptainermjr" "$work/apptainer-$command"
done
cd "$HOME/Project"
cat > "$work/apptainer" <<'FAKE'
#!/usr/bin/env bash
set -eu
if [[ $1 == sif ]]; then
    case $2 in
        list) echo '1 | JSON.Generic'; echo '2 | JSON.Generic' ;;
        info) if [[ $3 == 1 ]]; then echo 'Name: oci-config.json'; else echo 'Name: inspect-metadata.json'; fi ;;
        dump)
            [[ $3 == 2 ]]
            printf '{"data":{"attributes":{"labels":{"%s":%s}}}}\n' \
                "${LABEL_KEY-io.github.miguelrodo.r-packages}" "${LABEL_VALUE-\"0\"}" ;;
    esac
    exit 0
fi
# Check the actual environment of both the mount probe and the launch.
case ${CHECK_ORIGIN:-} in
    filtered)
        for key in R_LIBS R_PROFILE RENV_PATHS_ROOT RENV_PATHS_LIBRARY_ROOT RENV_PATHS_SANDBOX RENV_PATHS_CACHE; do
            [[ ! -v $key && ! -v R_PACKAGES_AUTO_$key ]]
        done
        [[ $APPTAINERENV_RENV_PATHS_ROOT == /explicit ]]
        ;;
    preserved)
        [[ $R_LIBS == /host && $R_PACKAGES_AUTO_R_LIBS == /host ]]
        ;;
    custom)
        [[ $R_LIBS == /host && $R_PROFILE == "" && ! -v R_PACKAGES_AUTO_R_PROFILE ]]
        [[ $RENV_PATHS_CACHE == /first:/second && ! -v R_PACKAGES_AUTO_RENV_PATHS_CACHE ]]
        [[ ! -v RENV_PATHS_SANDBOX && ! -v R_PACKAGES_AUTO_RENV_PATHS_SANDBOX ]]
        [[ $R_LIBS_USER == /explicit && $R_PACKAGES_AUTO_R_LIBS_USER == /explicit ]]
        ;;
esac
if [[ $1 == exec && ${3:-} == /bin/sh && ${4:-} == -s ]]; then
    cat >/dev/null
    printf '%s\n' "${MOUNTS-inspected}"
    exit "${PROBE_STATUS-0}"
fi
printf '%s\n' "$@" >> "$HOME/args"
if [[ $1 == build ]]; then
    if [[ ${CHECK_AUTH:-} ]]; then
        [[ $APPTAINER_DOCKER_USERNAME == tester && $APPTAINER_DOCKER_PASSWORD == fake-token ]]
    fi
    [[ $APPTAINER_CACHEDIR == "$HOME/native" ]]
    echo "$3" > "$2"
    [[ $3 != *missing:* ]] || exit 17
    echo 'native build'
else
    if [[ ${CHECK_POLICY:-} ]]; then
        [[ $APPTAINERENV_RENVVV_BINARY_POLICY == exact ]]
        [[ $APPTAINERENV_RENVVV_PROVIDER_PROFILE == custom ]]
        [[ $APPTAINERENV_RENVVV_PROVIDER_URLS == 'https://first.invalid,https://second.invalid/$value' ]]
        [[ $APPTAINERENV_CI == true && ! -v APPTAINERENV_GH_TOKEN ]]
        [[ $5 == --no-eval && $7 == renv-cache-restore && $8 == --development ]]
    fi
    echo 'native run'
fi
exit "${RESULT:-0}"
FAKE
cat > "$work/curl" <<'FAKE'
#!/usr/bin/env bash
set -eu
[[ $* != *fake-token* ]]
read -r header
[[ $header == 'Authorization: Bearer fake-token' ]]
echo '{"login":"tester"}'
FAKE
chmod +x "$work/apptainer" "$work/curl"

expect_status() {
    local want=$1 actual=0
    shift
    "$@" > "$HOME/out" 2>&1 || actual=$?
    if [[ $actual != "$want" ]]; then
        echo "Expected $want, got $actual for $1" >&2
        exit 1
    fi
}

expect_status 1 apptainermjr pull -o
expect_status 1 apptainer-path -f
expect_status 1 apptainer-rscript -q
expect_status 1 apptainer-exists -q
apptainermjr pull -o Org
[[ $(apptainer-path) == "$APPTAINER_CACHE_DIR/project.sif" ]]
[[ $(cat "$(apptainer-path)") == docker://ghcr.io/org/project:latest ]]
expect_status 1 apptainer-pull -o Org
expect_status 17 apptainer-pull -F -o Org -i missing,other
[[ $(cat "$(apptainer-path)") == docker://ghcr.io/org/project:latest ]]
if grep -q 'Successfully' "$HOME/out"; then exit 1; fi
[[ ! -d $APPTAINER_CACHEDIR ]]

git init -q -b 'Feature/Fix.1'
git -c user.name=Test -c user.email=test@example.org commit --allow-empty -qm init
git remote add origin git@github.com:MyOrg/Project.git
export APPTAINER_SIF_DIR="$HOME/new images"
apptainer-pull
sif="$APPTAINER_SIF_DIR/project-feature_fix_1.sif"
[[ $(apptainermjr path) == "$sif" ]]
[[ $(cat "$sif") == docker://ghcr.io/myorg/project-feature_fix_1:latest ]]
mv "$sif" "$APPTAINER_CACHE_DIR/project-Feature_Fix.1.sif"
[[ $(apptainer-path) == "$APPTAINER_CACHE_DIR/project-Feature_Fix.1.sif" ]]
expect_status 1 apptainer-path -d "$APPTAINER_SIF_DIR"
git checkout -q --detach
apptainer-pull -R docker -u library -i missing,alpine -t v1
[[ $(cat "$(apptainer-path)") == docker://docker.io/library/alpine:v1 ]]

dir="$HOME/other images"
opts=(-d "$dir" -f 'image one')
target="$dir/image one.sif"
CHECK_AUTH=1 expect_status 0 bash -x "$work/apptainer-pull" -D -u tester -p fake-token "${opts[@]}"
grep -q 'native build' "$HOME/out"
if grep -q fake-token "$HOME/out" "$HOME/args"; then exit 1; fi
git remote remove origin
CHECK_AUTH=1 GH_TOKEN=fake-token expect_status 0 bash -x "$work/apptainermjr" pull -D -F "${opts[@]}"
if grep -q fake-token "$HOME/out" "$HOME/args"; then exit 1; fi
[[ $(cat "$target") == docker://ghcr.io/tester/project:latest ]]
apptainer-exists -q "${opts[@]}"
[[ $(apptainer-path --directory "$dir" --file 'image one.sif') == "$target" ]]

: > "$HOME/args"
RESULT=42 expect_status 42 apptainer-run -q "${opts[@]}" -- python 'a b' '' '*'
[[ $(cat "$HOME/out") == 'native run' ]]
apptainer-rscript -q "${opts[@]}" 'print("a b")'
apptainermjr run -q "${opts[@]}"
diff -u "$HOME/args" - <<ARGS
exec
$target
python
a b

*
exec
$target
Rscript
-e
print("a b")
shell
$target
ARGS

runtime="$HOME/private runtime"
mkdir -m 700 "$runtime"
: > "$HOME/args"
apptainermjr run -q "${opts[@]}" --renv-runtime "$runtime" -- renv-cache-restore --restore
apptainer-rscript -q "${opts[@]}" --renv-runtime "$runtime" -- 'print(.libPaths())'
apptainer-run -q "${opts[@]}" --renv-runtime "$runtime"
diff -u "$HOME/args" - <<ARGS
exec
--cleanenv
--bind
$runtime:/renv/runtime
$target
renv-cache-restore
--restore
exec
--cleanenv
--bind
$runtime:/renv/runtime
$target
Rscript
-e
print(.libPaths())
shell
--cleanenv
--bind
$runtime:/renv/runtime
$target
ARGS

: > "$HOME/args"
# shellcheck disable=SC2016 # The URL contains a literal dollar sign.
CHECK_POLICY=true CI=true GH_TOKEN=fake-token RENVVV_BINARY_POLICY=exact_or_newer \
    APPTAINERENV_RENVVV_BINARY_POLICY=exact RENVVV_PROVIDER_PROFILE=custom \
    RENVVV_PROVIDER_URLS='https://first.invalid,https://second.invalid/$value' \
    apptainer-run "${opts[@]}" --renv-runtime "$runtime" -- renv-cache-restore --development
: > "$HOME/args"
mkdir -m 700 relative "$runtime,extra" "$runtime:extra" "$runtime/child"
ln -s "$runtime" "$HOME/link"
expect_status 1 apptainermjr run --renv-runtime
expect_status 1 apptainer-path --renv-runtime "$runtime"
for invalid in relative "$HOME/missing" "$target" "$runtime,extra" "$runtime:extra" "$HOME/link/" "$HOME/link/child"; do
    expect_status 1 apptainer-run "${opts[@]}" --renv-runtime "$invalid"
done
for mode in 755 500; do
    chmod "$mode" "$runtime"
    expect_status 1 apptainer-rscript "${opts[@]}" --renv-runtime "$runtime" -- '1'
    [[ $(stat -c %a "$runtime") == "$mode" ]]
done
chmod 700 "$runtime"
[[ ! -s $HOME/args ]]

# Only exact string-valued labels opt in. A valid label on an unrelated
# descriptor must not trigger a bind.
export SCRATCH="$work/scratch with spaces"
mkdir -m 700 "$SCRATCH"
# shellcheck disable=SC2089,SC2090 # Literal JSON values for the mocked SIF descriptor.
for LABEL_VALUE in '"2"' '1' 'null' '"1x"' 'bad-json'; do
    export LABEL_VALUE
    expect_status 0 apptainer-run "${opts[@]}" -- true
done
export LABEL_VALUE='"1"'
LABEL_KEY=io.github.miguelrodo.r-packages.extra expect_status 0 apptainer-run "${opts[@]}" -- true
for key in R_PACKAGES_MODE APPTAINERENV_R_PACKAGES_MODE SINGULARITYENV_R_PACKAGES_MODE; do
    expect_status 0 env "$key=off" PROBE_STATUS=1 apptainer-run "${opts[@]}" -- true
done
RENV_CACHE_RUNTIME=/manual PROBE_STATUS=1 expect_status 0 apptainer-run "${opts[@]}" -- true
PROBE_STATUS=1 expect_status 0 apptainer-run "${opts[@]}" --renv-runtime "$runtime" -- true
PROBE_STATUS=1 expect_status 1 apptainer-run "${opts[@]}" -- true
MOUNTS=$'/r-packages rw,relatime\nusable\ninspected' expect_status 0 apptainer-run "${opts[@]}" -- true
MOUNTS=$'/r-packages ro,relatime\ninspected' expect_status 1 apptainer-run "${opts[@]}" -- true
MOUNTS=$'/r-packages/subdir rw,relatime\ninspected' expect_status 1 apptainer-run "${opts[@]}" -- true
[[ ! -e $SCRATCH/.r-packages ]]

: > "$HOME/args"
apptainer-run -q "${opts[@]}"
RESULT=17 expect_status 17 apptainermjr run "${opts[@]}" -- true
apptainer-rscript -q "${opts[@]}" -- 'print(1)'
packages=$SCRATCH/.r-packages
[[ -d $packages && $(stat -c %a "$packages") == 700 ]]
diff -u "$HOME/args" - <<ARGS
shell
--bind
$packages:/r-packages
$target
exec
--bind
$packages:/r-packages
$target
true
exec
--bind
$packages:/r-packages
$target
Rscript
-e
print(1)
ARGS

# Exercise the common shell, exec and Rscript paths without changing the host.
(
    for key in R_LIBS R_PROFILE RENV_PATHS_ROOT RENV_PATHS_LIBRARY_ROOT RENV_PATHS_SANDBOX RENV_PATHS_CACHE; do
        export "$key=/host" "R_PACKAGES_AUTO_$key=/host"
    done
    export APPTAINERENV_RENV_PATHS_ROOT=/explicit CHECK_ORIGIN=filtered
    expect_status 0 apptainer-run "${opts[@]}"
    RESULT=17 expect_status 17 apptainermjr run "${opts[@]}" -- echo "one argument"
    MOUNTS=$'/r-packages rw,relatime\nusable\ninspected' \
        expect_status 0 apptainer-rscript "${opts[@]}" -- 'print(.libPaths())'
    [[ $R_LIBS == /host && $R_PACKAGES_AUTO_R_LIBS == /host ]]

    export CHECK_ORIGIN=preserved
    LABEL_VALUE='"2"' expect_status 0 apptainer-run "${opts[@]}" -- true
    LABEL_KEY=unrelated expect_status 0 apptainer-run "${opts[@]}" -- true
    R_PACKAGES_MODE=off expect_status 0 apptainer-run "${opts[@]}" -- true
    expect_status 0 apptainer-run "${opts[@]}" --renv-runtime "$runtime" -- true

    export CHECK_ORIGIN=custom R_PROFILE="" RENV_PATHS_CACHE=/first:/second
    export R_LIBS_USER=/explicit R_PACKAGES_AUTO_R_LIBS_USER=/explicit
    unset RENV_PATHS_SANDBOX
    expect_status 0 env -u R_PACKAGES_AUTO_R_LIBS apptainermjr rscript "${opts[@]}" -- 'print(1)'
)

# Avoid any real site scratch during negative tests.
printf '#!/bin/sh\necho nonexistent-uid-%s\n' "$$" > "$work/id"
chmod +x "$work/id"
chmod 755 "$packages"
expect_status 1 apptainer-run "${opts[@]}" -- true
[[ $(stat -c %a "$packages") == 755 ]]
rmdir "$packages"
chmod 777 "$SCRATCH"
expect_status 1 apptainer-run "${opts[@]}" -- true
[[ ! -e $packages ]]
chmod 700 "$SCRATCH"
ln -s "$runtime" "$packages"
expect_status 1 apptainer-run "${opts[@]}" -- true
[[ -L $packages && ! -e $HOME/.r-packages ]]
