#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work/test home" PATH="$work:$PATH" USER=
export APPTAINER_CACHE_DIR="$HOME/legacy cache" APPTAINER_CACHEDIR="$HOME/native"
unset APPTAINER_SIF_DIR GITHUB_USER GH_TOKEN GITHUB_TOKEN GITHUB_PAT APPTAINER_DOCKER_USERNAME APPTAINER_DOCKER_PASSWORD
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
