#!/usr/bin/env bash
# flutter-analyze.sh <file|dir>... — run `flutter analyze --fatal-infos` inside the
# penguinm/flutter-android:local toolchain image for every pubspec package that
# owns the given paths (used by the pre-commit hook; needs no host Flutter SDK).
# With no arguments, analyzes the whole workspace root. Fails if the image is
# missing (run `make docker-build`) or if zero packages were resolved.
set -euo pipefail

IMAGE="penguinm/flutter-android:local"
USE_DOCKER=0
if command -v docker >/dev/null 2>&1 && docker image inspect "$IMAGE" >/dev/null 2>&1; then
  USE_DOCKER=1
elif ! command -v flutter >/dev/null 2>&1; then
  echo "flutter-analyze.sh: FAIL - neither $IMAGE (docker) nor host flutter found" >&2
  exit 1
fi

dirs=()
if [ "$#" -eq 0 ]; then
  dirs=(.)
else
  for f in "$@"; do
    d=$(dirname "$f")
    while [ "$d" != "." ] && [ "$d" != "/" ] && [ ! -f "$d/pubspec.yaml" ]; do d=$(dirname "$d"); done
    [ -f "$d/pubspec.yaml" ] || continue
    case " ${dirs[*]:-} " in *" $d "*) ;; *) dirs+=("$d") ;; esac
  done
fi

if [ "${#dirs[@]}" -eq 0 ]; then
  echo "flutter-analyze.sh: FAIL - 0 packages resolved from $# path(s)" >&2
  exit 1
fi

if [ "$USE_DOCKER" -eq 1 ]; then
  echo "flutter-analyze.sh: analyzing ${#dirs[@]} package(s) in $IMAGE: ${dirs[*]}"
  docker run --rm -u "$(id -u):0" -e HOME=/tmp/home -v "$PWD":/work -w /work "$IMAGE" bash -c '
    set -euo pipefail
    mkdir -p "$HOME"
    flutter pub get >/dev/null
    for d in "$@"; do
      echo "flutter analyze: $d"
      (cd "$d" && flutter analyze --fatal-infos)
    done' _ "${dirs[@]}"
else
  echo "flutter-analyze.sh: analyzing ${#dirs[@]} package(s) with host flutter: ${dirs[*]}"
  ulimit -n 65536 2>/dev/null || true
  for d in "${dirs[@]}"; do
    echo "flutter analyze: $d"
    (cd "$d" && env -u GIT_DIR -u GIT_WORK_TREE -u GIT_COMMON_DIR -u GIT_INDEX_FILE -u GIT_OBJECT_DIRECTORY -u GIT_ALTERNATE_OBJECT_DIRECTORIES -u GIT_PREFIX flutter analyze --fatal-infos)
  done
fi
