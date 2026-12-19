#!/usr/bin/env bash
# Mirrors every file in pins.txt to the release TAG of this repository (created if missing): downloads it from its
# upstream URL, checks its SHA-256 against the pin (a mismatch stops the run, nothing is attached), and attaches it.
# For the GPL-3.0 AppImages (GitHub releases ending in .AppImage) it first attaches the corresponding source: the exact
# upstream tag with all submodules (recursive), packed as NAME-VERSION-source.tar.gz, without the .git folders; split
# into parts of 1900 MiB if it would not fit in one release asset. A binary is attached only once its source is.
# Assets already in the release (same name) are skipped. The release notes list every asset with its size and SHA-256.
#
#   mirror.sh TAG      (TAG like pins-2026-12-17)
# Needs gh with GH_TOKEN (contents: write), GITHUB_REPOSITORY, curl, git, GNU tar, sha256sum.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TAG="${1:-}"
REPO="${GITHUB_REPOSITORY:?not on GitHub Actions: GITHUB_REPOSITORY is not set}"
WORK="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/mirror"
MAX=2147483647            # a release asset must be smaller than 2 GiB
PART=1900m                # the size of the parts of a source tarball that is not
die() { echo "::error::$*" >&2; exit 1; }

[[ "$TAG" =~ ^pins-[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || die "the tag must look like pins-2026-12-17 (got \"$TAG\")"
rm -rf "$WORK"; mkdir -p "$WORK/src"

# Submodules named by SSH address (git@github.com:...) are cloned over HTTPS: the runner has no SSH key, and these are
# public repositories. In the environment, so it reaches the submodule clones too.
export GIT_CONFIG_COUNT=2 GIT_TERMINAL_PROMPT=0
export GIT_CONFIG_KEY_0=url.https://github.com/.insteadOf GIT_CONFIG_VALUE_0=git@github.com:
export GIT_CONFIG_KEY_1=url.https://github.com/.insteadOf GIT_CONFIG_VALUE_1=ssh://git@github.com/

fetch() { curl --http1.1 --fail --location --silent --show-error --retry 5 --retry-all-errors --retry-delay 15 -o "$1" "$2"; }
sha256() { sha256sum "$1" | cut -d' ' -f1; }
size() { stat -c %s "$1"; }

# retry N COMMAND...: up to N tries, 20 s, 40 s, ... apart
retry() {
  local n="$1" i=1; shift
  until "$@"; do
    [ "$i" -ge "$n" ] && return 1
    echo "   failed (try $i of $n); trying again in $((i * 20)) s"; sleep $((i * 20)); i=$((i + 1))
  done
}

if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  echo "Release $TAG exists: adding what it does not have yet."
else
  echo "Creating release $TAG."
  gh release create "$TAG" --repo "$REPO" --title "Pinned downloads ($TAG)" --notes "Being filled by the mirror workflow."
fi
existing="$(gh release view "$TAG" --repo "$REPO" --json assets --jq '.assets[].name')"
old_notes="$(gh release view "$TAG" --repo "$REPO" --json body --jq .body)"
have() { grep -qxF -- "$1" <<<"$existing"; }

declare -A SUM=() FROM=()   # asset name -> SHA-256, and where it came from (the release notes)
order=()

# upload FILE: attaches it (a retry replaces a half-finished upload of the same file)
upload() {
  echo "   attaching $(basename "$1") ($(size "$1") bytes)"
  gh release upload "$TAG" "$1" --repo "$REPO" || retry 3 gh release upload "$TAG" "$1" --repo "$REPO" --clobber
}

# The SHA-256 of an asset attached by an earlier run, from that run's release notes
old_sum() { grep -F -- "\`$1\`" <<<"$old_notes" | grep -oE '\b[0-9a-f]{64}\b' | head -n 1; }

# source_for URL: the source of a GitHub release's binary, at the release's tag, with all its submodules
source_for() {
  local url="$1" repo tag name dir out commit when f
  repo="$(sed -E 's#^https://github\.com/([^/]+/[^/]+)/releases/download/.*#\1#' <<<"$url")"
  tag="$(sed -E 's#^https://github\.com/[^/]+/[^/]+/releases/download/([^/]+)/.*#\1#' <<<"$url")"
  name="${repo#*/}-${tag#v}"
  out="$name-source.tar.gz"
  if have "$out" || have "$out.part-00"; then
    echo "== $out: in the release already, skipped"
    for f in $existing; do
      case "$f" in "$out".part-*) order+=("$f"); SUM[$f]="$(old_sum "$f")"; FROM[$f]="part of $out" ;; esac
    done
    order+=("$out"); SUM[$out]="$(old_sum "$out")"; FROM[$out]="source of $repo at $tag"
    return 0
  fi
  echo "== $out: $repo at $tag, with all submodules"
  dir="$WORK/src/$name"
  # clone_src [OPTION...]: a fresh clone of the tag (a failed try leaves nothing behind)
  clone_src() { rm -rf "$dir"; git clone --quiet --recursive --branch "$tag" --depth 1 "$@" "https://github.com/$repo.git" "$dir"; }
  if ! retry 2 clone_src --shallow-submodules; then
    echo "   shallow submodules failed; cloning them in full"
    retry 2 clone_src || die "could not clone $repo at $tag with its submodules: no source, so its binary is not attached either"
  fi
  commit="$(git -C "$dir" rev-parse HEAD)"
  when="$(git -C "$dir" log -1 --format=%ct)"
  {
    echo "Source of $repo at tag $tag (commit $commit), with all submodules, recursive. Packed by"
    echo "the mirror workflow of $REPO; the .git folders are left out. The submodules' commits:"
    git -C "$dir" submodule status --recursive
  } >"$dir/SOURCE-COMMITS.txt"
  # The same tag gives the same tarball: sorted names, fixed times and owners, gzip without a timestamp
  tar --exclude=.git --sort=name --mtime="@$when" --owner=0 --group=0 --numeric-owner \
      -C "$WORK/src" -cf - "$name" | gzip -n >"$WORK/$out"
  rm -rf "$dir"
  SUM[$out]="$(sha256 "$WORK/$out")"; FROM[$out]="source of $repo at $tag"
  echo "   $out: $(size "$WORK/$out") bytes, SHA-256 ${SUM[$out]}"
  if [ "$(size "$WORK/$out")" -lt "$MAX" ]; then
    upload "$WORK/$out"; order+=("$out")
  else
    echo "   too big for one release asset: split into parts of $PART (cat $out.part-* > $out)"
    split -b "$PART" -d -a 2 "$WORK/$out" "$WORK/$out.part-"
    for f in "$WORK/$out".part-*; do
      SUM[$(basename "$f")]="$(sha256 "$f")"; FROM[$(basename "$f")]="part of $out"
      upload "$f"; order+=("$(basename "$f")")
    done
    order+=("$out")   # listed with the whole file's SHA-256, though only its parts are attached
  fi
  rm -f "$WORK/$out" "$WORK/$out".part-*
}

n=0
while read -r name url sha extra <&3; do
  case "$name" in ''|'#'*) continue ;; esac
  [ -z "$extra" ] || die "pins.txt: more than three fields for $name"
  [[ "$name" =~ ^[A-Za-z0-9._-]+$ ]] || die "pins.txt: bad file name \"$name\""
  [[ "$url" =~ ^https:// ]] || die "pins.txt: $name: the URL must be https://"
  [[ "$sha" =~ ^[0-9a-f]{64}$ ]] || die "pins.txt: $name: the SHA-256 must be 64 lower-case hex digits"
  [ "$(basename "$url")" = "$name" ] || die "pins.txt: $name: the URL must end in the file name"
  # Never Apple software (its license does not allow redistribution)
  case "$(printf '%s %s' "$name" "$url" | tr '[:upper:]' '[:lower:]')" in
    *xcode*|*.xip*|*simruntime*|*apple.com*|*iphoneos*|*iphonesimulator*) die "$name looks like Apple software: never mirrored here" ;;
  esac
  n=$((n + 1))
  # The GPL binaries: their source first
  case "$url" in https://github.com/*/releases/download/*/*.AppImage) source_for "$url" ;; esac
  order+=("$name"); SUM[$name]="$sha"; FROM[$name]="$url"
  if have "$name"; then
    echo "== $name: in the release already, skipped"
    continue
  fi
  echo "== $name: downloading $url"
  fetch "$WORK/$name" "$url" || die "could not download $url"
  got="$(sha256 "$WORK/$name")"
  [ "$got" = "$sha" ] || die "$name: SHA-256 $got does not match the pin $sha; nothing attached"
  echo "   SHA-256 matches the pin"
  [ "$(size "$WORK/$name")" -lt "$MAX" ] || die "$name is 2 GiB or more: too big for a release asset"
  upload "$WORK/$name"
  rm -f "$WORK/$name"
done 3<"$ROOT/pins.txt"
[ "$n" -gt 0 ] || die "pins.txt lists no file"

# The release notes: every asset, its size and SHA-256
declare -A BYTES=()
while read -r a s; do BYTES[$a]="$s"; done < <(gh release view "$TAG" --repo "$REPO" --json assets --jq '.assets[] | "\(.name) \(.size)"')
human() { if [ -z "${1:-}" ]; then echo "(parts)"; else awk -v b="$1" 'BEGIN { printf "%.1f MiB (%d bytes)", b / 1048576, b }'; fi; }
{
  echo "Exact copies of the third-party downloads [loop-linux-build](https://github.com/dabear/loop-linux-build) pins"
  echo "(its \`docs/VERSIONS.md\`), kept so that its builds still work if an upstream release disappears."
  echo "loop-linux-build checks every download against the same pinned SHA-256, whether it comes from upstream or from"
  echo "here. **No Apple software is, or ever will be, in this repository.** Licenses: \`LICENSES/\` and the README."
  echo
  echo "| Asset | Size | SHA-256 | From |"
  echo "|---|---|---|---|"
  for a in "${order[@]}"; do
    echo "| \`$a\` | $(human "${BYTES[$a]:-}") | \`${SUM[$a]:-(see an earlier run)}\` | ${FROM[$a]:-} |"
  done
  echo
  echo "The \`-source.tar.gz\` files are the corresponding source of the GPL-3.0 AppImages: the exact upstream tag with all"
  echo "submodules, recursive, without the \`.git\` folders; \`SOURCE-COMMITS.txt\` inside lists the commits. A source"
  echo "tarball of 2 GiB or more is attached in parts: \`cat NAME.part-* > NAME\`, then check its SHA-256."
} >"$WORK/notes.md"
gh release edit "$TAG" --repo "$REPO" --notes-file "$WORK/notes.md"
cat "$WORK/notes.md"
[ -z "${GITHUB_STEP_SUMMARY:-}" ] || cat "$WORK/notes.md" >>"$GITHUB_STEP_SUMMARY"
