#!/usr/bin/env bash
# Tests for validate-target.sh. Run from anywhere; needs no Azure access.
set -uo pipefail

script="$(cd "$(dirname "$0")" && pwd)/validate-target.sh"
workspace=$(mktemp -d)
trap 'rm -rf "$workspace"' EXIT

# A small stand-in for the repository: one unit per environment, plus a folder
# that exists but contains no unit.
mkdir -p "$workspace"/{dev,prod}/resource-group "$workspace/dev/empty"
touch "$workspace"/{dev,prod}/resource-group/terragrunt.hcl
cd "$workspace" || exit 1

main=refs/heads/main
feature=refs/heads/feature/x
passed=0
failed=0

report() { # report <true|false> <description> <output>
  if [[ "$1" == "true" ]]; then
    passed=$((passed + 1))
    echo "PASS  $2"
  else
    failed=$((failed + 1))
    echo "FAIL  $2 (got: $3)"
  fi
}

# accepts <description> <environment> <directory> <ref> <expected target>
accepts() {
  local out ok=false
  if out=$(ENVIRONMENT=$2 DIRECTORY=$3 GIT_REF=$4 "$script" 2>&1) && [[ "$out" == "$5" ]]; then ok=true; fi
  report "$ok" "accepts $1" "$out"
}

# rejects <description> <environment> <directory> <ref> <expected message part>
# Checking the message proves it was rejected for the right reason.
rejects() {
  local out ok=true
  if out=$(ENVIRONMENT=$2 DIRECTORY=$3 GIT_REF=$4 "$script" 2>&1); then ok=false; fi
  [[ "$out" == *"$5"* ]] || ok=false
  report "$ok" "rejects $1" "$out"
}

accepts "one dev unit from a feature branch" dev resource-group "$feature" dev/resource-group
accepts "a trailing slash" dev resource-group/ "$main" dev/resource-group
accepts "the whole dev environment" dev . "$feature" dev
accepts "prod from main" prod resource-group "$main" prod/resource-group

rejects "prod plan from a feature branch" prod resource-group "$feature" "only be deployed from the main branch"
rejects "prod apply from a tag called main" prod resource-group refs/tags/main "only be deployed from the main branch"
rejects "an unknown environment" staging resource-group "$main" "Environment must be"
rejects "the environment inside the directory" dev dev/resource-group "$main" "Leave the environment out"
rejects "the other environment's directory" dev prod/resource-group "$main" "Leave the environment out"
rejects "a path that climbs out" dev ../prod/resource-group "$main" "Directory must look like"
rejects "an absolute path" dev /etc "$main" "Directory must look like"
rejects "an empty directory value" dev "" "$main" "Directory must look like"
rejects "a second shell command" dev "resource-group; id" "$main" "Directory must look like"
# shellcheck disable=SC2016 # the literal text is the point: it must not run
rejects "a command substitution" dev '$(id)' "$main" "Directory must look like"
rejects "a folder that does not exist" dev network/vnet "$main" "does not exist"
rejects "a folder without units" dev empty "$main" "contains no Terragrunt units"

# Destroy: the confirmation must be exactly the target.
# confirms <accepts|rejects> <description> <environment> <directory> <confirmation> <expected output or message part> [ref]
confirms() {
  local out ok=false
  if out=$(ENVIRONMENT=$3 DIRECTORY=$4 GIT_REF=${7:-$main} REQUIRE_CONFIRMATION=true CONFIRMATION=$5 "$script" 2>&1); then
    [[ "$1" == "accepts" && "$out" == "$6" ]] && ok=true
  else
    [[ "$1" == "rejects" && "$out" == *"$6"* ]] && ok=true
  fi
  report "$ok" "$1 $2" "$out"
}

confirms accepts "destroy with the exact target" dev resource-group dev/resource-group dev/resource-group
confirms accepts "destroy of a whole environment" dev . dev dev
confirms rejects "destroy with an empty confirmation" dev resource-group "" "type exactly dev/resource-group"
confirms rejects "destroy without the environment" dev resource-group resource-group "type exactly dev/resource-group"
confirms rejects "destroy of the other environment's target" dev resource-group prod/resource-group "type exactly dev/resource-group"
confirms rejects "destroy with different capitals" dev resource-group Dev/Resource-Group "type exactly dev/resource-group"
confirms rejects "destroy confirmed with a trailing space" dev resource-group "dev/resource-group " "type exactly dev/resource-group"
confirms rejects "destroy of prod from a feature branch" prod resource-group prod/resource-group "only be deployed from the main branch" "$feature"

echo
echo "$passed passed, $failed failed"
[[ "$failed" == "0" ]]
