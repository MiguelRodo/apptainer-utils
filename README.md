# apptainer-utils

Find and run project SIF images on Linux, including HPC systems and WSL with
native Apptainer available. The wrapper requires Bash 4.4+ and GNU coreutils.
Git enables branch and remote detection. Only building and running require
Apptainer on PATH.

## Usage

```bash
apptainer-utils pull -o my-org
apptainer-utils path
apptainer-utils exists -q
apptainer-utils run -- python 'analysis script.py' 'input file.csv'
apptainer-utils rscript -- 'print("hello world")'
apptainer-utils pull -R docker -o library -i alpine -t latest -d "$HOME/my images" -f alpine
apptainer-utils run -d "$HOME/my images" -f alpine
```

The installed names `apptainer-pull`, `apptainer-path`, `apptainer-exists`,
`apptainer-run` and `apptainer-rscript` accept the same options as the matching
subcommand. Use `apptainer-utils --help` for all flags. Both lookup commands
return 1 if missing. Run opens a shell without a command. Rscript joins the
expression arguments with spaces and invokes `Rscript -e`. Quiet mode suppresses
wrapper messages and preserves native output and exit status.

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

On Linux (including WSL), use Bash and GNU coreutils. With setupmjr's
HPC release installer, run `setupmjr install --apptainer-utils`. For a direct
installation without sudo, run this from a login node with GitHub access.
Use the same steps with a newer release tag to upgrade.

```bash
(
  set -eu
  bin="$HOME/.local/bin"
  mkdir -p "$bin"
  stage=$(mktemp -d "$bin/.apptainer-utils.XXXXXXXX")
  trap 'rm -rf "$stage"' EXIT
  cd "$stage"
  url=https://github.com/MiguelRodo/apptainer-utils/releases/download/v0.1.0
  for file in apptainer-utils checksums.txt; do
    curl -fsSL "$url/$file" -o "$file"
  done
  sha256sum --check --strict checksums.txt
  target=.apptainer-utils-$(sha256sum apptainer-utils | cut -d' ' -f1)
  for cmd in apptainer-utils apptainer-pull apptainer-path apptainer-exists apptainer-run apptainer-rscript; do
    if [[ -e "$bin/$cmd" || -L "$bin/$cmd" ]]; then
      link=$(readlink "$bin/$cmd" || true)
      if [[ $cmd == apptainer-utils && $link =~ ^\.apptainer-utils-[a-f0-9]{64}$ ]] ||
         [[ $cmd != apptainer-utils && $link == apptainer-utils ]]; then
        continue
      fi
      echo "Review existing $bin/$cmd before installing" >&2
      exit 1
    fi
  done
  chmod 755 apptainer-utils
  mv -T apptainer-utils "$bin/$target"
  ln -s "$target" apptainer-utils
  mv -T apptainer-utils "$bin/apptainer-utils"
  for cmd in apptainer-pull apptainer-path apptainer-exists apptainer-run apptainer-rscript; do
    [[ -L "$bin/$cmd" ]] || ln -s apptainer-utils "$bin/$cmd"
  done
)
export PATH="$HOME/.local/bin:$PATH"
```

The executable is a single architecture-independent Bash file. Old versions
remain under their hidden digest names. Use setupmjr to migrate unmodified
legacy scripts or move existing files aside after reviewing them.
Run `bash test.sh` to test with fake commands. Releases use semantic version
tags and publish the tested executable and its SHA-256 checksums.
