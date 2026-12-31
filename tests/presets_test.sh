#!/usr/bin/env bash
#
# Checks the preset catalog, src/scripts/lib/tree_presets.json, offline:
#
#   - it follows tests/tree_presets.schema.json (with Python's jsonschema), and
#     ends in one newline, as the run record's catalog_sha256 assumes
#   - every rule ID is unique, every rule names presets that exist, every
#     preset has rules, and a rule with a remedy per preset has one for each
#     preset it is in, and no other
#   - a rule's covers patterns each name a rule of its presets
#   - each preset's rules_sha256 is the SHA-256 of what its rules check (IDs,
#     tiers, effects, dispositions, patterns, versions, exceptions, covers and
#     whether a waiver needs a version), so a change to them can't go in
#     without a new revision: when it fails, raise the preset's revision by one
#     and set rules_sha256 to the value it prints
#   - tree_forbid's own code loads every preset at both tiers, with the
#     rules this test counts
#   - docs/presets.md is what tests/presets_doc.sh generates from it
#
# Run from a checkout:
#   bash tests/presets_test.sh

set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
CATALOG="${ROOT}/src/scripts/lib/tree_presets.json"
FAILURES=0
fail() {
    printf 'FAIL: %s\n' "$*"
    FAILURES=$((FAILURES + 1))
}
ok() {
    printf 'ok: %s\n' "$*"
}

if ! jq -e . "${CATALOG}" > /dev/null 2>&1; then
    echo "FAIL: ${CATALOG} is not JSON"
    exit 1
fi
if [[ "$(tail -c 1 "${CATALOG}" | od -An -c | tr -d ' ')" != '\n' || "$(tail -c 2 "${CATALOG}" | od -An -c | tr -d ' ')" == '\n\n' ]]; then
    fail "the catalog must end in exactly one newline: catalog_sha256 hashes the file as the step's environment gives it back"
fi

# The schema.
if OUTPUT=$(python3 -I - "${ROOT}/tests/tree_presets.schema.json" "${CATALOG}" 2>&1 << 'PY'
import json, sys
try:
    import jsonschema
except ImportError:
    sys.exit("jsonschema is not installed: pip install jsonschema")
schema = json.load(open(sys.argv[1]))
jsonschema.Draft202012Validator.check_schema(schema)
errors = list(jsonschema.Draft202012Validator(schema).iter_errors(json.load(open(sys.argv[2]))))
for error in errors:
    print(f"{'/'.join(map(str, error.absolute_path))}: {error.message}")
sys.exit(1 if errors else 0)
PY
); then
    ok "the catalog follows tests/tree_presets.schema.json"
else
    fail "the catalog doesn't follow tests/tree_presets.schema.json:"$'\n'"${OUTPUT}"
fi

# What a schema can't say.
# shellcheck disable=SC2016 # jq programs, not shell
check_jq() {
    local description=$1 program=$2 found
    found=$(jq -r "${program}" "${CATALOG}")
    if [[ -z "${found}" ]]; then
        ok "${description}"
    else
        fail "${description}:"$'\n'"${found}"
    fi
}
# shellcheck disable=SC2016 # jq programs, not shell
check_jq "every rule ID is unique" '[.rules[].id] | group_by(.)[] | select(length > 1) | .[0]'
# shellcheck disable=SC2016
check_jq "every rule names presets that exist" '.presets as $p | .rules[] | .id as $id | .presets[] | select($p[.] == null) | "\($id): \(.)"'
# shellcheck disable=SC2016
check_jq "every preset has rules" '.rules as $r | .presets | keys[] | select(. as $p | [$r[] | select(.presets | index($p))] == [])'
# shellcheck disable=SC2016
check_jq "a remedy per preset covers exactly the rule's presets" \
    '.rules[] | select(.remedy | type == "object") | select((.remedy | keys) != (.presets | sort)) | "\(.id): remedies for \(.remedy | keys | join(", ")), presets \(.presets | sort | join(", "))"'
# shellcheck disable=SC2016
check_jq "if_present goes only with a rule that requires packages" '.rules[] | select(.if_present and (.effect != "require" or .packages == null)) | .id'
# shellcheck disable=SC2016
check_jq "a note names only presets its rule is in" \
    '.rules[] | .presets as $p | .id as $id | (.notes // [])[] | (.presets // [])[] | select(. as $n | $p | index($n) | not) | "\($id): \(.)"'
# shellcheck disable=SC2016
check_jq "a rule's covers patterns each name another rule of its presets" \
    '.rules as $all | .rules[] | .id as $id | .presets as $p | (.covers // [])[] | . as $pattern
        | ("^" + (gsub("\\*"; ".*") | gsub("\\?"; ".")) + "$") as $re
        | select([$all[] | select(.id != $id and .id != null and (.id | test($re)) and any(.presets[]; . as $x | $p | index($x)))] == [])
        | "\($id): \($pattern)"'

# Each preset's revision against what its rules check.
while IFS= read -r preset; do
    # shellcheck disable=SC2016 # jq program, not shell
    actual=$(jq -c --arg p "${preset}" '[.rules[] | select(.presets | index($p)) | {id, tier, effect, disposition: (.disposition // "deny"), packages, features, if_present, versions, provider_for, exclude_packages, unless, unless_via, allowed_via, waive_by_version, covers}]' "${CATALOG}" \
        | sha256sum | awk '{ print $1 }')
    recorded=$(jq -r --arg p "${preset}" '.presets[$p].rules_sha256' "${CATALOG}")
    if [[ "${actual}" == "${recorded}" ]]; then
        ok "${preset}'s rules_sha256 matches its rules (revision $(jq -r --arg p "${preset}" '.presets[$p].revision' "${CATALOG}"))"
    else
        fail "${preset}'s rules changed what they check: raise its revision by one, and set its rules_sha256 to ${actual}"
    fi
done < <(jq -r '.presets | keys[]' "${CATALOG}")

# tree_forbid's own loader, for every preset and tier.
SCRIPT_RUST_SECURITY_LIB=$(cat "${ROOT}/src/scripts/lib/rust_security.sh")
SCRIPT_CARGO_TREE_LIB=$(cat "${ROOT}/src/scripts/lib/cargo_tree.sh")
SCRIPT_TREE_RULES_LIB=$(cat "${ROOT}/src/scripts/lib/tree_rules.sh")
SCRIPT_TREE_PRESETS_JSON=$(cat "${CATALOG}")
export SCRIPT_RUST_SECURITY_LIB SCRIPT_CARGO_TREE_LIB SCRIPT_TREE_RULES_LIB SCRIPT_TREE_PRESETS_JSON
while IFS= read -r preset; do
    for tier in standard strict; do
        # shellcheck disable=SC2016 # jq program, not shell
        expected=$(jq --arg p "${preset}" --arg t "${tier}" '[.rules[] | select((.presets | index($p)) and ($t == "strict" or .tier == "standard"))] | length' "${CATALOG}")
        # shellcheck disable=SC2016 # expanded by the inner shell
        if loaded=$(PARAM_FORBIDDEN_PACKAGES="" PARAM_FORBIDDEN_FEATURES="" PARAM_PRESET="${preset}" PARAM_PRESET_TIER="${tier}" \
            PARAM_PRESET_WAIVERS="" PARAM_UNUSED_WAIVERS=warn PARAM_UNRESOLVED_EVIDENCE=warn bash -c 'set -euo pipefail
                eval "${SCRIPT_RUST_SECURITY_LIB}"; eval "${SCRIPT_CARGO_TREE_LIB}"; eval "${SCRIPT_TREE_RULES_LIB}"
                rs_rules_params
                jq -r "[.[] | select(.source == \"preset\" and .reason != null and .remedy != null)] | length" <<< "${RS_RULES}"' 2>&1) \
            && [[ "${loaded}" == "${expected}" ]]; then
            ok "tree_forbid loads ${preset} at the ${tier} tier: ${loaded} rules, each with a reason and a fix"
        else
            fail "tree_forbid loads ${preset} at the ${tier} tier with ${loaded}, not ${expected} rules with a reason and a fix"
        fi
    done
done < <(jq -r '.presets | keys[]' "${CATALOG}")

# The generated reference.
if diff -u "${ROOT}/docs/presets.md" <(bash "${ROOT}/tests/presets_doc.sh") > /dev/null; then
    ok "docs/presets.md is generated from the catalog"
else
    fail "docs/presets.md is not what the catalog generates. Run: bash tests/presets_doc.sh > docs/presets.md"
fi

if [[ "${FAILURES}" -gt 0 ]]; then
    echo "${FAILURES} failure(s)"
    exit 1
fi
echo "ok: the preset catalog is valid, versioned and documented"
