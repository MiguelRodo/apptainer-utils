# apptainermjr

Find and run project SIF images on Linux, including HPC systems and WSL with
native Apptainer available. The wrapper requires Bash 4.4+ and GNU coreutils.
Git enables branch and remote detection. Only building and running require
Apptainer on PATH.

## Usage

```bash
apptainermjr pull -o my-org
apptainermjr path
apptainermjr exists -q
apptainermjr run -- python 'analysis script.py' 'input file.csv'
apptainermjr rscript -- 'print("hello world")'
apptainermjr pull -R docker -o library -i alpine -t latest -d "$HOME/my images" -f alpine
apptainermjr run -d "$HOME/my images" -f alpine
```

The installed names `apptainer-pull`, `apptainer-path`, `apptainer-exists`,
`apptainer-run` and `apptainer-rscript` accept the same options as the matching
subcommand. Use `apptainermjr --help` for all flags. Both lookup commands
return 1 if missing. Run opens a shell without a command. Rscript joins the
expression arguments with spaces and invokes `Rscript -e`. Quiet mode suppresses
wrapper messages and preserves native output and exit status.

## Automatic R package storage

With [apptainermjr 0.5.0](https://github.com/MiguelRodo/apptainermjr/releases/tag/v0.5.0)
or later, use a trusted, opted-in image from the project directory on
the compute node. Use the SIF name in your search path.

```bash
apptainer-run -f image
apptainer-rscript -f image -- 'print(.libPaths())'
```

The label enables storage only. Check the library paths in a fresh process
and use the project's own restore procedure. For a project with a lockfile
and its pinned renv available in the SIF, run an exact restore from the project root.

```bash
apptainer-rscript -f image -- 'renv::restore(prompt = FALSE)'
```

Keep the same image and scratch path during analysis. For images providing
`renv-cache-restore`, see [the private runtime workflow](#use-a-private-renv-runtime).

Only the exact SIF label `io.github.miguelrodo.r-packages=1` opts in.
The launcher reads SIF metadata using Apptainer and either Python 3 or
`jq`. Missing or unreadable metadata, other label versions and systems
without either parser retain ordinary launch behavior. Check your image
with `apptainer inspect --labels image.sif`. No setupmjr installation,
profile edits or additional project configuration are required.

The launcher checks the effective mounts in a short container invocation
before starting your command. This includes site mounts, `APPTAINER_BIND`,
`APPTAINER_BINDPATH` and `APPTAINER_MOUNT`. Existing writable mounts win.
A conflicting or read-only mount fails with a diagnostic. The probe
requires `/bin/sh`, `awk` and `/proc/self/mountinfo` in the image. On
systems that unpack a SIF at every launch this adds a second extraction.

Otherwise, the launcher tries `$SCRATCH` and then an existing
`/scratch/$(id -un)`. The parent must be an absolute writable directory you
own without group or world write access. It creates or reuses a private
`.r-packages` directory (mode 700, owned by you, no symlink) and binds it at
`/r-packages`. Keep scientific results and lockfiles elsewhere because sites
may purge scratch. There is no automatic fallback to home or temporary files.

The image chooses the R library and renv paths. The launcher preserves
explicit R settings, including ordered cache lists, and leaves the baked
`/renv/cache` visible. The legacy `--renv-runtime` option and an explicit
`RENV_CACHE_RUNTIME` skip automatic binding. Set `R_PACKAGES_MODE=off` to
disable it for a launch. To choose a different private location, use a
manual bind with Apptainer directly.

```bash
mkdir -m 700 /path/to/writable-dir
apptainer shell --bind /path/to/writable-dir:/r-packages image.sif
```

Image maintainers should add `LABEL io.github.miguelrodo.r-packages="1"`
only when the image provides the mount point and compatible package paths.
Check the label after SIF conversion. Use separate private storage for
incompatible system libraries.

### Host defaults and explicit overrides

For sites that set native R defaults, the launcher can distinguish an automatic
value from an explicit override using `R_PACKAGES_AUTO_<variable>`. This support
was added after 0.5.0. No markers are needed for a clean setup. The current
setupmjr scratch snippet leaves R settings alone at login.

Mark a value **only when assigning it**. For example, in a site snippet
where `scratch` already names a verified writable directory, use

```sh
if [ -z "${RENV_PATHS_CACHE+x}" ]; then
    export RENV_PATHS_CACHE="$scratch/renv/cache"
    export R_PACKAGES_AUTO_RENV_PATHS_CACHE="$RENV_PATHS_CACHE"
fi
```

The same convention covers `R_LIBS`, `R_PROFILE`, `RENV_PATHS_ROOT`,
`RENV_PATHS_LIBRARY_ROOT` and `RENV_PATHS_SANDBOX`. Update the original
assignment and start a fresh login. Never mark existing values by comparing
paths. An explicitly empty setting counts as set.

Only for the exact version 1 label, the launch process removes these markers
and omits settings still equal to their marked values. This also works with
a writable explicit bind. Changed values, unmarked settings, cache order
and `APPTAINERENV_*` overrides survive. Native R, unlabelled images,
`R_PACKAGES_MODE=off` and `--renv-runtime` retain their existing behaviour.

Reassigning the identical value leaves no detectable change. To explicitly
keep it, remove the marker for that command.

```bash
env -u R_PACKAGES_AUTO_RENV_PATHS_CACHE apptainer-run -f image
```

## Use a private renv runtime

For a SIF with a baked cache at `/renv/cache`, choose persistent scratch storage
and use a separate directory for each incompatible image. Create it once and
reuse it for both restore and analysis.

```bash
runtime="${SCRATCH:?Set SCRATCH to your absolute scratch directory}/renv/my-project-r46"
(umask 077 && mkdir -p -- "$runtime")
apptainermjr run --renv-runtime "$runtime" -- renv-cache-restore --restore
apptainermjr rscript --renv-runtime "$runtime" -- 'print(.libPaths())'
apptainermjr run --renv-runtime "$runtime"  # interactive shell
```

`--renv-runtime` adds `--cleanenv --bind DIR:/renv/runtime` for that invocation.
It leaves the baked cache visible. Mounted home and project startup files can
still affect R. Without the option, the wrapper preserves the usual environment and
adds only the automatic bind for opted-in images described above.

Supply an existing writable directory you own with mode 700. Use its absolute
canonical path without symlinks, commas, colons or control characters. Spaces
are fine. The wrapper leaves existing permissions unchanged.

### Development and reproducible restores

With [renv-cache](https://github.com/MiguelRodo/DevContainerFeatures/tree/main/src/renv-cache) 1.19.0
or later, request development startup explicitly. Keep the same scratch path
for compatible images. On a new runtime, build the image with
`partitionRuntime: true` to separate the writable cache and project libraries
by Linux distribution and version, R platform and series, and Bioconductor
release. Older images need separate directories for incompatible builds. Use
a separate runtime if system libraries or compiler ABIs differ within one
partition. The project path and renv profile distinguish project libraries.

```bash
apptainermjr run --renv-runtime "$runtime" -- renv-cache-restore --development
RENVVV_BINARY_POLICY=exact apptainermjr run --renv-runtime "$runtime" -- renv-cache-restore --development
apptainermjr run --renv-runtime "$runtime" -- renv-cache-restore --restore
```

Development requests `exact_or_newer`. CI and explicit `--restore` stay
exact. The Feature falls back to exact on older renvvv releases. Check the
reported deviations and failures. Development exits 0 for verified usable upgrades
while reporting deviations. Incomplete restores and deviations in exact
mode exit 2. Keep the lockfile unchanged for archival runs.
Warm offline reuse requires the pinned renv bootstrap, all packages and
system libraries. A link into the SIF needs that same baked cache path in
the next image. Run restore again to repair missing dependencies.

To disable optional repositories, export `RENVVV_PROVIDER_PROFILE=none`.
To replace them, export `RENVVV_PROVIDER_PROFILE=custom` and
`RENVVV_PROVIDER_URLS=https://example.org/repo` before launching. Multiple
URLs are comma-separated. These profiles require a provider-aware renvvv.
The wrapper forwards these two settings, `RENVVV_BINARY_POLICY` and `CI`
through `--cleanenv` only with `--renv-runtime`. Explicit
`APPTAINERENV_*` overrides win. Forwarding needs Apptainer with `--no-eval`.
Never put credentials in provider URLs.

See [renvvv](https://miguelrodo.github.io/renvvv/) for policy details and
[the optional SATVI catalogue](https://github.com/SATVILab/r-binaries)
for availability.

## Migration from setupmjr scripts

* Use `-d` to select a single SIF directory. Otherwise pulls write to
  `APPTAINER_SIF_DIR`, then legacy `APPTAINER_CACHE_DIR`, then
  `/scratch/$USER/.local/share/apptainer/sif` if the scratch root exists,
  otherwise `~/.local/share/apptainer/sif`. Lookup checks those locations
  in order for each filename, including the old scratch `.cache/apptainer`
  before home. Native `APPTAINER_CACHEDIR` controls Apptainer's internal cache.
* The project name is the lowercased current directory name. Pull tries
  `project-branch` then `project`, using only `project` outside Git or on a
  detached HEAD. New branch names are lowercase with dots and slashes replaced
  by underscores. Lookup also accepts the previous case and dots with slashes
  replaced by underscores. It checks the current branch, main, master, other
  local branches, then `project.sif`. Use `-f` for an exact filename.
* As before, custom images use `project.sif` unless they match the current
  project and branch or you specify `-f`. A build must produce a nonempty file
  before installation. Use `-F` to replace an existing file. If that refresh
  fails, the old file stays in place and the command returns the failure
  without switching images.
* Supply the namespace with `-o`. Otherwise the wrapper tries `-u`, then for
  GHCR the GitHub origin, `GITHUB_USER` or a GitHub API lookup using a token
  and curl. Specify `-u` or `GITHUB_USER` for private GHCR images. Tokens are
  read from `GH_TOKEN`, `GITHUB_TOKEN` or `GITHUB_PAT` in that order.
  Existing [Apptainer registry credentials](https://apptainer.org/docs/user/latest/docker_and_oci.html)
  work directly. The wrapper passes supplied credentials through
  `APPTAINER_DOCKER_USERNAME` and `APPTAINER_DOCKER_PASSWORD` for the build
  without saving a login. Avoid the legacy `-p` flag because the invoking
  shell's history, tracing or process list can expose command arguments.

Run `./test.sh` locally with Git. Tests use a temporary home and fake Apptainer.

## Install or upgrade

From v0.2.0 the executable is `apptainermjr`. Replace calls to `apptainer-utils` with
`apptainermjr`. The older hyphenated helper names still work. If you installed
v0.1.0, use setupmjr to migrate its links or review and move them aside before
following the direct installation steps. Remove the old `apptainer-utils` link only
if you recognise it as your own previous installation.

On Linux (including WSL), use Bash and GNU coreutils. Check `setupmjr --help` first.
If your build lists `--apptainermjr`, run `setupmjr install --apptainermjr`.
For a direct
installation without sudo, run this from a login node with GitHub access.
Use the same steps with a newer release tag to upgrade.

```bash
(
  set -eu
  bin="$HOME/.local/bin"
  mkdir -p "$bin"
  stage=$(mktemp -d "$bin/.apptainermjr.XXXXXXXX")
  trap 'rm -rf "$stage"' EXIT
  cd "$stage"
  url=https://github.com/MiguelRodo/apptainermjr/releases/download/v0.4.0
  for file in apptainermjr checksums.txt; do
    curl -fsSL "$url/$file" -o "$file"
  done
  sha256sum --check --strict checksums.txt
  target=.apptainermjr-$(sha256sum apptainermjr | cut -d' ' -f1)
  for cmd in apptainermjr apptainer-pull apptainer-path apptainer-exists apptainer-run apptainer-rscript; do
    if [[ -e "$bin/$cmd" || -L "$bin/$cmd" ]]; then
      link=$(readlink "$bin/$cmd" || true)
      if [[ $cmd == apptainermjr && $link =~ ^\.apptainermjr-[a-f0-9]{64}$ ]] ||
         [[ $cmd != apptainermjr && $link == apptainermjr ]]; then
        continue
      fi
      echo "Review existing $bin/$cmd before installing" >&2
      exit 1
    fi
  done
  chmod 755 apptainermjr
  if [[ -e "$bin/$target" || -L "$bin/$target" ]]; then
    [[ -f "$bin/$target" && ! -L "$bin/$target" && -x "$bin/$target" ]] || exit 1
    cmp apptainermjr "$bin/$target"
    rm apptainermjr
  else
    ln -T apptainermjr "$bin/$target"
    rm apptainermjr
  fi
  ln -s "$target" apptainermjr
  mv -T apptainermjr "$bin/apptainermjr"
  for cmd in apptainer-pull apptainer-path apptainer-exists apptainer-run apptainer-rscript; do
    [[ -L "$bin/$cmd" ]] || ln -s apptainermjr "$bin/$cmd"
  done
)
export PATH="$HOME/.local/bin:$PATH"
```

The executable is a single architecture-independent Bash file. Old versions
remain under their hidden digest names. Use setupmjr to migrate unmodified
legacy scripts or move existing files aside after reviewing them.

## Maintainers

Run `bash test.sh` with the bundled fake commands. To publish a changed
executable, run **Test and release** on `main` from GitHub Actions. Enter the
next patch, minor or major version as `X.Y.Z`. After tests pass, the workflow
publishes `apptainermjr` and `checksums.txt` together under `vX.Y.Z`.
Pushes and pull requests only run tests.

### Offline SIF regression

Run `bash test-runtime.sh a.sif b.sif c.sif /path/to/renv.lock` from this
checkout with a private executable scratch directory as `TMPDIR`. The first
two images should have the same runtime partition, a baked renv bootstrap
and compiled digest package matching the test lock. Use a different R,
Linux or Bioconductor release for the third partition. The test restricts
repository access, verifies namespace loading, compares link targets across
restarts, checks project isolation and verifies image and lockfile hashes.
