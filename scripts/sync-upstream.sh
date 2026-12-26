#!/usr/bin/env bash
set -euo pipefail

UPSTREAM_REMOTE="upstream"
UPSTREAM_URL="https://github.com/MetrolistGroup/Metrolist.git"
UPSTREAM_BRANCH="main"
TARGET_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
DO_PUSH=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --branch)
      TARGET_BRANCH="$2"
      shift 2
      ;;
    --upstream-url)
      UPSTREAM_URL="$2"
      shift 2
      ;;
    --push)
      DO_PUSH=1
      shift
      ;;
    -h|--help)
      cat <<'EOF'
Usage: scripts/sync-upstream.sh [--branch <name>] [--upstream-url <url>] [--push]

Fetches MetrolistGroup/Metrolist:main, fast-forwards local main when possible,
and rebases the target branch onto upstream/main. On conflict, aborts cleanly.
EOF
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 2
      ;;
  esac
done

if [ -z "$TARGET_BRANCH" ] || [ "$TARGET_BRANCH" = "HEAD" ]; then
  echo "Refusing to rebase a detached HEAD. Pass --branch <name>." >&2
  exit 1
fi

if [ "$TARGET_BRANCH" = "$UPSTREAM_BRANCH" ]; then
  echo "Refusing to rebase '$UPSTREAM_BRANCH'. Check out your feature or custom branch first." >&2
  exit 1
fi

if [ -n "$(git status --porcelain)" ]; then
  echo "Working tree has uncommitted changes. Commit or stash them first." >&2
  exit 1
fi

if ! git remote get-url "$UPSTREAM_REMOTE" >/dev/null 2>&1; then
  git remote add "$UPSTREAM_REMOTE" "$UPSTREAM_URL"
fi

echo "Fetching $UPSTREAM_REMOTE/$UPSTREAM_BRANCH..."
git fetch "$UPSTREAM_REMOTE" --prune

if git show-ref --verify --quiet "refs/heads/$UPSTREAM_BRANCH"; then
  if git merge-base --is-ancestor "refs/heads/$UPSTREAM_BRANCH" "refs/remotes/$UPSTREAM_REMOTE/$UPSTREAM_BRANCH"; then
    git update-ref "refs/heads/$UPSTREAM_BRANCH" "refs/remotes/$UPSTREAM_REMOTE/$UPSTREAM_BRANCH"
    echo "Fast-forwarded local '$UPSTREAM_BRANCH' to $UPSTREAM_REMOTE/$UPSTREAM_BRANCH."
  else
    echo "Warning: local '$UPSTREAM_BRANCH' has diverged from $UPSTREAM_REMOTE/$UPSTREAM_BRANCH; leaving it untouched." >&2
  fi
fi

git checkout "$TARGET_BRANCH"
OLD_HEAD="$(git rev-parse HEAD)"

if git merge-base --is-ancestor "refs/remotes/$UPSTREAM_REMOTE/$UPSTREAM_BRANCH" HEAD; then
  echo "'$TARGET_BRANCH' is already up to date with $UPSTREAM_REMOTE/$UPSTREAM_BRANCH."
  exit 0
fi

echo "Rebasing '$TARGET_BRANCH' onto $UPSTREAM_REMOTE/$UPSTREAM_BRANCH..."
if ! git rebase "$UPSTREAM_REMOTE/$UPSTREAM_BRANCH"; then
  echo "" >&2
  echo "Conflicts detected in:" >&2
  git diff --name-only --diff-filter=U >&2 || true
  git rebase --abort
  echo "Rebase aborted cleanly. Branch '$TARGET_BRANCH' was not modified." >&2
  exit 1
fi

NEW_HEAD="$(git rev-parse HEAD)"
echo "Rebased '$TARGET_BRANCH': ${OLD_HEAD} -> ${NEW_HEAD}"

if [ "$DO_PUSH" -eq 1 ]; then
  PUSH_REMOTE="origin"
  if git remote get-url fork >/dev/null 2>&1; then
    PUSH_REMOTE="fork"
  fi
  git push "$PUSH_REMOTE" "HEAD:refs/heads/$TARGET_BRANCH" --force-with-lease
  echo "Pushed '$TARGET_BRANCH' to $PUSH_REMOTE with --force-with-lease."
else
  echo "Run 'git push <remote> $TARGET_BRANCH --force-with-lease' to publish."
fi
