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
# A rule is {id, source, effect, disposition, packages | features,
# if_present, versions, unless, unless_via, allowed_via, waive_by_version,
# covers, reason, remedy, notes}:
#   - source is parameter (id is the pattern itself) or preset (id is the
#     rule's ID, such as FIPS-BACKEND-RING, and reason and remedy explain it)
#   - effect forbid with packages: no package whose name matches one of the
#     patterns may be in the graph, at a version one of versions' requirements
#     (such as ">=0.14") meets, or at any version without versions
#   - effect forbid with features (crate:feature): no matching crate may have
#     a matching feature enabled
#   - effect require with features: every matching crate must have a
#     matching feature enabled; the rule doesn't apply when no crate matches
#   - versions limits a features rule too, to the matching crates at a version
#     one of its requirements meets
#   - effect require with packages: a matching package must be in the graph
#     whenever a package if_present names is (always, without if_present)
#   - provider_for (require with packages): each matching package context
#     must have a direct dependent in packages, at the indicated subject
#     versions. A provider for another version cannot satisfy this check.
#   - exclude_packages: exact names to exclude from a forbidden family
#   - unless (forbid with packages): crate:feature patterns that put a
#     forbidden package on the selected module, such as
#     openssl-sys:aws-lc-fips. The package is accepted where a crate one
#     pattern names is that package or beneath it, and every such crate there
#     has the feature
#   - unless_via (with unless): the only packages that may depend directly on
#     a forbidden package that is itself a crate unless names. Beneath any
#     other, such as a C library that finds OpenSSL through openssl-sys's
#     build but may link the system's, it is still a finding
#   - allowed_via (forbid with packages): the packages that may depend on a
#     forbidden package directly; it is a finding only where something else
#     does, or where it is a root of the graph
#   - waive_by_version (evidence rules): the evidence holds for one version of
#     the package only, so a waiver must name the version
#   - disposition (preset rules): deny, the default, and review fail the step
#     until a waiver accepts the violation (review marks a finding that needs
#     a decision, such as whether a client's password login ever runs);
#     evidence lists what the graph can't show, such as which module a FIPS
#     build links, for the release to prove elsewhere, and fails the step only
#     when unresolved_evidence is deny (tree_forbid.sh decides that)
#   - covers (preset rules): patterns of the rule IDs whose findings beneath
#     this rule's flagged packages it accounts for (see evaluate)
#
# A waiver ({rule, for, via, reason}, from preset_waivers) accepts a preset
# rule's violations: all of them, or with for, those of the packages for names
# (name, or name@version for that version only), and with via, those of a
# package whose every direct dependent is a package via names, as cargo-deny's
# wrappers do. A rule can have several waivers, each with its own for.

# jq functions, after RS_TREE_JQ, over the lines tree_lines parsed:
# - evaluate($rules; $waivers): {violations, waived, covered, evidence,
#   rules}, where rules is each rule's {id, source, disposition, status,
#   violations, waived, covered, evidence}, and status is passed, failed,
#   evidence-required, waived (every finding waived), covered (every finding
#   covered) or not-applicable. A preset rule's finding of a package
#   (forbidden, or with a forbidden feature) is covered when every path from
#   a root to it passes through another package flagged by the same rule, or
#   by a rule whose covers names this rule's ID: removing or waiving that
#   package settles both, and the report names the topmost flagged package
#   instead of every crate beneath it, each covered one with the reported
#   flagged packages above it (covered_by). Coverage never crosses to a rule
#   no covers names, so a waiver of one rule can't accept another rule's
#   finding beneath it. Each violation carries the notes of its rule whose
#   via names the violating package or a package above it: what that client
#   needs, such as the feature that picks the FIPS build.
# - describe: one finding as the line the log prints, after verdict
# - found: what a violation found, in a few words, for summaries
# shellcheck disable=SC2016 # jq program, not shell
RS_RULES_JQ='
    def unique_in_order(f): reduce .[] as $x ({seen: {}, out: []};
        ($x | f | tojson) as $k | if .seen[$k] then . else .seen[$k] = true | .out += [$x] end) | .out;
    def globs_re: "^(?:" + (map(glob_re | .[1:-1]) | join("|")) + ")$";
    def matching($names; $globs): ($globs | globs_re) as $re
        | [$names[] | select(test($re)) | {key: ., value: true}] | from_entries;
    def feature_pattern: {krate: (split(":")[0]), feature: (split(":")[1:] | join(":"))};
    # A version by SemVer precedence: [major, minor, patch] (a partial
    # version padded with zeros) and its pre-release identifiers, numeric
    # ones as numbers, or null without any. Build metadata does not count.
    def semver: (split("+")[0]) as $v | ($v | index("-")) as $i
        | {core: (((if $i == null then $v else $v[:$i] end) | split(".") | map(tonumber)) + [0, 0, 0])[:3],
            pre: (if $i == null then null else $v[$i + 1:] | split(".") | map(if test("^[0-9]+$") then tonumber else . end) end)};
    def ident_cmp($a; $b): if ($a | type) != ($b | type) then (if ($a | type) == "number" then -1 else 1 end)
        elif $a < $b then -1 elif $a > $b then 1 else 0 end;
    # -1, 0 or 1 as version $a precedes, equals or follows $b: a pre-release
    # precedes its release (1.0.0-rc.1 < 1.0.0), and pre-releases compare
    # identifier by identifier, numbers before text, the shorter list first.
    def version_cmp($a; $b): ($a | semver) as $x | ($b | semver) as $y
        | if $x.core < $y.core then -1 elif $x.core > $y.core then 1
          elif $x.pre == $y.pre then 0 elif $x.pre == null then 1 elif $y.pre == null then -1
          else ([range(0; [($x.pre | length), ($y.pre | length)] | min) | ident_cmp($x.pre[.]; $y.pre[.]) | select(. != 0)] | first)
              // (if ($x.pre | length) < ($y.pre | length) then -1 else 1 end) end;
    # Whether a version meets a requirement such as ">=0.13, <0.14": every
    # comparator (>=, >, <=, <, =, or none for =) must hold, by precedence.
    def meets($req): . as $v
        | all($req | split(",")[] | gsub("^\\s+|\\s+$"; "")
            | capture("^(?<op>>=|<=|>|<|=)?\\s*(?<version>[0-9]+(\\.[0-9]+){0,2}(-[0-9A-Za-z.-]+)?)$") // error("a version requirement this command cannot read: \($req)");
            version_cmp($v; .version) as $c
            | if .op == ">=" then $c >= 0 elif .op == ">" then $c > 0 elif .op == "<=" then $c <= 0 elif .op == "<" then $c < 0
              else $c == 0 end);
    def in_versions($reqs): $reqs == null or (.version as $v | any($reqs[]; . as $req | $v | meets($req)));
    def dependents: reduce (.[] | select(.depth > 0)) as $l ({}; .[$l.key] += [$l.path[-2] | split(" ")[0]]) | map_values(unique);
    # The nodes reachable from $start, as an object of node: true, by the
    # edges $children holds, without going past the nodes $stop names.
    def reach($start; $children; $stop):
        {seen: ($start | map({key: ., value: true}) | from_entries), queue: $start, i: 0}
        | until(.i >= (.queue | length); .queue[.i] as $n | .i += 1
            | if $stop[$n] then . else reduce ($children[$n] // [])[] as $c (.;
                if .seen[$c] then . else .seen[$c] = true | .queue += [$c] end) end)
        | .seen;
    def label_name: split(" ")[0];
    # Whether a line is directly beneath a package $allowed names.
    def beneath($allowed): .depth > 0 and (.path[-2] | label_name | test($allowed | globs_re));
    # The lines, as an object of index: true, that surely are or have beneath
    # them a crate whose name matches $krate. A repeated line can stand for any
    # expanded line of its context, and cargo'"'"'s host and target builds of a
    # package can have the same features and other dependencies, so it has the
    # crate only when each of those lines has.
    def surely($krate; $lines; $shape):
        {sure: {}, changed: true}
        | until(.changed | not; .changed = false | reduce range(($lines | length) - 1; -1; -1) as $n (.;
            $lines[$n] as $l | ($n | tostring) as $i
            | if .sure[$i] then .
              elif ($l.name | test($krate)) or (.sure as $s
                | (if $l.repeat then $shape.expanded[$l.ctx] // [] else [$i] end) as $stands
                | $stands != [] and all($stands[]; any(($shape.printed[.] // [])[]; $s[.])))
              then .sure[$i] = true | .changed = true
              else . end))
        | .sure;
    # The lines among the input that $rule'"'"'s unless does not accept. It accepts
    # a line on the selected module: a crate one of its patterns names is that
    # line or beneath it, every such crate there has the feature, and when it
    # is the line itself, the package above it is one unless_via names. $lines
    # are the lines contexts gives, and $shape how they hang together.
    def off_module($rule; $lines; $shape): . as $found
        | [if $found == [] then empty else $rule.unless[] | feature_pattern | ([.krate] | globs_re) as $krate
            | {krate: $krate, feature: (.feature | glob_re), sure: surely($krate; $lines; $shape)} end] as $patterns
        | [$found[] | . as $line
            | [reach([.i | tostring]; $shape.children; {}) | keys[] | $lines[tonumber]] as $here
            | select(any($patterns[]; . as $p
                | $p.sure[$line.i | tostring]
                    and all($here[] | select(.name | test($p.krate)); any(.features[]; test($p.feature)))
                    and ($rule.unless_via == null or ($line.name | test($p.krate) | not) or ($line | beneath($rule.unless_via)))) | not)];
    # Each line with ctx, its package in one feature context (its key and
    # features: resolver 2 builds a build dependency apart from a normal one),
    # i, its index, and pi, the index of the line above it.
    def contexts: reduce .[] as $l ({stack: [], out: []};
            (.out | length) as $i
            | .stack = (.stack[:$l.depth] + [$i])
            | .out += [$l + {ctx: ($l.key + "\t" + ($l.features | join(","))), i: $i,
                pi: (if $l.depth == 0 then null else .stack[$l.depth - 1] end)}])
        | .out;
    # Each package key to the keys of the packages that depend on it directly.
    def parents: reduce (.[] | select(.depth > 0)) as $l ({}; .[$l.key] += [$l.parent]) | map_values(unique);
    # The notes of $rule whose via names the violating package or a package
    # above it, on any path: the client whose features decide it.
    def with_notes($rule; $parents; $names): . as $v
        | (if $v.package == null then [] else reach([$v.package]; $parents; {}) | keys | map($names[.]) end) as $context
        | [($rule.notes // [])[] | . as $n | ($n.via | globs_re) as $re
            | [$context[] | select(test($re))] | unique | select(. != []) | {via: ., text: $n.text}] as $notes
        | if $notes == [] then . else . + {notes: $notes} end;
    # Cargo prints each incoming edge even for a repeated subtree. A
    # provider depends directly on its API, which can also appear elsewhere.
    # Compare the API version, source and features on those incoming edges.
    def provider_eval($rule; $providers):
        def api: [.ctx, .source];
        $rule.provider_for as $target
        | [.[] | select(.name == $target.package and in_versions($target.versions))] as $apis
        | [$apis[] | select(.depth > 0 and $providers[.path[-2] | label_name]) | api] as $bound
        | {applies: ($apis != []), findings: [($apis | unique_in_order(api))[]
            | select(api as $id | any($bound[]; . == $id) | not)
            | {kind: "missing-package", pattern: ($rule.packages | join(" ")), package: .key, feature: null, path}]};
    # The findings of a rule. One of a forbidden package or feature has the
    # lines that break the rule (lines, by index): not one the rule accepts
    # (unless, allowed_via), nor one without the feature, even when another
    # line of the same package breaks the rule.
    def rule_eval($lines; $names; $shape): . as $r
        | if $r.provider_for then
            $lines | provider_eval($r; matching($names; $r.packages))
          elif $r.packages then
            matching($names; $r.packages) as $hit
            | [$lines[] | select($hit[.name]) | select(in_versions($r.versions))
                | select(.name as $name | ($r.exclude_packages // []) | index($name) | not)
                | select($r.allowed_via == null or (beneath($r.allowed_via) | not))]
            | if $r.unless == null then . else off_module($r; $lines; $shape) end | . as $found
            | if $r.effect == "forbid" then
                ($found | reduce .[] as $l ({}; .[$l.key] += [$l.i | tostring])) as $at
                | {applies: true, findings: [($found | unique_in_order(.key))[] | . as $l
                    | {kind: "package", pattern: first($r.packages[] | select(. as $g | $l.name | glob_match($g))),
                        package: .key, feature: null, path, lines: $at[.key]}]}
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
                | $lines[] | select($hit[.name]) | select(in_versions($r.versions))
                | {line: ., fp: $fp, on: [.features[] | select(test($re))]}] as $checked
            | if $r.effect == "forbid" then
                ($checked | reduce .[] as $c ({}; reduce $c.on[] as $f (.; .[$c.line.key][$f] += [$c.line.i | tostring]))) as $at
                | {applies: true, findings: ([$checked[] | .line as $l | .fp as $fp | .on[]
                    | {kind: "feature", pattern: "\($fp.krate):\($fp.feature)", package: $l.key, feature: ., path: $l.path}]
                    | unique_in_order([.package, .feature]) | map(. + {lines: ($at[.package][.feature] | unique)}))}
              else
                {applies: (($checked | length) > 0), findings: ([$checked[] | select(.on == [])
                    | {kind: "missing-feature", pattern: "\(.fp.krate):\(.fp.feature)", package: .line.key, feature: .fp.feature, path: .line.path}]
                    | unique_in_order([.package, .pattern]))}
              end
          end;
    # Whether a waiver names the package a finding is about: any, without for,
    # or one for names, at the version it gives when it gives one.
    def names_package($package): .for == null or ($package != null
        and ($package | capture("^(?:(?:path|git):)?(?<name>[^@]+)@(?<version>.+)$")) as $p
            | any(.for[]; split("@") as $f | ($p.name | glob_match($f[0])) and (($f | length) == 1 or $f[1] == $p.version)));
    # The first waiver that accepts a finding. One with via accepts a package
    # only where every direct dependent on the lines that break the rule (every
    # one, for a missing feature) matches it, and never a root of the graph
    # (such as a workspace member another member also depends on), which
    # nothing above it wraps. A finding none accepts says why the first that
    # names it does not, or which packages the waivers of its rule name
    # instead. $cl are the lines contexts gives.
    def waive($waivers; $cl; $deps; $roots):
        reduce .[] as $v ({violations: [], waived: []};
            if $waivers == [] then .violations += [$v]
            else [$waivers[] | select(names_package($v.package)) | . as $w
                    | if .via == null then {waiver: $w, ok: true}
                      else (if $v.lines then [$v.lines[] | $cl[tonumber] | select(.depth > 0) | .path[-2] | label_name] | unique
                            else $deps[$v.package // ""] // [] end) as $d | (.via | globs_re) as $re
                        | [$d[] | select(test($re) | not)] as $others
                        | ($v.package != null and ($roots | index($v.package)) != null) as $root
                        | {waiver: $w, ok: (($d | length) > 0 and ($others | length) == 0 and ($root | not)),
                            gap: {via: .via, other_dependents: $others, root: $root}}
                      end] as $tried
                | ([$tried[] | select(.ok)] | first) as $accepted
                | if $accepted != null then .waived += [$v + {waiver: $accepted.waiver}]
                  elif $tried != [] then .violations += [$v + {waiver_gap: $tried[0].gap}]
                  else .violations += [$v + {waiver_gap: {for: ([$waivers[].for[]?] | unique)}}] end
            end);
    # A waiver'"'"'s for and via, as it was written after the rule ID.
    def scope: (if .for then " for \(.for | join(", "))" else "" end) + (if .via then " via \(.via | join(", "))" else "" end);
    def evaluate($rules; $waivers): . as $lines
        | ($lines | map(.name) | unique) as $names
        | ($lines | dependents) as $deps
        | ($lines | parents) as $parents
        | ($lines | map({key: .key, value: .name}) | from_entries) as $key_names
        | ($lines | map(select(.depth == 0) | .key) | unique) as $roots
        # Coverage walks the lines cargo tree printed, each with the lines
        # printed beneath it, so a feature one context of a package enables
        # does not cover what another brings in, and cargo'"'"'s host and target
        # builds of a package (cross-compiling) keep their own dependencies,
        # even with the same features. A repeated line, which cargo prints
        # without its dependencies, has those of the lines it repeats.
        | ($lines | contexts) as $cl
        | ($cl | reduce (.[] | select(.depth > 0)) as $l ({}; .[$l.pi | tostring] += [$l.i | tostring])) as $printed
        | ($cl | reduce (.[] | select(.repeat | not)) as $l ({}; .[$l.ctx] += [$l.i | tostring])) as $expanded
        | ($cl | reduce .[] as $l ({}; .[$l.i | tostring] = (if $l.repeat
            then [($expanded[$l.ctx] // [])[] | ($printed[.] // [])[]] | unique else ($printed[$l.i | tostring] // []) end))) as $cchildren
        | ($cl | map(.key)) as $line_keys
        | ($cl | map(select(.depth == 0) | .i | tostring)) as $croots
        | [$rules[] | . as $r | ($r.disposition // "deny") as $disposition | rule_eval($cl; $names; {printed: $printed, expanded: $expanded, children: $cchildren}) as $e
            | {rule: $r, disposition: $disposition,
                applies: (if $disposition == "evidence" then $e.findings != [] else $e.applies end),
                findings: [$e.findings[] | {rule: $r.id, source: $r.source, disposition: $disposition} + .
                    + {reason: $r.reason, remedy: $r.remedy} | with_notes($r; $parents; $key_names)]}] as $evals
        # Each line a preset rule flags (a forbidden package, or one with a
        # forbidden feature), with the IDs of the rules that flag it. An
        # evidence rule flags nothing: it asks for proof, it does not forbid.
        | ([$evals[].findings[] | select(.source == "preset" and .disposition != "evidence")
            | .rule as $rule | .lines[]? | {line: ., rule: $rule}]
            | group_by(.line) | map({key: .[0].line, value: (map(.rule) | unique)}) | from_entries) as $flagged
        | [$evals[] | . as $e
            | [$waivers[] | select(.rule == $e.rule.id and $e.rule.source == "preset")] as $waivers
            # The rules whose flagged packages can cover this rule'"'"'s findings:
            # the rule itself, and the preset rules whose covers names it.
            | (if $e.rule.source == "preset" and $e.disposition != "evidence" then
                [$rules[] | select(.source == "preset") | . as $c | select($c.id == $e.rule.id
                    or (($c.covers // []) != [] and ($e.rule.id | test($c.covers | globs_re)))) | $c.id]
               else [] end) as $coverers
            | (any($e.findings[]; .lines != null) and $coverers != []) as $coverable
            # The lines a covering rule flags.
            | ($flagged | map_values(map(select(. as $id | $coverers | index($id))) | select(. != []))) as $stop
            | (if $coverable then reach($croots; $cchildren; $stop) else null end) as $open
            # A finding is covered when none of the lines that break its rule is
            # reached without passing a line a covering rule flags.
            | [$e.findings[] | . + {hidden: ($coverable and .lines != null and (any(.lines[]; $open[.]) | not))}] as $found
            | ([$found[] | select(.hidden) | .lines[]] | unique) as $hidden
            # For each covered line, the reported flagged packages above it.
            | (if $hidden == [] then {} else
                reduce ($stop | keys[] | select($open[.])) as $top ({};
                    reach($cchildren[$top] // []; $cchildren; {}) as $below
                    | reduce ($hidden[] | select($below[.])) as $h (.; .[$h] += [{package: $line_keys[$top | tonumber], rule: $stop[$top][0]}]))
              end) as $above
            | [$found[] | if .hidden then . + {covered_by: ([.lines[] | ($above[.] // [])[]] | unique)} else . end | del(.hidden)] as $marked
            | [$marked[] | select(.covered_by != null) | del(.lines)] as $covered
            | ([$marked[] | select(.covered_by == null)] | waive($waivers; $cl; $deps; $roots)
                | map_values(map(del(.lines)))) as $w
            | (if $e.disposition == "evidence" then {violations: [], evidence: $w.violations, waived: $w.waived}
               else $w + {evidence: []} end) as $w
            | {id: $e.rule.id, source: $e.rule.source, disposition: $e.disposition, applies: $e.applies, covered: $covered} + $w] as $evals
        | {violations: [$evals[].violations[]], waived: [$evals[].waived[]], covered: [$evals[].covered[]], evidence: [$evals[].evidence[]],
            rules: [$evals[] | {id, source, disposition,
                status: (if .applies | not then "not-applicable" elif .violations != [] then "failed"
                    elif .evidence != [] then "evidence-required" elif .waived != [] then "waived"
                    elif .covered != [] then "covered" else "passed" end),
                violations: (.violations | length), waived: (.waived | length), covered: (.covered | length),
                evidence: (.evidence | length)}]};
    def found: if .kind == "feature" then "\(.package) with \(.feature)"
        elif .kind == "missing-feature" then "\(.package) without \(.feature)"
        elif .kind == "missing-package" then (if .package == null then "no \(.pattern)" else "\(.package) without \(.pattern)" end)
        else .package end;
    def reached: if .path == null then "" else ", reached by \(.path | join(" -> "))" end;
    # What a finding asks for: forbidden or missing (deny), review (a
    # decision a waiver records), or evidence (proof from outside the graph).
    def verdict: (.disposition // "deny") as $d
        | if $d == "review" or $d == "evidence" then $d elif (.kind | startswith("missing")) then "missing" else "forbidden" end;
    def describe: verdict as $v
        | if .kind == "package" then "\($v): \(.package) (\(.rule))\(reached)"
          elif .kind == "feature" then "\($v): \(.package) with feature \(.feature) (\(.rule))\(reached)"
          elif .kind == "missing-feature" then "\($v): \(.package) without feature \(.feature) (\(.rule))\(reached)"
          elif .package == null then "\($v): \(.pattern) (\(.rule)), which the graph must hold"
          else "\($v): \(.pattern) (\(.rule)), required with \(.package)\(reached)" end;
'

# rs_rules_params: reads the rules' parameters, stopping the step on any value
# it can't take, before cargo tree runs, and sets
#   RS_RULES             every rule, the parameters' then the preset's, as JSON
#   RS_PRESET            the preset as {name, title, tier, revision,
#                        catalog_sha256, docs}, or null
#   RS_WAIVERS           preset_waivers as a JSON array of {rule, for, via,
#                        reason}
#   RS_UNUSED_WAIVERS    allow, warn or deny
#   RS_UNRESOLVED_EVIDENCE  warn or deny: whether evidence no waiver records
#                        fails the step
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
    RS_UNRESOLVED_EVIDENCE=${PARAM_UNRESOLVED_EVIDENCE}
    case "${RS_UNRESOLVED_EVIDENCE}" in
        warn | deny) ;;
        *)
            echo "ERROR: unresolved_evidence must be warn or deny, not '${RS_UNRESOLVED_EVIDENCE}'." >&2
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
        | {id, source: "preset", title, tier, effect, disposition: (.disposition // "deny"), packages, features, if_present, versions, provider_for, exclude_packages,
            unless, unless_via, allowed_via, waive_by_version, covers, reason,
            remedy: (if (.remedy | type) == "object" then .remedy[$name] else .remedy end), references: (.references // []),
            notes: ([(.notes // [])[] | select(.presets == null or (.presets | index($name))) | {via, text}] | if . == [] then null else . end)}
        | with_entries(select(.value != null))]' <<< "${RS_PRESET_CATALOG}")
}

# rs_preset_waivers VALUE: parses preset_waivers, one waiver a line:
#   RULE-ID: reason
#   RULE-ID for PACKAGE[@VERSION][, ...]: reason
#   RULE-ID via PACKAGE[, PACKAGE...]: reason
#   RULE-ID for PACKAGE[@VERSION][, ...] via PACKAGE[, PACKAGE...]: reason
# Blank lines and lines starting with # are skipped. Values are taken as
# written: a reason is text for a reader, never expanded. Sets RS_WAIVERS.
# A waiver that names no rule of the preset at its tier, repeats another, has
# no reason, scopes a rule that has no package to scope, or leaves out the
# version a waive_by_version rule needs, stops the step: each is a waiver that
# wouldn't do what it says.
rs_preset_waivers() {
    local line id waived_for via reason item pattern known rule name tier items=() patterns=()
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
        if ! rs_match "${line}" '^([A-Z][A-Z0-9]*(-[A-Z0-9]+)+)([[:space:]]+([^:]*[^:[:space:]]))?[[:space:]]*:[[:space:]]*(.*)$'; then
            rs_waiver_syntax "${line}"
        fi
        id=${BASH_REMATCH[1]}
        via=${BASH_REMATCH[4]}
        reason=${BASH_REMATCH[5]}
        waived_for=""
        # What is between the ID and the colon: for and its packages, then via
        # and its own.
        if rs_match "${via}" '^for[[:space:]]+(.*)$'; then
            waived_for=${BASH_REMATCH[1]}
            via=""
            if rs_match "${waived_for}" '^(.*[^[:space:]])[[:space:]]+(via[[:space:]].*)$'; then
                waived_for=${BASH_REMATCH[1]}
                via=${BASH_REMATCH[2]}
            fi
        fi
        if [[ -n "${via}" ]]; then
            if ! rs_match "${via}" '^via[[:space:]]+(.*)$'; then
                rs_waiver_syntax "${line}"
            fi
            via=${BASH_REMATCH[1]}
        fi
        if [[ -z "${reason}" ]]; then
            echo "ERROR: preset_waivers waives ${id} without a reason. Say why the rule's violation is acceptable, after the colon." >&2
            exit 1
        fi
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
        # A package's name in the log can start with its source, whose colon
        # would end the waiver's scope here.
        if rs_match "${line}" '^[^:]*[[:space:],](path|git):[^[:space:]]'; then
            echo "ERROR: preset_waivers names packages without their source: leave out ${BASH_REMATCH[1]}: (in ${id}), and put a space after the colon before the reason." >&2
            exit 1
        fi
        # shellcheck disable=SC2016 # jq program, not shell
        rule=$(jq -r --arg id "${id}" 'first(.rules[] | select(.id == $id))
            | if .effect == "require" and .packages != null then "missing" elif .waive_by_version then "versioned \(.packages[0])" else "any" end' <<< "${RS_PRESET_CATALOG}")
        if [[ "${rule}" == missing && -n "${waived_for}${via}" ]]; then
            echo "ERROR: preset_waivers scopes ${id} with $([[ -n "${waived_for}" ]] && echo for || echo via), but it requires a package that is missing, which has neither a version nor dependents to scope by." >&2
            exit 1
        fi
        # Split, never expanded: serde* is a pattern, not files.
        read -r -a items <<< "${waived_for//,/ }"
        for item in ${items[@]+"${items[@]}"}; do
            if ! rs_match "${item}" '^[A-Za-z0-9_*?-]+(@[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.+-]+)?)?$'; then
                echo "ERROR: preset_waivers' for takes crate names, with * and ? as wildcards, or name@version with a full version, such as aws-lc-fips-sys@0.13.11, separated by commas or spaces, not '${item}' (in ${id})." >&2
                exit 1
            fi
            if [[ "${rule}" == versioned* && "${item}" != *@* ]]; then
                rs_waiver_version "${id}" "${rule#versioned }"
            fi
        done
        if [[ "${rule}" == versioned* && ${#items[@]} -eq 0 ]]; then
            rs_waiver_version "${id}" "${rule#versioned }"
        fi
        read -r -a patterns <<< "${via//,/ }"
        for pattern in ${patterns[@]+"${patterns[@]}"}; do
            if ! rs_match "${pattern}" '^[A-Za-z0-9_*?-]+$'; then
                echo "ERROR: preset_waivers' via takes crate names, with * and ? as wildcards, separated by commas or spaces, not '${pattern}' (in ${id})." >&2
                exit 1
            fi
        done
        # Several lines can waive one rule, each for its own packages.
        if [[ -n "${seen[${id}]:-}" && ( ${#items[@]} -eq 0 || "${seen[${id}]}" == all ) ]]; then
            echo "ERROR: preset_waivers waives ${id} twice. Give it one line, with every package its via allows, or name the packages each line accepts with for." >&2
            exit 1
        fi
        seen[${id}]=some
        if [[ ${#items[@]} -eq 0 ]]; then
            seen[${id}]=all
        fi
        for item in ${items[@]+"${items[@]}"}; do
            if [[ -n "${seen[${id} ${item}]:-}" ]]; then
                echo "ERROR: preset_waivers waives ${id} twice for ${item}. Give it one line." >&2
                exit 1
            fi
            seen[${id} ${item}]=1
        done
        # shellcheck disable=SC2016 # jq program, not shell
        RS_WAIVERS=$(jq -c --arg id "${id}" --arg for "${waived_for}" --arg via "${via}" --arg reason "${reason}" \
            'def items: if . == "" then null else [splits("[, \t]+") | select(. != "")] end;
            . + [{rule: $id, for: ($for | items), via: ($via | items), reason: $reason}]' <<< "${RS_WAIVERS}")
    done <<< "$1"
}

# rs_waiver_syntax LINE: stops the step for a line that is no waiver.
rs_waiver_syntax() {
    echo "ERROR: preset_waivers takes one waiver a line, as RULE-ID: reason, with for PACKAGE@VERSION, via PACKAGE or both (in that order) after the ID, not '$1'." >&2
    exit 1
}

# rs_waiver_version ID PACKAGE: stops the step for a waiver of a
# waive_by_version rule that names no version.
rs_waiver_version() {
    echo "ERROR: preset_waivers waives $1 without a version. The evidence it asks for holds for one version of $2 only, so the waiver must name it, and be renewed when the version changes." >&2
    echo "  Write it as $1 for $2@VERSION: reason, with the version the log shows and your evidence covers." >&2
    exit 1
}

# rs_rules_log < RESULT: prints what evaluate found, a rule at a time: each
# violation, or finding that needs evidence, with the path to it, then, for a
# preset rule, why it matters, how to fix it (or what to show) and the notes
# for the clients above it, once; then what is covered, beneath which
# package; then each waived finding with its waiver.
rs_rules_log() {
    # shellcheck disable=SC2016 # jq program, not shell
    jq -r "${RS_TREE_JQ}${RS_RULES_JQ}"'. as $result
        | ($result.rules[] | select(.status == "failed" or .status == "evidence-required") | .id as $id
            | [($result.violations + ($result.evidence // []))[] | select(.rule == $id)] as $found
            | ($found[] | "  \(describe)",
                (.package as $package | .waiver_gap // empty
                    | if .for then "    not waived: preset_waivers waives \($id) only for \(.for | join(", ")), not \($package)."
                    else "    not waived: the waiver for \($id) covers it only via \(.via | join(", ")), "
                    + (if .root then "but it is also a root of the graph"
                        + (if .other_dependents == [] then "" else ", and a direct dependency of \(.other_dependents | join(", "))" end)
                       elif .other_dependents == [] then "and nothing depends on it"
                       else "but it is also a direct dependency of \(.other_dependents | join(", "))" end) + "." end)),
              ($found[0] | select(.source == "preset") | "    why: \(.reason)",
                  (if .disposition == "evidence" then "    show: " else "    fix: " end) + .remedy),
              ([$found[].notes[]?] | unique_in_order(.text)[] | "    note (\(.via | join(", "))): \(.text)")),
          ($result.covered // [] | group_by(.covered_by | map(.package) | join(", "))[]
            | "  covered, only beneath \(.[0].covered_by | map(.package) | unique | join(", ")): \(map("\(.package)\(if .feature then " with feature \(.feature)" else "" end) (\(.rule))") | join(", "))"),
          ($result.waived[] | "  waived: \(.package // .pattern) (\(.rule))\(.waiver | scope): \(.waiver.reason)")'
}

# rs_rules_junit_cases VERDICT REASON < RESULT: the JUnit test cases for
# one selection, one per rule, as rs_junit_suites takes them: a parameter's
# pattern as tree-forbid.package or tree-forbid.feature, a preset's rule as
# tree-forbid.preset.<name>, named by its ID. A waived rule is skipped with
# its waiver's reason; so is one that doesn't apply, one whose findings are
# all covered, one that only asks for evidence (failed instead when
# unresolved_evidence is deny), and every rule of a selection
# only_if_reachable skipped. RESULT, on stdin, is evaluate's
# output, or {} when the selection was skipped.
rs_rules_junit_cases() {
    local verdict=$1 reason=$2
    # shellcheck disable=SC2016 # jq program, not shell
    jq -c --slurpfile rules <(printf '%s' "${RS_RULES}") --slurpfile preset <(printf '%s' "${RS_PRESET}") \
        --arg verdict "${verdict}" --arg reason "${reason}" --arg evidence "${RS_UNRESOLVED_EVIDENCE}" "${RS_TREE_JQ}${RS_RULES_JQ}"'. as $result | $preset[0] as $preset
        | [$rules[0][] | . as $r
            | (if .source == "preset" then "tree-forbid.preset.\($preset.name)" elif .packages then "tree-forbid.package" else "tree-forbid.feature" end) as $class
            | ([$result.rules[]? | select(.id == $r.id)] | first) as $status
            | [$result.violations[]? | select(.rule == $r.id)] as $found
            | [$result.waived[]? | select(.rule == $r.id)] as $waived
            | {classname: $class, name: .id}
            + if $verdict == "skipped" then {status: "skipped", message: $reason}
              elif $status.status == "failed" then {status: "failed",
                message: (if $r.source == "preset" then "\(if $r.disposition == "review" then "Review: " else "" end)\($r.reason) Found: \([$found[] | found] | join(", "))."
                    else "forbidden: \([$found[] | .package + (if .feature then " with feature " + .feature else "" end)] | join(", "))" end),
                detail: (if $r.source == "preset" then [($found[] | describe), "fix: \($r.remedy)",
                        ([$found[].notes[]?] | unique_in_order(.text)[] | "note (\(.via | join(", "))): \(.text)")]
                    else [$found[] | .path | join(" -> ")] end | join("\n"))}
              elif $status.status == "evidence-required" then {status: (if $evidence == "deny" then "failed" else "skipped" end),
                message: "evidence required: \($r.reason) Found: \([$result.evidence[] | select(.rule == $r.id) | found] | join(", ")). Show: \($r.remedy)"}
              elif $status.status == "waived" then {status: "skipped",
                message: ([$waived[].waiver] | unique_in_order(.) | map("waived\(scope): \(.reason)") | join("; "))}
              elif $status.status == "covered" then {status: "skipped",
                message: "covered: only beneath \([$result.covered[] | select(.rule == $r.id) | .covered_by[] | "\(.package) (\(.rule))"] | unique | join(", "))"}
              elif $status.status == "not-applicable" then {status: "skipped",
                message: "not applicable: no package in the graph matches \(if $r.features then [$r.features[] | split(":")[0]] elif $r.provider_for then [$r.provider_for.package] else ($r.if_present // $r.packages) end | join(", "))"}
              else {status: "passed"} end]'
}
