#!/bin/bash

# The rules tree_forbid checks a dependency graph against: the patterns of its
# forbidden_packages and forbidden_features parameters, and the named rules of
# a preset from scripts/lib/tree_presets.json, which the command passes as
# SCRIPT_TREE_PRESETS_JSON. One engine evaluates both, so a preset rule is a
# named, documented bundle of the same patterns, with a reason and a fix.
# tree_forbid passes this file as SCRIPT_TREE_RULES_LIB and evals it after
# SCRIPT_CARGO_TREE_LIB, whose RS_TREE_JQ (glob_match) RS_RULES_JQ builds on,
# so it only defines functions and variables.
#
# A rule is {id, source, effect, packages | features, if_present, reason,
# remedy}:
#   - source is parameter (id is the pattern itself) or preset (id is the
#     rule's ID, such as FIPS-BACKEND-RING, and reason and remedy explain it)
#   - effect forbid with packages: no package whose name matches one of the
#     patterns may be in the graph
#   - effect forbid with features (crate:feature): no matching crate may have
#     a matching feature enabled
#   - effect require with features: every matching crate must have a
#     matching feature enabled; the rule doesn't apply when no crate matches
#   - effect require with packages: a matching package must be in the graph
#     whenever a package if_present names is (always, without if_present)
#
# A waiver ({rule, via, reason}, from preset_waivers) accepts a preset rule's
# violations: all of them, or with via, those of a package whose every direct
# dependent is a package via names, as cargo-deny's wrappers do.

# jq functions, after RS_TREE_JQ, over the lines tree_lines parsed:
# - evaluate($rules; $waivers): {violations, waived, rules}, where rules is
#   each rule's {id, source, status, violations, waived}, and status is
#   passed, failed, waived (every violation waived) or not-applicable
# - describe: one violation as the line the log prints
# - found: what a violation found, in a few words, for summaries
# shellcheck disable=SC2016 # jq program, not shell
RS_RULES_JQ='
    def unique_in_order(f): reduce .[] as $x ({seen: {}, out: []};
        ($x | f | tojson) as $k | if .seen[$k] then . else .seen[$k] = true | .out += [$x] end) | .out;
    def globs_re: "^(?:" + (map(glob_re | .[1:-1]) | join("|")) + ")$";
    def matching($names; $globs): ($globs | globs_re) as $re
        | [$names[] | select(test($re)) | {key: ., value: true}] | from_entries;
    def feature_pattern: {krate: (split(":")[0]), feature: (split(":")[1:] | join(":"))};
    def dependents: reduce (.[] | select(.depth > 0)) as $l ({}; .[$l.key] += [$l.path[-2] | split(" ")[0]]) | map_values(unique);
    def rule_eval($lines; $names): . as $r
        | if $r.packages then
            matching($names; $r.packages) as $hit
            | [$lines[] | select($hit[.name])] as $found
            | if $r.effect == "forbid" then
                {applies: true, findings: [($found | unique_in_order(.key))[] | . as $l
                    | {kind: "package", pattern: first($r.packages[] | select(. as $g | $l.name | glob_match($g))),
                        package: .key, feature: null, path}]}
              else
                (if ($r.if_present // []) == [] then [null]
                 else matching($names; $r.if_present) as $trigger | [$lines[] | select($trigger[.name])][:1] end) as $triggers
                | if ($triggers | length) == 0 then {applies: false, findings: []}
                  elif ($found | length) > 0 then {applies: true, findings: []}
                  else {applies: true, findings: [$triggers[0] | {kind: "missing-package", pattern: ($r.packages | join(" ")),
                      package: (if . == null then null else .key end), feature: null, path: (if . == null then null else .path end)}]}
                  end
              end
          else
            [$r.features[] | feature_pattern | . as $fp | (.feature | glob_re) as $re
                | matching($names; [$fp.krate]) as $hit
                | $lines[] | select($hit[.name]) | {line: ., fp: $fp, on: [.features[] | select(test($re))]}] as $checked
            | if $r.effect == "forbid" then
                {applies: true, findings: ([$checked[] | .line as $l | .fp as $fp | .on[]
                    | {kind: "feature", pattern: "\($fp.krate):\($fp.feature)", package: $l.key, feature: ., path: $l.path}]
                    | unique_in_order([.package, .feature]))}
              else
                {applies: (($checked | length) > 0), findings: ([$checked[] | select(.on == [])
                    | {kind: "missing-feature", pattern: "\(.fp.krate):\(.fp.feature)", package: .line.key, feature: .fp.feature, path: .line.path}]
                    | unique_in_order([.package, .pattern]))}
              end
          end;
    def waive($waiver; $deps):
        reduce .[] as $v ({violations: [], waived: []};
            if $waiver == null then .violations += [$v]
            elif $waiver.via == null then .waived += [$v + {waiver: $waiver}]
            else ($deps[$v.package // ""] // []) as $d | ($waiver.via | globs_re) as $re
                | [$d[] | select(test($re) | not)] as $others
                | if ($d | length) > 0 and ($others | length) == 0 then .waived += [$v + {waiver: $waiver}]
                  else .violations += [$v + {waiver_gap: {via: $waiver.via, other_dependents: $others}}] end
            end);
    def evaluate($rules; $waivers): . as $lines
        | ($lines | map(.name) | unique) as $names
        | ($lines | dependents) as $deps
        | [$rules[] | . as $r | rule_eval($lines; $names) as $e
            | ([$waivers[] | select(.rule == $r.id and $r.source == "preset")] | first) as $waiver
            | ($e.findings | map({rule: $r.id, source: $r.source} + . + {reason: $r.reason, remedy: $r.remedy}) | waive($waiver; $deps)) as $w
            | {id: $r.id, source: $r.source, applies: $e.applies} + $w] as $evals
        | {violations: [$evals[].violations[]], waived: [$evals[].waived[]],
            rules: [$evals[] | {id, source,
                status: (if .applies | not then "not-applicable" elif .violations != [] then "failed" elif .waived != [] then "waived" else "passed" end),
                violations: (.violations | length), waived: (.waived | length)}]};
    def found: if .kind == "feature" then "\(.package) with \(.feature)"
        elif .kind == "missing-feature" then "\(.package) without \(.feature)"
        elif .kind == "missing-package" then (if .package == null then "no \(.pattern)" else "\(.package) without \(.pattern)" end)
        else .package end;
    def reached: if .path == null then "" else ", reached by \(.path | join(" -> "))" end;
    def describe:
        if .kind == "package" then "forbidden: \(.package) (\(.rule))\(reached)"
        elif .kind == "feature" then "forbidden: \(.package) with feature \(.feature) (\(.rule))\(reached)"
        elif .kind == "missing-feature" then "missing: \(.package) without feature \(.feature) (\(.rule))\(reached)"
        elif .package == null then "missing: \(.pattern) (\(.rule)), which the graph must hold"
        else "missing: \(.pattern) (\(.rule)), required with \(.package)\(reached)" end;
'

# rs_rules_params: reads the rules' parameters, stopping the step on any value
# it can't take, before cargo tree runs, and sets
#   RS_RULES             every rule, the parameters' then the preset's, as JSON
#   RS_PRESET            the preset as {name, title, tier, revision,
#                        catalog_sha256, docs}, or null
#   RS_WAIVERS           preset_waivers as a JSON array of {rule, via, reason}
#   RS_UNUSED_WAIVERS    allow, warn or deny
#   RS_FORBIDDEN         forbidden_packages' patterns, as a JSON array
#   RS_FORBIDDEN_FEATURES  forbidden_features' patterns, as a JSON array
rs_rules_params() {
    local pattern preset tier packages=() features=() names
    rs_list_lines forbidden_packages "${PARAM_FORBIDDEN_PACKAGES}"
    packages=(${RS_LIST[@]+"${RS_LIST[@]}"})
    for pattern in ${packages[@]+"${packages[@]}"}; do
        if ! rs_match "${pattern}" '^[A-Za-z0-9_*?-]+$'; then
            echo "ERROR: forbidden_packages takes crate names, with * and ? as wildcards, not '${pattern}'." >&2
            exit 1
        fi
    done
    rs_list_lines forbidden_features "${PARAM_FORBIDDEN_FEATURES}"
    features=(${RS_LIST[@]+"${RS_LIST[@]}"})
    for pattern in ${features[@]+"${features[@]}"}; do
        if ! rs_match "${pattern}" '^[A-Za-z0-9_*?-]+:[^:]+$'; then
            echo "ERROR: forbidden_features takes crate:feature, such as index:writer, with * and ? as wildcards, not '${pattern}'." >&2
            exit 1
        fi
    done
    RS_FORBIDDEN=$(jq -nc --args '$ARGS.positional' ${packages[@]+"${packages[@]}"})
    RS_FORBIDDEN_FEATURES=$(jq -nc --args '$ARGS.positional' ${features[@]+"${features[@]}"})
    # shellcheck disable=SC2016 # jq program, not shell
    RS_RULES=$(jq -nc --slurpfile packages <(printf '%s' "${RS_FORBIDDEN}") --slurpfile features <(printf '%s' "${RS_FORBIDDEN_FEATURES}") \
        '[($packages[0][] | {id: ., source: "parameter", effect: "forbid", packages: [.]}),
          ($features[0][] | {id: ., source: "parameter", effect: "forbid", features: [.]})]')

    preset=${PARAM_PRESET}
    tier=${PARAM_PRESET_TIER}
    RS_UNUSED_WAIVERS=${PARAM_UNUSED_WAIVERS}
    case "${RS_UNUSED_WAIVERS}" in
        allow | warn | deny) ;;
        *)
            echo "ERROR: unused_waivers must be allow, warn or deny, not '${RS_UNUSED_WAIVERS}'." >&2
            exit 1
            ;;
    esac
    case "${tier}" in
        standard | strict) ;;
        *)
            echo "ERROR: preset_tier must be standard or strict, not '${tier}'." >&2
            exit 1
            ;;
    esac
    RS_PRESET=null
    RS_WAIVERS="[]"
    if [[ -z "${preset}" ]]; then
        if [[ "${tier}" != standard ]]; then
            echo "ERROR: preset_tier is ${tier}, but preset is empty. Name the preset whose ${tier} tier to check." >&2
            exit 1
        fi
        if [[ -n "${PARAM_PRESET_WAIVERS//[[:space:]]/}" ]]; then
            echo "ERROR: preset_waivers is set, but preset is empty. Waivers accept a preset's rules; name the preset." >&2
            exit 1
        fi
        if [[ ${#packages[@]} -eq 0 && ${#features[@]} -eq 0 ]]; then
            echo "ERROR: forbidden_packages, forbidden_features and preset are all empty, so there is nothing to check." >&2
            exit 1
        fi
        return 0
    fi
    rs_preset_load "${preset}" "${tier}"
    rs_preset_waivers "${PARAM_PRESET_WAIVERS}"
}

# rs_preset_load NAME TIER: adds preset NAME's rules for TIER (standard, or
# strict, which also checks the standard rules) to RS_RULES, with each rule's
# remedy for NAME, and sets RS_PRESET and RS_PRESET_CATALOG (the catalog).
rs_preset_load() {
    local name=$1 tier=$2 names title revision docs sha
    if [[ -z "${SCRIPT_TREE_PRESETS_JSON:-}" ]] || ! RS_PRESET_CATALOG=$(jq -c '.' <<< "${SCRIPT_TREE_PRESETS_JSON}" 2> /dev/null) \
        || [[ "$(jq '.format' <<< "${RS_PRESET_CATALOG}")" != 1 ]]; then
        echo "ERROR: The preset catalog was not loaded: SCRIPT_TREE_PRESETS_JSON is empty, or isn't the orb's tree_presets.json." >&2
        exit 1
    fi
    if [[ "$(jq --arg name "${name}" '.presets | has($name)' <<< "${RS_PRESET_CATALOG}")" != true ]]; then
        names=$(jq -r '.presets | keys | join(", ")' <<< "${RS_PRESET_CATALOG}")
        echo "ERROR: preset must be one of ${names}, or empty, not '${name}'." >&2
        exit 1
    fi
    title=$(jq -r --arg name "${name}" '.presets[$name].title' <<< "${RS_PRESET_CATALOG}")
    revision=$(jq -r --arg name "${name}" '.presets[$name].revision' <<< "${RS_PRESET_CATALOG}")
    docs=$(jq -r '.docs // ""' <<< "${RS_PRESET_CATALOG}")
    # As the file is in the orb's source, ending in one newline, whatever the
    # step's environment kept of it.
    sha=$(printf '%s\n' "$(printf '%s' "${SCRIPT_TREE_PRESETS_JSON}")" | sha256sum | awk '{ print $1 }')
    # shellcheck disable=SC2016 # jq program, not shell
    RS_PRESET=$(jq -nc --arg name "${name}" --arg title "${title}" --arg tier "${tier}" --argjson revision "${revision}" \
        --arg sha "${sha}" --arg docs "${docs}" \
        '{name: $name, title: $title, tier: $tier, revision: $revision, catalog_sha256: $sha, docs: (if $docs == "" then null else $docs end)}')
    # shellcheck disable=SC2016 # jq program, not shell
    RS_RULES=$(jq -c --arg name "${name}" --arg tier "${tier}" --slurpfile rules <(printf '%s' "${RS_RULES}") '$rules[0] + [.rules[]
        | select(.presets | index($name)) | select($tier == "strict" or .tier == "standard")
        | {id, source: "preset", title, tier, effect, packages, features, if_present, reason,
            remedy: (if (.remedy | type) == "object" then .remedy[$name] else .remedy end), references: (.references // [])}
        | with_entries(select(.value != null))]' <<< "${RS_PRESET_CATALOG}")
}

# rs_preset_waivers VALUE: parses preset_waivers, one waiver a line:
#   RULE-ID: reason
#   RULE-ID via PACKAGE[, PACKAGE...]: reason
# Blank lines and lines starting with # are skipped. Values are taken as
# written: a reason is text for a reader, never expanded. Sets RS_WAIVERS.
# A waiver that names no rule of the preset at its tier, names one twice, has
# no reason, or scopes a rule that has no package to scope with via, stops
# the step: each is a waiver that wouldn't do what it says.
rs_preset_waivers() {
    local line id via reason pattern known name tier patterns=()
    local -A seen=()
    name=$(jq -r '.name' <<< "${RS_PRESET}")
    tier=$(jq -r '.tier' <<< "${RS_PRESET}")
    while IFS= read -r line || [[ -n "${line}" ]]; do
        line=${line%$'\r'}
        line=${line#"${line%%[![:space:]]*}"}
        line=${line%"${line##*[![:space:]]}"}
        if [[ -z "${line}" || "${line}" == '#'* ]]; then
            continue
        fi
        if ! rs_match "${line}" '^([A-Z][A-Z0-9]*(-[A-Z0-9]+)+)([[:space:]]+via[[:space:]]+([^:]*[^:[:space:]]))?[[:space:]]*:[[:space:]]*(.*)$'; then
            echo "ERROR: preset_waivers takes one waiver a line, as RULE-ID: reason or RULE-ID via PACKAGE: reason, not '${line}'." >&2
            exit 1
        fi
        id=${BASH_REMATCH[1]}
        via=${BASH_REMATCH[4]}
        reason=${BASH_REMATCH[5]}
        if [[ -z "${reason}" ]]; then
            echo "ERROR: preset_waivers waives ${id} without a reason. Say why the rule's violation is acceptable, after the colon." >&2
            exit 1
        fi
        if [[ -n "${seen[${id}]:-}" ]]; then
            echo "ERROR: preset_waivers waives ${id} twice. Give it one line, with every package its via allows." >&2
            exit 1
        fi
        seen[${id}]=1
        # shellcheck disable=SC2016 # jq program, not shell
        known=$(jq -r --arg id "${id}" --arg name "${name}" 'first(.rules[] | select(.id == $id)) // null
            | if . == null then "unknown" elif (.presets | index($name)) == null then "other-preset" else .tier end' <<< "${RS_PRESET_CATALOG}")
        case "${known}" in
            unknown)
                echo "ERROR: preset_waivers waives ${id}, which is not a rule of any preset. Check its spelling against the rule IDs the log and reports name." >&2
                exit 1
                ;;
            other-preset)
                echo "ERROR: preset_waivers waives ${id}, which is not a rule of preset ${name}, so the waiver would accept nothing." >&2
                exit 1
                ;;
            strict)
                if [[ "${tier}" != strict ]]; then
                    echo "ERROR: preset_waivers waives ${id}, a strict-tier rule, but preset_tier is ${tier}, so the rule isn't checked." >&2
                    echo "  Remove the waiver, or set preset_tier to strict." >&2
                    exit 1
                fi
                ;;
        esac
        if [[ -n "${via}" ]]; then
            # shellcheck disable=SC2016 # jq program, not shell
            if [[ "$(jq -r --arg id "${id}" 'first(.rules[] | select(.id == $id)) | .effect == "require" and .packages != null' <<< "${RS_PRESET_CATALOG}")" == true ]]; then
                echo "ERROR: preset_waivers scopes ${id} with via, but it requires a package that is missing, which has no dependents to scope by." >&2
                exit 1
            fi
            # Split, never expanded: serde* is a pattern, not files.
            read -r -a patterns <<< "${via//,/ }"
            for pattern in "${patterns[@]}"; do
                if ! rs_match "${pattern}" '^[A-Za-z0-9_*?-]+$'; then
                    echo "ERROR: preset_waivers' via takes crate names, with * and ? as wildcards, separated by commas or spaces, not '${pattern}' (in ${id})." >&2
                    exit 1
                fi
            done
        fi
        # shellcheck disable=SC2016 # jq program, not shell
        RS_WAIVERS=$(jq -c --arg id "${id}" --arg via "${via}" --arg reason "${reason}" \
            '. + [{rule: $id, via: (if $via == "" then null else [$via | splits("[, \t]+") | select(. != "")] end), reason: $reason}]' <<< "${RS_WAIVERS}")
    done <<< "${PARAM_PRESET_WAIVERS}"
}

# rs_rules_log < RESULT: prints what evaluate found, a rule at a time: each
# violation with the path to it, then, for a preset rule, why it matters and
# how to fix it, once; then each waived violation with its waiver.
rs_rules_log() {
    # shellcheck disable=SC2016 # jq program, not shell
    jq -r "${RS_TREE_JQ}${RS_RULES_JQ}"'. as $result
        | ($result.rules[] | select(.status == "failed") | .id as $id
            | [$result.violations[] | select(.rule == $id)] as $found
            | ($found[] | "  \(describe)",
                (.waiver_gap // empty | "    not waived: the waiver for \($id) covers it only via \(.via | join(", ")), "
                    + (if .other_dependents == [] then "and nothing depends on it" else "but it is also a direct dependency of \(.other_dependents | join(", "))" end) + ".")),
              ($found[0] | select(.source == "preset") | "    why: \(.reason)", "    fix: \(.remedy)")),
          ($result.waived[] | "  waived: \(.package // .pattern) (\(.rule))\(if .waiver.via then " via \(.waiver.via | join(", "))" else "" end): \(.waiver.reason)")'
}

# rs_rules_junit_cases VERDICT REASON < RESULT: the JUnit test cases for
# one selection, one per rule, as rs_junit_suites takes them: a parameter's
# pattern as tree-forbid.package or tree-forbid.feature, a preset's rule as
# tree-forbid.preset.<name>, named by its ID. A waived rule is skipped with
# its waiver's reason; so is one that doesn't apply, and every rule of a
# selection only_if_reachable skipped. RESULT, on stdin, is evaluate's
# output, or {} when the selection was skipped.
rs_rules_junit_cases() {
    local verdict=$1 reason=$2
    # shellcheck disable=SC2016 # jq program, not shell
    jq -c --slurpfile rules <(printf '%s' "${RS_RULES}") --slurpfile preset <(printf '%s' "${RS_PRESET}") \
        --arg verdict "${verdict}" --arg reason "${reason}" "${RS_TREE_JQ}${RS_RULES_JQ}"'. as $result | $preset[0] as $preset
        | [$rules[0][] | . as $r
            | (if .source == "preset" then "tree-forbid.preset.\($preset.name)" elif .packages then "tree-forbid.package" else "tree-forbid.feature" end) as $class
            | ([$result.rules[]? | select(.id == $r.id)] | first) as $status
            | [$result.violations[]? | select(.rule == $r.id)] as $found
            | [$result.waived[]? | select(.rule == $r.id)] as $waived
            | {classname: $class, name: .id}
            + if $verdict == "skipped" then {status: "skipped", message: $reason}
              elif $status.status == "failed" then {status: "failed",
                message: (if $r.source == "preset" then "\($r.reason) Found: \([$found[] | found] | join(", "))."
                    else "forbidden: \([$found[] | .package + (if .feature then " with feature " + .feature else "" end)] | join(", "))" end),
                detail: (if $r.source == "preset" then [($found[] | describe), "fix: \($r.remedy)"] else [$found[] | .path | join(" -> ")] end | join("\n"))}
              elif $status.status == "waived" then {status: "skipped",
                message: "waived\(if $waived[0].waiver.via then " via \($waived[0].waiver.via | join(", "))" else "" end): \($waived[0].waiver.reason)"}
              elif $status.status == "not-applicable" then {status: "skipped",
                message: "not applicable: no package in the graph matches \(if $r.features then [$r.features[] | split(":")[0]] else $r.if_present end | join(", "))"}
              else {status: "passed"} end]'
}
