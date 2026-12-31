#!/usr/bin/env bash
#
# Prints docs/presets.md, the reference for tree_forbid's presets and their
# rules, generated from src/scripts/lib/tree_presets.json, the catalog the
# command reads. tests/presets_test.sh fails when the two differ, so after a
# change to the catalog, run from a checkout:
#
#   bash tests/presets_doc.sh > docs/presets.md

set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
CATALOG="${ROOT}/src/scripts/lib/tree_presets.json"

# shellcheck disable=SC2016 # jq program, not shell
jq -r '
    def code: "`\(.)`";
    def list: map(code) | if length < 2 then join("") else (.[:-1] | join(", ")) + " or " + .[-1] end;
    def all_of: if length < 2 then join("") else (.[:-1] | join(", ")) + " and " + .[-1] end;
    def features: map(split(":") | "feature `\(.[1])` of `\(.[0])`") | join(", ");
    def at_versions: if .versions then " at versions \(.versions | map(code) | join(" or "))" else "" end;
    # What a rule that forbids packages accepts.
    def accepted:
        (if .exclude_packages then " Excludes \(.exclude_packages | list)." else "" end)
        + (if .unless then " Accepted where \(.unless | map(split(":") | "`\(.[0])` has feature `\(.[1])`") | join(" or "))\(
            if .unless_via then ", with `\(.unless[0] | split(":")[0])` itself directly beneath \(.unless_via | list)" else "" end)." else "" end)
        + (if .allowed_via then " Accepted directly beneath \(.allowed_via | list)." else "" end);
    def checks:
        if .disposition == "evidence" then "Asks for evidence whenever \(.packages | list) is in the graph; fails the step only with `unresolved_evidence: deny`.\(if .waive_by_version then " A waiver must name the version: `\(.id) for \(.packages[0])@VERSION: reason`." else "" end)"
        elif .effect == "forbid" and .packages then "\(if .disposition == "review" then "Flags" else "Forbids" end) \(.packages | list)\(at_versions)\(if .disposition == "review" then " for review" else "" end).\(accepted)"
        elif .effect == "forbid" then "\(if .disposition == "review" then "Flags" else "Forbids" end) \(.features | features)\(at_versions)\(if .disposition == "review" then " for review" else "" end)."
        elif .features then "Requires \(.features | features), wherever that crate is in the graph\(at_versions)."
        elif .provider_for then "Requires a direct dependency from \(.packages | list) to every version and feature context of \(.provider_for.package | code)\(.provider_for | at_versions)."
        elif .if_present then "Requires \(.packages | list) whenever \(.if_present | list) is in the graph."
        else "Requires \(.packages | list)." end;
    def anchor: ascii_downcase;
    . as $catalog
    | "# Dependency Graph Presets",
      "",
      "<!-- Generated from src/scripts/lib/tree_presets.json by tests/presets_doc.sh: edit the catalog, then run",
      "     bash tests/presets_doc.sh > docs/presets.md -->",
      "",
      "A preset is a set of named rules that [`tree_forbid`](../README.md#rust-securitytree_forbid) checks against the dependency graph `cargo tree` resolves, besides its own `forbidden_packages` and `forbidden_features`. Each rule has an ID, which the log, the JSON report, JUnit and the run record name, a reason, and a fix. `preset_tier: standard` checks the standard rules; `strict` adds the strict ones. A violation you accept goes in `preset_waivers`, by rule ID, with its reason, and `for` or `via` to limit it to the packages, versions or dependents you accept (see [Check a FIPS 140 Build'"'"'s Cryptography](../README.md#check-a-fips-140-builds-cryptography)).",
      "",
      "Rule IDs name a family: `FIPS-BACKEND-*` forbid other cryptographic libraries and rustls providers, `FIPS-BUILD-*` require the module'"'"'s FIPS build, `FIPS-EVIDENCE-*` ask for what the graph can'"'"'t show, such as which module the build links, `FIPS-AUTH-*` flag clients that authenticate, sign or verify in pure Rust, and `FIPS-PROTOCOL-*` security protocols and formats in pure Rust, all in the standard tier. In the strict tier, `FIPS-FORMAT-*` flag file formats whose encryption most programs never use, and `FIPS-PRIMITIVE-*` forbid algorithms and random number sources outside the module, which are often not a security use.",
      "",
      "Each rule has a disposition. Most deny: a violation fails the step until it is fixed or waived. Review rules flag a crate whose use the graph can'"'"'t judge, such as a database client that runs its pure-Rust password exchange only when a password is configured: they fail the step until it is fixed or a waiver records the decision. Evidence rules say what to show from outside the graph, and a waiver records where that evidence is kept. They warn, and fail the step only with `unresolved_evidence: deny`, which a release gate should set. Where the evidence holds for one version of a package only, the waiver must name that version, so an update asks for it again.",
      "",
      "A finding beneath a crate another rule flags is reported as covered by it, not as a violation of its own, only when that rule covers it: every rule covers its own findings, and a rule'"'"'s covers list names the other rules it settles, such as a client'"'"'s rule covering the pure-Rust primitives it brings in. A waiver can therefore settle covered primitives. A separate backend such as ring beneath a waived SSH client still requires its own decision. A rule'"'"'s notes are shown with a violation when the client they name is above it in the graph.",
      "",
      "A preset checks the crates and features Cargo resolves. Build dependencies and unused code can appear in the tree. Passing is one piece of evidence for an assessment, not a FIPS 140 validation. Check the graph that ships: one delivered target, `edges: no-dev`, and the release'"'"'s features.",
      "",
      "| Preset | Title | Revision | Rules (standard) | Rules (strict) |",
      "| --- | --- | --- | --- | --- |",
      ($catalog.presets | to_entries[] | .key as $name
        | "| [`\($name)`](#\($name)) | \(.value.title) | \(.value.revision) | \([$catalog.rules[] | select((.presets | index($name)) and .tier == "standard")] | length) | \([$catalog.rules[] | select(.presets | index($name))] | length) |"),
      "",
      ($catalog.presets | to_entries[] | .key as $name | .value as $preset
        | "## \($name)",
          "",
          "**\($preset.title)**, revision \($preset.revision).",
          "",
          $preset.summary,
          "",
          "What passing doesn'"'"'t show:",
          "",
          ($preset.caveats[] | "- \(.)"),
          "",
          (["standard", "strict"][] as $tier
            | [$catalog.rules[] | select((.presets | index($name)) and .tier == $tier)] as $rules
            | select($rules != [])
            | (if $tier == "standard" then "### Standard tier" else "### Strict tier (with `preset_tier: strict`, besides the standard rules)" end),
              "",
              "| Rule | Checks |",
              "| --- | --- |",
              ($rules[] | "| [`\(.id)`](#\(.id | anchor)) | \(checks) |"),
              "")),
      "## Rules",
      "",
      ($catalog.rules[]
        | "### \(.id)",
          "",
          "**\(.title)**: \(.tier) tier\(if (.disposition // "deny") != "deny" then ", \(.disposition)" else "" end), in \(.presets | map("[`\(.)`](#\(.))") | all_of).",
          "",
          checks,
          "",
          "**Why:** \(.reason)",
          "",
          (if .disposition == "evidence" then "Show" else "Fix" end) as $fix
          | (if (.remedy | type) == "string" then "**\($fix):** \(.remedy)", ""
           else (.remedy | to_entries[] | "**\($fix), with `\(.key)`:** \(.value)", "") end),
          (if (.notes // []) != [] then "**Notes:**", "",
              (.notes[] | "- With \(.via | list)\(if .presets then " (\(.presets | map(code) | join(", ")))" else "" end): \(.text)"), ""
           else empty end),
          (if .covers then "Covers \(.covers | list) findings that only its own findings bring in.", "" else empty end),
          (if .references != [] then "References: \(.references | map("<\(.)>") | join(", "))", "" else empty end),
          "Checked \(.checked.at) against \(.checked.against | map(code) | all_of).",
          "")
' "${CATALOG}" | sed -e '${/^$/d;}'
