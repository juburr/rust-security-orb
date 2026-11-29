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
    def checks:
        if .effect == "forbid" and .packages then "Forbids \(.packages | list)\(if .versions then " at versions \(.versions | map(code) | join(" or "))" else "" end)."
        elif .effect == "forbid" then "Forbids \(.features | map(split(":") | "feature `\(.[1])` of `\(.[0])`") | join(", "))."
        elif .features then "Requires \(.features | map(split(":") | "feature `\(.[1])` of `\(.[0])`") | join(", ")), wherever that crate is in the graph."
        elif .if_present then "Requires \(.packages | list) whenever \(.if_present | list) is in the graph."
        else "Requires \(.packages | list)." end;
    def anchor: ascii_downcase;
    . as $catalog
    | "# Dependency Graph Presets",
      "",
      "<!-- Generated from src/scripts/lib/tree_presets.json by tests/presets_doc.sh: edit the catalog, then run",
      "     bash tests/presets_doc.sh > docs/presets.md -->",
      "",
      "A preset is a set of named rules that [`tree_forbid`](../README.md#rust-securitytree_forbid) checks against the dependency graph `cargo tree` resolves, besides its own `forbidden_packages` and `forbidden_features`. Each rule has an ID, which the log, the JSON report, JUnit and the run record name, a reason, and a fix. `preset_tier: standard` checks the standard rules; `strict` adds the strict ones. A violation you accept goes in `preset_waivers`, by rule ID, with its reason (see [Check a FIPS 140 Build'"'"'s Cryptography](../README.md#check-a-fips-140-builds-cryptography)).",
      "",
      "Rule IDs name a family: `FIPS-BACKEND-*` forbid other cryptographic libraries and rustls providers, `FIPS-BUILD-*` require the module'"'"'s FIPS build and a validated version, `FIPS-AUTH-*` flag clients that authenticate, sign or verify in pure Rust, and `FIPS-PROTOCOL-*` security protocols and formats in pure Rust, all in the standard tier; `FIPS-PRIMITIVE-*` forbid pure-Rust algorithms, which are often not a security use, in the strict tier. A forbidden crate that only other forbidden crates bring in is reported as covered by them, not as a violation of its own. A rule'"'"'s notes are shown with a violation when the client they name is above it in the graph.",
      "",
      "A preset checks which crates and features a build links, not how the program uses them. Passing is evidence for an assessment, not a FIPS 140 validation.",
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
          "**\(.title)**: \(.tier) tier, in \(.presets | map("[`\(.)`](#\(.))") | all_of).",
          "",
          checks,
          "",
          "**Why:** \(.reason)",
          "",
          (if (.remedy | type) == "string" then "**Fix:** \(.remedy)", ""
           else (.remedy | to_entries[] | "**Fix, with `\(.key)`:** \(.value)", "") end),
          (if (.notes // []) != [] then "**Notes:**", "",
              (.notes[] | "- With \(.via | list)\(if .presets then " (\(.presets | map(code) | join(", ")))" else "" end): \(.text)"), ""
           else empty end),
          (if .references != [] then "References: \(.references | map("<\(.)>") | join(", "))", "" else empty end))
' "${CATALOG}" | sed -e '${/^$/d;}'
