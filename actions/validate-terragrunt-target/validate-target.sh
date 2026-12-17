#!/usr/bin/env bash
# Checks the choices made in "Run workflow" BEFORE anything signs in to Azure.
# Input (environment variables): ENVIRONMENT, DIRECTORY, GIT_REF, and for
# destroy also CONFIRMATION, which must be the exact target, e.g. dev/acr.
# On success prints the folder to run in, e.g. "dev/resource-group".
# Run from the root of the repository that holds the dev/ and prod/ folders.
set -euo pipefail

fail() {
  echo "::error::$1" >&2
  exit 1
}

case "$ENVIRONMENT" in
  dev | prod) ;;
  *) fail "Environment must be dev or prod." ;;
esac

if [[ "$ENVIRONMENT" == "prod" && "$GIT_REF" != "refs/heads/main" ]]; then
  fail "prod can only be deployed from the main branch."
fi

# "resource-group/" and "resource-group" mean the same thing.
folder="${DIRECTORY%/}"

if [[ "$folder" == "." ]]; then
  target="$ENVIRONMENT"
else
  # Only lowercase names separated by single slashes: no "..", spaces, absolute
  # paths or shell characters.
  if [[ ! "$folder" =~ ^[a-z0-9][a-z0-9-]*(/[a-z0-9][a-z0-9-]*)*$ ]]; then
    fail "Directory must look like resource-group or network/vnet, or . for the whole environment."
  fi
  # The environment comes only from its own dropdown, so the two can't disagree.
  case "$folder" in
    dev | dev/* | prod | prod/*)
      fail "Leave the environment out of the directory: use resource-group, not dev/resource-group."
      ;;
  esac
  target="$ENVIRONMENT/$folder"
fi

[[ -d "$target" ]] || fail "Directory $target does not exist on this branch."

if [[ -z "$(find "$target" -name terragrunt.hcl -not -path '*/.terragrunt-cache/*' -print -quit)" ]]; then
  fail "Directory $target contains no Terragrunt units."
fi

# Destroy only: the person must type the exact target, so a wrong choice in a
# dropdown can't delete the wrong thing.
if [[ "${REQUIRE_CONFIRMATION:-false}" == "true" && "${CONFIRMATION:-}" != "$target" ]]; then
  fail "To destroy, type exactly $target in the confirmation box."
fi

echo "$target"
