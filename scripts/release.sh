#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 PHYTEC
# SPDX-License-Identifier: MIT

set -euo pipefail

usage() {
    echo "Usage: $0 {--build-only|--publish} vMAJOR.MINOR.PATCH [--notes-file FILE]"
}

die() { echo "Error: $*" >&2; exit 1; }

if [[ ${1:-} == --help ]]; then
    usage
    exit 0
fi
mode=${1:-}
tag=${2:-}
if [[ $mode != --build-only && $mode != --publish ]] ||
   [[ ! $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    usage >&2
    exit 2
fi
shift 2
notes=()
if (( $# )); then
    [[ $mode == --publish && $# == 2 && $1 == --notes-file && -r $2 ]] ||
        die 'Pass --notes-file FILE only with --publish; FILE must be readable.'
    notes=(--notes-file "$(realpath -- "$2")")
fi

cd "$(git -C "$(dirname -- "$0")" rev-parse --show-toplevel)"
[[ -z $(git status --porcelain) ]] || die 'Commit or stash local changes first.'
commit=$(git rev-parse HEAD)
version=$(git show "$commit:phytec_eeprom_flashtool/src/__init__.py" |
    awk -F "['\"]" '/^__version__ = / {print $2}')
[[ $tag == "v$version" ]] || die "$tag does not match version $version at HEAD."

public=github.com/phytec/phytec-eeprom-flashtool
dev=$public-dev
dev_git=git@github.com:${dev#*/}.git
public_git=git@github.com:${public#*/}.git
workflow=publish.yml
pdf=phytec-eeprom-flashtool.pdf

if [[ $mode == --publish ]]; then
    [[ $(git branch --show-current) == main ]] || die 'Publish from main.'
    gh auth status --hostname github.com
    if gh release view "$tag" --repo "$public" >/dev/null 2>&1; then
        die "Release $tag already exists (possibly as a draft); inspect it on GitHub."
    fi
    git fetch --no-tags "$dev_git" refs/heads/main
    dev_head=$(git rev-parse FETCH_HEAD)
    if ! git merge-base --is-ancestor "$dev_head" "$commit"; then
        die 'Dev main is not an ancestor of HEAD. Update local main and retry.'
    fi

    # The mirror uses git push --follow-tags, which only syncs annotated tags.
    for repo in "$dev_git" "$public_git"; do
        remote_tag=$(git ls-remote "$repo" "refs/tags/$tag" "refs/tags/$tag^{}")
        if [[ -n $remote_tag && $(awk '/\^\{\}$/ {print $1}' <<< "$remote_tag") != "$commit" ]]; then
            die "Tag $tag on $repo is not an annotated tag for $commit."
        fi
    done
    if git show-ref --verify --quiet "refs/tags/$tag"; then
        [[ $(git cat-file -t "refs/tags/$tag") == tag &&
           $(git rev-parse "refs/tags/$tag^{commit}") == "$commit" ]] ||
            die "Local tag $tag is not an annotated tag for $commit."
    fi
fi

build=$(mktemp -d)
trap 'rm -rf -- "$build"' EXIT
git archive "$commit" | tar -x -C "$build"
SOURCE_DATE_EPOCH=$(git show -s --format=%ct "$commit") make -C "$build/docs" latexpdf
artifact=$PWD/docs/build/releases/$tag/$pdf
mkdir -p -- "$(dirname -- "$artifact")"
test -s "$build/docs/build/latex/$pdf"
cp -- "$build/docs/build/latex/$pdf" "$artifact"
echo "PDF: $artifact"
[[ $mode == --publish ]] || exit 0

if ! git show-ref --verify --quiet "refs/tags/$tag"; then
    git tag -a "$tag" "$commit" -m "PHYTEC EEPROM Flashtool $tag"
fi
git -c push.followTags=false push --atomic "$dev_git" "$commit:refs/heads/main" "refs/tags/$tag"

public_synced() {
    local tag_sha
    tag_sha=$(git ls-remote "$public_git" "refs/tags/$tag^{}") || return
    [[ ${tag_sha%%$'\t'*} == "$commit" ]] || return 1
    git fetch --no-tags "$public_git" refs/heads/main || return
    git merge-base --is-ancestor "$commit" FETCH_HEAD
}

if [[ $dev_head != "$commit" ]]; then
    # The push to main already triggers the workflow; wait for that exact run.
    run=
    for ((attempt = 0; attempt < 30; attempt++)); do
        run=$(gh run list --repo "$dev" --workflow "$workflow" --branch main \
            --event push --commit "$commit" --limit 1 --json databaseId --jq '.[0].databaseId // empty')
        [[ -z $run ]] || break
        sleep 2
    done
    [[ -n $run ]] || die 'Cannot find the push-triggered sync run. Check Actions before retrying.'
    timeout 10m gh run watch "$run" --repo "$dev" --exit-status --interval 5
elif ! public_synced; then
    # Resuming a release after an earlier push, or adding a tag to an existing main tip.
    run_url=$(gh workflow run "$workflow" --ref main --repo "$dev")
    run=${run_url##*/}
    [[ $run =~ ^[0-9]+$ ]] || die 'Could not get the dispatched run ID. Check Actions before retrying.'
    timeout 10m gh run watch "$run" --repo "$dev" --exit-status --interval 5
fi

public_synced || die "Public main and tag $tag have not both synced to $commit."
gh release create "$tag" "$artifact" --repo "$public" --verify-tag --title "$tag" \
    --generate-notes "${notes[@]}"
