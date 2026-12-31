#!/bin/bash
#
# Fails, for the tree_forbid command, when the dependency graph cargo tree
# resolves for a selection (a package or the workspace, a feature set, a
# target, edge kinds) breaks a rule: it holds a forbidden package, or a
# package with a forbidden feature enabled ("this crate never ships in that
# binary"), or it breaks a rule of the preset the command names (such as
# fips-aws-lc: no other cryptographic library, and aws-lc-rs only with its
# fips feature). Writes the graph cargo tree printed, a JSON report naming
# each violation, how the root reaches it and, for a preset's rule, why it
# matters and how to fix it, and, when asked, JUnit XML and a run record.
#
# A cargo tree that fails, or prints a line that doesn't parse, stops the step
# even with report_only: an empty or unread graph would pass every check.

set -euo pipefail

if [[ -z "${SCRIPT_RUST_SECURITY_LIB:-}" || -z "${SCRIPT_CARGO_TREE_LIB:-}" || -z "${SCRIPT_TREE_RULES_LIB:-}" ]]; then
    echo "ERROR: The shared helpers were not loaded: SCRIPT_RUST_SECURITY_LIB, SCRIPT_CARGO_TREE_LIB or SCRIPT_TREE_RULES_LIB is empty." >&2
    exit 1
fi
eval "${SCRIPT_RUST_SECURITY_LIB}"
eval "${SCRIPT_CARGO_TREE_LIB}"
eval "${SCRIPT_TREE_RULES_LIB}"

STARTED=$(date -u +%Y-%m-%dT%H:%M:%SZ)
REACHABLE=$(rs_subst "${PARAM_ONLY_IF_REACHABLE}")
REACHABLE_FROM=$(rs_subst "${PARAM_ONLY_IF_REACHABLE_FROM}")
JUNIT=$(rs_bool junit "${PARAM_JUNIT}")
REPORT_ONLY=$(rs_bool report_only "${PARAM_REPORT_ONLY}")
RUN_RECORD=$(rs_bool run_record "${PARAM_RUN_RECORD}")
rs_output "${PARAM_OUTPUT_DIR}" "${PARAM_REPORT_NAME}"
# The CI integrations upload these files even when validation or Cargo fails.
# Invalidate only this report name, leaving other steps in the directory alone.
rm -f "${RS_BASE}.json" "${RS_BASE}.run-record.json" "${RS_OUT}/junit/${PARAM_REPORT_NAME}.xml" \
    "${RS_BASE}.tree.txt" "${RS_BASE}.reachability.txt" "${RS_BASE}.cargo.log"
rs_require_jq
if ! RS_CARGO=$(command -v cargo); then
    echo "ERROR: cargo is not on the PATH, and cargo tree resolves the graph this command checks. Use a Rust image such as cimg/rust." >&2
    exit 1
fi
rs_tree_params

# The rules: forbidden_packages and forbidden_features, where * matches any
# run of characters and ? any one, against the whole name, and the preset's
# rules at its tier, with the waivers that accept some of their violations.
rs_rules_params
if [[ "${RS_PRESET}" != null ]]; then
    # shellcheck disable=SC2016 # jq program, not shell
    jq -r --slurpfile rules <(printf '%s' "${RS_RULES}") '"Preset \(.name) (\(.title)), revision \(.revision), \(.tier) tier: \([$rules[0][] | select(.source == "preset")] | length) rules."' <<< "${RS_PRESET}"
    if [[ "${RS_WAIVERS}" != "[]" ]]; then
        jq -r "${RS_TREE_JQ}${RS_RULES_JQ}"'.[] | "  waiver: \(.rule)\(scope): \(.reason)"' <<< "${RS_WAIVERS}"
    fi
    # Release evidence describes the graph that ships: one delivered target,
    # without dev-dependencies. target all and dev edges find more, which
    # suits discovery, and a waiver written for a target or a test that
    # doesn't ship can hide the same rule where it does.
    RELEASE_TARGET=$(rs_subst "${PARAM_TARGET}")
    rs_list edges "${PARAM_EDGES}"
    case " ${RS_LIST[*]-} " in
        *" no-normal "* | *" no-build "* | *" no-proc-macro "*)
            echo "WARN: The selected edges omit part of the build. Use edges: no-dev for the full preset check." >&2 ;;
        *" all "* | *" no-dev "* | *" normal "*"build "* | *" build "*"normal "* | "  ") ;;
        *) echo "WARN: The selected edges omit part of the build. Use edges: no-dev for the full preset check." >&2 ;;
    esac
    DEV_EDGES=true
    if [[ " ${RS_LIST[*]-} " == *" no-dev "* ]]; then
        DEV_EDGES=false
    elif [[ ${#RS_LIST[@]} -gt 0 && " ${RS_LIST[*]} " != *" dev "* && " ${RS_LIST[*]} " != *" all "* && " ${RS_LIST[*]} " != *" no-"* ]]; then
        DEV_EDGES=false
    fi
    if [[ "${RELEASE_TARGET}" == all || "${DEV_EDGES}" == true ]]; then
        if [[ "${RELEASE_TARGET}" == all ]]; then
            CHECKED="every target (target: all)"
        elif [[ -z "${RELEASE_TARGET}" ]]; then
            CHECKED="the host's target"
        else
            CHECKED="target ${RELEASE_TARGET}"
        fi
        if [[ "${DEV_EDGES}" == true ]]; then
            CHECKED="${CHECKED}, dev-dependencies included"
        fi
        echo "WARN: The preset checks ${CHECKED}, so it can find code that doesn't ship." >&2
        echo "WARN: For release evidence, run it once per delivered target (such as target: x86_64-unknown-linux-gnu), with edges: no-dev and the release's features." >&2
    fi
fi
# The check runs only when only_if_reachable is in the graph of
# only_if_reachable_from (or of the selection itself), as when a feature only
# a workspace-wide build unifies matters only if the binary links the crate.
REACH_PICK=()
if [[ -n "${REACHABLE}" ]]; then
    rs_tree_spec only_if_reachable "${REACHABLE}"
    REACH_PICK=(${RS_TREE_PICK[@]+"${RS_TREE_PICK[@]}"})
    if [[ -n "${REACHABLE_FROM}" ]]; then
        rs_tree_spec only_if_reachable_from "${REACHABLE_FROM}"
        REACH_PICK=(-p "${REACHABLE_FROM}")
    fi
elif [[ -n "${REACHABLE_FROM}" ]]; then
    echo "ERROR: only_if_reachable_from is set without only_if_reachable, the package that must be reachable from it." >&2
    exit 1
fi

# shellcheck disable=SC2034 # read by rs_run_record
RS_TOOL=${RS_CARGO}
RS_TOOL_VERSION=$("${RS_CARGO}" --version 2> /dev/null || true)
# shellcheck disable=SC2034 # read by rs_run_record
RS_INPUTS=()
RS_REPORTS=()
RS_TREE_LOG="${RS_BASE}.cargo.log"
TREE_ARGS=(tree ${RS_TREE_PICK[@]+"${RS_TREE_PICK[@]}"} ${RS_TREE_GRAPH[@]+"${RS_TREE_GRAPH[@]}"}
    --prefix depth --format "${RS_TREE_FORMAT}" --color never)
# The arguments the manifests' calls share, without --manifest-path.
RS_ARGS=("${TREE_ARGS[@]}")

# tree_error: stops the step for a graph that couldn't be read, with an error
# run record that lists what cargo said.
tree_error() {
    if [[ -s "${RS_TREE_LOG}" ]]; then
        RS_REPORTS+=("${RS_TREE_LOG}")
    fi
    # Keep the policy identity on failed Cargo calls, without asserting
    # whether a waiver would have been used by an incomplete selection.
    if [[ "${RS_PRESET}" != null ]]; then
        # shellcheck disable=SC2016,SC2034
        RS_RUN_PRESET=$(jq -c --slurpfile rules <(printf '%s' "${RS_RULES}") --slurpfile waivers <(printf '%s' "${RS_WAIVERS}") \
            '. + {rules: [$rules[0][] | select(.source == "preset") | .id],
                waivers: [$waivers[0][] | . + {used: null}]}' <<< "${RS_PRESET}")
    fi
    # With one manifest, the call that failed.
    if [[ "${RS_TREE_MULTI}" != true && -n "${RS_TREE_LAST_ARGS[*]+set}" ]]; then
        RS_ARGS=("${RS_TREE_LAST_ARGS[@]}")
    fi
    if [[ "${RUN_RECORD}" == true ]]; then
        rs_run_record "${RS_BASE}.run-record.json" tree_forbid error "${RS_TREE_CODE:-1}" "${STARTED}"
    fi
    exit 1
}

rs_tree_slugs
# Clear all selected reports first, including later manifests if an earlier one fails.
for base in "${RS_TREE_BASES[@]}"; do
    rm -f "${base}.json" "${base}.tree.txt" "${base}.reachability.txt" "${base}.tree.txt.json" "${base}.reachability.txt.json"
done
INDEX="[]"
SUITES="[]"
# The waivers that accepted a violation in some graph, whether any graph was
# checked (rather than skipped), and the preset rules' violations, for the
# summary at the end.
WAIVED_USED="[]"
EVALUATED=false
PRESET_VIOLATIONS="[]"
EVIDENCE="[]"
for ((i = 0; i < ${#RS_TREE_MANIFESTS[@]}; i++)); do
    manifest=${RS_TREE_MANIFESTS[i]}
    slug=${RS_TREE_SLUGS[i]}
    base=${RS_TREE_BASES[i]}
    MANIFEST_ARGS=()
    if [[ -n "${manifest}" ]]; then
        MANIFEST_ARGS=(--manifest-path "${manifest}")
    fi
    RS_TREE_RUNS="[]"
    if ! rs_tree_metadata "${manifest}"; then
        echo "ERROR: cargo metadata could not read ${manifest:-the workspace in $(pwd)}:" >&2
        sed 's/^/  /' "${RS_TREE_LOG}" | tail -n 20 >&2
        tree_error
    fi
    echo "Checking the graph of ${manifest:-$(pwd)}..."
    verdict=""
    reason=""
    if [[ -n "${REACHABLE}" ]]; then
        if ! rs_tree_run reachability "${base}.reachability.txt" tree ${MANIFEST_ARGS[@]+"${MANIFEST_ARGS[@]}"} \
            ${REACH_PICK[@]+"${REACH_PICK[@]}"} ${RS_TREE_GRAPH[@]+"${RS_TREE_GRAPH[@]}"} \
            --prefix depth --format "${RS_TREE_FORMAT}" --color never \
            || ! rs_tree_roots "${base}.reachability.txt.json" "${REACHABLE_FROM:-${RS_TREE_PACKAGE}}"; then
            tree_error
        fi
        # shellcheck disable=SC2016 # jq program, not shell
        if [[ "$(jq --arg spec "${REACHABLE}" "${RS_TREE_JQ}"'any(.[]; spec_match($spec))' "${base}.reachability.txt.json")" != true ]]; then
            verdict=skipped
            reason="${REACHABLE} is not in the graph of ${REACHABLE_FROM:-${RS_TREE_PACKAGE:-the selection}}, so the check does not apply"
            echo "  Skipped: ${reason}."
        fi
    fi
    # What evaluate found: {violations, waived, rules}, or {} when skipped.
    result="{}"
    violations="[]"
    nodes="[]"
    if [[ -z "${verdict}" ]]; then
        if ! rs_tree_run graph "${base}.tree.txt" "${TREE_ARGS[0]}" ${MANIFEST_ARGS[@]+"${MANIFEST_ARGS[@]}"} "${TREE_ARGS[@]:1}" \
            || ! rs_tree_roots "${base}.tree.txt.json" "${RS_TREE_PACKAGE}"; then
            tree_error
        fi
        # Each forbidden package once a rule, each forbidden feature once a
        # package, each missing feature once a package, with the first path
        # cargo tree printed to it, less what a waiver accepts.
        # shellcheck disable=SC2016 # jq program, not shell
        result=$(jq -c --slurpfile rules <(printf '%s' "${RS_RULES}") --slurpfile waivers <(printf '%s' "${RS_WAIVERS}") \
            "${RS_TREE_JQ}${RS_RULES_JQ}"'evaluate($rules[0]; $waivers[0])' "${base}.tree.txt.json")
        violations=$(jq -c '.violations' <<< "${result}")
        PRESET_VIOLATIONS=$(jq -c --slurpfile seen <(printf '%s' "${PRESET_VIOLATIONS}") \
            "${RS_TREE_JQ}${RS_RULES_JQ}"'$seen[0] + [.violations[] | select(.source == "preset") | {rule, disposition, reason, found: found}]' <<< "${result}")
        EVIDENCE=$(jq -c --slurpfile seen <(printf '%s' "${EVIDENCE}") \
            "${RS_TREE_JQ}${RS_RULES_JQ}"'$seen[0] + [.evidence[] | {rule, found: found}]' <<< "${result}")
        WAIVED_USED=$(jq -c --slurpfile used <(printf '%s' "${WAIVED_USED}") '$used[0] + [.waived[].waiver] | unique' <<< "${result}")
        EVALUATED=true
        nodes=$(jq -c "${RS_TREE_JQ}"'nodes' "${base}.tree.txt.json")
        verdict=passed
        if [[ "${violations}" != "[]" ]]; then
            verdict=failed
        fi
        echo "  cargo tree resolved $(jq 'length' <<< "${nodes}") packages."
        rs_rules_log <<< "${result}"
    fi
    rm -f "${base}.tree.txt.json" "${base}.reachability.txt.json"

    sha=""
    if [[ -f "${RS_TREE_LOCKFILE}" ]]; then
        sha=$(rs_sha256 "${RS_TREE_LOCKFILE}")
    fi
    # The graph, and what is derived from it, reach jq through files, never
    # as arguments: Linux refuses to run a program with any one argument over
    # 128 KiB (exit 126, "Argument list too long"), which a graph of some 700
    # packages passes.
    # shellcheck disable=SC2016 # jq program, not shell
    jq -n --arg manifest "${manifest}" --arg cargo "${RS_TOOL_VERSION}" --arg lockfile "${RS_TREE_LOCKFILE}" --arg sha "${sha}" \
        --arg verdict "${verdict}" --arg reason "${reason}" --arg reachable "${REACHABLE}" --arg from "${REACHABLE_FROM}" \
        --slurpfile exceptions <(printf '%s' "${RS_EXCEPTIONS}") --slurpfile runs <(printf '%s' "${RS_TREE_RUNS}") \
        --slurpfile packages <(printf '%s' "${RS_FORBIDDEN}") --slurpfile features <(printf '%s' "${RS_FORBIDDEN_FEATURES}") \
        --slurpfile preset <(printf '%s' "${RS_PRESET}") --slurpfile rules <(printf '%s' "${RS_RULES}") \
        --slurpfile waivers <(printf '%s' "${RS_WAIVERS}") --slurpfile result <(printf '%s' "${result}") \
        --slurpfile nodes <(printf '%s' "${nodes}") '$result[0] as $result | {
            command: "tree_forbid", manifest: (if $manifest == "" then null else $manifest end), exceptions: $exceptions[0],
            cargo: $cargo, lockfile: {path: $lockfile, sha256: (if $sha == "" then null else $sha end)}, runs: $runs[0],
            forbidden_packages: $packages[0], forbidden_features: $features[0], preset: $preset[0],
            only_if_reachable: (if $reachable == "" then null else {package: $reachable, from: (if $from == "" then null else $from end)} end),
            verdict: $verdict, reason: (if $reason == "" then null else $reason end), nodes: $nodes[0],
            rules: [$rules[0][] | . as $r | . + (([$result.rules[]? | select(.id == $r.id)] | first)
                // {status: (if $verdict == "skipped" then "skipped" else null end), violations: 0, waived: 0, covered: 0, evidence: 0}
                | {status, violations, waived, covered, evidence})],
            waivers: [$waivers[0][] | . as $w | . + {used: (if $verdict == "skipped" then null else any($result.waived[]?; .waiver == $w) end)}],
            violations: ($result.violations // []), waived: ($result.waived // []), covered: ($result.covered // []),
            evidence: ($result.evidence // [])
        }' > "${base}.json"
    RS_REPORTS+=("${base}.json")
    INDEX=$(jq -c --arg manifest "${manifest}" --arg slug "${slug}" --arg report "${base}.json" --arg verdict "${verdict}" \
        --argjson nodes "$(jq 'length' <<< "${nodes}")" --argjson violations "$(jq 'length' <<< "${violations}")" \
        --argjson waived "$(jq '.waived // [] | length' <<< "${result}")" --argjson covered "$(jq '.covered // [] | length' <<< "${result}")" \
        --argjson evidence "$(jq '.evidence // [] | length' <<< "${result}")" \
        '. + [{manifest: $manifest, slug: $slug, report: $report, verdict: $verdict, nodes: $nodes, violations: $violations,
            waived: $waived, covered: $covered, evidence: $evidence}]' <<< "${INDEX}")
    if [[ "${JUNIT}" == true ]]; then
        # One test case per rule: each forbidden package and feature pattern,
        # and each of the preset's rules.
        cases=$(rs_rules_junit_cases "${verdict}" "${reason}" <<< "${result}")
        suite=${PARAM_REPORT_NAME}
        if [[ "${RS_TREE_MULTI}" == true ]]; then
            suite="${PARAM_REPORT_NAME}-${slug}"
        fi
        SUITES=$(jq -c --arg name "${suite}" --slurpfile cases <(printf '%s' "${cases}") '. + [{name: $name, cases: $cases[0]}]' <<< "${SUITES}")
    fi
done
rm -f "${RS_TREE_LOG}"
# With one manifest, the run record names the cargo tree call whose output
# decided; with several, the arguments their calls share.
if [[ "${RS_TREE_MULTI}" != true ]]; then
    # shellcheck disable=SC2034 # read by rs_run_record
    RS_ARGS=("${RS_TREE_LAST_ARGS[@]}")
fi

if [[ "${RS_TREE_MULTI}" == true ]]; then
    jq '{selections: .}' <<< "${INDEX}" > "${RS_BASE}.json"
    RS_REPORTS+=("${RS_BASE}.json")
fi
# shellcheck disable=SC2034 # read by rs_run_record
RS_COUNTS=$(jq -c '{selections: length, nodes: (map(.nodes) | add), violations: (map(.violations) | add),
    waived: (map(.waived) | add), covered: (map(.covered) | add), evidence: (map(.evidence) | add),
    skipped: ([.[] | select(.verdict == "skipped")] | length)}' <<< "${INDEX}")
# A waiver that accepted nothing in any graph the step checked: the rule no
# longer fails there, or the waiver names the wrong rule, version or packages.
UNUSED="[]"
if [[ "${RS_PRESET}" != null && "${EVALUATED}" == true ]]; then
    # shellcheck disable=SC2016 # jq program, not shell
    UNUSED=$(jq -c --slurpfile used <(printf '%s' "${WAIVED_USED}") '[.[] | . as $w | select(any($used[0][]; . == $w) | not)]' <<< "${RS_WAIVERS}")
    RS_COUNTS=$(jq -c --argjson unused "$(jq 'length' <<< "${UNUSED}")" '. + {unused_waivers: $unused}' <<< "${RS_COUNTS}")
    # JUnit has a case for each, failed when unused_waivers is deny (which
    # fails the step) and skipped when it is warn, in a suite of its own.
    if [[ "${UNUSED}" != "[]" && "${RS_UNUSED_WAIVERS}" != allow ]]; then
        # shellcheck disable=SC2016 # jq program, not shell
        SUITES=$(jq -c --arg name "${PARAM_REPORT_NAME}-waivers" --arg mode "${RS_UNUSED_WAIVERS}" --slurpfile unused <(printf '%s' "${UNUSED}") \
            "${RS_TREE_JQ}${RS_RULES_JQ}"'. + [{name: $name, cases: [$unused[0][] | {classname: "tree-forbid.unused-waiver", name: "\(.rule)\({for} | scope)",
                status: (if $mode == "deny" then "failed" else "skipped" end),
                message: "preset_waivers waives \(.rule)\(scope), which accepted no violation in any graph this step checked.",
                detail: .reason}]}]' <<< "${SUITES}")
    fi
fi
if [[ "${JUNIT}" == true ]]; then
    rs_junit_suites "${RS_OUT}/junit/${PARAM_REPORT_NAME}.xml" "${SUITES}"
    RS_REPORTS+=("${RS_OUT}/junit/${PARAM_REPORT_NAME}.xml")
fi
if [[ "${RS_PRESET}" != null ]]; then
    # shellcheck disable=SC2016,SC2034 # jq program, not shell; read by rs_run_record
    RS_RUN_PRESET=$(jq -c --slurpfile rules <(printf '%s' "${RS_RULES}") --slurpfile waivers <(printf '%s' "${RS_WAIVERS}") \
        --slurpfile used <(printf '%s' "${WAIVED_USED}") --argjson evaluated "${EVALUATED}" \
        '. + {rules: [$rules[0][] | select(.source == "preset") | .id],
            waivers: [$waivers[0][] | . + {used: (if $evaluated then (. as $w | any($used[0][]; . == $w)) else null end)}]}' <<< "${RS_PRESET}")
fi

FINDINGS=false
OUTCOME=passed
if [[ "$(jq '.violations' <<< "${RS_COUNTS}")" -gt 0 || ( "${RS_UNUSED_WAIVERS}" == deny && "${UNUSED}" != "[]" )
    || ( "${RS_UNRESOLVED_EVIDENCE}" == deny && "${EVIDENCE}" != "[]" ) ]]; then
    FINDINGS=true
    OUTCOME=findings
    if [[ "${REPORT_ONLY}" == true ]]; then
        OUTCOME=findings-reported
    fi
elif [[ "$(jq '.skipped == .selections' <<< "${RS_COUNTS}")" == true ]]; then
    OUTCOME=skipped
fi
if [[ "${RUN_RECORD}" == true ]]; then
    rs_run_record "${RS_BASE}.run-record.json" tree_forbid "${OUTCOME}" "${RS_TREE_CODE:-0}" "${STARTED}"
fi
if [[ "${OUTCOME}" == skipped ]]; then
    echo "Skipped: ${REACHABLE} is not in the graph of ${REACHABLE_FROM:-${RS_TREE_PACKAGE:-the selection}}, so nothing was checked."
    exit 0
fi

LEVEL=ERROR
if [[ "${REPORT_ONLY}" == true ]]; then
    LEVEL=WARN
fi
# Each broken rule of the preset once, with why it matters: the log above has
# each violation's path and the fix.
if [[ "${PRESET_VIOLATIONS}" != "[]" ]]; then
    # shellcheck disable=SC2016 # jq program, not shell
    jq -r --arg level "${LEVEL}" "${RS_TREE_JQ}${RS_RULES_JQ}"'. as $all | [.[].rule] | unique_in_order(.)[] as $rule | [$all[] | select(.rule == $rule)]
        | "\($level): \($rule)\(if .[0].disposition == "review" then " (review)" else "" end): \(.[0].reason) Found: \([.[].found] | unique_in_order(.) | join(", "))."' \
        <<< "${PRESET_VIOLATIONS}" >&2
    DOCS=$(jq -r '.docs // empty' <<< "${RS_PRESET}")
    if [[ -n "${DOCS}" ]]; then
        echo "${LEVEL}: Each rule's fix is in the log above, and in ${DOCS}." >&2
    fi
fi
# What the graph can't show: the release proves it elsewhere, and a waiver
# records where. It fails the step only when unresolved_evidence is deny.
if [[ "${EVIDENCE}" != "[]" ]]; then
    EVIDENCE_LEVEL=WARN
    if [[ "${RS_UNRESOLVED_EVIDENCE}" == deny ]]; then
        EVIDENCE_LEVEL=${LEVEL}
    fi
    # shellcheck disable=SC2016 # jq program, not shell
    jq -r --arg level "${EVIDENCE_LEVEL}" "${RS_TREE_JQ}${RS_RULES_JQ}"'. as $all | [.[].rule] | unique_in_order(.)[] as $rule | [$all[] | select(.rule == $rule)]
        | "\($level): \($rule) needs evidence from outside the graph (\([.[].found] | unique_in_order(.) | join(", "))): what to show is in the log above."' \
        <<< "${EVIDENCE}" >&2
fi
if [[ "${UNUSED}" != "[]" && "${RS_UNUSED_WAIVERS}" != allow ]]; then
    UNUSED_LEVEL=WARN
    if [[ "${RS_UNUSED_WAIVERS}" == deny ]]; then
        UNUSED_LEVEL=${LEVEL}
    fi
    # shellcheck disable=SC2016 # jq program, not shell
    jq -r --arg level "${UNUSED_LEVEL}" "${RS_TREE_JQ}${RS_RULES_JQ}"'.[] | "\($level): preset_waivers waives \(.rule)\(scope), which accepted no violation in any graph this step checked. Remove it, or check its rule and the packages it names."' \
        <<< "${UNUSED}" >&2
fi

TOTAL=$(jq '.violations' <<< "${RS_COUNTS}")
MESSAGE="cargo tree's graph holds no forbidden package or feature."
if [[ "${RS_PRESET}" != null ]]; then
    PRESET_LABEL=$(jq -r '"\(.name) (revision \(.revision), \(.tier) tier)"' <<< "${RS_PRESET}")
    MESSAGE="cargo tree's graph breaks no rule of preset ${PRESET_LABEL}."
    if [[ "${RS_RULES}" != "$(jq -c '[.[] | select(.source == "preset")]' <<< "${RS_RULES}")" ]]; then
        MESSAGE="cargo tree's graph breaks no rule of preset ${PRESET_LABEL}, and holds no forbidden package or feature."
    fi
fi
if [[ "${TOTAL}" -gt 0 ]]; then
    MESSAGE="cargo tree's graph holds ${TOTAL} forbidden packages or features."
    if [[ "${RS_PRESET}" != null ]]; then
        PRESET_COUNT=$(jq 'length' <<< "${PRESET_VIOLATIONS}")
        PARTS=""
        if [[ "${PRESET_COUNT}" -gt 0 ]]; then
            BROKEN=$(jq '[.[].rule] | unique | length' <<< "${PRESET_VIOLATIONS}")
            PARTS="breaks ${BROKEN} rule(s) of preset ${PRESET_LABEL}, with ${PRESET_COUNT} violation(s)"
        fi
        if [[ "${TOTAL}" -gt "${PRESET_COUNT}" ]]; then
            PARTS="${PARTS:+${PARTS}, and }holds $((TOTAL - PRESET_COUNT)) forbidden packages or features"
        fi
        MESSAGE="cargo tree's graph ${PARTS}."
    fi
    if [[ "${RS_TREE_MULTI}" == true ]]; then
        MESSAGE="${MESSAGE} In: $(jq -r '[.[] | select(.verdict == "failed") | .manifest] | join(", ")' <<< "${INDEX}")."
    fi
elif [[ "${FINDINGS}" == true ]]; then
    MESSAGE=""
    if [[ "${RS_UNUSED_WAIVERS}" == deny && "${UNUSED}" != "[]" ]]; then
        MESSAGE="preset_waivers has $(jq 'length' <<< "${UNUSED}") unused waivers, and unused_waivers is deny."
    fi
    if [[ "${RS_UNRESOLVED_EVIDENCE}" == deny && "${EVIDENCE}" != "[]" ]]; then
        MESSAGE="${MESSAGE:+${MESSAGE} }Evidence from outside the graph is still needed for $(jq -r '[.[].rule] | unique | join(", ")' <<< "${EVIDENCE}"), and unresolved_evidence is deny: waive each rule with where its evidence is kept."
    fi
elif [[ "${EVIDENCE}" != "[]" ]]; then
    MESSAGE="${MESSAGE} Evidence from outside the graph is still needed for $(jq -r '[.[].rule] | unique | join(", ")' <<< "${EVIDENCE}")."
fi
rs_gate "${FINDINGS}" "${REPORT_ONLY}" "${MESSAGE}"
