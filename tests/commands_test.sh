#!/usr/bin/env bash
#
# Tests the command scripts offline, against stand-ins for cargo-audit,
# cargo-deny, cargo-vet, cargo-cyclonedx, rust-audit-info, auditable2cdx,
# cargo, rustc and the CircleCI CLI, which record how they were run and
# answer with the scenario each test picks: findings, none, a failure.
# git is real, except that "git clone" copies a local repository.
#
# What the real tools print is checked by test-deploy.yml, which runs every
# command against a fixture workspace.
#
# Run from a checkout:
#   bash tests/commands_test.sh

set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SCRIPTS="${ROOT}/src/scripts"
WORK=$(mktemp -d)
# Only the test's own shell cleans up: bash 4.0 runs the EXIT trap in a
# subshell that dies on an unbound variable too, which would remove WORK
# while the tests still run.
trap '[[ "${BASHPID}" != "$$" ]] || rm -rf "${WORK}"' EXIT
STUBS="${WORK}/stubs"
CALLS="${WORK}/calls"
mkdir -p "${STUBS}" "${CALLS}"
REAL_GIT=$(command -v git)
export REAL_GIT CALLS

FAILURES=0
OUTPUT=""
RC=0
CASE=""

begin() {
    echo "--- $1"
}
check() {
    local name=$1
    shift
    if "$@"; then
        echo "  ok: ${name}"
    else
        echo "  FAIL: ${name}"
        tail -n 25 <<< "${OUTPUT}" | while IFS= read -r line; do printf '    | %s\n' "${line}"; done
        FAILURES=$((FAILURES + 1))
    fi
}
succeeded() { [[ "${RC}" -eq 0 ]]; }
failed() { [[ "${RC}" -ne 0 ]]; }
said() { grep -qF -- "$1" <<< "${OUTPUT}"; }
not_said() { ! said "$1"; }
# called TOOL ARGS...: TOOL was run with exactly ARGS (one call, as recorded).
called() {
    local tool=$1 file
    shift
    for file in "${CALLS}/${tool}".*; do
        [[ -f "${file}" ]] || continue
        if [[ "$(cat "${file}")" == "$(printf '%s\n' "$@")" ]]; then
            return 0
        fi
    done
    OUTPUT+=$'\n'"calls of ${tool}:"$'\n'"$(for f in "${CALLS}/${tool}".*; do [[ -f "${f}" ]] && tr '\n' ' ' < "${f}" && echo; done)"
    return 1
}
# called_with TOOL WORD...: some call of TOOL had every WORD among its arguments.
called_with() {
    local tool=$1 file word ok
    shift
    for file in "${CALLS}/${tool}".*; do
        [[ -f "${file}" ]] || continue
        ok=true
        for word in "$@"; do
            grep -qxF -- "${word}" "${file}" || ok=false
        done
        if [[ "${ok}" == true ]]; then
            return 0
        fi
    done
    OUTPUT+=$'\n'"calls of ${tool}:"$'\n'"$(for f in "${CALLS}/${tool}".*; do [[ -f "${f}" ]] && tr '\n' ' ' < "${f}" && echo; done)"
    return 1
}
# not_called_with TOOL WORD...: no call of TOOL had every WORD (OUTPUT is
# left as it was, without the calls called_with appends).
not_called_with() {
    local saved=${OUTPUT}
    if called_with "$@"; then
        return 1
    fi
    OUTPUT=${saved}
}
call_count() { [[ "$(find "${CALLS}" -name "$1.*" | wc -l)" -eq "$2" ]]; }
file_has() { grep -qF -- "$2" "$1"; }
not_file_has() { ! grep -qF -- "$2" "$1"; }
json_is() { [[ "$(jq -r "$2" "$1" 2> /dev/null)" == "$3" ]] || { OUTPUT+=$'\n'"$1: $2 is $(jq -c "$2" "$1" 2>&1)"; return 1; }; }
exists() { [[ -e "$1" ]]; }
absent() { [[ ! -e "$1" ]]; }

# Stand-ins. Each records its arguments, one per line, to CALLS/<tool>.<n>.
record() {
    cat << 'EOF'
n=$(find "${CALLS}" -name "${0##*/}.*" | wc -l)
printf '%s\n' "$@" > "${CALLS}/${0##*/}.$((n + 1))"
EOF
}

cat > "${STUBS}/circleci" << 'EOF'
#!/usr/bin/env bash
# Like `circleci env subst`: expands $NAME and ${NAME} on stdin.
input=$(cat)
output=""
re='^([^$]*)\$(\{([A-Za-z_][A-Za-z0-9_]*)\}|([A-Za-z_][A-Za-z0-9_]*))(.*)$'
while [[ "${input}" =~ ${re} ]]; do
    name=${BASH_REMATCH[3]:-${BASH_REMATCH[4]}}
    output+="${BASH_REMATCH[1]}${!name-}"
    input=${BASH_REMATCH[5]}
done
printf '%s\n' "${output}${input}"
EOF

# cargo-audit: STUB_AUDIT is clean, vuln, warn (an unmaintained crate; exits 1
# when --deny names it), warn-config (the same, denied by .cargo/audit.toml),
# crash, nodata (bin: no dependency information), empty (a lockfile with no
# packages), exit1 (exits 1, reporting nothing), yanked-unchecked (the
# crates.io index was unreachable) or vuln-warn (a vulnerability and an
# unmaintained crate). A lockfile that holds "STUB_VULN" is vuln whatever
# STUB_AUDIT says. Like cargo audit, it drops the findings whose advisory ID
# the config's advisories.ignore (read with Python's tomllib, from
# .cargo/audit.toml in the directory it runs in, or else CARGO_HOME's) or an
# --ignore names, and reports both in settings.ignore. STUB_EXTRA_IGNORE
# adds one it reports, and STUB_PASS=crash fails a run with --no-yanked.
{
    echo '#!/usr/bin/env bash'
    record
    cat << 'EOF'
if [[ "$1" == --version ]]; then echo "cargo-audit 0.22.2"; exit 0; fi
mode=${STUB_AUDIT:-clean}
args=" $* "
prev=""
for a in "$@"; do
    if [[ "${prev}" == --file ]] && grep -q STUB_VULN -- "${a}" 2> /dev/null; then mode=vuln; fi
    prev=${a}
done
if [[ "${mode}" == crash ]]; then echo "error: couldn't load the advisory database" >&2; exit 1; fi
if [[ "${STUB_PASS:-}" == crash && "${args}" == *" --no-yanked "* ]]; then echo "error: the second pass failed" >&2; exit 1; fi
config=.cargo/audit.toml
[[ -f "${config}" ]] || config="${CARGO_HOME:-${HOME}/.cargo}/audit.toml"
ignores="[]"
if [[ -f "${config}" ]] && grep -q ignore "${config}"; then
    if ! ignores=$(python3 -I -c 'import json, sys, tomllib; print(json.dumps(tomllib.load(open(sys.argv[1], "rb")).get("advisories", {}).get("ignore", [])))' "${config}" 2>&1); then
        echo "error: invalid config ${config}: ${ignores}" >&2; exit 1
    fi
fi
prev=""
for a in "$@"; do
    if [[ "${prev}" == --ignore ]]; then ignores=$(jq -c --arg id "${a}" '. + [$id]' <<< "${ignores}"); fi
    if [[ "${a}" == --ignore=* ]]; then ignores=$(jq -c --arg id "${a#--ignore=}" '. + [$id]' <<< "${ignores}"); fi
    prev=${a}
done
reported=${ignores}
if [[ -n "${STUB_EXTRA_IGNORE:-}" ]]; then reported=$(jq -c --arg id "${STUB_EXTRA_IGNORE}" '. + [$id]' <<< "${ignores}"); fi
if [[ "${mode}" == nodata && "${args}" == *" bin "* ]]; then
    echo "error: parse error: No dependency information found! Is this a Rust executable built with cargo?" >&2; exit 2
fi
vulns='{"found":false,"count":0,"list":[]}'
warnings='{}'
rc=0
if [[ "${mode}" == vuln-warn ]]; then
    warnings='{"unmaintained":[{"kind":"unmaintained","package":{"name":"ansi_term","version":"0.12.1"},"advisory":{"id":"RUSTSEC-2021-0139","title":"ansi_term is unmaintained"}}]}'
    mode=vuln
fi
if [[ "${mode}" == vuln ]]; then
    vulns='{"found":true,"count":1,"list":[{"advisory":{"id":"RUSTSEC-2021-0003","aliases":["CVE-2021-25900","GHSA-43w2-9j62-hq99"],"package":"smallvec","title":"Buffer overflow <in> SmallVec & co","url":"https://example.test/252"},"versions":{"patched":[">=1.6.1"]},"package":{"name":"smallvec","version":"1.6.0"}}]}'
    rc=1
elif [[ "${mode}" == warn || "${mode}" == warn-config ]]; then
    warnings='{"unmaintained":[{"kind":"unmaintained","package":{"name":"ansi_term","version":"0.12.1"},"advisory":{"id":"RUSTSEC-2021-0139","title":"ansi_term is unmaintained"}}]}'
    if [[ "${mode}" == warn-config || "${args}" == *" --deny unmaintained "* || "${args}" == *" --deny warnings "* ]]; then rc=1; fi
elif [[ "${mode}" == exit1 ]]; then
    rc=1
elif [[ "${mode}" == yanked-unchecked && "${args}" != *" --no-yanked "* ]]; then
    echo "error: couldn't check if the package is yanked: not found: No such crate in crates.io index: smallvec" >&2
fi
if [[ "${args}" == *" --format sarif "* && "${args}" != *" --json "* ]]; then
    if [[ "${STUB_SARIF:-}" == crash ]]; then echo "thread 'main' panicked at src/sarif.rs" >&2; exit 101; fi
    echo '{"$schema":"https://json.schemastore.org/sarif-2.1.0.json","version":"2.1.0","runs":[{"tool":{"driver":{"name":"cargo-audit"}},"results":[]}]}'
    exit "${rc}"
fi
count=4
[[ "${mode}" == empty ]] && count=0
printf '{"database":{"advisory-count":3,"last-commit":null,"last-updated":null},"lockfile":{"dependency-count":%s},"vulnerabilities":%s,"warnings":%s}\n' \
    "${count}" "${vulns}" "${warnings}" | jq -c --argjson ignore "${ignores}" --argjson reported "${reported}" '.settings = {ignore: $reported}
        | .vulnerabilities.list |= map(select(.advisory.id as $id | $ignore | index($id) | not))
        | .vulnerabilities.count = (.vulnerabilities.list | length) | .vulnerabilities.found = (.vulnerabilities.count > 0)
        | .warnings |= (map_values(map(select((.advisory.id // "") as $id | $ignore | index($id) | not))) | with_entries(select(.value | length > 0)))' \
    > "${TMPDIR:-/tmp}/stub-audit.$$"
if [[ "${mode}" == vuln && "$(jq '.vulnerabilities.count' "${TMPDIR:-/tmp}/stub-audit.$$")" -eq 0 ]]; then rc=0; fi
cat "${TMPDIR:-/tmp}/stub-audit.$$"
rm -f "${TMPDIR:-/tmp}/stub-audit.$$"
exit "${rc}"
EOF
} > "${STUBS}/cargo-audit"

# cargo-deny: STUB_DENY is clean, vuln, banned, crash, ignored-bare,
# ignored-reason, yanked-reason (a yanked crate ignored with a reason),
# yanked-bare (one ignored without), not-detected (an ignored advisory and an
# ignored yanked crate that matched nothing), warn, nolabel (a warning about no
# crate or advisory) or nostd (std-replacement-data that couldn't be loaded).
# "list" prints an inventory.
{
    echo '#!/usr/bin/env bash'
    record
    cat << 'EOF'
if [[ "$1" == --version ]]; then echo "cargo-deny 0.20.2"; exit 0; fi
mode=${STUB_DENY:-clean}
args=" $* "
# STUB_DENY_ONLY: STUB_DENY applies to that manifest's check only.
if [[ -n "${STUB_DENY_ONLY:-}" && "${args}" != *" --manifest-path ${STUB_DENY_ONLY} "* ]]; then mode=clean; fi
format=human
prev=""
for a in "$@"; do [[ "${prev}" == --format ]] && format=${a}; prev=${a}; done
if [[ "${args}" == *" list "* ]]; then
    if [[ "${mode}" == crash ]]; then echo "error: list failed" >&2; exit 3; fi
    # STUB_UNLICENSED adds a crate without a licence, which the TSV marks in an
    # Unlicensed column, as cargo deny does only when there is one.
    lonely_list="" lonely_crate="" lonely_column="" lonely_row=""
    if [[ -n "${STUB_UNLICENSED:-}" ]]; then
        lonely_list='"lonely 0.1.0 path+file:///lonely"'
        lonely_crate=',"lonely 0.1.0 path+file:///lonely":{"licenses":[]}'
        lonely_column=$'\tUnlicensed'
        lonely_row=$'lonely@0.1.0\t\t\tX\n'
    fi
    case "${format}:${args}" in
        json:*" --layout license "*) echo '{"licenses":[["Apache-2.0",["smallvec 1.6.0 registry+https://github.com/rust-lang/crates.io-index"]],["MIT",["app 0.1.0 path+file:///app","smallvec 1.6.0 registry+https://github.com/rust-lang/crates.io-index"]]],"unlicensed":['"${lonely_list}"']}' ;;
        json:*) echo '{"smallvec 1.6.0 registry+https://github.com/rust-lang/crates.io-index":{"licenses":["MIT","Apache-2.0"]},"app 0.1.0 path+file:///app":{"licenses":["MIT"]}'"${lonely_crate}"'}' ;;
        tsv:*) printf 'crate\tApache-2.0\tMIT%s\nsmallvec@1.6.0\tX\tX\napp@0.1.0\t\tX\n%s' "${lonely_column}" "${lonely_row}" ;;
    esac
    exit 0
fi
if [[ "${mode}" == crash ]]; then
    echo '{"type":"log","fields":{"level":"ERROR","message":"failed to validate configuration file deny.toml"}}' >&2
    exit 1
fi
if [[ "${format}" == sarif ]]; then
    if [[ "${STUB_SARIF:-}" == crash ]]; then echo "thread 'main' panicked at src/sarif.rs" >&2; exit 101; fi
    echo '{"version":"2.1.0","runs":[{"tool":{"driver":{"name":"cargo-deny"}},"results":[]}]}'
    exit 0
fi
zero='{"errors":0,"warnings":0,"notes":0,"helps":0}'
adv=${zero} bans=${zero} rc=0
# STUB_DENY_FETCH_FROM/TO: the JSON pass fetches a database, as cargo deny
# does unless offline.
# STUB_DENY_LOCK: the JSON pass writes that Cargo.lock, as cargo does when
# there is none and it isn't --locked.
if [[ -n "${STUB_DENY_LOCK:-}" && "${format}" == json ]]; then echo "# written by cargo" > "${STUB_DENY_LOCK}"; fi
if [[ -n "${STUB_DENY_FETCH_TO:-}" && "${format}" == json ]]; then
    mkdir -p "$(dirname "${STUB_DENY_FETCH_TO}")" && cp -a "${STUB_DENY_FETCH_FROM}" "${STUB_DENY_FETCH_TO}"
fi
case "${mode}" in
    nostd)
        echo '{"fields":{"level":"ERROR","message":"failed to load std-replacement-data - failed to acquire std-replacement-data lock"},"type":"log"}' >&2 ;;
    vuln)
        echo '{"type":"diagnostic","fields":{"severity":"error","code":"vulnerability","message":"Buffer overflow","notes":["ID: RUSTSEC-2021-0003"],"labels":[],"graphs":[{"Krate":{"name":"smallvec","version":"1.6.0"}}],"advisory":{"id":"RUSTSEC-2021-0003"}}}' >&2
        adv='{"errors":1,"warnings":0,"notes":0,"helps":0}'; rc=1 ;;
    banned)
        echo '{"type":"diagnostic","fields":{"severity":"error","code":"banned","message":"crate is explicitly banned","labels":[],"graphs":[{"Krate":{"name":"backend-b","version":"0.1.0"}}]}}' >&2
        bans='{"errors":1,"warnings":0,"notes":0,"helps":0}'; rc=2 ;;
    warn)
        echo '{"type":"diagnostic","fields":{"severity":"warning","code":"unmaintained","message":"ansi_term is unmaintained","labels":[],"graphs":[{"Krate":{"name":"ansi_term","version":"0.12.1"}}],"advisory":{"id":"RUSTSEC-2021-0139"}}}' >&2
        adv='{"errors":0,"warnings":1,"notes":0,"helps":0}' ;;
    ignored-bare)
        echo '{"type":"diagnostic","fields":{"severity":"note","code":"advisory-ignored","message":"advisory was not encountered","labels":[{"message":"advisory ignored here","span":"RUSTSEC-2021-0003"}]}}' >&2 ;;
    nolabel)
        echo '{"type":"diagnostic","fields":{"severity":"warning","code":"license-not-encountered","message":"license was not encountered","labels":[]}}' >&2
        ;;
    # As cargo-deny 0.20.2 labels them: the ignore's ID, or the yanked crate's
    # spec, is the first label's span, and a yanked crate's reason is "reason".
    not-detected)
        echo '{"type":"diagnostic","fields":{"severity":"warning","code":"advisory-not-detected","message":"advisory was not encountered","graphs":[],"labels":[{"message":"no crate matched advisory criteria","span":"RUSTSEC-2023-0071"},{"message":"ignore reason","span":"rsa is not linked"}]}}' >&2
        echo '{"type":"diagnostic","fields":{"severity":"warning","code":"yanked-not-detected","message":"yanked crate was not encountered","graphs":[],"labels":[{"message":"yanked crate not detected","span":"gone@1.0.0"},{"message":"reason","span":"pinned"}]}}' >&2
        adv='{"errors":0,"warnings":2,"notes":0,"helps":0}' ;;
    yanked-reason)
        echo '{"type":"diagnostic","fields":{"severity":"note","code":"yanked-ignored","message":"yanked crate '"'"'old 0.1.0'"'"' detected, but ignored","labels":[{"message":"yanked ignore","span":"old@0.1.0"},{"message":"reason","span":"no fixed release yet"}]}}' >&2 ;;
    yanked-bare)
        echo '{"type":"diagnostic","fields":{"severity":"note","code":"yanked-ignored","message":"yanked crate '"'"'old 0.1.0'"'"' detected, but ignored","labels":[{"message":"yanked ignore","span":"old@0.1.0"}]}}' >&2 ;;
    # The ignore reason label's span is the reason's text: STUB_REASON, or else "never called".
    ignored-reason)
        printf '{"type":"diagnostic","fields":{"severity":"note","code":"advisory-ignored","message":"advisory was not encountered","labels":[{"message":"advisory ignored here","span":"RUSTSEC-2021-0003"},{"message":"ignore reason","span":"%s"}]}}\n' \
            "${STUB_REASON-never called}" >&2 ;;
esac
printf '{"type":"summary","fields":{"advisories":%s,"bans":%s,"licenses":%s,"sources":%s}}\n' "${adv}" "${bans}" "${zero}" "${zero}" >&2
if [[ "${args}" == *" --audit-compatible-output "* ]]; then echo '{"vulnerabilities":[]}'; fi
exit "${rc}"
EOF
} > "${STUBS}/cargo-deny"

# cargo-vet: STUB_VET is success, fail, error or badarg (exits 2 before it
# writes a report). It needs CARGO, as the real
# one does when run outside cargo.
{
    echo '#!/usr/bin/env bash'
    record
    cat << 'EOF'
if [[ "$1" == --version ]]; then echo "cargo-vet 0.10.2"; exit 0; fi
[[ -n "${CARGO:-}" ]] || { echo "thread 'main' panicked: Cargo failed to set \$CARGO, how?" >&2; exit 101; }
out=""
prev=""
for a in "$@"; do [[ "${prev}" == --output-file ]] && out=${a}; prev=${a}; done
case "${STUB_VET:-success}" in
    success) echo '{"conclusion":"success","vetted_fully":[],"vetted_partially":[],"vetted_with_exemptions":[{"name":"smallvec","version":"1.6.0"}]}' > "${out}"; exit 0 ;;
    fail) echo '{"conclusion":"fail (vetting)","failures":[{"name":"smallvec","version":"1.6.0","missing_criteria":["safe-to-deploy"]}],"suggest":null}' > "${out}"; exit 255 ;;
    badarg) echo "error: unexpected argument '--bogus' found" >&2; exit 2 ;;
    error) echo '{"error":{"message":"You must run '"'"'cargo vet init'"'"' (store not found at supply-chain)","severity":"error","causes":[]}}' > "${out}"; exit 255 ;;
esac
EOF
} > "${STUBS}/cargo-vet"

# cargo-cyclonedx writes an SBOM beside every member's Cargo.toml (members
# from STUB_MEMBERS, relative to the working directory); STUB_CDX=crash fails,
# STUB_CDX=busy also writes other JSON and XML files meanwhile, STUB_CDX=bad
# writes an SBOM that isn't one, STUB_CDX=truncated one cut short,
# STUB_CDX=comment an XML file whose only bom is in a comment, and
# STUB_CDX=none writes nothing.
{
    echo '#!/usr/bin/env bash'
    record
    cat << 'EOF'
if [[ "$2" == --version ]]; then echo "cargo-cyclonedx-cyclonedx 0.5.9"; exit 0; fi
if [[ "${STUB_CDX:-}" == crash ]]; then echo "Error: cargo metadata failed" >&2; exit 1; fi
if [[ "${STUB_CDX:-}" == none ]]; then exit 0; fi
format=xml
prev=""
for a in "$@"; do [[ "${prev}" == --format ]] && format=${a}; prev=${a}; done
for member in ${STUB_MEMBERS:-.}; do
    name=$(basename "$(cd "${member}" && pwd)")
    # STUB_CDX=busy: another process writes project files meanwhile.
    if [[ "${STUB_CDX:-}" == busy ]]; then echo '{"name":"web"}' > "${member}/package.json"; echo '<x/>' > "${member}/pom.xml"; fi
    if [[ "${STUB_CDX:-}" == bad ]]; then
        echo '{"name":"not an sbom"}' > "${member}/${name}.cdx.${format}"
    elif [[ "${format}" == json ]]; then
        printf '{"bomFormat":"CycloneDX","specVersion":"1.5","components":[{"name":"dep"}],"target":"%s","offline":"%s"}\n' \
            "${CARGO_BUILD_TARGET:-unset}" "${CARGO_NET_OFFLINE:-unset}" > "${member}/${name}.cdx.json"
    elif [[ "${STUB_CDX:-}" == truncated ]]; then
        printf '<?xml version="1.0" encoding="utf-8"?>\n<bom xmlns="http://cyclonedx.org/schema/bom/1.5" version="1">\n  <components>\n' > "${member}/${name}.cdx.xml"
    elif [[ "${STUB_CDX:-}" == comment ]]; then
        echo '<!-- <bom> --><x/>' > "${member}/${name}.cdx.xml"
    else
        printf '<?xml version="1.0" encoding="utf-8"?>\n<bom xmlns="http://cyclonedx.org/schema/bom/1.5" version="1">\n  <components />\n</bom>\n' > "${member}/${name}.cdx.xml"
    fi
done
EOF
} > "${STUBS}/cargo-cyclonedx"

# rust-audit-info reads a file that holds "AUDITABLE"; any other file has no data.
{
    echo '#!/usr/bin/env bash'
    record
    cat << 'EOF'
if [[ $# -eq 0 ]]; then echo "Usage: rust-audit-info FILE [INPUT_SIZE_LIMIT] [OUTPUT_SIZE_LIMIT]" >&2; exit 1; fi
if grep -q AUDITABLE "$1" 2> /dev/null; then
    printf '{"packages":[{"name":"app","version":"0.1.0","source":"local","dependencies":[1],"root":true},{"name":"smallvec","version":"1.6.0","source":"crates.io"}],"format":1}'
    exit 0
fi
echo "No audit data found in the binary! Was it built with 'cargo auditable'?" >&2
exit 1
EOF
} > "${STUBS}/rust-audit-info"

{
    echo '#!/usr/bin/env bash'
    record
    cat << 'EOF'
if [[ "${STUB_A2C:-}" == crash ]]; then echo "Error: invalid dependency list" >&2; exit 2; fi
printf '{"bomFormat":"CycloneDX","specVersion":"1.3","metadata":{"component":{"name":"app"}},"components":[{"name":"smallvec"}]}'
EOF
} > "${STUBS}/auditable2cdx"

# cargo-auditable: runs as cargo runs it, with "auditable" first and CARGO set
# (STUB_BUILD=fail fails the build).
{
    echo '#!/usr/bin/env bash'
    record
    cat << 'EOF'
if [[ "${1:-}" != auditable || -z "${CARGO:-}" ]]; then echo "cargo-auditable stand-in: not run as cargo runs it" >&2; exit 1; fi
echo "cargo-auditable stand-in: building with ${CARGO}"
[[ "${STUB_BUILD:-}" == fail ]] && { echo "error: could not compile" >&2; exit 101; }
echo "built"
EOF
} > "${STUBS}/cargo-auditable"

# cargo: --version, metadata (STUB_LOCK=stale fails --locked; the workspace
# root is STUB_WORKSPACE_ROOT or else the manifest's directory, the members
# STUB_MEMBERS, each named after its directory at version 0.1.0, with
# STUB_LICENSE_FILE as the license-file of each but the root package, and the
# workspace's and root package's metadata tables STUB_WORKSPACE_METADATA and
# STUB_PACKAGE_METADATA), pkgid (STUB_PKGIDS lists "name@version=URL path"
# pairs), locate-project, tree (STUB_TREE_MAP names a file of
# "PATTERN<TAB>OUTPUT<TAB>CODE" lines: the first PATTERN that matches " ARGS "
# decides what cargo tree prints and exits with), and auditable, which prints
# help, as cargo does when a .cargo/config.toml sets [alias] auditable = "help".
{
    echo '#!/usr/bin/env bash'
    record
    cat << 'EOF'
case "$1" in
    --version) echo "cargo 1.99.0 (stand-in)"; exit 0 ;;
    auditable) echo "Rust's package manager (help)"; exit 0 ;;
    metadata)
        if [[ " $* " == *" --locked "* && "${STUB_LOCK:-}" == stale ]]; then
            echo "error: the lock file Cargo.lock needs to be updated but --locked was passed to prevent this" >&2; exit 101
        fi
        prev=""
        for a in "$@"; do
            if [[ "${prev}" == --manifest-path ]]; then cd "$(dirname "${a}")" || exit 101; fi
            prev=${a}
        done
        root=${STUB_WORKSPACE_ROOT:-$(pwd)}
        packages=""
        members=""
        for member in ${STUB_MEMBERS:-.}; do
            dir=$(cd "${member}" && pwd)
            id="path+file://${dir}#$(basename "${dir}")@0.1.0"
            metadata=null
            license_file=null
            if [[ "${dir}" == "${root}" ]]; then
                metadata=${STUB_PACKAGE_METADATA:-null}
            elif [[ -n "${STUB_LICENSE_FILE:-}" ]]; then
                license_file="\"${STUB_LICENSE_FILE}\""
            fi
            packages+="${packages:+,}{\"id\":\"${id}\",\"name\":\"$(basename "${dir}")\",\"version\":\"0.1.0\",\"license_file\":${license_file}"
            packages+=",\"manifest_path\":\"${dir}/Cargo.toml\",\"metadata\":${metadata}}"
            members+="${members:+,}\"${id}\""
        done
        printf '{"workspace_root":"%s","workspace_members":[%s],"packages":[%s],"metadata":%s}\n' \
            "${root}" "${members}" "${packages}" "${STUB_WORKSPACE_METADATA:-null}"
        exit 0 ;;
    pkgid)
        for pair in ${STUB_PKGIDS:-}; do
            if [[ "${!#}" == "${pair%%=*}" ]]; then echo "path+file://${pair#*=}#${pair%%=*}"; exit 0; fi
        done
        echo "error: package ID specification \`${!#}\` did not match any packages" >&2
        exit 101 ;;
    tree)
        while IFS=$'\t' read -r pattern output code; do
            [[ -z "${pattern}" ]] && continue
            # shellcheck disable=SC2053 # the pattern is a glob
            if [[ " $* " == ${pattern} ]]; then
                [[ -n "${output}" ]] && cat "${output}"
                [[ "${code}" -ne 0 ]] && echo "error: the lock file needs to be updated but --locked was passed to prevent this" >&2
                exit "${code}"
            fi
        done < "${STUB_TREE_MAP:-/dev/null}"
        echo "cargo stand-in: no tree for $*" >&2
        exit 2 ;;
    locate-project)
        manifest="$(pwd)/Cargo.toml"
        [[ "$2 $3 $4" == "--message-format plain --manifest-path" ]] && manifest=$(cd "$(dirname "$5")" && pwd)/${5##*/}
        echo "${manifest}"
        exit 0 ;;
esac
echo "cargo stand-in: unexpected $*" >&2
exit 2
EOF
} > "${STUBS}/cargo"

printf '#!/usr/bin/env bash\necho "rustc 1.99.0 (stand-in)"\n' > "${STUBS}/rustc"

# env: records its arguments, so a test can tell what reached a command line.
{
    echo '#!/bin/bash'
    record
    echo 'exec /usr/bin/env "$@"'
} > "${STUBS}/env"

# git: "clone" copies the repository FAKE_REMOTE (whatever the URL), recording
# its arguments and whether an Authorization header came through the
# environment; everything else is the real git.
{
    echo '#!/usr/bin/env bash'
    cat << 'EOF'
if [[ "$1" == clone ]]; then
    n=$(find "${CALLS}" -name "git-clone.*" | wc -l)
    { printf '%s\n' "$@"; printf 'header=%s\n' "${GIT_CONFIG_VALUE_0:-}"; } > "${CALLS}/git-clone.$((n + 1))"
    [[ -n "${FAKE_CLONE_FAIL:-}" ]] && { echo "fatal: repository not found" >&2; exit 128; }
    # The clone's origin is the URL asked for, as with a real clone.
    "${REAL_GIT}" clone --quiet "${FAKE_REMOTE}" "${@: -1}" && exec "${REAL_GIT}" -C "${@: -1}" remote set-url origin "${@: -2:1}"
    exit 128
fi
exec "${REAL_GIT}" "$@"
EOF
} > "${STUBS}/git"
chmod +x "${STUBS}"/*
# Install records like the ones the install command writes, so the commands
# take the stand-ins for verified tools.
for stub in "${STUBS}"/*; do
    printf '{"tool":"%s","version":"0","arch":"amd64","method":"prebuilt","asset":"a","asset_sha512":"","verify_checksums":"false","binary_sha512":"%s"}\n' \
        "${stub##*/}" "$(sha512sum "${stub}" | awk '{ print $1 }')" > "${STUBS}/.${stub##*/}.install.json"
done

SCRIPT_RUST_SECURITY_LIB=$(cat "${SCRIPTS}/lib/rust_security.sh")
SCRIPT_CARGO_TREE_LIB=$(cat "${SCRIPTS}/lib/cargo_tree.sh")
SCRIPT_TREE_RULES_LIB=$(cat "${SCRIPTS}/lib/tree_rules.sh")
SCRIPT_TREE_PRESETS_JSON=$(cat "${SCRIPTS}/lib/tree_presets.json")
SCRIPT_DEP_V0_PY=$(cat "${SCRIPTS}/lib/dep_v0.py")
export SCRIPT_RUST_SECURITY_LIB SCRIPT_CARGO_TREE_LIB SCRIPT_TREE_RULES_LIB SCRIPT_TREE_PRESETS_JSON SCRIPT_DEP_V0_PY

# new_case: a fresh HOME, working directory, output_dir and record of calls.
new_case() {
    # Without WORK, every path a test writes would be relative to /.
    if ! CASE=$(mktemp -d "${WORK}/case.XXXXXX") || [[ -z "${CASE}" ]]; then
        echo "FAIL: could not make a directory for the next test case in ${WORK}"
        exit 1
    fi
    mkdir -p "${CASE}/home" "${CASE}/work"
    : > "${CASE}/bash_env"
    rm -f "${CALLS:?}"/*
}

# run SCRIPT [VAR=value ...]: runs SCRIPT in CASE/work with DEFAULTS, the
# given settings overriding them, and sets RC and OUTPUT.
run() {
    local script=$1 settings=()
    shift
    # Bash 4.0 calls an empty "$@" unbound under set -u, even as ${@+"$@"}.
    if [[ $# -gt 0 ]]; then
        settings=("$@")
    fi
    OUTPUT=$(cd "${CASE}/work" && env -u CARGO_HOME -u RUSTSEC_ADVISORY_DB -u CARGO_BUILD_TARGET \
        PATH="${STUBS}:${PATH}" HOME="${CASE}/home" BASH_ENV="${CASE}/bash_env" \
        "${DEFAULTS[@]}" ${settings[@]+"${settings[@]}"} bash "${SCRIPTS}/${script}" 2>&1)
    RC=$?
}

# set_default NAME=VALUE: replaces NAME's entry in DEFAULTS.
set_default() {
    local i
    for i in "${!DEFAULTS[@]}"; do
        if [[ "${DEFAULTS[i]}" == "${1%%=*}="* ]]; then
            DEFAULTS[i]=$1
            return 0
        fi
    done
    DEFAULTS+=("$1")
}

# path_without TOOL...: a PATH with every stand-in but TOOL, and no real
# Rust tools.
path_without() {
    local dir file
    dir=$(mktemp -d "${WORK}/path.XXXXXX")
    for file in "${STUBS}"/*; do
        if [[ " $* " != *" ${file##*/} "* ]]; then
            ln -s "${file}" "${dir}/${file##*/}"
        fi
    done
    printf '%s:/usr/bin:/bin' "${dir}"
}

# A local advisory database: a git repository with one advisory, committed
# DAYS_AGO days ago (default 1).
make_db() {
    local dir=$1 days=${2:-1} when
    mkdir -p "${dir}/crates/smallvec"
    echo "# RUSTSEC-2021-0003" > "${dir}/crates/smallvec/RUSTSEC-2021-0003.md"
    when=$(($(date +%s) - days * 86400))
    (cd "${dir}" && "${REAL_GIT}" init -q && "${REAL_GIT}" add . \
        && GIT_COMMITTER_DATE="@${when}" GIT_AUTHOR_DATE="@${when}" \
            "${REAL_GIT}" -c user.name=t -c user.email=t@example.test commit -q -m db)
}

# A lockfile with the workspace's root package (work), a path dependency
# outside the workspace (outside), a [patch] path (smallvec), a registry
# package and an unused patch, which cargo pkgid doesn't know.
path_lockfile() {
    cat > "$1" << 'EOF'
version = 4

[[package]]
name = "work"
version = "0.1.0"
dependencies = [
 "outside",
 "smallvec",
]

[[package]]
name = "outside"
version = "0.1.0"

[[package]]
name = "smallvec"
version = "1.99.0"

[[package]]
name = "serde"
version = "1.0.0"
source = "registry+https://github.com/rust-lang/crates.io-index"
checksum = "0000000000000000000000000000000000000000000000000000000000000000"

[[patch.unused]]
name = "unused"
version = "0.1.0"
EOF
}

# --- fetch_advisory_db
REMOTE="${WORK}/remote-db"
make_db "${REMOTE}" 3
export FAKE_REMOTE="${REMOTE}"
DEFAULTS=(PARAM_URL=https://github.com/RustSec/advisory-db PARAM_IMPORT= PARAM_DB_DIR= PARAM_ARCHIVE=
    PARAM_AUTH_HEADER_ENV_VAR=)
DB_NAME=advisory-db-3157b0e258782691
# The directory cargo-deny names after the test mirror's URL.
MIRROR_NAME=$(bash -c 'eval "${SCRIPT_RUST_SECURITY_LIB}"; rs_db_name https://mirror.example.test/advisory-db; echo "${RS_DB_NAME}"')

begin "fetch_advisory_db: names the directory as cargo-deny does"
# rs_xxh64 against the reference XXH64 test vectors.
XXH=$(sed -n '/^rs_xxh64() {$/,/^}$/p' "${SCRIPTS}/lib/rust_security.sh")
for vector in ":0:ef46db3751d8e999" "a:0:d24ec4f1a98c6e5b" "abc:0:44bc2cf5ad770999" \
    "Nobody inspects the spammish repetition:0:fbcea83c8a378bf1"; do
    input=${vector%%:*}
    rest=${vector#*:}
    OUTPUT=$(bash -c "${XXH}"$'\n''rs_xxh64 "$1" "$2"' _ "${rest%%:*}" "${input}" 2>&1)
    check "XXH64(\"${input}\") is ${rest#*:}" test "${OUTPUT}" = "${rest#*:}"
done
for spec in "https://github.com/RustSec/advisory-db:${DB_NAME}" \
    "https://github.com/rustsec/advisory-db.git:advisory-db.git-ec6cac7151e04d4b" \
    "https://github.com/rustsec/advisory-db/:-a4901529771e07b1" \
    "HTTPS://GitHub.com:443/RustSec/advisory-db:${DB_NAME}" \
    "https://github.com:0443/rustsec/advisory-db:${DB_NAME}"; do
    new_case
    run fetch_advisory_db.sh "PARAM_URL=${spec%:*}"
    check "${spec%:*} goes in ${spec##*:}" exists "${CASE}/home/.cargo/advisory-dbs/${spec##*:}/crates"
done
new_case
run fetch_advisory_db.sh "PARAM_URL=https://github.com:8080/rustsec/advisory-db"
PORT_NAME=$(ls "${CASE}/home/.cargo/advisory-dbs")
new_case
run fetch_advisory_db.sh "PARAM_URL=https://github.com:08080/rustsec/advisory-db"
check "a port with leading zeros is the same port, as the url crate reads it" exists "${CASE}/home/.cargo/advisory-dbs/${PORT_NAME}/crates"
check "and another port another directory" test "${PORT_NAME}" != "${DB_NAME}"
for port in 65536 0000065536; do
    new_case
    run fetch_advisory_db.sh "PARAM_URL=https://github.com:${port}/rustsec/advisory-db"
    check "refuses port ${port}" said "ERROR: url's port must be 65535 or less."
    check "before cloning" call_count git-clone 0
done
# The url crate reads a host ending in a number as an IPv4 address, and
# writes it (or refuses it) its own way.
for host in 127.1 0x7f.0.0.1 2130706433 127.000.0.1 127.0.0.1. 256.0.0.1 mirror.0x10; do
    new_case
    run fetch_advisory_db.sh "PARAM_URL=https://${host}/advisory-db"
    check "refuses the host ${host}, which the url crate doesn't keep as written" said "ERROR: url's host must be a name, or an IPv4 address"
    check "before cloning" call_count git-clone 0
done
for host in 192.0.2.10 0.0.0.0 mirror1.example.test 1mirror.example.test; do
    new_case
    run fetch_advisory_db.sh "PARAM_URL=https://${host}/advisory-db"
    check "takes the host ${host}" succeeded
done

begin "fetch_advisory_db: fetching"
new_case
run fetch_advisory_db.sh
DEST="${CASE}/home/.cargo/advisory-dbs/${DB_NAME}"
check "succeeds" succeeded
check "clones the URL, shallow" called_with git-clone clone --quiet --depth 1 -- https://github.com/RustSec/advisory-db
check "into \$HOME/.cargo/advisory-dbs, where cargo-deny looks" exists "${DEST}/crates/smallvec/RUSTSEC-2021-0003.md"
check "exports RUSTSEC_ADVISORY_DB for the audit commands" file_has "${CASE}/bash_env" "export RUSTSEC_ADVISORY_DB=$(printf '%q' "${DEST}")"
check "says how old it is" said "(3 days ago)"
check "gives .git/HEAD the newest commit's time" test "$(stat -c %Y "${DEST}/.git/HEAD")" = "$(git -C "${DEST}" log -1 --format=%ct)"
check "leaves no FETCH_HEAD" absent "${DEST}/.git/FETCH_HEAD"
check "leaves nothing else in advisory-dbs" test "$(ls -A "${CASE}/home/.cargo/advisory-dbs")" = "${DB_NAME}"
run fetch_advisory_db.sh
check "fetching again replaces the copy" succeeded
check "and still leaves nothing else" test "$(ls -A "${CASE}/home/.cargo/advisory-dbs")" = "${DB_NAME}"
new_case
run fetch_advisory_db.sh "CARGO_HOME=${CASE}/cargo"
check "uses CARGO_HOME when it is set" exists "${CASE}/cargo/advisory-dbs/${DB_NAME}/crates"
new_case
run fetch_advisory_db.sh "PARAM_DB_DIR=${CASE}/elsewhere"
check "puts it in db_dir" exists "${CASE}/elsewhere/${DB_NAME}/crates"
check "warning that cargo deny reads it only through db-path" said "deny.toml sets db-path"
new_case
run fetch_advisory_db.sh FAKE_CLONE_FAIL=1
check "a failed clone fails" failed
check "saying so" said "ERROR: Could not clone https://github.com/RustSec/advisory-db"
for url in "git@github.com:rustsec/advisory-db" "https://github.com/rustsec/advisory-db?x=1" "https://user@github.com/rustsec/advisory-db" \
    "ftp://example.test/db" "http://mirror.example.test/advisory-db" "https://mirror.example.test/café" \
    "https://mirror.example.test/x/../advisory-db" "https://mirror.example.test/./advisory-db"; do
    new_case
    run fetch_advisory_db.sh "PARAM_URL=${url}"
    check "refuses the url ${url}" failed
    check "before cloning" call_count git-clone 0
done

begin "fetch_advisory_db: a private mirror's Authorization header"
new_case
run fetch_advisory_db.sh PARAM_AUTH_HEADER_ENV_VAR=MIRROR_AUTH "MIRROR_AUTH=Bearer s3cret-value"
check "succeeds" succeeded
check "reaches git through its environment" called_with git-clone "header=Authorization: Bearer s3cret-value"
check "not its arguments" not_called_with git-clone "Authorization: Bearer s3cret-value"
check "nor any other command's, such as env's" test -z "$(grep -rhF -- s3cret-value "${CALLS}" | grep -v '^header=')"
check "and is never printed" not_said "s3cret-value"
new_case
run fetch_advisory_db.sh PARAM_AUTH_HEADER_ENV_VAR=MIRROR_AUTH
check "an unset variable fails" failed
check "saying so" said "names MIRROR_AUTH, which is empty or not set"
new_case
run fetch_advisory_db.sh "PARAM_AUTH_HEADER_ENV_VAR=not a name"
check "a name that can't be a variable fails" failed

begin "fetch_advisory_db: archive and import"
for archive in "advisory-dbs/${DB_NAME}/db.tar.gz" "advisory-dbs/x/../${DB_NAME}/sub/db.tar.gz" "advisory-dbs/${DB_NAME}" \
    "advisory-dbs/${DB_NAME}/"; do
    new_case
    run fetch_advisory_db.sh "PARAM_ARCHIVE=${CASE}/home/.cargo/${archive}"
    check "refuses an archive inside the database's own directory (${archive#*/})" failed
    check "saying so" said "inside the database's directory"
    check "before fetching" call_count git-clone 0
done
new_case
mkdir -p "${CASE}/out/existing"
run fetch_advisory_db.sh "PARAM_ARCHIVE=${CASE}/out/existing"
check "refuses an archive path that is a directory" failed
check "saying so" said "is a directory"
check "before fetching" call_count git-clone 0
new_case
run fetch_advisory_db.sh "PARAM_ARCHIVE=${CASE}/out/advisory-db.tar.gz"
check "writes the archive" exists "${CASE}/out/advisory-db.tar.gz"
ARCHIVE="${CASE}/out/advisory-db.tar.gz"
new_case
run fetch_advisory_db.sh "PARAM_IMPORT=${ARCHIVE}"
DEST="${CASE}/home/.cargo/advisory-dbs/${DB_NAME}"
check "imports the archive" succeeded
check "without cloning" call_count git-clone 0
check "into the same directory" exists "${DEST}/crates/smallvec/RUSTSEC-2021-0003.md"
check "with its history" test "$(git -C "${DEST}" log -1 --format=%H)" = "$(git -C "${REMOTE}" log -1 --format=%H)"
check "and the newest commit's time on .git/HEAD" test "$(stat -c %Y "${DEST}/.git/HEAD")" = "$(git -C "${REMOTE}" log -1 --format=%ct)"
new_case
cp -a "${REMOTE}" "${CASE}/staged"
touch "${CASE}/staged/.git/FETCH_HEAD"
run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/staged"
check "imports a directory" exists "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}/crates"
check "dropping its FETCH_HEAD, which cargo-deny would date it by" absent "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}/.git/FETCH_HEAD"
new_case
cp -a "${REMOTE}" "${CASE}/mirror"
"${REAL_GIT}" -C "${CASE}/mirror" remote add origin "https://ci:s3cret@mirror.example.test/advisory-db?x=1"
run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/mirror"
check "refuses a copy of another URL than url, which cargo deny would read as url's" failed
check "naming the URL to set" said "is a copy of https://mirror.example.test/advisory-db, not of url (https://github.com/RustSec/advisory-db)"
check "without the credentials in its remote" not_said "s3cret"
new_case
cp -a "${REMOTE}" "${CASE}/mirror"
"${REAL_GIT}" -C "${CASE}/mirror" remote add origin "https://Mirror.Example.Test:0443/advisory-db"
run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/mirror" "PARAM_URL=https://mirror.example.test/advisory-db"
check "takes it when url is that URL, however it is spelled" succeeded
new_case
cp -a "${REMOTE}" "${CASE}/local"
"${REAL_GIT}" -C "${CASE}/local" remote add origin "/srv/advisory-db"
run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/local"
check "and a copy whose origin is a local path, which says nothing about the URL" succeeded
new_case
cp -a "${REMOTE}" "${CASE}/withcreds"
"${REAL_GIT}" -C "${CASE}/withcreds" remote add origin "https://ci:s3cret-token@github.com/RustSec/advisory-db?access_token=s3cret-token"
"${REAL_GIT}" -C "${CASE}/withcreds" config http.https://github.com/.extraheader "AUTHORIZATION: basic s3cret-token"
"${REAL_GIT}" -C "${CASE}/withcreds" config url.https://ci:s3cret-token@mirror.example.test/.insteadOf https://mirror.example.test/
"${REAL_GIT}" -C "${CASE}/withcreds" config http.proxy "https://ci:s3cret-token@proxy.example.test"
"${REAL_GIT}" -C "${CASE}/withcreds" config remote.origin.proxy "https://ci:s3cret-token@proxy.example.test"
printf '#!/bin/sh\ntouch "%s"\n' "${CASE}/fsmonitor-ran" > "${CASE}/fsmonitor"
chmod +x "${CASE}/fsmonitor"
"${REAL_GIT}" -C "${CASE}/withcreds" config core.fsmonitor "${CASE}/fsmonitor"
run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/withcreds" "PARAM_ARCHIVE=${CASE}/out/advisory-db.tar.gz"
check "imports a copy whose git config holds credentials" succeeded
check "keeping its remote without them" \
    test "$("${REAL_GIT}" -C "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}" config --get remote.origin.url)" = "https://github.com/RustSec/advisory-db"
check "and dropping its http.extraHeader and insteadOf" not_file_has "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}/.git/config" "s3cret-token"
mkdir -p "${CASE}/unpacked" && tar -xzf "${CASE}/out/advisory-db.tar.gz" -C "${CASE}/unpacked"
check "so the archive holds none of them" test -z "$(grep -rl s3cret-token "${CASE}/unpacked/.git" 2> /dev/null)"
check "nor the log" not_said "s3cret-token"
check "and git ran none of the copy's own commands, such as its core.fsmonitor" absent "${CASE}/fsmonitor-ran"
check "keeping the settings a checkout needs" \
    test "$("${REAL_GIT}" -C "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}" config --get core.repositoryformatversion)" = 0
new_case
cp -a "${REMOTE}" "${CASE}/linked"
mv "${CASE}/linked/.git" "${CASE}/linked-gitdir"
echo "gitdir: ${CASE}/linked-gitdir" > "${CASE}/linked/.git"
run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/linked"
check "refuses a copy whose .git only points to another directory" failed
check "saying it needs its own .git directory" said "not a git checkout with its own .git directory"
new_case
cp -a "${REMOTE}" "${CASE}/wtconfig"
printf '#!/bin/sh\ntouch "%s"\n' "${CASE}/fsmonitor-ran" > "${CASE}/fsmonitor"
chmod +x "${CASE}/fsmonitor"
"${REAL_GIT}" -C "${CASE}/wtconfig" config core.repositoryformatversion 1
"${REAL_GIT}" -C "${CASE}/wtconfig" config extensions.worktreeConfig true
"${REAL_GIT}" -C "${CASE}/wtconfig" config --worktree core.fsmonitor "${CASE}/fsmonitor"
printf '#!/bin/sh\ntouch "%s"\n' "${CASE}/hook-ran" > "${CASE}/wtconfig/.git/hooks/post-checkout"
chmod +x "${CASE}/wtconfig/.git/hooks/post-checkout"
run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/wtconfig" "PARAM_ARCHIVE=${CASE}/out/advisory-db.tar.gz"
DEST="${CASE}/home/.cargo/advisory-dbs/${DB_NAME}"
check "imports a copy with per-worktree config" succeeded
check "without running the commands in it, such as a core.fsmonitor" absent "${CASE}/fsmonitor-ran"
check "dropping that config" absent "${DEST}/.git/config.worktree"
check "and the extension that reads it" test -z "$("${REAL_GIT}" -C "${DEST}" config --get extensions.worktreeconfig)"
check "and the copy's hooks" absent "${DEST}/.git/hooks/post-checkout"
mkdir -p "${CASE}/unpacked" && tar -xzf "${CASE}/out/advisory-db.tar.gz" -C "${CASE}/unpacked"
check "so the archive carries none of them" test -z "$(find "${CASE}/unpacked/.git" -name config.worktree -o -name post-checkout)"
for target in /etc/hostname /etc; do
    new_case
    cp -a "${REMOTE}" "${CASE}/linking"
    ln -s "${target}" "${CASE}/linking/crates/smallvec/RUSTSEC-0000-0009.md"
    "${REAL_GIT}" -C "${CASE}/linking" add -A && "${REAL_GIT}" -C "${CASE}/linking" -c user.name=t -c user.email=t@example.test commit -q -m link
    run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/linking"
    check "refuses a copy with a committed symbolic link (to ${target}), which the tools would follow out of the copy" failed
    check "saying so" said "crates/smallvec/RUSTSEC-0000-0009.md, which is a symbolic link"
    check "leaving nothing behind" absent "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}"
done
for place in .git/config crates/smallvec/pipe; do
    new_case
    cp -a "${REMOTE}" "${CASE}/piped"
    rm -f "${CASE}/piped/${place}"
    mkfifo "${CASE}/piped/${place}"
    OUTPUT=$(cd "${CASE}/work" && env -u CARGO_HOME -u RUSTSEC_ADVISORY_DB PATH="${STUBS}:${PATH}" HOME="${CASE}/home" \
        BASH_ENV="${CASE}/bash_env" "${DEFAULTS[@]}" "PARAM_IMPORT=${CASE}/piped" timeout 30 bash "${SCRIPTS}/fetch_advisory_db.sh" 2>&1)
    RC=$?
    check "refuses a copy with a FIFO at ${place}, which git or the tools would block on (exit ${RC})" failed
    check "saying so" said "${place}, which is a symbolic link, FIFO, socket or device"
done
new_case
cp -a "${REMOTE}" "${CASE}/including"
mkfifo "${CASE}/outside-fifo"
printf '[include]\n\tpath = %s\n[includeIf "gitdir:/"]\n\tpath = %s\n' "${CASE}/outside-fifo" "${CASE}/outside-fifo" >> "${CASE}/including/.git/config"
OUTPUT=$(cd "${CASE}/work" && env -u CARGO_HOME -u RUSTSEC_ADVISORY_DB PATH="${STUBS}:${PATH}" HOME="${CASE}/home" \
    BASH_ENV="${CASE}/bash_env" "${DEFAULTS[@]}" "PARAM_IMPORT=${CASE}/including" timeout 30 bash "${SCRIPTS}/fetch_advisory_db.sh" 2>&1)
RC=$?
check "imports a copy whose config includes a file outside it, a FIFO here, without reading that file (exit ${RC})" succeeded
check "dropping its include directives" test -z "$(grep -i include "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}/.git/config")"
new_case
"${REAL_GIT}" clone -q --shared "${REMOTE}" "${CASE}/borrowing"
"${REAL_GIT}" -C "${CASE}/borrowing" remote remove origin
run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/borrowing"
check "refuses a copy that borrows objects from another repository, whose archive couldn't be imported without it" failed
check "saying so" said "borrows objects from another repository"
check "leaving nothing behind" absent "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}"
new_case
"${REAL_GIT}" init -q "${CASE}/other"
cp "${CASE}/other/.git/config" "${CASE}/other-config"
cp -a "${REMOTE}" "${CASE}/common"
echo "${CASE}/other/.git" > "${CASE}/common/.git/commondir"
run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/common"
check "refuses a copy that keeps its repository elsewhere (commondir)" failed
check "saying so" said "keeps its repository elsewhere"
check "without changing that repository's config" cmp -s "${CASE}/other/.git/config" "${CASE}/other-config"
for ignore in all none; do
    new_case
    make_db "${CASE}/sub"
    cp -a "${REMOTE}" "${CASE}/withsub"
    "${REAL_GIT}" -C "${CASE}/withsub" -c protocol.file.allow=always submodule add -q "${CASE}/sub" crates/sub
    "${REAL_GIT}" -C "${CASE}/withsub" config -f .gitmodules submodule.crates/sub.ignore "${ignore}"
    "${REAL_GIT}" -C "${CASE}/withsub" add -A
    "${REAL_GIT}" -C "${CASE}/withsub" -c user.name=t -c user.email=t@example.test commit -q -m sub
    printf '#!/bin/sh\ntouch "%s"\n' "${CASE}/fsmonitor-ran" > "${CASE}/fsmonitor"
    chmod +x "${CASE}/fsmonitor"
    "${REAL_GIT}" -C "${CASE}/withsub/crates/sub" config core.fsmonitor "${CASE}/fsmonitor"
    echo "changed" >> "${CASE}/withsub/crates/sub/crates/smallvec/RUSTSEC-2021-0003.md"
    run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/withsub"
    check "refuses a copy with a submodule (ignore = ${ignore}), whose changed advisories git status needn't show" failed
    check "saying so" said "has a git repository inside it (crates/sub/.git)"
    check "without running the submodule's commands, such as its core.fsmonitor" absent "${CASE}/fsmonitor-ran"
    check "leaving nothing behind" absent "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}"
done
new_case
cp -a "${REMOTE}" "${CASE}/gitlink"
"${REAL_GIT}" -C "${CASE}/gitlink" update-index --add --cacheinfo "160000,$("${REAL_GIT}" -C "${REMOTE}" rev-parse HEAD),crates/sub"
"${REAL_GIT}" -C "${CASE}/gitlink" -c user.name=t -c user.email=t@example.test commit -q -m gitlink
mkdir "${CASE}/gitlink/crates/sub"
run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/gitlink"
check "refuses a commit with a submodule, even one that isn't checked out" failed
check "saying so" said "has a submodule at crates/sub"
new_case
cp -a "${REMOTE}" "${CASE}/symlinked"
mv "${CASE}/symlinked/.git/config" "${CASE}/outside-config"
ln -s "${CASE}/outside-config" "${CASE}/symlinked/.git/config"
"${REAL_GIT}" -C "${CASE}/symlinked" config http.proxy https://proxy.example.test
cp "${CASE}/outside-config" "${CASE}/outside-config.before"
run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/symlinked"
check "refuses a copy whose .git holds a symbolic link, which could point git's writes outside it" failed
check "saying so" said "symbolic link"
check "without changing the file it points to" cmp -s "${CASE}/outside-config" "${CASE}/outside-config.before"
new_case
cp -a "${REMOTE}" "${CASE}/sparse"
mkdir -p "${CASE}/sparse/crates/hidden" && echo "# RUSTSEC-0000-0003" > "${CASE}/sparse/crates/hidden/RUSTSEC-0000-0003.md"
"${REAL_GIT}" -C "${CASE}/sparse" add -A && "${REAL_GIT}" -C "${CASE}/sparse" -c user.name=t -c user.email=t@example.test commit -q -m hidden
"${REAL_GIT}" -C "${CASE}/sparse" sparse-checkout set --no-cone /crates/smallvec/ 2> /dev/null
run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/sparse"
check "refuses a sparse checkout, missing files git status doesn't report" failed
check "saying its files differ from its commit" said "files differ from its commit"
check "naming the missing advisory" said "crates/hidden/RUSTSEC-0000-0003.md"
new_case
cp -a "${REMOTE}" "${CASE}/assumed"
"${REAL_GIT}" -C "${CASE}/assumed" update-index --assume-unchanged crates/smallvec/RUSTSEC-2021-0003.md
echo changed >> "${CASE}/assumed/crates/smallvec/RUSTSEC-2021-0003.md"
run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/assumed"
check "refuses a copy with a changed file the index marks assume-unchanged" failed
check "saying its files differ from its commit" said "files differ from its commit"
for change in "rm crates/smallvec/RUSTSEC-2021-0003.md" "echo changed >> crates/smallvec/RUSTSEC-2021-0003.md" \
    "mkdir crates/x && echo extra > crates/x/RUSTSEC-0000-0001.md"; do
    new_case
    cp -a "${REMOTE}" "${CASE}/dirty"
    mkdir -p "${CASE}/dirty/crates/keep" && echo "# RUSTSEC-0000-0002" > "${CASE}/dirty/crates/keep/RUSTSEC-0000-0002.md"
    "${REAL_GIT}" -C "${CASE}/dirty" add -A && "${REAL_GIT}" -C "${CASE}/dirty" -c user.name=t -c user.email=t@example.test commit -q -m keep
    (cd "${CASE}/dirty" && eval "${change}")
    run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/dirty"
    check "refuses a copy whose files differ from its commit (${change%% *})" failed
    check "saying so" said "files differ from its commit"
    check "leaving nothing behind" absent "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}"
done
new_case
mkdir -p "${CASE}/plain/crates/x"
echo "# RUSTSEC-0000-0000" > "${CASE}/plain/crates/x/RUSTSEC-0000-0000.md"
run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/plain"
check "refuses a copy without git history, whose age can't be told" failed
check "saying so" said "is not a git checkout"
check "leaving nothing behind" absent "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}"
make_db "${CASE}/future" -30
run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/future"
check "refuses a database dated in the future, which would never look stale" failed
check "saying so" said "newest commit is dated in the future"
make_db "${CASE}/repo" 1
run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/plain" "PARAM_DB_DIR=${CASE}/repo/dbs"
check "even into a db_dir inside another repository" failed
check "saying so" said "is not a git checkout"
new_case
mkdir -p "${CASE}/empty"
"${REAL_GIT}" -C "${CASE}/empty" init -q
run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/empty"
check "refuses a repository with no crates/ directory" failed
check "saying it isn't an advisory database" said "has no crates/ directory"
new_case
run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/missing"
check "refuses an import that doesn't exist" failed
new_case
echo "not an archive" > "${CASE}/bad.tar.gz"
run fetch_advisory_db.sh "PARAM_IMPORT=${CASE}/bad.tar.gz"
check "refuses a file that isn't a .tar.gz" failed
check "saying so" said "Could not unpack"

# --- audit
DEFAULTS=(PARAM_LOCKFILE= PARAM_LOCKFILES= PARAM_DB_PATH= PARAM_NO_FETCH=false PARAM_ALLOW_STALE=false PARAM_NO_YANKED=false
    PARAM_DENY= PARAM_TARGET_ARCH= PARAM_TARGET_OS= PARAM_EXTRA_ARGS= PARAM_OUTPUT_DIR=/will/be/set
    PARAM_REPORT_NAME=cargo-audit PARAM_SARIF=1 PARAM_JUNIT=0 PARAM_REPORT_ONLY=0 PARAM_RUN_RECORD=0 PARAM_UNUSED_IGNORES=allow)
audit_case() {
    new_case
    echo "# lockfile" > "${CASE}/work/Cargo.lock"
    set_default "PARAM_OUTPUT_DIR=${CASE}/out"
}

begin "audit: a clean lockfile"
audit_case
run audit.sh
check "succeeds" succeeded
check "audits the lockfile as JSON" called cargo-audit audit --file Cargo.lock --json
check "then as SARIF, from the same database without fetching" called cargo-audit audit --file Cargo.lock --no-fetch --format sarif
check "writes the JSON report" json_is "${CASE}/out/cargo-audit.json" '.vulnerabilities.count' 0
check "writes the SARIF report" json_is "${CASE}/out/cargo-audit.sarif" '.version' 2.1.0
check "says it passed" said "Passed: cargo audit found 0 vulnerabilities and 0 denied warnings in Cargo.lock."
check "writes no JUnit unless asked" absent "${CASE}/out/junit"
check "writes no run record unless asked" absent "${CASE}/out/cargo-audit.run-record.json"
audit_case
run audit.sh PARAM_SARIF=0
check "sarif false runs cargo audit once" call_count cargo-audit 2
check "and writes no SARIF" absent "${CASE}/out/cargo-audit.sarif"

begin "audit: vulnerabilities"
audit_case
run audit.sh STUB_AUDIT=vuln PARAM_JUNIT=1 PARAM_RUN_RECORD=1
check "fail the step" failed
check "with the count" said "ERROR: cargo audit found 1 vulnerabilities and 0 denied warnings in Cargo.lock."
check "list the advisory" said "vulnerability  RUSTSEC-2021-0003  smallvec 1.6.0"
check "and still write the reports" exists "${CASE}/out/cargo-audit.sarif"
check "JUnit has a failed case for it" file_has "${CASE}/out/junit/cargo-audit.xml" 'failures="1"'
check "named by advisory and crate" file_has "${CASE}/out/junit/cargo-audit.xml" 'name="RUSTSEC-2021-0003 smallvec 1.6.0"'
check "with the title escaped for XML" file_has "${CASE}/out/junit/cargo-audit.xml" 'message="Buffer overflow &lt;in&gt; SmallVec &amp; co"'
check "the run record says findings" json_is "${CASE}/out/cargo-audit.run-record.json" .outcome findings
check "with cargo audit's exit code" json_is "${CASE}/out/cargo-audit.run-record.json" .exit_code 1
check "and the counts" json_is "${CASE}/out/cargo-audit.run-record.json" .counts.vulnerabilities 1
audit_case
run audit.sh STUB_AUDIT=vuln PARAM_REPORT_ONLY=1 PARAM_RUN_RECORD=1
check "report_only passes" succeeded
check "with a warning" said "WARN: cargo audit found 1 vulnerabilities"
check "the run record says findings-reported" json_is "${CASE}/out/cargo-audit.run-record.json" .outcome findings-reported

begin "audit: warnings"
audit_case
run audit.sh STUB_AUDIT=warn PARAM_JUNIT=1
check "pass when deny doesn't name them" succeeded
check "listed" said "unmaintained  RUSTSEC-2021-0139  ansi_term 0.12.1"
check "as skipped JUnit cases" file_has "${CASE}/out/junit/cargo-audit.xml" 'skipped="1"'
audit_case
run audit.sh STUB_AUDIT=warn PARAM_JUNIT=1 "PARAM_DENY=unmaintained, unsound"
check "fail when deny names them" failed
check "passing each kind to --deny" called_with cargo-audit --deny unmaintained --deny unsound
check "counted as denied warnings" said "and 1 denied warnings"
check "as failed JUnit cases" file_has "${CASE}/out/junit/cargo-audit.xml" 'failures="1"'
audit_case
run audit.sh STUB_AUDIT=warn PARAM_DENY=warnings
check "deny warnings covers every kind" failed
audit_case
run audit.sh PARAM_DENY=notice
check "deny refuses a kind cargo audit can't deny" failed
check "saying which it takes" said "deny takes warnings, unmaintained, unsound and yanked"
check "before running cargo audit" call_count cargo-audit 0

audit_case
run audit.sh STUB_AUDIT=warn-config PARAM_JUNIT=1 PARAM_RUN_RECORD=1
check "warnings .cargo/audit.toml denies fail" failed
check "counted as denied" said "ERROR: cargo audit found 0 vulnerabilities and 1 denied warnings in Cargo.lock."
check "saying cargo audit's config denied them" said "the deny list in .cargo/audit.toml"
check "as failed JUnit cases" file_has "${CASE}/out/junit/cargo-audit.xml" 'failures="1"'
check "and in the run record" json_is "${CASE}/out/cargo-audit.run-record.json" .counts.denied_warnings 1

audit_case
mkdir -p "${CASE}/work/.cargo"
printf '[output]\ndeny = [\n  "unmaintained", # reviewed: these fail\n]\n' > "${CASE}/work/.cargo/audit.toml"
run audit.sh STUB_AUDIT=vuln-warn PARAM_JUNIT=1 PARAM_RUN_RECORD=1
check "with a vulnerability too, warnings .cargo/audit.toml denies still count as denied" said "1 vulnerabilities and 1 denied warnings"
printf 'output.deny = ["unmaintained"]\n' > "${CASE}/work/.cargo/audit.toml"
run audit.sh STUB_AUDIT=vuln-warn
check "and so do those a dotted output.deny names" said "1 vulnerabilities and 1 denied warnings"
printf '[output]\ndeny = ["unmaintained"]\n' > "${CASE}/work/.cargo/audit.toml"
check "and fail in JUnit" file_has "${CASE}/out/junit/cargo-audit.xml" 'failures="2"'
check "the run record names the config" json_is "${CASE}/out/cargo-audit.run-record.json" '.inputs[] | select(.role == "config") | .path' "${CASE}/work/.cargo/audit.toml"
audit_case
run audit.sh STUB_AUDIT=vuln-warn PARAM_JUNIT=1
check "without a config denying them, they are only reported" said "1 vulnerabilities and 0 denied warnings"
check "as skipped JUnit cases" file_has "${CASE}/out/junit/cargo-audit.xml" 'skipped="1"'

begin "audit: a cargo audit that doesn't complete"
audit_case
run audit.sh STUB_AUDIT=crash PARAM_REPORT_ONLY=1 PARAM_RUN_RECORD=1
check "fails the step even with report_only" failed
check "saying it didn't complete" said "ERROR: cargo audit did not complete (exit code 1)"
check "with cargo audit's own error" said "couldn't load the advisory database"
check "the run record says error" json_is "${CASE}/out/cargo-audit.run-record.json" .outcome error
audit_case
run audit.sh STUB_AUDIT=empty PARAM_REPORT_ONLY=1 PARAM_RUN_RECORD=1
check "a lockfile with no packages fails even with report_only" failed
check "saying it is not a Cargo.lock" said "ERROR: cargo audit found no packages in Cargo.lock, so it is not a Cargo.lock"
check "the run record says error" json_is "${CASE}/out/cargo-audit.run-record.json" .outcome error
audit_case
run audit.sh STUB_AUDIT=exit1 PARAM_REPORT_ONLY=1 PARAM_RUN_RECORD=1
check "a non-zero exit with nothing reported fails even with report_only" failed
check "saying so" said "ERROR: cargo audit exited with 1 but reported no vulnerability or warning."
check "the run record says error" json_is "${CASE}/out/cargo-audit.run-record.json" .outcome error
audit_case
run audit.sh STUB_SARIF=crash PARAM_REPORT_ONLY=1 PARAM_RUN_RECORD=1
check "a SARIF pass that fails fails the step even with report_only" failed
check "saying so, with its output" said "thread 'main' panicked at src/sarif.rs"
check "the run record says error" json_is "${CASE}/out/cargo-audit.run-record.json" .outcome error
check "with the SARIF pass's exit code" json_is "${CASE}/out/cargo-audit.run-record.json" .exit_code 101
check "and the report and log" json_is "${CASE}/out/cargo-audit.run-record.json" '[.reports[].path | split("/")[-1]] | join(" ")' "cargo-audit.json cargo-audit.log"
audit_case
run audit.sh STUB_AUDIT=yanked-unchecked
check "a yanked check that couldn't run passes" succeeded
check "with a warning naming the crate" said "WARN:   error: couldn't check if the package is yanked: not found: No such crate in crates.io index: smallvec"
audit_case
run audit.sh STUB_AUDIT=yanked-unchecked PARAM_DENY=yanked PARAM_REPORT_ONLY=1
check "but fails, even with report_only, when deny covers yanked crates" failed
check "saying why" said "ERROR: cargo audit could not check for yanked crates, which deny makes fail the step:"
audit_case
mkdir -p "${CASE}/work/.cargo"
printf '[output]\ndeny = ["yanked"]\n' > "${CASE}/work/.cargo/audit.toml"
run audit.sh STUB_AUDIT=yanked-unchecked
check "and when .cargo/audit.toml denies yanked crates" failed
audit_case
run audit.sh STUB_AUDIT=yanked-unchecked PARAM_NO_YANKED=1
check "no_yanked skips the check, and the warning" not_said "could not check for yanked crates"
audit_case
rm "${CASE}/work/Cargo.lock"
run audit.sh
check "a missing lockfile fails" failed
check "saying so" said "Cargo.lock does not exist"
check "before running cargo audit" call_count cargo-audit 0

begin "audit: options"
audit_case
run audit.sh "PARAM_TARGET_ARCH=x86_64 aarch64" PARAM_TARGET_OS=linux PARAM_NO_YANKED=1 PARAM_ALLOW_STALE=1 \
    'PARAM_EXTRA_ARGS=--ignore "RUSTSEC-2020-0071"'
check "passes targets, --no-yanked, --stale and extra_args" \
    called cargo-audit audit --file Cargo.lock --stale --target-arch x86_64 --target-arch aarch64 --target-os linux --no-yanked \
    --ignore RUSTSEC-2020-0071 --json
for word in --json --format=sarif; do
    audit_case
    run audit.sh "PARAM_EXTRA_ARGS=${word}"
    check "refuses ${word} in extra_args" failed
done
for word in --no-fetch -n -qn --db --db=/elsewhere -d/elsewhere -qd; do
    audit_case
    run audit.sh "PARAM_EXTRA_ARGS=${word}"
    check "refuses ${word} in extra_args, which the staleness check and run record wouldn't follow" failed
    check "naming the parameter to use" said "use the $([[ "${word}" == *d* ]] && echo db_path || echo no_fetch) parameter"
    check "before running cargo audit" call_count cargo-audit 0
done
audit_case
run audit.sh PARAM_EXTRA_ARGS=--stale
check "refuses --stale in extra_args, which the staleness check wouldn't follow" failed
check "naming the allow_stale parameter" said "use the allow_stale parameter"
audit_case
cp "${CASE}/work/Cargo.lock" "${CASE}/work/-b"
run audit.sh PARAM_LOCKFILE=-b PARAM_RUN_RECORD=true
check "hashes a lockfile whose name starts with a dash as a file" \
    json_is "${CASE}/out/cargo-audit.run-record.json" '.inputs[] | select(.role == "lockfile") | .sha256' "$(sha256sum -- "${CASE}/work/-b" | awk '{ print $1 }')"
for word in --deny --deny=unmaintained "-D unmaintained" -Dunsound -qDyanked; do
    audit_case
    run audit.sh "PARAM_EXTRA_ARGS=${word}"
    check "refuses ${word} in extra_args, which the counts and JUnit report wouldn't follow" failed
    check "naming the deny parameter" said "use the deny parameter"
    check "before running cargo audit" call_count cargo-audit 0
done
for word in -q -cnever "--color never"; do
    audit_case
    run audit.sh "PARAM_EXTRA_ARGS=${word}"
    check "takes ${word}" succeeded
done
for words in "bin target/release/app" help "--ignore RUSTSEC-2020-0071 bin app" "-qc never bin app" "-- x" -; do
    audit_case
    run audit.sh "PARAM_EXTRA_ARGS=${words}"
    check "refuses '${words}' in extra_args, which would make cargo audit check something other than the lockfile" failed
    check "saying so" said "cargo audit would read"
    check "before running cargo audit" call_count cargo-audit 0
done
audit_case
run audit.sh "PARAM_EXTRA_ARGS=--ignore RUSTSEC-2020-0071 -qc never --target-os linux -fCargo.lock"
check "but takes option values that aren't options" succeeded
audit_case
# shellcheck disable=SC2016 # expanded by the script
run audit.sh 'PARAM_LOCKFILE=${LOCK_NAME}' LOCK_NAME=Cargo.lock
check "expands variables in lockfile" called_with cargo-audit --file Cargo.lock

begin "audit: several lockfiles"
lockfiles_case() {
    audit_case
    mkdir -p "${CASE}/work/crates/a" "${CASE}/work/crates/b"
    echo "# lockfile" > "${CASE}/work/crates/a/Cargo.lock"
    echo "# lockfile" > "${CASE}/work/crates/b/Cargo.lock"
}
lockfiles_case
run audit.sh "PARAM_LOCKFILES=Cargo.lock, crates/*/Cargo.lock" PARAM_RUN_RECORD=true PARAM_JUNIT=true
check "succeeds" succeeded
check "audits each lockfile on its own, the first one fetching" called cargo-audit audit --file Cargo.lock --json
check "and the others reading that copy" called cargo-audit audit --file crates/a/Cargo.lock --no-fetch --json
check "with SARIF passes that don't fetch either" called cargo-audit audit --file crates/b/Cargo.lock --no-fetch --format sarif
check "and the first one's SARIF pass too" called cargo-audit audit --file Cargo.lock --no-fetch --format sarif
check "writes each one's reports under its slug" exists "${CASE}/out/cargo-audit-crates-a.sarif"
check "root for the working directory's own" json_is "${CASE}/out/cargo-audit-root.json" '.vulnerabilities.count' 0
check "lists them in an index" json_is "${CASE}/out/cargo-audit.json" '[.lockfiles[] | "\(.lockfile)=\(.slug)"] | join(" ")' \
    "Cargo.lock=root crates/a/Cargo.lock=crates-a crates/b/Cargo.lock=crates-b"
check "with each one's SHA-256, report and outcome" json_is "${CASE}/out/cargo-audit.json" \
    '.lockfiles[1] | "\(.sha256 | length) \(.report | split("/")[-1]) \(.outcome)"' "64 cargo-audit-crates-a.json passed"
check "one JUnit file with a suite per lockfile" \
    test "$(grep -o '<testsuite name="[^"]*"' "${CASE}/out/junit/cargo-audit.xml" | tr '\n' ' ')" \
    = '<testsuite name="cargo-audit-root" <testsuite name="cargo-audit-crates-a" <testsuite name="cargo-audit-crates-b" '
check "one run record, with every lockfile as an input" \
    json_is "${CASE}/out/cargo-audit.run-record.json" '[.inputs[] | select(.role == "lockfile") | .path | split("/")[-2:] | join("/")] | join(" ")' \
    "work/Cargo.lock a/Cargo.lock b/Cargo.lock"
check "the arguments they share" json_is "${CASE}/out/cargo-audit.run-record.json" '.arguments | join(" ")' "audit"
check "and the counts over all of them" json_is "${CASE}/out/cargo-audit.run-record.json" '.counts | "\(.lockfiles) \(.vulnerabilities)"' "3 0"
check "says so" said "Passed: cargo audit found 0 vulnerabilities and 0 denied warnings in 3 lockfiles."
lockfiles_case
echo "# STUB_VULN" >> "${CASE}/work/crates/a/Cargo.lock"
run audit.sh "PARAM_LOCKFILES=crates/a/Cargo.lock crates/b/Cargo.lock" PARAM_RUN_RECORD=true PARAM_JUNIT=true
check "findings in one lockfile fail the step" failed
check "after every lockfile is audited (and asked for its version)" call_count cargo-audit 5
check "naming the lockfile" said "ERROR: cargo audit found 1 vulnerabilities and 0 denied warnings in 2 lockfiles. Findings in: crates/a/Cargo.lock."
check "the index says which" json_is "${CASE}/out/cargo-audit.json" '[.lockfiles[].outcome] | join(" ")' "findings passed"
check "and JUnit, in its suite" file_has "${CASE}/out/junit/cargo-audit.xml" '<testsuite name="cargo-audit-crates-a" tests="1" failures="1"'
check "the run record says findings, with cargo audit's exit code" \
    json_is "${CASE}/out/cargo-audit.run-record.json" '"\(.outcome) \(.exit_code) \(.counts.vulnerabilities)"' "findings 1 1"
lockfiles_case
make_db "${CASE}/db" 10
run audit.sh "PARAM_LOCKFILES=crates/a/Cargo.lock crates/b/Cargo.lock" PARAM_NO_FETCH=true "PARAM_DB_PATH=${CASE}/db"
check "no_fetch passes --no-fetch to each audit once" called cargo-audit audit --file crates/b/Cargo.lock --db "${CASE}/db" --no-fetch --json
lockfiles_case
run audit.sh PARAM_LOCKFILE=Cargo.lock PARAM_LOCKFILES=crates/a/Cargo.lock
check "lockfile and lockfiles together fail" failed
check "saying so" said "ERROR: lockfile and lockfiles are both set."
lockfiles_case
run audit.sh "PARAM_LOCKFILES=crates/a/Cargo.lock fuzz/*/Cargo.lock"
check "a pattern that matches nothing fails" failed
check "saying so" said "ERROR: lockfiles names fuzz/*/Cargo.lock, which matches no file"
check "before running cargo audit" call_count cargo-audit 0
lockfiles_case
mkdir -p "${CASE}/work/crates-a"
echo "# lockfile" > "${CASE}/work/crates-a/Cargo.lock"
run audit.sh "PARAM_LOCKFILES=crates/a/Cargo.lock crates-a/Cargo.lock"
check "two lockfiles whose reports would share a name fail" failed
check "saying which" said "ERROR: lockfiles names crates/a/Cargo.lock and crates-a/Cargo.lock, whose reports would both be named cargo-audit-crates-a."
lockfiles_case
printf '# lockfile\n' > "${CASE}/work/crates/a/Cargo.lock"
run audit.sh "PARAM_LOCKFILES=crates/a/Cargo.lock
crates/b/Cargo.lock
crates/a/Cargo.lock"
check "lockfiles takes newlines, and audits a lockfile named twice once" call_count cargo-audit 5

begin "audit: unused ignores"
# ignores_case: a lockfile whose smallvec RUSTSEC-2021-0003 affects, and a
# .cargo/audit.toml that ignores it and an advisory that matches nothing,
# in an array that spans lines and holds comments.
ignores_case() {
    audit_case
    echo "# STUB_VULN" >> "${CASE}/work/Cargo.lock"
    mkdir -p "${CASE}/work/.cargo"
    cat > "${CASE}/work/.cargo/audit.toml" << 'TOML'
[advisories]
ignore = [
    # smallvec: insert_many is never called [reviewed]
    "RUSTSEC-2021-0003",
    'RUSTSEC-2023-0071', # rsa, which this project doesn't use
]
informational_warnings = ["unmaintained"]

[output]
quiet = false
TOML
}
ignores_case
run audit.sh PARAM_UNUSED_IGNORES=deny PARAM_JUNIT=true PARAM_RUN_RECORD=true
check "an unused ignore fails the step with deny" failed
check "naming it, and where it is" said "unused ignore: RUSTSEC-2023-0071 (from .cargo/audit.toml) matches no finding"
check "and why the step failed" said "ERROR: cargo audit found 0 vulnerabilities and 0 denied warnings in Cargo.lock. 1 ignores match no finding: RUSTSEC-2023-0071."
check "after auditing again, offline, without the ignores" \
    called_with cargo-audit audit --no-fetch --no-yanked --json --file "${CASE}/work/Cargo.lock"
check "from a directory whose .cargo/audit.toml, a copy without the ignores, cargo audit read: it found the ignored advisory" \
    json_is "${CASE}/out/cargo-audit.ignores.json" '.ignores[0] | "\(.id) \(.used) \(.matched_in | join(","))"' "RUSTSEC-2021-0003 true Cargo.lock"
check "the report says which is unused" json_is "${CASE}/out/cargo-audit.ignores.json" '.ignores[1] | "\(.id) \(.used) \(.source)"' \
    "RUSTSEC-2023-0071 false .cargo/audit.toml"
check "leaving cargo audit's own report alone" json_is "${CASE}/out/cargo-audit.json" '.vulnerabilities.count' 0
check "JUnit fails it, in a suite of its own" \
    file_has "${CASE}/out/junit/cargo-audit.xml" '<testsuite name="cargo-audit-ignores" tests="1" failures="1"'
check "the run record counts it" json_is "${CASE}/out/cargo-audit.run-record.json" '"\(.outcome) \(.counts.unused_ignores)"' "findings 1"
check "and lists the ignores report" json_is "${CASE}/out/cargo-audit.run-record.json" '[.reports[].path | split("/")[-1]] | index("cargo-audit.ignores.json") != null' true
ignores_case
run audit.sh PARAM_UNUSED_IGNORES=warn PARAM_JUNIT=true
check "warn passes" succeeded
check "with a warning" said "WARN: unused ignore: RUSTSEC-2023-0071 (from .cargo/audit.toml) matches no finding"
check "and a skipped JUnit case" file_has "${CASE}/out/junit/cargo-audit.xml" '<testsuite name="cargo-audit-ignores" tests="1" failures="0" skipped="1"'
ignores_case
run audit.sh
check "allow, the default, doesn't check" succeeded
check "auditing once" call_count cargo-audit 3
check "and writing no ignores report" absent "${CASE}/out/cargo-audit.ignores.json"
ignores_case
run audit.sh PARAM_UNUSED_IGNORES=warn "PARAM_EXTRA_ARGS=--ignore GHSA-43w2-9j62-hq99 --ignore=RUSTSEC-2021-0139"
check "takes --ignore and --ignore= from extra_args" \
    json_is "${CASE}/out/cargo-audit.ignores.json" '[.ignores[] | "\(.id)=\(.source)"] | join(" ")' \
    "RUSTSEC-2021-0003=.cargo/audit.toml RUSTSEC-2023-0071=.cargo/audit.toml GHSA-43w2-9j62-hq99=extra_args RUSTSEC-2021-0139=extra_args"
check "leaving them out of the second pass" not_called_with cargo-audit --no-yanked --ignore
check "an ignore that names an advisory by an alias is unused, since cargo audit matches IDs only" \
    json_is "${CASE}/out/cargo-audit.ignores.json" '.ignores[2] | "\(.used) \(.alias_of | join(","))"' "false RUSTSEC-2021-0003"
check "saying which advisory to ignore instead" said "it names RUSTSEC-2021-0003 by an alias, and cargo audit matches ignores by advisory ID only"
ignores_case
printf 'advisories.ignore = ["RUSTSEC-2021-0003", "RUSTSEC-2023-0071"]\n' > "${CASE}/work/.cargo/audit.toml"
run audit.sh PARAM_UNUSED_IGNORES=warn
check "reads advisories.ignore written as a dotted key" said "WARN: unused ignore: RUSTSEC-2023-0071"
check "and still finds the used one" json_is "${CASE}/out/cargo-audit.ignores.json" '.ignores[0].used' true
for config in 'advisories = { ignore = ["RUSTSEC-2021-0003"] }' $'[advisories]\nignore = ["RUSTSEC\\u002d2021-0003"]' \
    $'[advisories]\nignore = ["""RUSTSEC-2021-0003"""]' $'[advisories]\nignore = [ { id = "x" } ]' $'[advisories]\nignore = [\n  "RUSTSEC-2021-0003",' \
    $'[advisories]\nignore = "RUSTSEC-2021-0003"'; do
    ignores_case
    printf '%s\n' "${config}" > "${CASE}/work/.cargo/audit.toml"
    run audit.sh PARAM_UNUSED_IGNORES=warn
    check "a config it can't rewrite exactly fails the step ($(head -c 40 <<< "${config//$'\n'/ }"))" failed
    check "saying so" said "ERROR: unused_ignores can't read .cargo/audit.toml's advisories.ignore exactly"
    check "before running cargo audit" call_count cargo-audit 0
done
ignores_case
mkdir -p "${CASE}/cargo"
mv "${CASE}/work/.cargo/audit.toml" "${CASE}/cargo/audit.toml"
run audit.sh PARAM_UNUSED_IGNORES=warn "CARGO_HOME=${CASE}/cargo"
check "reads the ignores of a config only in CARGO_HOME" said "WARN: unused ignore: RUSTSEC-2023-0071 (from ${CASE}/cargo/audit.toml)"
check "and shadows it in the second pass" json_is "${CASE}/out/cargo-audit.ignores.json" '.ignores[0].used' true
ignores_case
mkdir -p "${CASE}/work/crates/a"
echo "# lockfile" > "${CASE}/work/crates/a/Cargo.lock"
run audit.sh PARAM_UNUSED_IGNORES=deny "PARAM_LOCKFILES=Cargo.lock crates/a/Cargo.lock"
check "an ignore used in one of several lockfiles isn't unused" \
    json_is "${CASE}/out/cargo-audit.ignores.json" '.ignores[0] | "\(.used) \(.matched_in | join(","))"' "true Cargo.lock"
check "while one used in none is" said "unused ignore: RUSTSEC-2023-0071"
ignores_case
run audit.sh PARAM_UNUSED_IGNORES=warn STUB_EXTRA_IGNORE=RUSTSEC-2099-0001 PARAM_RUN_RECORD=true
check "ignores cargo audit applied that the config reader missed fail the step" failed
check "saying so" said "ERROR: cargo audit applied the ignores"
check "with an error run record" json_is "${CASE}/out/cargo-audit.run-record.json" .outcome error
ignores_case
run audit.sh PARAM_UNUSED_IGNORES=warn STUB_PASS=crash
check "a second pass that doesn't complete fails the step" failed
check "saying so" said "ERROR: cargo audit did not complete without the ignores"
ignores_case
make_db "${CASE}/db" 3
mkdir -p "${CASE}/db/crates/rsa"
cat > "${CASE}/db/crates/rsa/RUSTSEC-2023-0071.md" << 'ADVISORY'
```toml
[advisory]
id = "RUSTSEC-2023-0071"
package = "rsa"
aliases = ["CVE-2023-49092"]

[versions]
patched = []
unaffected = [
    "< 0.1.0", # before the timing side channel
]
```

# Marvin Attack
ADVISORY
"${REAL_GIT}" -C "${CASE}/db" add -A && "${REAL_GIT}" -C "${CASE}/db" -c user.name=t -c user.email=t@example.test commit -q -m rsa
run audit.sh PARAM_UNUSED_IGNORES=warn "PARAM_DB_PATH=${CASE}/db" PARAM_NO_FETCH=true
check "names what the database says of an unused ignore's advisory" said "the database's RUSTSEC-2023-0071 is for rsa, with no patched version, and leaves out < 0.1.0"
check "in the report too" json_is "${CASE}/out/cargo-audit.ignores.json" '.ignores[1].advisory | "\(.package) \(.unaffected | join(","))"' "rsa < 0.1.0"
check "passing the second pass that database" called_with cargo-audit --db "${CASE}/db" --no-fetch --no-yanked
ignores_case
run audit.sh PARAM_UNUSED_IGNORES=never
check "unused_ignores refuses another value" failed
check "saying which it takes" said "unused_ignores must be allow, warn or deny"

begin "audit: the advisory database"
audit_case
run audit.sh "RUSTSEC_ADVISORY_DB=${CASE}/db"
check "uses the one fetch_advisory_db exported" called_with cargo-audit --db "${CASE}/db" --json
audit_case
run audit.sh "RUSTSEC_ADVISORY_DB=${CASE}/db" "PARAM_DB_PATH=${CASE}/mine"
check "db_path wins over it" called_with cargo-audit --db "${CASE}/mine" --json
audit_case
make_db "${CASE}/db" 10
run audit.sh "PARAM_DB_PATH=${CASE}/db" PARAM_NO_FETCH=1
check "no_fetch with a fresh database succeeds" succeeded
check "passing --no-fetch once" called cargo-audit audit --file Cargo.lock --db "${CASE}/db" --no-fetch --json
check "and once to the SARIF pass" called cargo-audit audit --file Cargo.lock --db "${CASE}/db" --no-fetch --format sarif
check "saying how old it is" said "(10 days old)"
audit_case
make_db "${CASE}/db" 10
printf '#!/bin/sh\ntouch "%s"\n' "${CASE}/fsmonitor-ran" > "${CASE}/fsmonitor"
chmod +x "${CASE}/fsmonitor"
"${REAL_GIT}" -C "${CASE}/db" config core.fsmonitor "${CASE}/fsmonitor"
run audit.sh "PARAM_DB_PATH=${CASE}/db" PARAM_NO_FETCH=1 PARAM_RUN_RECORD=1
check "the run record says when the database's files are exactly its commit's" \
    json_is "${CASE}/out/cargo-audit.run-record.json" .advisory_db.files_match_commit true
check "without running commands from the database's git config" absent "${CASE}/fsmonitor-ran"
for change in "rm crates/smallvec/RUSTSEC-2021-0003.md" "echo changed >> crates/smallvec/RUSTSEC-2021-0003.md" \
    "echo extra > crates/smallvec/RUSTSEC-0000-0009.md" skip-worktree assume-unchanged; do
    audit_case
    make_db "${CASE}/db" 10
    ADVISORY=crates/smallvec/RUSTSEC-2021-0003.md
    case "${change}" in
        skip-worktree) "${REAL_GIT}" -C "${CASE}/db" update-index --skip-worktree "${ADVISORY}" && rm "${CASE}/db/${ADVISORY}" ;;
        assume-unchanged) "${REAL_GIT}" -C "${CASE}/db" update-index --assume-unchanged "${ADVISORY}" && echo changed >> "${CASE}/db/${ADVISORY}" ;;
        *) (cd "${CASE}/db" && eval "${change}") ;;
    esac
    run audit.sh "PARAM_DB_PATH=${CASE}/db" PARAM_NO_FETCH=1 PARAM_RUN_RECORD=1
    check "and when they differ (${change%% *}), so its commit doesn't identify what was scanned" \
        json_is "${CASE}/out/cargo-audit.run-record.json" .advisory_db.files_match_commit false
    check "with a warning" said "WARN: The advisory database's files in ${CASE}/db differ from its newest commit"
done
audit_case
make_db "${CASE}/db" 120
run audit.sh "PARAM_DB_PATH=${CASE}/db" PARAM_NO_FETCH=1
check "no_fetch with a database 90 days old or more fails" failed
check "saying it is stale" said "newest commit is 120 days old"
check "before running cargo audit" call_count cargo-audit 0
run audit.sh "PARAM_DB_PATH=${CASE}/db" PARAM_NO_FETCH=1 PARAM_ALLOW_STALE=1
check "unless allow_stale is true" succeeded
check "with a warning" said "allow_stale is true, so it is used anyway"
audit_case
make_db "${CASE}/db" -30
run audit.sh "PARAM_DB_PATH=${CASE}/db" PARAM_NO_FETCH=1
check "no_fetch with a database dated in the future fails, since it would never look stale" failed
check "saying so" said "days in the future, so its age can't be told"
run audit.sh "PARAM_DB_PATH=${CASE}/db" PARAM_NO_FETCH=1 PARAM_ALLOW_STALE=1
check "unless allow_stale is true" succeeded
audit_case
mkdir -p "${CASE}/db/crates"
run audit.sh "PARAM_DB_PATH=${CASE}/db" PARAM_NO_FETCH=1
check "no_fetch with a database whose age can't be read fails" failed
check "saying why" said "is not a git checkout"
audit_case
make_db "${CASE}/project" 1
mkdir -p "${CASE}/project/db/crates/x"
echo "# RUSTSEC-0000-0000" > "${CASE}/project/db/crates/x/RUSTSEC-0000-0000.md"
run audit.sh "PARAM_DB_PATH=${CASE}/project/db" PARAM_NO_FETCH=1
check "no_fetch doesn't date a database by the repository around it" failed
check "saying it is not a git checkout" said "is not a git checkout"
audit_case
make_db "${CASE}/db" 120
mkdir -p "${CASE}/work/.cargo"
printf '[database]\npath = "%s" # the staged copy\nfetch = false\n' "${CASE}/db" > "${CASE}/work/.cargo/audit.toml"
run audit.sh PARAM_RUN_RECORD=1
check "a stale database fails when .cargo/audit.toml turns fetching off" failed
check "saying so" said "newest commit is 120 days old"
check "after saying the config turned fetching off" said "turns fetching off ([database] fetch = false)"
check "before running cargo audit" call_count cargo-audit 0
printf '[database]\npath = "%s"\nfetch = false\nstale = true\n' "${CASE}/db" > "${CASE}/work/.cargo/audit.toml"
run audit.sh PARAM_RUN_RECORD=1
check "unless it also allows stale databases" succeeded
check "the run record names the database the config points to" json_is "${CASE}/out/cargo-audit.run-record.json" .advisory_db.path "${CASE}/db"
for config in 'database.path = "%s"\ndatabase.fetch = false\n' '"database" . "path" = "%s"\n[ database ]\nfetch = false\n'; do
    # shellcheck disable=SC2059 # the format is the config, with %s for the database
    printf "${config}" "${CASE}/db" > "${CASE}/work/.cargo/audit.toml"
    run audit.sh PARAM_RUN_RECORD=1
    check "dotted and quoted keys are the same settings ($(head -n 1 "${CASE}/work/.cargo/audit.toml" | cut -c1-24)...)" failed
    check "so the stale database still fails" said "newest commit is 120 days old"
done
# A quoted key holding a dot is one key, not database.stale.
printf '"database.stale" = true
[database]
path = "%s"
fetch = false
' "${CASE}/db" > "${CASE}/work/.cargo/audit.toml"
run audit.sh PARAM_RUN_RECORD=1
check "a quoted key with a dot (\"database.stale\") isn't read as database.stale" failed
check "so the stale database still fails" said "newest commit is 120 days old"
for value in '"""/srv/stale-db"""' "'''/srv/stale-db'''" '"/srv/stale\u002Ddb"'; do
    audit_case
    mkdir -p "${CASE}/work/.cargo"
    printf '[database]\npath = %s\nfetch = false\nstale = false\n' "${value}" > "${CASE}/work/.cargo/audit.toml"
    run audit.sh
    check "a database path it can't read (${value}) fails" failed
    check "saying how to write it" said "writes database.path as a multiline string or with escapes"
    check "before running cargo audit" call_count cargo-audit 0
done
for config in '"data\\u0062ase".fetch = false\n' '["data\\u0062ase"]\nfetch = false\n'; do
    audit_case
    mkdir -p "${CASE}/work/.cargo"
    # shellcheck disable=SC2059 # the format is the config
    printf "${config}" > "${CASE}/work/.cargo/audit.toml"
    run audit.sh
    check "a name written with escapes ($(head -n 1 "${CASE}/work/.cargo/audit.toml")) fails, rather than be missed" failed
    check "saying how to write it" said "writes a key or table name with escapes"
    check "before running cargo audit" call_count cargo-audit 0
done
audit_case
mkdir -p "${CASE}/work/.cargo"
printf '[output]\nquiet = false\n# C:\\notes = a comment\n' > "${CASE}/work/.cargo/audit.toml"
run audit.sh
check "a backslash outside a name is no escaped name" succeeded
audit_case
mkdir -p "${CASE}/work/.cargo"
printf '[output]\ndeny = ["uns\\u006fund"]\n' > "${CASE}/work/.cargo/audit.toml"
run audit.sh
check "a denied kind written with escapes fails, rather than be missed" failed
check "saying how to write it" said "writes output.deny as a multiline string or with escapes"
check "before running cargo audit" call_count cargo-audit 0
audit_case
mkdir -p "${CASE}/work/.cargo"
printf 'database = { fetch = false }\n' > "${CASE}/work/.cargo/audit.toml"
run audit.sh
check "an inline database table fails, rather than be ignored" failed
check "saying how to write it" said "sets database as an inline table, which this command can't read."
check "before running cargo audit" call_count cargo-audit 0
audit_case
make_db "${CASE}/home/.cargo/advisory-db" 1
run audit.sh PARAM_NO_FETCH=1
check "no_fetch checks cargo audit's default database" said "(1 days old)"

begin "audit: run records"
audit_case
mkdir -p "${CASE}/bin"
cp "${STUBS}/cargo-audit" "${CASE}/bin/cargo-audit"
printf '{"tool":"cargo-audit","version":"0.22.2","method":"prebuilt","binary_sha512":"%s"}\n' \
    "$(sha512sum "${CASE}/bin/cargo-audit" | awk '{ print $1 }')" > "${CASE}/bin/.cargo-audit.install.json"
run audit.sh "PATH=${CASE}/bin:${STUBS}:${PATH}" PARAM_RUN_RECORD=1 CIRCLE_BUILD_URL=https://circleci.example/1 CIRCLE_SHA1=abc CIRCLE_JOB=audit \
    GITHUB_ACTIONS=
RECORD="${CASE}/out/cargo-audit.run-record.json"
check "names the binary that ran" json_is "${RECORD}" .tool.path "${CASE}/bin/cargo-audit"
check "with its SHA-512" json_is "${RECORD}" .tool.sha512 "$(sha512sum "${CASE}/bin/cargo-audit" | awk '{ print $1 }')"
check "and the install record that matches it" json_is "${RECORD}" .tool.install.method prebuilt
check "and no other tools" json_is "${RECORD}" '.other_tools | length' 0
check "records the lockfile's SHA-256" json_is "${RECORD}" '.inputs[0].sha256' "$(sha256sum "${CASE}/work/Cargo.lock" | awk '{ print $1 }')"
check "records the arguments" json_is "${RECORD}" '.arguments | join(" ")' "audit --file Cargo.lock"
check "records the CircleCI job" json_is "${RECORD}" .ci.build_url https://circleci.example/1
check "as a CircleCI job" json_is "${RECORD}" .ci.provider circleci
check "records each report's SHA-256" json_is "${RECORD}" '.reports | length' 2
check "records cargo's version" json_is "${RECORD}" .toolchain.cargo "cargo 1.99.0 (stand-in)"
run audit.sh "PATH=${CASE}/bin:${STUBS}:${PATH}" PARAM_RUN_RECORD=1 CIRCLE_BUILD_URL= GITHUB_ACTIONS=true \
    GITHUB_SERVER_URL=https://github.example GITHUB_REPOSITORY=owner/repo GITHUB_RUN_ID=7 GITHUB_RUN_ATTEMPT=2 \
    GITHUB_SHA=def GITHUB_JOB=audit
check "records the GitHub Actions run" json_is "${RECORD}" .ci.build_url https://github.example/owner/repo/actions/runs/7/attempts/2
check "as a GitHub Actions run" json_is "${RECORD}" '"\(.ci.provider) \(.ci.sha1) \(.ci.job)"' "github-actions def audit"
run audit.sh "PATH=${CASE}/bin:${STUBS}:${PATH}" PARAM_RUN_RECORD=1 CIRCLE_BUILD_URL= GITHUB_ACTIONS=
check "records no CI job outside CI" json_is "${RECORD}" .ci null
echo "changed" >> "${CASE}/bin/cargo-audit"
run audit.sh "PATH=${CASE}/bin:${STUBS}:${PATH}" PARAM_RUN_RECORD=1
check "leaves out an install record that doesn't match the binary" json_is "${RECORD}" .tool.install null
check "and warns that the binary is not one the install command verified" \
    said "WARN: ${CASE}/bin/cargo-audit is not the cargo-audit this orb's install command verified against its checksum table."
audit_case
run audit.sh
check "a verified binary gets no such warning" not_said "install command verified"
audit_case
run audit.sh PARAM_RUN_RECORD=true "PARAM_EXTRA_ARGS=--url https://ci:s3cret-token@mirror.example.test/advisory-db?access_token=s3cret-token#x -uhttps://ci:s3cret-token@mirror.example.test/db"
check "records a URL in the arguments without its credentials, query or fragment" \
    json_is "${CASE}/out/cargo-audit.run-record.json" '.arguments[3:] | join(" ")' \
    "--url https://mirror.example.test/advisory-db -uhttps://mirror.example.test/db"
check "which reach the run record nowhere" not_file_has "${CASE}/out/cargo-audit.run-record.json" "s3cret-token"
check "the log shows the command with the URL stripped the same way" \
    said "Running: cargo-audit audit --file Cargo.lock --url https://mirror.example.test/advisory-db -uhttps://mirror.example.test/db --json"
check "and never the credentials" not_said "s3cret-token"
audit_case
mkdir -p "${CASE}/nosha"
printf '#!/bin/sh\necho "sha512sum: not available" >&2\nexit 127\n' > "${CASE}/nosha/sha512sum"
chmod +x "${CASE}/nosha/sha512sum"
run audit.sh "PATH=${CASE}/nosha:${STUBS}:${PATH}" PARAM_RUN_RECORD=1
check "without a working sha512sum, the step still passes" succeeded
check "and the run record has no SHA-512 for the tool" json_is "${CASE}/out/cargo-audit.run-record.json" .tool.sha512 null

# --- audit_bin
AUDIT_BIN_DEFAULTS=(PARAM_BINARIES="app" PARAM_REQUIRE_AUDITABLE=0 PARAM_DECODER=auto PARAM_DB_PATH= PARAM_NO_FETCH=false PARAM_ALLOW_STALE=false
    PARAM_NO_YANKED=false PARAM_DENY= PARAM_TARGET_ARCH= PARAM_TARGET_OS= PARAM_EXTRA_ARGS= PARAM_OUTPUT_DIR=/will/be/set
    PARAM_REPORT_NAME=cargo-audit-bin PARAM_SARIF=1 PARAM_JUNIT=0 PARAM_REPORT_ONLY=0 PARAM_RUN_RECORD=0 PARAM_UNUSED_IGNORES=allow)
DEFAULTS=("${AUDIT_BIN_DEFAULTS[@]}")
bin_case() {
    new_case
    mkdir -p "${CASE}/work/target/release" "${CASE}/work/dist"
    echo AUDITABLE > "${CASE}/work/app"
    echo AUDITABLE > "${CASE}/work/target/release/app"
    echo AUDITABLE > "${CASE}/work/target/release/tool"
    echo plain > "${CASE}/work/dist/plain"
    set_default "PARAM_OUTPUT_DIR=${CASE}/out"
}

begin "audit_bin"
bin_case
echo AUDITABLE > "${CASE}/work/target/release/my app"
run audit_bin.sh "PARAM_BINARIES=target/release/my*"
check "a pattern's matches keep their spaces" called cargo-audit audit --json bin "target/release/my app"
bin_case
echo AUDITABLE > "${CASE}/work/-app"
run audit_bin.sh PARAM_BINARIES=-app
check "audits a binary whose name starts with a dash as ./-app, which cargo audit can't read as an option" \
    called cargo-audit audit --json bin ./-app
bin_case
run audit_bin.sh PARAM_BINARIES=app "PARAM_EXTRA_ARGS=bin target/release/tool"
check "refuses a binary in extra_args, which cargo audit bin would audit and the report credit to another" failed
check "before running cargo audit" call_count cargo-audit 0
bin_case
mkdir -p "${CASE}/work/x" "${CASE}/work/a" "${CASE}/work/b"
for f in x/app-2 a/app b/app; do echo AUDITABLE > "${CASE}/work/${f}"; done
run audit_bin.sh "PARAM_BINARIES=x/app-2 a/app b/app"
check "names each binary's reports apart, even when <name>-2 is taken" \
    json_is "${CASE}/out/cargo-audit-bin.json" '[.binaries[].report | split("/")[-1]] | join(" ")' \
    "cargo-audit-bin-app-2.json cargo-audit-bin-app.json cargo-audit-bin-app-3.json"
bin_case
run audit_bin.sh "PARAM_BINARIES=app target/release/*" PARAM_RUN_RECORD=1
check "succeeds" succeeded
check "audits each binary on its own" call_count cargo-audit 7
check "the first may fetch the database" called cargo-audit audit --json bin app
check "the others read that copy" called cargo-audit audit --no-fetch --json bin target/release/tool
check "SARIF reads it too" called cargo-audit audit --no-fetch --format sarif bin app
check "writes a report per binary" exists "${CASE}/out/cargo-audit-bin-tool.json"
check "and an index of them" json_is "${CASE}/out/cargo-audit-bin.json" '[.binaries[].binary] | join(" ")' "app target/release/app target/release/tool"
check "naming a second binary called app apart" exists "${CASE}/out/cargo-audit-bin-app-2.json"
check "with each binary's SHA-256" json_is "${CASE}/out/cargo-audit-bin.json" '.binaries[0].sha256' "$(sha256sum "${CASE}/work/app" | awk '{ print $1 }')"
check "the run record lists each binary as an input" json_is "${CASE}/out/cargo-audit-bin.run-record.json" '[.inputs[] | select(.role == "binary")] | length' 3
check "and the arguments without them" json_is "${CASE}/out/cargo-audit-bin.run-record.json" '.arguments | join(" ")' "audit bin"
bin_case
run audit_bin.sh STUB_AUDIT=vuln PARAM_JUNIT=1
check "vulnerabilities fail the step" failed
check "naming the binary" said "app: 1 vulnerabilities"
check "JUnit names the binary's class" file_has "${CASE}/out/junit/cargo-audit-bin.xml" 'classname="cargo-audit-bin.app.vulnerability"'
bin_case
run audit_bin.sh STUB_AUDIT=vuln PARAM_REPORT_ONLY=1
check "report_only passes" succeeded
bin_case
run audit_bin.sh STUB_AUDIT=nodata PARAM_REPORT_ONLY=1 PARAM_RUN_RECORD=1
check "a binary with no dependency information fails even with report_only" failed
check "the run record says error" json_is "${CASE}/out/cargo-audit-bin.run-record.json" .outcome error
check "saying to build it with cargo auditable" said "build it with cargo auditable"
bin_case
run audit_bin.sh STUB_AUDIT=warn-config
check "warnings .cargo/audit.toml denies fail" failed
check "saying cargo audit's config denied them" said "the deny list in .cargo/audit.toml"
bin_case
run audit_bin.sh STUB_AUDIT=exit1 PARAM_REPORT_ONLY=1
check "a non-zero exit with nothing reported fails even with report_only" failed
bin_case
run audit_bin.sh "PARAM_BINARIES=app dist/plain" PARAM_REQUIRE_AUDITABLE=1 PARAM_JUNIT=1
check "require_auditable fails on a binary without cargo-auditable data" failed
check "naming it" said "1 carry no cargo-auditable data (require_auditable): dist/plain"
check "listing it in the index" json_is "${CASE}/out/cargo-audit-bin.json" '.without_auditable_data[0]' dist/plain
check "and in JUnit" file_has "${CASE}/out/junit/cargo-audit-bin.xml" 'classname="cargo-audit-bin.auditable" name="dist/plain"'
bin_case
run audit_bin.sh PARAM_REQUIRE_AUDITABLE=1 PARAM_RUN_RECORD=1
check "require_auditable's run record names rust-audit-info as well" \
    json_is "${CASE}/out/cargo-audit-bin.run-record.json" '.other_tools[0].install.tool' rust-audit-info
bin_case
mkdir -p "${CASE}/bin"
cp "${STUBS}/rust-audit-info" "${CASE}/bin/rust-audit-info"
echo "# changed" >> "${CASE}/bin/rust-audit-info"
run audit_bin.sh PARAM_REQUIRE_AUDITABLE=1 PARAM_DECODER=rust-audit-info "PATH=${CASE}/bin:${STUBS}:${PATH}"
check "and warns about one the install command didn't verify" \
    said "WARN: ${CASE}/bin/rust-audit-info is not the rust-audit-info this orb's install command verified"
bin_case
run audit_bin.sh PARAM_REQUIRE_AUDITABLE=1 PARAM_DECODER=rust-audit-info "PATH=$(path_without rust-audit-info)"
check "decoder rust-audit-info needs rust-audit-info" failed
check "saying how to install it" said "ERROR: decoder rust-audit-info needs rust-audit-info, which is not on the PATH."
bin_case
run audit_bin.sh "PARAM_BINARIES=missing/*"
check "a pattern that matches nothing fails" failed
check "saying so" said "matches no file"
bin_case
run audit_bin.sh PARAM_BINARIES=
check "no binaries fails" failed
bin_case
mkdir -p "${CASE}/work/.cargo"
printf '[advisories]\nignore = ["RUSTSEC-2021-0003", "RUSTSEC-2023-0071"]\n' > "${CASE}/work/.cargo/audit.toml"
run audit_bin.sh STUB_AUDIT=vuln "PARAM_BINARIES=app target/release/tool" PARAM_UNUSED_IGNORES=deny PARAM_JUNIT=true
check "unused_ignores audits each binary again without the ignores" called_with cargo-audit --no-yanked --json bin "${CASE}/work/target/release/tool"
check "and fails on an ignore no binary needs" failed
check "naming it" said "unused ignore: RUSTSEC-2023-0071"
check "while the used one isn't" json_is "${CASE}/out/cargo-audit-bin.ignores.json" '.ignores[0] | "\(.used) \(.matched_in | join(","))"' "true app,target/release/tool"
check "in a JUnit suite of its own" file_has "${CASE}/out/junit/cargo-audit-bin.xml" '<testsuite name="cargo-audit-bin-ignores" tests="1" failures="1"'
bin_case
run audit_bin.sh STUB_SARIF=crash PARAM_RUN_RECORD=1
check "a SARIF pass that fails fails the step" failed
check "saying so" said "ERROR: cargo audit bin did not write a SARIF report for app."
check "the run record says error" json_is "${CASE}/out/cargo-audit-bin.run-record.json" .outcome error
check "with the SARIF pass's exit code" json_is "${CASE}/out/cargo-audit-bin.run-record.json" .exit_code 101
check "and its log" json_is "${CASE}/out/cargo-audit-bin.run-record.json" '[.reports[].path | split("/")[-1]] | join(" ")' "cargo-audit-bin-app.json cargo-audit-bin-app.sarif.log"

# --- deny
DEFAULTS=(PARAM_CHECKS= PARAM_MANIFEST_PATH= PARAM_MANIFEST_PATHS= PARAM_CONFIG_PATH= PARAM_METADATA_PATH= PARAM_FEATURES= PARAM_ALL_FEATURES=false
    PARAM_NO_DEFAULT_FEATURES=false PARAM_TARGET= PARAM_OFFLINE=false PARAM_LOCKED=false PARAM_FROZEN=false PARAM_WORKSPACE=false
    PARAM_EXCLUDE= PARAM_EXCLUDE_DEV=false PARAM_ALLOW= PARAM_WARN= PARAM_DENY= PARAM_REQUIRE_IGNORE_REASONS=false
    PARAM_AUDIT_COMPATIBLE_OUTPUT=false PARAM_EXTRA_ARGS= PARAM_OUTPUT_DIR=/will/be/set PARAM_REPORT_NAME=cargo-deny
    PARAM_SARIF=true PARAM_JUNIT=false PARAM_REPORT_ONLY=false PARAM_RUN_RECORD=false)
deny_case() {
    new_case
    mkdir -p "${CASE}/work/app"
    echo "[package]" > "${CASE}/work/app/Cargo.toml"
    echo "# lockfile" > "${CASE}/work/Cargo.lock"
    echo "[advisories]" > "${CASE}/work/deny.toml"
    set_default "PARAM_OUTPUT_DIR=${CASE}/out"
}

begin "deny: no findings"
deny_case
run deny.sh
check "succeeds" succeeded
check "checks with JSON diagnostics at info level" called cargo-deny --format json --log-level info check
check "then writes SARIF in a second pass, offline" called cargo-deny --format sarif --offline check
check "keeps the JSON diagnostics" file_has "${CASE}/out/cargo-deny.jsonl" '"type":"summary"'
check "writes the SARIF report" json_is "${CASE}/out/cargo-deny.sarif" .version 2.1.0
check "says it passed" said "Passed: cargo deny found no errors."
check "with each check's counts" said "  bans: 0 errors, 0 warnings"
check "writes no audit-compatible report unless asked" absent "${CASE}/out/cargo-deny.audit.json"
deny_case
run deny.sh PARAM_SARIF=false
check "sarif false runs cargo deny once" call_count cargo-deny 2
check "and writes no SARIF" absent "${CASE}/out/cargo-deny.sarif"

begin "deny: findings"
deny_case
run deny.sh STUB_DENY=vuln PARAM_JUNIT=true PARAM_RUN_RECORD=true
check "an advisory fails the step" failed
check "naming the failed check" said "ERROR: cargo deny failed: advisories."
check "listing the finding" said "error[vulnerability] RUSTSEC-2021-0003 smallvec 1.6.0: Buffer overflow"
check "still writes the SARIF report" exists "${CASE}/out/cargo-deny.sarif"
check "JUnit has a failed case for it" file_has "${CASE}/out/junit/cargo-deny.xml" 'classname="cargo-deny.vulnerability" name="RUSTSEC-2021-0003 smallvec 1.6.0"><failure'
check "with its notes" file_has "${CASE}/out/junit/cargo-deny.xml" 'ID: RUSTSEC-2021-0003</failure>'
check "the run record says findings" json_is "${CASE}/out/cargo-deny.run-record.json" .outcome findings
check "with the counts per check" json_is "${CASE}/out/cargo-deny.run-record.json" .counts.advisories.errors 1
deny_case
run deny.sh STUB_DENY=banned PARAM_RUN_RECORD=true
check "a banned crate fails the step" failed
check "naming bans" said "cargo deny failed: bans."
check "the run record keeps cargo deny's exit code" json_is "${CASE}/out/cargo-deny.run-record.json" .exit_code 2
deny_case
run deny.sh STUB_DENY=banned PARAM_REPORT_ONLY=true PARAM_RUN_RECORD=true
check "report_only passes" succeeded
check "with a warning" said "WARN: cargo deny failed: bans."
check "the run record says findings-reported" json_is "${CASE}/out/cargo-deny.run-record.json" .outcome findings-reported
deny_case
run deny.sh STUB_DENY=warn PARAM_JUNIT=true
check "warnings pass" succeeded
check "listed" said "warning[unmaintained] RUSTSEC-2021-0139 ansi_term 0.12.1"
check "as skipped JUnit cases" file_has "${CASE}/out/junit/cargo-deny.xml" 'skipped="1"'

deny_case
run deny.sh STUB_DENY=nolabel PARAM_JUNIT=true
check "a diagnostic about no crate or advisory" succeeded
check "is a JUnit case named by its code" file_has "${CASE}/out/junit/cargo-deny.xml" 'classname="cargo-deny.license-not-encountered" name="license-not-encountered"><skipped'

begin "deny: a cargo deny that doesn't complete"
deny_case
run deny.sh STUB_DENY=nostd PARAM_OFFLINE=true PARAM_RUN_RECORD=true
check "fails when cargo deny skipped [bans.std-replacements] for want of its data" failed
check "saying why" said "ERROR: cargo deny skipped its [bans.std-replacements] check: failed to load std-replacement-data"
check "and how to fetch it first" said "cargo deny fetch std-replacement"
check "with an error run record" json_is "${CASE}/out/cargo-deny.run-record.json" .outcome error
deny_case
run deny.sh STUB_DENY=crash PARAM_REPORT_ONLY=true PARAM_RUN_RECORD=true
check "fails the step even with report_only" failed
check "saying it didn't complete" said "ERROR: cargo deny did not complete (exit code 1)"
check "with cargo deny's own error" said "failed to validate configuration file deny.toml"
check "without a SARIF pass" call_count cargo-deny 2
check "the run record says error" json_is "${CASE}/out/cargo-deny.run-record.json" .outcome error
deny_case
run deny.sh STUB_SARIF=crash PARAM_REPORT_ONLY=true PARAM_RUN_RECORD=true
check "a SARIF pass that fails fails the step even with report_only" failed
check "saying so" said "ERROR: cargo deny did not write a SARIF report."
check "the run record says error" json_is "${CASE}/out/cargo-deny.run-record.json" .outcome error
check "with the SARIF pass's exit code" json_is "${CASE}/out/cargo-deny.run-record.json" .exit_code 101
check "and its log" json_is "${CASE}/out/cargo-deny.run-record.json" '[.reports[].path | split("/")[-1]] | join(" ")' "cargo-deny.jsonl cargo-deny.sarif.log"
deny_case
run deny.sh PARAM_CONFIG_PATH=missing.toml
check "a config_path that doesn't exist fails" failed
check "saying so, rather than fall back to cargo deny's default config" said "config_path missing.toml does not exist"
check "before running cargo deny" not_called_with cargo-deny check
deny_case
run deny.sh PARAM_METADATA_PATH=missing.json
check "a metadata_path that doesn't exist fails" failed
deny_case
echo '{}' > "${CASE}/work/metadata.json"
path_lockfile "${CASE}/work/Cargo.lock"
run deny.sh PARAM_METADATA_PATH=metadata.json PARAM_RUN_RECORD=true "STUB_PKGIDS=outside@0.1.0=${CASE}/outside"
check "with metadata_path, the run record lists the metadata" \
    json_is "${CASE}/out/cargo-deny.run-record.json" '[.inputs[] | select(.role == "metadata" or .role == "manifest") | .role] | join(" ")' metadata
check "and cargo metadata doesn't run, since cargo deny reads no manifest" not_called_with cargo metadata
check "nor does cargo pkgid, for path packages' manifests" not_called_with cargo pkgid
deny_case
mkdir -p "${CASE}/registry/serde"
for file in app/LICENSE app/TERMS app/README; do echo "${file}" > "${CASE}/work/${file}"; done
echo "registry" > "${CASE}/registry/serde/LICENSE"
jq -n --arg app "${CASE}/work/app/Cargo.toml" --arg serde "${CASE}/registry/serde/Cargo.toml" '{workspace_root: "", packages: [
    {name: "app", source: null, manifest_path: $app, license_file: "TERMS"},
    {name: "serde", source: "registry+https://github.com/rust-lang/crates.io-index", manifest_path: $serde, license_file: null}]}' \
    > "${CASE}/work/metadata.json"
run deny.sh PARAM_METADATA_PATH=metadata.json PARAM_RUN_RECORD=true
check "with metadata_path, records the licence files of the local packages it names" \
    json_is "${CASE}/out/cargo-deny.run-record.json" '[.inputs[] | select(.role == "license") | .path] | sort | join(",")' \
    "${CASE}/work/app/LICENSE,${CASE}/work/app/TERMS"
deny_case
run deny.sh PARAM_CHECKS=advisory
check "checks refuses a check cargo deny doesn't have" failed
check "saying which it takes" said "checks takes advisories, bans, licenses, sources and all"
deny_case
run deny.sh PARAM_EXTRA_ARGS=--audit-compatible-output
check "refuses --audit-compatible-output in extra_args, whose report it would not keep" failed
check "naming the audit_compatible_output parameter" said "use the audit_compatible_output parameter"
for word in --format=sarif -fjson; do
    deny_case
    run deny.sh "PARAM_EXTRA_ARGS=${word}"
    check "refuses ${word} in extra_args" failed
done
for words in advisories "--allow unmaintained advisories" "-A unmaintained sources" "-sg graphs licenses" "-- bans"; do
    deny_case
    run deny.sh PARAM_CHECKS=bans "PARAM_EXTRA_ARGS=${words}"
    check "refuses '${words}' in extra_args, which would run a check checks doesn't name" failed
    check "naming the checks parameter" said "use the checks parameter"
    check "before running cargo deny" not_called_with cargo-deny check
done
for words in "--allow unmaintained" "-A unmaintained -s" "--graph graphs --hide-inclusion-graph" -Wunmaintained "--feature-depth 2"; do
    deny_case
    run deny.sh "PARAM_EXTRA_ARGS=${words}"
    check "takes '${words}'" succeeded
done

begin "deny: ignored advisories"
deny_case
run deny.sh STUB_DENY=ignored-bare PARAM_REQUIRE_IGNORE_REASONS=true PARAM_JUNIT=true PARAM_RUN_RECORD=true
check "require_ignore_reasons fails on an ignore without a reason" failed
check "naming the advisory" said "Ignored without a reason in deny.toml: RUSTSEC-2021-0003"
check "and why the step failed" said "1 ignored advisories have no reason in deny.toml (require_ignore_reasons)"
check "as a failed JUnit case" file_has "${CASE}/out/junit/cargo-deny.xml" 'classname="cargo-deny.ignore-reason" name="RUSTSEC-2021-0003"'
check "counted in the run record" json_is "${CASE}/out/cargo-deny.run-record.json" .counts.ignores_without_reason 1
deny_case
run deny.sh STUB_DENY=ignored-reason PARAM_REQUIRE_IGNORE_REASONS=true
check "an ignore with a reason passes" succeeded
for reason in "" "  "; do
    deny_case
    run deny.sh STUB_DENY=ignored-reason "STUB_REASON=${reason}" PARAM_REQUIRE_IGNORE_REASONS=true
    check "an ignore whose reason is blank (\"${reason}\"), which cargo deny accepts, counts as one without a reason" failed
    check "naming the advisory" said "Ignored without a reason in deny.toml: RUSTSEC-2021-0003"
done
deny_case
run deny.sh STUB_DENY=ignored-bare
check "an ignore without a reason passes unless require_ignore_reasons is true" succeeded
check "quietly" not_said "Ignored without a reason"
deny_case
run deny.sh STUB_DENY=yanked-reason PARAM_REQUIRE_IGNORE_REASONS=true
check "a yanked crate ignored with a reason, which cargo deny labels \"reason\", passes" succeeded
deny_case
run deny.sh STUB_DENY=yanked-bare PARAM_REQUIRE_IGNORE_REASONS=true
check "and one without a reason fails" failed
check "naming the crate" said "Ignored without a reason in deny.toml: old@0.1.0"
deny_case
run deny.sh STUB_DENY=not-detected PARAM_JUNIT=true
check "an ignore that matched nothing" succeeded
check "is listed with its advisory's ID, which cargo deny puts in a label" said "warning[advisory-not-detected] RUSTSEC-2023-0071: advisory was not encountered"
check "and a yanked crate's ignore with its crate spec" said "warning[yanked-not-detected] gone@1.0.0: yanked crate was not encountered"
check "named so in JUnit" file_has "${CASE}/out/junit/cargo-deny.xml" 'classname="cargo-deny.advisory-not-detected" name="RUSTSEC-2023-0071"><skipped'
check "both of them" file_has "${CASE}/out/junit/cargo-deny.xml" 'classname="cargo-deny.yanked-not-detected" name="gone@1.0.0"><skipped'
deny_case
run deny.sh STUB_DENY=nolabel
check "a diagnostic about no crate or advisory is listed by its code alone" said "  warning[license-not-encountered]: license was not encountered"

begin "deny: options"
deny_case
run deny.sh PARAM_MANIFEST_PATH=app/Cargo.toml PARAM_ALL_FEATURES=true "PARAM_EXTRA_ARGS=--hide-inclusion-graph"
check "logs the whole command, the options before check included" \
    said "Running: cargo-deny --format json --log-level info --manifest-path app/Cargo.toml --all-features check --hide-inclusion-graph"
deny_case
run deny.sh PARAM_MANIFEST_PATH=app/Cargo.toml PARAM_CONFIG_PATH=deny.toml "PARAM_FEATURES=a, b" PARAM_WORKSPACE=true \
    "PARAM_EXCLUDE=x y" PARAM_EXCLUDE_DEV=true PARAM_TARGET=x86_64-unknown-linux-gnu PARAM_OFFLINE=true PARAM_LOCKED=true \
    "PARAM_CHECKS=advisories bans" PARAM_ALLOW=unmaintained "PARAM_WARN=duplicate" "PARAM_DENY=unlicensed,yanked" \
    'PARAM_EXTRA_ARGS=--hide-inclusion-graph'
check "puts the graph options before check, and the rest after" \
    called cargo-deny --format json --log-level info --manifest-path app/Cargo.toml --config deny.toml --workspace \
    --exclude x --exclude y --exclude-dev --features a,b --target x86_64-unknown-linux-gnu --offline --locked \
    check advisories bans --allow unmaintained --warn duplicate --deny unlicensed --deny yanked --hide-inclusion-graph
check "and passes them to the SARIF pass, offline once" \
    called cargo-deny --format sarif --manifest-path app/Cargo.toml --config deny.toml --workspace \
    --exclude x --exclude y --exclude-dev --features a,b --target x86_64-unknown-linux-gnu --offline --locked \
    check advisories bans --allow unmaintained --warn duplicate --deny unlicensed --deny yanked --hide-inclusion-graph
deny_case
run deny.sh PARAM_FROZEN=true PARAM_OFFLINE=true PARAM_LOCKED=true PARAM_ALL_FEATURES=true PARAM_NO_DEFAULT_FEATURES=true
check "frozen stands for offline and locked" called cargo-deny --format json --log-level info --all-features --no-default-features --frozen check
check "including in the SARIF pass" called cargo-deny --format sarif --all-features --no-default-features --frozen check
deny_case
run deny.sh PARAM_AUDIT_COMPATIBLE_OUTPUT=true
check "audit_compatible_output passes --audit-compatible-output" called_with cargo-deny --audit-compatible-output
check "and keeps that report" json_is "${CASE}/out/cargo-deny.audit.json" '.vulnerabilities | length' 0

begin "deny: several manifests"
manifests_case() {
    deny_case
    mkdir -p "${CASE}/work/fuzz"
    echo "[package]" > "${CASE}/work/fuzz/Cargo.toml"
    echo "# lockfile" > "${CASE}/work/fuzz/Cargo.lock"
}
manifests_case
run deny.sh "PARAM_MANIFEST_PATHS=app/Cargo.toml fuzz/Cargo.toml" PARAM_CHECKS=bans PARAM_RUN_RECORD=true PARAM_JUNIT=true
check "succeeds" succeeded
check "checks each manifest on its own" called cargo-deny --format json --log-level info --manifest-path fuzz/Cargo.toml check bans
check "with a SARIF pass each" called cargo-deny --format sarif --manifest-path app/Cargo.toml --offline check bans
check "writes each one's reports under its slug" exists "${CASE}/out/cargo-deny-fuzz.sarif"
check "lists them in an index" json_is "${CASE}/out/cargo-deny.json" '[.manifests[] | "\(.manifest)=\(.slug) \(.outcome)"] | join(", ")' \
    "app/Cargo.toml=app passed, fuzz/Cargo.toml=fuzz passed"
check "with each manifest's SHA-256" json_is "${CASE}/out/cargo-deny.json" '.manifests[1].sha256' "$(sha256sum "${CASE}/work/fuzz/Cargo.toml" | awk '{ print $1 }')"
check "one JUnit suite per manifest" file_has "${CASE}/out/junit/cargo-deny.xml" '<testsuite name="cargo-deny-fuzz"'
check "one run record, with each manifest's lockfile" \
    json_is "${CASE}/out/cargo-deny.run-record.json" '[.inputs[] | select(.role == "lockfile") | .path | split("/")[-2:] | join("/")] | join(" ")' \
    "app/Cargo.lock fuzz/Cargo.lock"
check "and the deny.toml they share once" json_is "${CASE}/out/cargo-deny.run-record.json" '[.inputs[] | select(.role == "config")] | length' 1
check "the arguments they share" json_is "${CASE}/out/cargo-deny.run-record.json" '.arguments | join(" ")' "check bans"
check "and the counts summed" json_is "${CASE}/out/cargo-deny.run-record.json" '.counts | "\(.manifests) \(.bans.errors)"' "2 0"
check "says so" said "Passed: cargo deny found no errors in 2 manifests."
manifests_case
run deny.sh "PARAM_MANIFEST_PATHS=app/Cargo.toml fuzz/Cargo.toml" STUB_DENY=banned STUB_DENY_ONLY=app/Cargo.toml PARAM_RUN_RECORD=true
check "findings in one manifest fail the step" failed
check "after every manifest is checked" called_with cargo-deny --format json --manifest-path fuzz/Cargo.toml
check "naming the manifest and the check" said "ERROR: cargo deny failed in 1 of 2 manifests: app/Cargo.toml (bans)."
check "the run record says findings, with cargo deny's exit code" \
    json_is "${CASE}/out/cargo-deny.run-record.json" '"\(.outcome) \(.exit_code) \(.counts.bans.errors)"' "findings 2 1"
manifests_case
run deny.sh PARAM_MANIFEST_PATH=app/Cargo.toml PARAM_MANIFEST_PATHS=fuzz/Cargo.toml
check "manifest_path and manifest_paths together fail" failed
check "saying so" said "ERROR: manifest_path and manifest_paths are both set."
manifests_case
echo '{}' > "${CASE}/work/metadata.json"
run deny.sh PARAM_METADATA_PATH=metadata.json PARAM_MANIFEST_PATHS=fuzz/Cargo.toml
check "and so do metadata_path and manifest_paths" failed
manifests_case
run deny.sh "PARAM_MANIFEST_PATHS=*/Nothing.toml"
check "a pattern that matches nothing fails" failed
check "before running cargo deny" not_called_with cargo-deny check
manifests_case
make_db "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}" 2
mkdir -p "${CASE}/work/fuzz/dbs"
make_db "${CASE}/work/fuzz/dbs/${DB_NAME}" 5
printf '[advisories]\ndb-path = "fuzz/dbs"\n' > "${CASE}/work/fuzz/deny.toml"
run deny.sh "PARAM_MANIFEST_PATHS=app/Cargo.toml fuzz/Cargo.toml" PARAM_RUN_RECORD=true
check "manifests whose checks read different databases" succeeded
check "get a run record that names none" json_is "${CASE}/out/cargo-deny.run-record.json" .advisory_db null
check "with a warning" said "WARN: The manifests' checks read different advisory databases"
manifests_case
make_db "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}" 2
run deny.sh "PARAM_MANIFEST_PATHS=app/Cargo.toml fuzz/Cargo.toml" PARAM_RUN_RECORD=true
check "and those that read the same one name it" json_is "${CASE}/out/cargo-deny.run-record.json" '.advisory_db.path | split("/")[-1]' "${DB_NAME}"
manifests_case
# Each workspace has a path dependency outside it: app the lockfile's
# outside and smallvec, fuzz its own fuzzdep, which has a licence file.
path_lockfile "${CASE}/work/app/Cargo.lock"
printf 'version = 4\n\n[[package]]\nname = "fuzz"\nversion = "0.1.0"\ndependencies = [\n "fuzzdep",\n]\n\n[[package]]\nname = "fuzzdep"\nversion = "0.1.0"\n' \
    > "${CASE}/work/fuzz/Cargo.lock"
for dir in outside patched fuzzdep; do
    mkdir -p "${CASE}/${dir}"
    echo "[package]" > "${CASE}/${dir}/Cargo.toml"
done
echo "MIT" > "${CASE}/fuzzdep/LICENSE"
run deny.sh "PARAM_MANIFEST_PATHS=app/Cargo.toml fuzz/Cargo.toml" PARAM_RUN_RECORD=true \
    "STUB_PKGIDS=outside@0.1.0=${CASE}/outside smallvec@1.99.0=${CASE}/patched fuzzdep@0.1.0=${CASE}/fuzzdep"
check "the run record has the path dependencies of every manifest's workspace, not only the last one's" \
    json_is "${CASE}/out/cargo-deny.run-record.json" '[.inputs[] | select(.role == "manifest") | .path | split("/")[-2:] | join("/")] | join(" ")' \
    "app/Cargo.toml fuzz/Cargo.toml outside/Cargo.toml patched/Cargo.toml fuzzdep/Cargo.toml"
check "each looked up in its own workspace" called cargo pkgid --offline --manifest-path "${CASE}/work/fuzz/Cargo.toml" fuzzdep@0.1.0
check "and their licence files" json_is "${CASE}/out/cargo-deny.run-record.json" '[.inputs[] | select(.role == "license") | .path] | join(" ")' "${CASE}/fuzzdep/LICENSE"

begin "deny: run records"
deny_case
make_db "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}" 2
echo "[workspace]" > "${CASE}/work/Cargo.toml"
run deny.sh PARAM_MANIFEST_PATH=app/Cargo.toml PARAM_RUN_RECORD=true "STUB_WORKSPACE_ROOT=${CASE}/work"
RECORD="${CASE}/out/cargo-deny.run-record.json"
check "records the deny.toml cargo deny finds above the manifest" json_is "${RECORD}" '.inputs[] | select(.role == "config") | .path' "${CASE}/work/deny.toml"
check "and the workspace's lockfile" json_is "${RECORD}" '.inputs[] | select(.role == "lockfile") | .sha256' "$(sha256sum "${CASE}/work/Cargo.lock" | awk '{ print $1 }')"
check "records the database cargo deny reads" json_is "${RECORD}" .advisory_db.commit "$(git -C "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}" log -1 --format=%H)"
for checks in "bans licenses" "sources"; do
    deny_case
    make_db "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}" 2
    run deny.sh PARAM_RUN_RECORD=true "PARAM_CHECKS=${checks}"
    check "but none when checks (${checks}) leaves out advisories, so cargo deny reads no database" \
        json_is "${CASE}/out/cargo-deny.run-record.json" .advisory_db null
done
deny_case
make_db "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}" 2
run deny.sh PARAM_RUN_RECORD=true "PARAM_CHECKS=bans advisories"
check "and does when checks names advisories" json_is "${CASE}/out/cargo-deny.run-record.json" '.advisory_db.path | split("/")[-1]' "${DB_NAME}"
check "records every report" json_is "${RECORD}" '[.reports[].path | split("/")[-1]] | join(" ")' "cargo-deny.jsonl cargo-deny.sarif"
deny_case
make_db "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}" 2
"${REAL_GIT}" -C "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}" remote add origin "https://ci:s3cret-token@mirror.example.test/advisory-db"
run deny.sh PARAM_RUN_RECORD=true
check "records the database's remote without the credentials in its URL" \
    json_is "${CASE}/out/cargo-deny.run-record.json" .advisory_db.url "https://mirror.example.test/advisory-db"
check "anywhere in the run record" not_file_has "${CASE}/out/cargo-deny.run-record.json" "s3cret-token"
"${REAL_GIT}" -C "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}" remote set-url origin "https://mirror.example.test/advisory-db?access_token=s3cret-token#x"
run deny.sh PARAM_RUN_RECORD=true
check "nor in its query or fragment" \
    json_is "${CASE}/out/cargo-deny.run-record.json" .advisory_db.url "https://mirror.example.test/advisory-db"
check "which reach the run record nowhere" not_file_has "${CASE}/out/cargo-deny.run-record.json" "s3cret-token"
check "records the arguments" json_is "${RECORD}" '.arguments | join(" ")' "--manifest-path app/Cargo.toml check"
check "and the workspace's manifests, which cargo deny reads through cargo metadata" \
    json_is "${RECORD}" '[.inputs[] | select(.role == "manifest") | .path | split("/")[-2:] | join("/")] | join(" ")' "work/Cargo.toml app/Cargo.toml"
deny_case
echo "[workspace]" > "${CASE}/work/Cargo.toml"
echo "# a member's own, which cargo ignores in a workspace" > "${CASE}/work/app/Cargo.lock"
run deny.sh PARAM_MANIFEST_PATH=app/Cargo.toml PARAM_RUN_RECORD=true "STUB_WORKSPACE_ROOT=${CASE}/work"
check "records the workspace root's lockfile, not a member's own" \
    json_is "${CASE}/out/cargo-deny.run-record.json" '[.inputs[] | select(.role == "lockfile") | .path] | join(" ")' "${CASE}/work/Cargo.lock"
deny_case
echo "# a member's own, which cargo ignores in a workspace" > "${CASE}/work/app/Cargo.lock"
printf '{"workspace_root":"%s"}' "${CASE}/work" > "${CASE}/work/metadata.json"
run deny.sh PARAM_MANIFEST_PATH=app/Cargo.toml PARAM_METADATA_PATH=metadata.json PARAM_RUN_RECORD=true
check "as named in metadata_path's file" \
    json_is "${CASE}/out/cargo-deny.run-record.json" '[.inputs[] | select(.role == "lockfile") | .path] | join(" ")' "${CASE}/work/Cargo.lock"
deny_case
echo "# a member's own" > "${CASE}/work/app/Cargo.lock"
run deny.sh PARAM_MANIFEST_PATH=app/Cargo.toml PARAM_RUN_RECORD=true
check "and a package's own lockfile when it is its own workspace" \
    json_is "${CASE}/out/cargo-deny.run-record.json" '[.inputs[] | select(.role == "lockfile") | .path] | join(" ")' "${CASE}/work/app/Cargo.lock"
deny_case
echo "[workspace]" > "${CASE}/work/Cargo.toml"
rm "${CASE}/work/Cargo.lock"
run deny.sh PARAM_RUN_RECORD=true "STUB_WORKSPACE_ROOT=${CASE}/work" "STUB_DENY_LOCK=${CASE}/work/Cargo.lock"
check "records a lockfile cargo deny wrote during the check" \
    json_is "${CASE}/out/cargo-deny.run-record.json" '.inputs[] | select(.role == "lockfile") | "\(.path) \(.sha256)"' \
    "${CASE}/work/Cargo.lock $(sha256sum "${CASE}/work/Cargo.lock" | awk '{ print $1 }')"
deny_case
mkdir -p "${CASE}/work/.cargo"
echo "exceptions = []" > "${CASE}/work/.cargo/deny.exceptions.toml"
run deny.sh PARAM_MANIFEST_PATH=app/Cargo.toml PARAM_CONFIG_PATH=deny.toml PARAM_RUN_RECORD=true
check "records the local exceptions file cargo deny adds to any config" \
    json_is "${CASE}/out/cargo-deny.run-record.json" '[.inputs[] | select(.role == "config") | .path] | join(" ")' \
    "${CASE}/work/deny.toml ${CASE}/work/.cargo/deny.exceptions.toml"
deny_case
make_db "${CASE}/fetched" 2
run deny.sh PARAM_RUN_RECORD=true "STUB_DENY_FETCH_FROM=${CASE}/fetched" "STUB_DENY_FETCH_TO=${CASE}/home/.cargo/advisory-dbs/${DB_NAME}"
check "records the database cargo deny fetched during the check" \
    json_is "${CASE}/out/cargo-deny.run-record.json" .advisory_db.path "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}"
deny_case
mkdir -p "${CASE}/home/dbs"
make_db "${CASE}/home/dbs/advisory-db-3157b0e258782691" 2
printf '[advisories]\ndb-path = "~/dbs"\n' > "${CASE}/work/deny.toml"
run deny.sh PARAM_RUN_RECORD=true "RUSTSEC_ADVISORY_DB=${CASE}/home/dbs/advisory-db-3157b0e258782691"
check "records a database in deny.toml's db-path" json_is "${CASE}/out/cargo-deny.run-record.json" '.advisory_db.path' "${CASE}/home/dbs/advisory-db-3157b0e258782691"
check "with its commit" json_is "${CASE}/out/cargo-deny.run-record.json" '.advisory_db.commit | length' 40
deny_case
mkdir -p "${CASE}/ci/dbs"
make_db "${CASE}/ci/dbs/advisory-db-3157b0e258782691" 2
# shellcheck disable=SC2016 # a literal reference, which cargo-deny expands
printf '[advisories]\ndb-path = "${CI_PROJECT_DIR:-/nowhere}/dbs"\n' > "${CASE}/work/deny.toml"
run deny.sh PARAM_RUN_RECORD=true "CI_PROJECT_DIR=${CASE}/ci"
check "expands variables in db-path as cargo-deny does" json_is "${CASE}/out/cargo-deny.run-record.json" '.advisory_db.path' "${CASE}/ci/dbs/advisory-db-3157b0e258782691"
deny_case
make_db "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}" 2
make_db "${CASE}/work/dbs/${DB_NAME}" 2
printf '[advisories]\ndb-path = "dbs"\n' > "${CASE}/work/deny.toml"
run deny.sh PARAM_RUN_RECORD=true
check "records a database in a relative db-path, from the directory cargo deny runs in, as cargo deny opens it" \
    json_is "${CASE}/out/cargo-deny.run-record.json" '.advisory_db.path' "${CASE}/work/dbs/${DB_NAME}"
deny_case
make_db "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}" 2
printf '[advisories]\ndb-path = "dbs"\n' > "${CASE}/work/deny.toml"
run deny.sh PARAM_RUN_RECORD=true
check "and none when it isn't there, rather than the default one" json_is "${CASE}/out/cargo-deny.run-record.json" .advisory_db null
deny_case
make_db "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}" 2
printf '[advisories]\ndb-urls = ["https://mirror.example.test/advisory-db"]\n' > "${CASE}/work/deny.toml"
run deny.sh PARAM_RUN_RECORD=true
check "and the RustSec default's copy when deny.toml names other db-urls" json_is "${CASE}/out/cargo-deny.run-record.json" .advisory_db null
for urls in '["https://mirror.example.test/advisory-db"]' $'[\n  # the mirror\n  \'https://Mirror.Example.Test:443/advisory-db\',\n]' \
    '["https://mirror.example.test/advisory-db", "https://mirror.example.test/advisory-db"]'; do
    deny_case
    make_db "${CASE}/home/.cargo/advisory-dbs/${MIRROR_NAME}" 2
    "${REAL_GIT}" -C "${CASE}/home/.cargo/advisory-dbs/${MIRROR_NAME}" remote add origin "https://mirror.example.test/advisory-db"
    printf '[advisories]\ndb-urls = %s\n' "${urls}" > "${CASE}/work/deny.toml"
    run deny.sh PARAM_RUN_RECORD=true "RUSTSEC_ADVISORY_DB=${CASE}/home/.cargo/advisory-dbs/${MIRROR_NAME}"
    check "records fetch_advisory_db's copy of a URL db-urls names (${urls//$'\n'/ })" \
        json_is "${CASE}/out/cargo-deny.run-record.json" .advisory_db.path "${CASE}/home/.cargo/advisory-dbs/${MIRROR_NAME}"
done
deny_case
make_db "${CASE}/home/.cargo/advisory-dbs/advisory-db-0123456789abcdef" 2
"${REAL_GIT}" -C "${CASE}/home/.cargo/advisory-dbs/advisory-db-0123456789abcdef" remote add origin "https://github.com/rustsec/advisory-db"
printf '[advisories]\ndb-urls = ["https://mirror.example.test/advisory-db"]\n' > "${CASE}/work/deny.toml"
run deny.sh PARAM_RUN_RECORD=true "RUSTSEC_ADVISORY_DB=${CASE}/home/.cargo/advisory-dbs/advisory-db-0123456789abcdef"
check "but not its copy of another URL, which cargo deny doesn't read" json_is "${CASE}/out/cargo-deny.run-record.json" .advisory_db null
deny_case
make_db "${CASE}/home/.cargo/advisory-dbs/advisory-db-0123456789abcdef" 2
"${REAL_GIT}" -C "${CASE}/home/.cargo/advisory-dbs/advisory-db-0123456789abcdef" remote add origin "https://mirror.example.test/advisory-db"
printf '[advisories]\ndb-urls = ["https://mirror.example.test/advisory-db", "https://other.example.test/db"]\n' > "${CASE}/work/deny.toml"
run deny.sh PARAM_RUN_RECORD=true "RUSTSEC_ADVISORY_DB=${CASE}/home/.cargo/advisory-dbs/advisory-db-0123456789abcdef"
check "nor any one database when db-urls names several, all of which cargo deny reads" json_is "${CASE}/out/cargo-deny.run-record.json" .advisory_db null
deny_case
make_db "${CASE}/home/.cargo/advisory-dbs/advisory-db-0123456789abcdef" 2
"${REAL_GIT}" -C "${CASE}/home/.cargo/advisory-dbs/advisory-db-0123456789abcdef" remote add origin "https://mirror.example.test/advisory-db"
run deny.sh PARAM_RUN_RECORD=true "RUSTSEC_ADVISORY_DB=${CASE}/home/.cargo/advisory-dbs/advisory-db-0123456789abcdef"
check "nor a mirror's copy without db-urls, when cargo deny reads RustSec's" json_is "${CASE}/out/cargo-deny.run-record.json" .advisory_db null
deny_case
make_db "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}" 2
mkdir -p "${CASE}/home/dbs"
make_db "${CASE}/home/dbs/advisory-db-3157b0e258782691" 2
printf '"advisories.db-path" = "~/dbs"\n[advisories]\n' > "${CASE}/work/deny.toml"
run deny.sh PARAM_RUN_RECORD=true
check "a quoted key with a dot (\"advisories.db-path\") isn't read as advisories.db-path" \
    json_is "${CASE}/out/cargo-deny.run-record.json" .advisory_db.path "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}"
# TOML sets the same key under its [table] header or dotted, quoted or not.
for config in 'advisories.db-path = "~/dbs"' $'[advisories]\n"db-path" = \'~/dbs\'' $'[ "advisories" ] # the database\ndb-path = "~/dbs" # a copy'; do
    deny_case
    make_db "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}" 2
    mkdir -p "${CASE}/home/dbs"
    make_db "${CASE}/home/dbs/advisory-db-3157b0e258782691" 2
    printf '%s\n' "${config}" > "${CASE}/work/deny.toml"
    run deny.sh PARAM_RUN_RECORD=true
    check "records the database in db-path written as ${config//$'\n'/ }" \
        json_is "${CASE}/out/cargo-deny.run-record.json" .advisory_db.path "${CASE}/home/dbs/advisory-db-3157b0e258782691"
done
deny_case
make_db "${CASE}/fetched" 2
"${REAL_GIT}" -C "${CASE}/fetched" remote add origin "https://mirror.example.test/advisory-db"
printf 'advisories.db-urls = [\n  "https://mirror.example.test/advisory-db",\n]\n' > "${CASE}/work/deny.toml"
run deny.sh PARAM_RUN_RECORD=true "STUB_DENY_FETCH_FROM=${CASE}/fetched" "STUB_DENY_FETCH_TO=${CASE}/home/.cargo/advisory-dbs/${MIRROR_NAME}"
check "and the db-urls database written as advisories.db-urls, which cargo deny cloned itself" \
    json_is "${CASE}/out/cargo-deny.run-record.json" .advisory_db.path "${CASE}/home/.cargo/advisory-dbs/${MIRROR_NAME}"
deny_case
make_db "${CASE}/home/.cargo/advisory-dbs/${MIRROR_NAME}" 2
printf '[advisories]\ndb-urls = ["ssh://git@mirror.example.test/advisory-db"]\n' > "${CASE}/work/deny.toml"
run deny.sh PARAM_RUN_RECORD=true
check "and names no database for a db-urls URL it can't name as cargo deny does" json_is "${CASE}/out/cargo-deny.run-record.json" .advisory_db null
deny_case
make_db "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}" 2
printf 'advisories.db-urls = ["https://mirror.example.test/advisory-db"]\n' > "${CASE}/work/deny.toml"
run deny.sh PARAM_RUN_RECORD=true
check "rather than RustSec's copy, which cargo deny doesn't read then" json_is "${CASE}/out/cargo-deny.run-record.json" .advisory_db null
for config in 'advisories = { db-path = "~/dbs" }' $'[advisories]\ndb-path = """~/dbs"""' $'[advisories]\ndb-path = \'\'\'~/dbs\'\'\'' \
    $'[advisories]\ndb-path = "~/d\\u0062s"' $'[advisories]\ndb-urls = ["https://mirror.example.test/advisory\\u002ddb"]' \
    $'"advisori\\u0065s".db-path = "~/dbs"' $'["advisori\\u0065s"]\ndb-path = "~/dbs"'; do
    deny_case
    make_db "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}" 2
    printf '%s\n' "${config}" > "${CASE}/work/deny.toml"
    run deny.sh PARAM_RUN_RECORD=true
    check "names no database for settings it can't read exactly (${config//$'\n'/ })" \
        json_is "${CASE}/out/cargo-deny.run-record.json" .advisory_db null
    check "and still runs cargo deny" succeeded
done
deny_case
mkdir -p "${CASE}/home/.cargo/advisory-dbs/${DB_NAME}"
run deny.sh PARAM_RUN_RECORD=true
check "a database without git history leaves its commit null" json_is "${CASE}/out/cargo-deny.run-record.json" '.advisory_db | "\(.path | split("/")[-1]) \(.commit)"' "${DB_NAME} null"

# --- licenses
DEFAULTS=("PARAM_FORMATS=json,tsv" PARAM_LAYOUT=crate PARAM_MANIFEST_PATH= PARAM_CONFIG_PATH= PARAM_METADATA_PATH= PARAM_FEATURES=
    PARAM_ALL_FEATURES=false PARAM_NO_DEFAULT_FEATURES=false PARAM_TARGET= PARAM_OFFLINE=false PARAM_LOCKED=false
    PARAM_OUTPUT_DIR=/will/be/set PARAM_REPORT_NAME=licenses PARAM_RUN_RECORD=false)

begin "licenses"
deny_case
run licenses.sh PARAM_RUN_RECORD=true
check "succeeds" succeeded
check "lists licences per crate as JSON" called cargo-deny list --layout crate --format json
check "and as TSV" called cargo-deny list --layout crate --format tsv
check "writes the JSON inventory" json_is "${CASE}/out/licenses.json" 'keys | length' 2
check "writes the TSV inventory" file_has "${CASE}/out/licenses.tsv" $'smallvec@1.6.0\tX\tX'
check "prints each crate's licences" said "smallvec 1.6.0: MIT, Apache-2.0"
check "counts them in the run record" json_is "${CASE}/out/licenses.run-record.json" '.counts | "\(.crates) \(.licenses)"' "2 2"
check "and lists the workspace's manifest" json_is "${CASE}/out/licenses.run-record.json" '[.inputs[] | select(.role == "manifest") | .path] | join(" ")' "${CASE}/work/Cargo.toml"
check "records the deny.toml cargo deny finds, which can clarify licences" \
    json_is "${CASE}/out/licenses.run-record.json" '.inputs[] | select(.role == "config") | .path' "${CASE}/work/deny.toml"
deny_case
run licenses.sh PARAM_LAYOUT=license PARAM_FORMATS=json PARAM_MANIFEST_PATH=app/Cargo.toml "PARAM_FEATURES=a b" PARAM_OFFLINE=true \
    PARAM_TARGET=aarch64-unknown-linux-gnu
check "layout license lists crates per licence, with the graph options first" \
    called cargo-deny --manifest-path app/Cargo.toml --features a,b --target aarch64-unknown-linux-gnu --offline list --layout license --format json
check "prints each licence's crates" said "MIT: 2 crates"
check "writes only the formats asked for" absent "${CASE}/out/licenses.tsv"
for unlicensed in "" 1; do
    for layout in crate license; do
        deny_case
        run licenses.sh PARAM_RUN_RECORD=true "PARAM_LAYOUT=${layout}" PARAM_FORMATS=json "STUB_UNLICENSED=${unlicensed}"
        JSON_COUNTS=$(jq -c .counts "${CASE}/out/licenses.run-record.json")
        deny_case
        run licenses.sh PARAM_RUN_RECORD=true "PARAM_LAYOUT=${layout}" PARAM_FORMATS=tsv "STUB_UNLICENSED=${unlicensed}"
        check "with formats tsv alone, the run record counts what JSON would (layout ${layout}${unlicensed:+, an unlicensed crate}: ${JSON_COUNTS})" \
            json_is "${CASE}/out/licenses.run-record.json" '.counts | tojson' "${JSON_COUNTS}"
    done
done
deny_case
run licenses.sh PARAM_FORMATS=json STUB_UNLICENSED=1
run licenses.sh PARAM_RUN_RECORD=true PARAM_FORMATS=tsv
check "counts this run's inventory, not a JSON one an earlier run left in output_dir" \
    json_is "${CASE}/out/licenses.run-record.json" .counts.unlicensed 0
deny_case
run licenses.sh STUB_DENY=crash PARAM_RUN_RECORD=true
check "a failing cargo deny list fails" failed
check "with its error" said "error: list failed"
check "and a run record that says so" json_is "${CASE}/out/licenses.run-record.json" .outcome error
check "with cargo deny's exit code" json_is "${CASE}/out/licenses.run-record.json" .exit_code 3
check "and its log, which explains the failure" json_is "${CASE}/out/licenses.run-record.json" '[.reports[].path | split("/")[-1]] | join(" ")' licenses.log
deny_case
echo "exceptions = []" > "${CASE}/work/deny.exceptions.toml"
run licenses.sh PARAM_RUN_RECORD=true
check "records the local exceptions file, whose licence exceptions cargo deny adds" \
    json_is "${CASE}/out/licenses.run-record.json" '[.inputs[] | select(.role == "config") | .path] | join(" ")' \
    "${CASE}/work/deny.toml ${CASE}/work/deny.exceptions.toml"
for bad in "PARAM_FORMATS=csv" "PARAM_FORMATS=" "PARAM_LAYOUT=tree" "PARAM_CONFIG_PATH=missing.toml"; do
    deny_case
    run licenses.sh "${bad}"
    check "refuses ${bad#PARAM_}" failed
    check "before running cargo deny list" not_called_with cargo-deny list
done

# --- auditable_build
DEFAULTS=(PARAM_SUBCOMMAND=build PARAM_EXTRA_ARGS=)

begin "auditable_build"
new_case
run auditable_build.sh 'PARAM_EXTRA_ARGS=--release --locked --features "a b"'
check "succeeds" succeeded
check "builds with cargo-auditable, passing extra_args" called cargo-auditable auditable build --release --locked --features "a b"
check "with CARGO naming cargo" said "cargo-auditable stand-in: building with ${STUBS}/cargo"
check "not through cargo, where an auditable alias would run instead" not_called_with cargo auditable
check "says what it built with" said "with cargo 1.99.0 (stand-in) and ${STUBS}/cargo-auditable"
check "without a warning" not_said "WARN:"
new_case
run auditable_build.sh PARAM_SUBCOMMAND=install 'PARAM_EXTRA_ARGS=--path . --root /tmp/x'
check "runs install" called cargo-auditable auditable install --path . --root /tmp/x
new_case
run auditable_build.sh STUB_BUILD=fail
check "a failed build fails" failed
check "with cargo's error" said "error: could not compile"
new_case
run auditable_build.sh PARAM_SUBCOMMAND=test
check "refuses another subcommand" failed
check "before building" call_count cargo 0
new_case
mkdir -p "${CASE}/home/.cargo/bin"
printf '#!/bin/sh\necho "another cargo-auditable"\n' > "${CASE}/home/.cargo/bin/cargo-auditable"
chmod +x "${CASE}/home/.cargo/bin/cargo-auditable"
run auditable_build.sh
check "runs the cargo-auditable on the PATH, not one in \$CARGO_HOME/bin" called cargo-auditable auditable build
check "only that one" not_said "another cargo-auditable"
new_case
run auditable_build.sh "PATH=$(path_without cargo-auditable)"
check "needs cargo-auditable" failed
check "saying so" said "cargo-auditable"
new_case
run auditable_build.sh 'PARAM_EXTRA_ARGS=--release; rm -rf /'
check "refuses shell operators in extra_args" failed

# --- verify_auditable
DEFAULTS=(PARAM_BINARIES=app PARAM_DECODER=auto PARAM_CYCLONEDX=false PARAM_OUTPUT_DIR=/will/be/set PARAM_REPORT_NAME=auditable PARAM_JUNIT=false
    PARAM_RUN_RECORD=false)

begin "verify_auditable"
bin_case
echo AUDITABLE > "${CASE}/work/-app"
run verify_auditable.sh PARAM_BINARIES=-app
check "reads a binary whose name starts with a dash as ./-app" called rust-audit-info ./-app
bin_case
run verify_auditable.sh "PARAM_BINARIES=app target/release/*" PARAM_JUNIT=true
check "succeeds" succeeded
check "reads each binary with rust-audit-info" called rust-audit-info target/release/tool
check "says what each holds" said "app: ok, app 0.1.0, 2 packages"
check "writes each binary's dependency list" json_is "${CASE}/out/auditable-tool.audit.json" '.packages | length' 2
check "naming a second binary called app apart" exists "${CASE}/out/auditable-app-2.audit.json"
check "and an index" json_is "${CASE}/out/auditable.json" '[.binaries[] | select(.auditable)] | length' 3
check "JUnit has a passing case per binary" file_has "${CASE}/out/junit/auditable.xml" 'tests="3" failures="0"'
check "says it passed" said "Passed: every binary carries cargo-auditable data that decodes."
bin_case
mkdir -p "${CASE}/work/x" "${CASE}/work/a" "${CASE}/work/b"
for f in x/app-2 a/app b/app; do echo AUDITABLE > "${CASE}/work/${f}"; done
echo plain > "${CASE}/work/b/app"
run verify_auditable.sh "PARAM_BINARIES=x/app-2 a/app b/app" PARAM_RUN_RECORD=true
check "names each binary's reports apart, even when <name>-2 is taken" exists "${CASE}/out/auditable-app-2.audit.json"
check "so a failing binary leaves the others' reports alone" json_is "${CASE}/out/auditable.json" '[.binaries[].report // empty | split("/")[-1]] | join(" ")' \
    "auditable-app-2.audit.json auditable-app.audit.json"
check "the run record has no arguments" json_is "${CASE}/out/auditable.run-record.json" '.arguments | length' 0
bin_case
run verify_auditable.sh PARAM_CYCLONEDX=true
check "cyclonedx turns it into a CycloneDX SBOM" json_is "${CASE}/out/auditable-app.cdx.json" .specVersion 1.3
check "with auditable2cdx" called auditable2cdx app
check "listed in the index" json_is "${CASE}/out/auditable.json" '.binaries[0].sbom' "${CASE}/out/auditable-app.cdx.json"
bin_case
run verify_auditable.sh PARAM_CYCLONEDX=true PARAM_RUN_RECORD=true STUB_A2C=crash
check "an auditable2cdx that fails fails the step" failed
check "with its error" said "Error: invalid dependency list"
check "the run record says error" json_is "${CASE}/out/auditable.run-record.json" .outcome error
check "with auditable2cdx's exit code" json_is "${CASE}/out/auditable.run-record.json" .exit_code 2
bin_case
run verify_auditable.sh PARAM_CYCLONEDX=true PARAM_RUN_RECORD=true
check "the run record names auditable2cdx as well" json_is "${CASE}/out/auditable.run-record.json" '.other_tools[0].path' "${STUBS}/auditable2cdx"
check "with its SHA-512" json_is "${CASE}/out/auditable.run-record.json" '.other_tools[0].sha512' "$(sha512sum "${STUBS}/auditable2cdx" | awk '{ print $1 }')"
check "and its install record" json_is "${CASE}/out/auditable.run-record.json" '.other_tools[0].install.tool' auditable2cdx
bin_case
mkdir -p "${CASE}/bin"
cp "${STUBS}/auditable2cdx" "${CASE}/bin/auditable2cdx"
echo "# changed" >> "${CASE}/bin/auditable2cdx"
run verify_auditable.sh PARAM_CYCLONEDX=true PARAM_RUN_RECORD=true "PATH=${CASE}/bin:${STUBS}:${PATH}"
check "an auditable2cdx the install command didn't verify gets the warning" \
    said "WARN: ${CASE}/bin/auditable2cdx is not the auditable2cdx this orb's install command verified against its checksum table."
check "and no install record in the run record" json_is "${CASE}/out/auditable.run-record.json" '.other_tools[0].install' null
bin_case
run verify_auditable.sh "PARAM_BINARIES=app dist/plain" PARAM_JUNIT=true PARAM_RUN_RECORD=true
check "a binary without the data fails" failed
check "naming it" said "ERROR: 1 of 2 binaries carry no cargo-auditable data that decodes: dist/plain."
check "saying what removes it" said "llvm-strip or --strip-section-headers"
check "with rust-audit-info's reason" said "dist/plain: FAILED: No audit data found in the binary!"
check "still checks the rest" exists "${CASE}/out/auditable-app.audit.json"
check "JUnit has a failed case for it" file_has "${CASE}/out/junit/auditable.xml" 'name="dist/plain"><failure'
check "the index records it" json_is "${CASE}/out/auditable.json" '.binaries[1].auditable' false
check "the run record says findings" json_is "${CASE}/out/auditable.run-record.json" .outcome findings
bin_case
run verify_auditable.sh PARAM_CYCLONEDX=true "PATH=$(path_without auditable2cdx)"
check "cyclonedx needs auditable2cdx" failed
check "saying how to install it" said "Add auditable2cdx to the install command's"
check "before reading any binary" call_count rust-audit-info 0
bin_case
run verify_auditable.sh "PARAM_BINARIES=target/debug/*"
check "a pattern that matches nothing fails" failed
check "saying so" said "matches no file"
bin_case
run verify_auditable.sh PARAM_BINARIES=target
check "a directory fails" failed
check "saying it isn't a file" said "target is not a file"

begin "the native .dep-v0 decoder"
# make_elf FILE BITS ORDER MODE: an ELF file of BITS (32 or 64) and byte ORDER
# (le or be) with a .text section and, unless MODE is none, a .dep-v0 section:
# good (the dependency list cargo auditable writes), truncated, notzlib,
# notjson, empty (no packages), tworoots, badindex or nobits.
cat > "${WORK}/make_elf.py" << 'PY'
import json, struct, sys, zlib
path, bits, order, mode = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]
e = "<" if order == "le" else ">"
good = json.dumps({"packages": [{"name": "app", "version": "0.1.0", "source": "local", "dependencies": [1], "root": True},
                                {"name": "smallvec", "version": "1.6.0", "source": "crates.io"}], "format": 1},
                  separators=(",", ":")).encode()
lists = {
    "good": good, "nobits": good, "notjson": b"not json",
    "empty": b'{"packages":[],"format":1}',
    "tworoots": b'{"packages":[{"name":"a","version":"1.0.0","source":"local","root":true},{"name":"b","version":"1.0.0","source":"local","root":true}],"format":1}',
    "badindex": b'{"packages":[{"name":"a","version":"1.0.0","source":"local","root":true,"dependencies":[5]}],"format":1}',
    "badformat": b'{"packages":[{"name":"a","version":"1.0.0","source":"local","root":true}],"format":"1"}',
    # cargo auditable before 0.7 writes no format.
    "noformat": b'{"packages":[{"name":"a","version":"1.0.0","source":"local","root":true}]}',
}
payload = {"none": None, "notzlib": b"plain bytes", "truncated": zlib.compress(good)[:-6]}.get(mode)
if mode in lists:
    payload = zlib.compress(lists[mode])
names = b"\0.text\0.shstrtab\0" + (b".dep-v0\0" if payload is not None else b"")
ehsize, shentsize = (64, 64) if bits == 64 else (52, 40)
text = b"\x90" * 4
sections = [(0, 0, b""), (1, 1, text)]
if payload is not None:
    sections.append((17, 8 if mode == "nobits" else 1, payload))
sections.append((7, 3, names))
body, offsets = b"", []
for _, _, data in sections:
    offsets.append(ehsize + len(body) if data else 0)
    body += data
shoff = ehsize + len(body)
ident = b"\x7fELF" + bytes([2 if bits == 64 else 1, 1 if order == "le" else 2, 1]) + bytes(9)
fmt = "HHIQQQIHHHHHH" if bits == 64 else "HHIIIIIHHHHHH"
header = ident + struct.pack(e + fmt, 2, 0xB7, 1, 0, 0, shoff, 0, ehsize, 0, 0, shentsize, len(sections), len(sections) - 1)
entry = "IIQQQQIIQQ" if bits == 64 else "IIIIIIIIII"
table = b"".join(struct.pack(e + entry, name, kind, 0, 0, offset, len(data), 0, 0, 1, 0)
                 for (name, kind, data), offset in zip(sections, offsets))
open(path, "wb").write(header + body + table)
if mode == "good":
    open(path + ".json", "wb").write(good)
PY
make_elf() { python3 -I "${WORK}/make_elf.py" "$@"; }
bin_case
for spec in 64-le 32-be 64-be 32-le; do
    make_elf "${CASE}/work/elf-${spec}" "${spec%-*}" "${spec#*-}" good
done
run verify_auditable.sh "PARAM_BINARIES=elf-64-le elf-32-be elf-64-be elf-32-le" PARAM_DECODER=native PARAM_JUNIT=true PARAM_RUN_RECORD=true
check "reads 32- and 64-bit ELF of either byte order, with no Rust tool" succeeded
check "saying which decoder it used" said "with the native decoder"
check "and never runs rust-audit-info" call_count rust-audit-info 0
check "writing the dependency list exactly as it is stored" cmp -s "${CASE}/out/auditable-elf-32-be.audit.json" "${CASE}/work/elf-32-be.json"
check "the index names the decoder" json_is "${CASE}/out/auditable.json" '"\(.decoder) \([.binaries[] | select(.auditable)] | length)"' "native 4"
check "and the run record python3, with the decoder by its SHA-256 as stored in the orb's source" \
    json_is "${CASE}/out/auditable.run-record.json" '.tool | "\(.name) \(.program.name) \(.program.sha256)"' \
    "python3 dep_v0.py $(sha256sum "${SCRIPTS}/lib/dep_v0.py" | awk '{ print $1 }')"
bin_case
for mode in none truncated notzlib notjson empty tworoots badindex badformat nobits; do
    make_elf "${CASE}/work/bad-${mode}" 64 le "${mode}"
done
make_elf "${CASE}/work/fine" 64 be good
make_elf "${CASE}/work/old" 64 le noformat
run verify_auditable.sh "PARAM_BINARIES=bad-* fine old" PARAM_DECODER=native PARAM_JUNIT=true PARAM_RUN_RECORD=true
check "fails on every binary whose data is missing or broken" said "ERROR: 9 of 11 binaries carry no cargo-auditable data that decodes"
check "after checking them all, passing a list with no format, as cargo auditable before 0.7 writes" \
    json_is "${CASE}/out/auditable.json" '[.binaries[] | select(.auditable) | .binary] | join(" ")' "fine old"
for reason in "bad-none: FAILED: No usable audit data: it has no .dep-v0 section" \
    "bad-truncated: FAILED: No usable audit data: its .dep-v0 section's zlib stream is cut short" \
    "bad-notzlib: FAILED: No usable audit data: its .dep-v0 section is not a zlib stream that decodes" \
    "bad-nobits: FAILED: No usable audit data: its .dep-v0 section holds no data" \
    "bad-tworoots: FAILED: Its dependency list is not the JSON cargo auditable writes" \
    "bad-badformat: FAILED: Its dependency list is not the JSON cargo auditable writes"; do
    check "saying why (${reason%%:*})" said "${reason}"
done
check "the run record says findings" json_is "${CASE}/out/auditable.run-record.json" .outcome findings
bin_case
make_elf "${CASE}/work/tworoots" 64 le tworoots
run verify_auditable.sh PARAM_BINARIES=tworoots
check "rust-audit-info's output must have the shape cargo auditable writes too" failed
bin_case
run verify_auditable.sh PARAM_BINARIES=app PARAM_DECODER=native PARAM_RUN_RECORD=true
check "a file the native decoder can't read fails the step" failed
check "as an error, not a finding" json_is "${CASE}/out/auditable.run-record.json" .outcome error
check "saying to use rust-audit-info" said "is not an ELF file, and the native decoder reads only ELF; use decoder: rust-audit-info"
bin_case
make_elf "${CASE}/work/elf" 64 le good
mkdir -p "${CASE}/bin"
cp "${STUBS}/rust-audit-info" "${CASE}/bin/rust-audit-info"
echo "# not the verified one" >> "${CASE}/bin/rust-audit-info"
run verify_auditable.sh PARAM_BINARIES=elf "PATH=${CASE}/bin:${STUBS}:${PATH}"
check "auto takes the native decoder over a rust-audit-info the install command didn't verify" said "with the native decoder"
check "without warning about it" not_said "WARN"
bin_case
run verify_auditable.sh PARAM_BINARIES=app
check "and a verified rust-audit-info over the native decoder" said "with the rust-audit-info decoder"
bin_case
run verify_auditable.sh PARAM_DECODER=objdump
check "decoder refuses another value" said "ERROR: decoder must be auto, native or rust-audit-info, not 'objdump'."
DEFAULTS=("${AUDIT_BIN_DEFAULTS[@]}")
bin_case
make_elf "${CASE}/work/elf" 32 be good
make_elf "${CASE}/work/stripped" 64 le none
run audit_bin.sh "PARAM_BINARIES=elf stripped" PARAM_REQUIRE_AUDITABLE=1 PARAM_DECODER=native PARAM_RUN_RECORD=1
check "audit_bin's require_auditable reads the data with the native decoder too" said "stripped: no cargo-auditable data (No usable audit data: it has no .dep-v0 section"
check "telling the two binaries apart" json_is "${CASE}/out/cargo-audit-bin.json" '.without_auditable_data | join(" ")' stripped
check "and names it in the run record" json_is "${CASE}/out/cargo-audit-bin.run-record.json" '.other_tools[0].program.name' dep_v0.py
bin_case
run audit_bin.sh PARAM_REQUIRE_AUDITABLE=1 PARAM_DECODER=native PARAM_RUN_RECORD=1
check "and fails, as an error, on a file it can't read" json_is "${CASE}/out/cargo-audit-bin.run-record.json" .outcome error

# --- sbom
DEFAULTS=(PARAM_MANIFEST_PATH= PARAM_FORMAT=json PARAM_SPEC_VERSION=1.5 PARAM_DESCRIBE=crate PARAM_FEATURES= PARAM_ALL_FEATURES=false
    PARAM_NO_DEFAULT_FEATURES=false PARAM_TARGET= PARAM_TOP_LEVEL=false PARAM_OFFLINE=false PARAM_LOCKED=true PARAM_EXTRA_ARGS=
    PARAM_OUTPUT_DIR=/will/be/set PARAM_REPORT_NAME=sbom PARAM_RUN_RECORD=false "STUB_MEMBERS=. crates/a")
sbom_case() {
    new_case
    mkdir -p "${CASE}/work/crates/a"
    echo "[workspace]" > "${CASE}/work/Cargo.toml"
    echo "[package]" > "${CASE}/work/crates/a/Cargo.toml"
    echo "# lockfile" > "${CASE}/work/Cargo.lock"
    set_default "PARAM_OUTPUT_DIR=${CASE}/out"
}

begin "sbom"
sbom_case
echo '{"bomFormat":"CycloneDX"}' > "${CASE}/work/crates/a/old.cdx.json"
touch -d '2 days ago' "${CASE}/work/crates/a/old.cdx.json"
run sbom.sh PARAM_RUN_RECORD=true
check "succeeds" succeeded
check "checks the lockfile is up to date first" called cargo metadata --format-version 1 --locked
check "runs cargo cyclonedx" called cargo-cyclonedx cyclonedx --format json --spec-version 1.5 --describe crate
check "moves each member's SBOM into output_dir, by its path in the workspace" json_is "${CASE}/out/sbom/crates/a/a.cdx.json" .bomFormat CycloneDX
check "the root's too" exists "${CASE}/out/sbom/work.cdx.json"
check "leaving none in the workspace" absent "${CASE}/work/crates/a/a.cdx.json"
check "leaves an SBOM it didn't write where it was" exists "${CASE}/work/crates/a/old.cdx.json"
check "and out of output_dir" absent "${CASE}/out/sbom/crates/a/old.cdx.json"
check "says how many components each has" said "crates/a/a.cdx.json: 1 components"
check "says how many it wrote" said "Wrote 2 SBOMs to ${CASE}/out/sbom."
check "records them in the run record" json_is "${CASE}/out/sbom.run-record.json" '.reports | length' 2
check "with the workspace's manifests, which shape them" \
    json_is "${CASE}/out/sbom.run-record.json" '[.inputs[] | select(.role == "manifest") | .path | split("/")[-2:] | join("/")] | join(" ")' "work/Cargo.toml a/Cargo.toml"
check "leaves CARGO_BUILD_TARGET alone without target" json_is "${CASE}/out/sbom/work.cdx.json" .target unset
sbom_case
echo '{"bomFormat":"CycloneDX","stale":true}' > "${CASE}/work/crates/a/ahead.cdx.json"
echo '{"bomFormat":"CycloneDX","stale":true}' > "${CASE}/work/crates/a/a.cdx.json"
touch -d 'now + 1 hour' "${CASE}/work/crates/a/ahead.cdx.json" "${CASE}/work/crates/a/a.cdx.json"
run sbom.sh PARAM_RUN_RECORD=true
check "an SBOM dated in the future that cargo cyclonedx didn't write stays where it was" exists "${CASE}/work/crates/a/ahead.cdx.json"
check "out of output_dir" absent "${CASE}/out/sbom/crates/a/ahead.cdx.json"
check "and out of the counts" json_is "${CASE}/out/sbom.run-record.json" .counts.sboms 2
check "with a warning" said "WARN: crates/a/ahead.cdx.json is dated in the future, and cargo cyclonedx didn't write it"
check "while one it rewrote is taken" json_is "${CASE}/out/sbom/crates/a/a.cdx.json" '.stale // false' false
sbom_case
mkdir -p "${CASE}/out/sbom/crates/gone"
echo '{"bomFormat":"CycloneDX"}' > "${CASE}/out/sbom/crates/gone/gone.cdx.json"
echo '<bom/>' > "${CASE}/out/sbom/work.cdx.xml"
echo "notes" > "${CASE}/out/sbom/notes.txt"
run sbom.sh
check "replaces the SBOMs an earlier run left in output_dir/<report_name>: one for a member since removed" \
    absent "${CASE}/out/sbom/crates/gone/gone.cdx.json"
check "or in the other format" absent "${CASE}/out/sbom/work.cdx.xml"
check "with this run's" exists "${CASE}/out/sbom/work.cdx.json"
check "leaving other files there" exists "${CASE}/out/sbom/notes.txt"
sbom_case
mkdir -p "${CASE}/work/legal"
for file in LICENSE-MIT legal/terms.txt crates/a/COPYING crates/a/NOTICE; do echo "${file}" > "${CASE}/work/${file}"; done
mkdir "${CASE}/work/crates/a/LICENSES"
run sbom.sh PARAM_RUN_RECORD=true STUB_LICENSE_FILE=../../legal/terms.txt
check "records the local packages' licence files, which cargo cyclonedx and cargo-deny read: LICENSE* and COPYING* files and license-file" \
    json_is "${CASE}/out/sbom.run-record.json" '[.inputs[] | select(.role == "license") | .path] | sort | join(",")' \
    "${CASE}/work/LICENSE-MIT,${CASE}/work/crates/a/COPYING,${CASE}/work/legal/terms.txt"
check "with their hashes" json_is "${CASE}/out/sbom.run-record.json" '[.inputs[] | select(.role == "license") | .sha256 | strings] | length' 3
sbom_case
rm "${CASE}/work/Cargo.lock"
run sbom.sh PARAM_LOCKED=false PARAM_RUN_RECORD=true
check "names the workspace's lockfile even when there is none, with a null hash" \
    json_is "${CASE}/out/sbom.run-record.json" '.inputs[] | select(.role == "lockfile") | "\(.path) \(.sha256)"' "${CASE}/work/Cargo.lock null"
sbom_case
echo '{"bomFormat":"CycloneDX","components":[]}' > "${CASE}/work/crates/a/just-written.cdx.json"
run sbom.sh
check "leaves an SBOM written just before the step, in the same second, where it was" exists "${CASE}/work/crates/a/just-written.cdx.json"
check "and out of output_dir" absent "${CASE}/out/sbom/crates/a/just-written.cdx.json"
check "taking only the SBOMs cargo cyclonedx wrote" said "Wrote 2 SBOMs to ${CASE}/out/sbom."
sbom_case
run sbom.sh STUB_CDX=busy
check "leaves other JSON files written meanwhile in the workspace" exists "${CASE}/work/crates/a/package.json"
check "and out of output_dir" absent "${CASE}/out/sbom/crates/a/package.json"
sbom_case
run sbom.sh STUB_CDX=busy PARAM_FORMAT=xml
check "and other XML files" exists "${CASE}/work/crates/a/pom.xml"
check "moving only the SBOMs" said "Wrote 2 SBOMs"
sbom_case
run sbom.sh STUB_LOCK=stale
check "an out-of-date Cargo.lock fails" failed
check "saying the SBOM would not describe it" said "Cargo.lock is missing or out of date"
check "before cargo cyclonedx can rewrite it" not_called_with cargo-cyclonedx --format
sbom_case
run sbom.sh STUB_LOCK=stale PARAM_LOCKED=false
check "unless locked is false" succeeded
sbom_case
run sbom.sh PARAM_FORMAT=xml PARAM_SPEC_VERSION=1.4 PARAM_DESCRIBE=binaries "PARAM_FEATURES=a b" PARAM_NO_DEFAULT_FEATURES=true \
    PARAM_TOP_LEVEL=true PARAM_TARGET=x86_64-unknown-linux-gnu CARGO_BUILD_TARGET=aarch64-unknown-linux-gnu
check "passes the options" called cargo-cyclonedx cyclonedx --format xml --spec-version 1.4 --describe binaries --features a,b \
    --no-default-features --target x86_64-unknown-linux-gnu --top-level
check "moves XML SBOMs" exists "${CASE}/out/sbom/crates/a/a.cdx.xml"
for mode in "truncated:cut short" "comment:only a comment"; do
    sbom_case
    run sbom.sh "STUB_CDX=${mode%%:*}" PARAM_FORMAT=xml PARAM_RUN_RECORD=true
    check "refuses an XML SBOM that is ${mode#*:}" failed
    check "naming it" said "ERROR: work.cdx.xml is not a CycloneDX XML document."
    check "with an error run record" json_is "${CASE}/out/sbom.run-record.json" .outcome error
done
sbom_case
run sbom.sh PARAM_TARGET=x86_64-unknown-linux-gnu CARGO_BUILD_TARGET=aarch64-unknown-linux-gnu
check "target unsets CARGO_BUILD_TARGET, which would override it" json_is "${CASE}/out/sbom/work.cdx.json" .target unset
sbom_case
run sbom.sh CARGO_BUILD_TARGET=aarch64-unknown-linux-gnu PARAM_RUN_RECORD=true
check "without target, describes the job's CARGO_BUILD_TARGET, as cargo cyclonedx would" \
    called_with cargo-cyclonedx --target aarch64-unknown-linux-gnu
check "passing it as --target, so the run record's arguments name it" \
    json_is "${CASE}/out/sbom.run-record.json" '.arguments | index("aarch64-unknown-linux-gnu") != null' true
check "and saying so" said "CARGO_BUILD_TARGET"
sbom_case
run sbom.sh PARAM_OFFLINE=true PARAM_MANIFEST_PATH=Cargo.toml
check "offline keeps cargo metadata off the network" called cargo metadata --format-version 1 --locked --manifest-path Cargo.toml --offline
check "and cargo cyclonedx's cargo too" json_is "${CASE}/out/sbom/work.cdx.json" .offline true
sbom_case
run sbom.sh STUB_CDX=crash PARAM_RUN_RECORD=true
check "a failing cargo cyclonedx fails" failed
check "with its error" said "Error: cargo metadata failed"
check "the run record says error" json_is "${CASE}/out/sbom.run-record.json" .outcome error
check "with its exit code and log" json_is "${CASE}/out/sbom.run-record.json" '"\(.exit_code) \([.reports[].path | split("/")[-1]] | join(" "))"' "1 sbom.log"
sbom_case
run sbom.sh STUB_CDX=bad PARAM_RUN_RECORD=true
check "an SBOM that isn't one fails" failed
check "naming it" said "ERROR: work.cdx.json is not a CycloneDX JSON document."
check "with an error run record that lists it" json_is "${CASE}/out/sbom.run-record.json" '"\(.outcome) \([.reports[].path | split("/")[-1]] | join(" "))"' "error work.cdx.json"
sbom_case
run sbom.sh STUB_CDX=none PARAM_RUN_RECORD=true
check "no SBOM at all fails" failed
check "saying so" said "ERROR: cargo cyclonedx wrote no SBOM"
check "with an error run record" json_is "${CASE}/out/sbom.run-record.json" .outcome error
for bad in PARAM_FORMAT=spdx PARAM_SPEC_VERSION=1.6 PARAM_DESCRIBE=all PARAM_EXTRA_ARGS=--override-filename=x \
    "PARAM_EXTRA_ARGS=--manifest-path other/Cargo.toml"; do
    sbom_case
    run sbom.sh "${bad}"
    check "refuses ${bad#PARAM_}" failed
    check "before running cargo cyclonedx" not_called_with cargo-cyclonedx --format
done

# --- vet
DEFAULTS=(PARAM_MANIFEST_PATH= PARAM_STORE_PATH= PARAM_FILTER_GRAPH= PARAM_LOCKED=false PARAM_FROZEN=false PARAM_FEATURES=
    PARAM_NO_DEFAULT_FEATURES=false PARAM_NO_ALL_FEATURES=false PARAM_EXTRA_ARGS= PARAM_OUTPUT_DIR=/will/be/set
    PARAM_REPORT_NAME=cargo-vet PARAM_JUNIT=false PARAM_REPORT_ONLY=false PARAM_RUN_RECORD=false)
vet_case() {
    new_case
    mkdir -p "${CASE}/work/supply-chain"
    echo "# lockfile" > "${CASE}/work/Cargo.lock"
    echo "[cargo-vet]" > "${CASE}/work/supply-chain/config.toml"
    echo "" > "${CASE}/work/supply-chain/audits.toml"
    set_default "PARAM_OUTPUT_DIR=${CASE}/out"
}

begin "vet"
vet_case
run vet.sh PARAM_RUN_RECORD=true
check "succeeds" succeeded
check "warns that without locked the run record can't hash the imported audits cargo vet fetched" said "WARN: Without locked, cargo vet fetches imported audits"
vet_case
run vet.sh PARAM_RUN_RECORD=true PARAM_LOCKED=true
check "but not with locked" not_said "WARN: Without locked"
vet_case
run vet.sh PARAM_RUN_RECORD=true
check "runs cargo-vet with the job's cargo, writing JSON" called cargo-vet vet check --output-format json --output-file "${CASE}/out/cargo-vet.json"
check "writes the report" json_is "${CASE}/out/cargo-vet.json" .conclusion success
check "says it passed" said "Passed: cargo vet: success."
check "records the store's files" json_is "${CASE}/out/cargo-vet.run-record.json" '[.inputs[] | select(.role == "store")] | length' 2
check "and the workspace's manifest" json_is "${CASE}/out/cargo-vet.run-record.json" '[.inputs[] | select(.role == "manifest") | .path] | join(" ")' "${CASE}/work/Cargo.toml"
check "and the counts" json_is "${CASE}/out/cargo-vet.run-record.json" .counts.vetted_with_exemptions 1
check "and no licence files, which cargo vet doesn't read" \
    json_is "${CASE}/out/cargo-vet.run-record.json" '[.inputs[] | select(.role == "license")] | length' 0
check "and the workspace's Cargo.lock, which cargo vet's graph comes from" \
    json_is "${CASE}/out/cargo-vet.run-record.json" '.inputs[] | select(.role == "lockfile") | .path' "${CASE}/work/Cargo.lock"
vet_case
path_lockfile "${CASE}/work/Cargo.lock"
mkdir -p "${CASE}/out side" "${CASE}/patched"
echo "[package]" > "${CASE}/work/Cargo.toml"
echo "[package]" > "${CASE}/out side/Cargo.toml"
echo "[package]" > "${CASE}/patched/Cargo.toml"
run vet.sh PARAM_RUN_RECORD=true "STUB_PKGIDS=outside@0.1.0=${CASE}/out%20side smallvec@1.99.0=${CASE}/patched"
check "and the manifests of the lockfile's path packages outside the workspace: path dependencies and [patch] paths" \
    json_is "${CASE}/out/cargo-vet.run-record.json" '[.inputs[] | select(.role == "manifest") | .path] | join(",")' \
    "${CASE}/work/Cargo.toml,${CASE}/out side/Cargo.toml,${CASE}/patched/Cargo.toml"
check "with their hashes" json_is "${CASE}/out/cargo-vet.run-record.json" '[.inputs[] | select(.role == "manifest") | .sha256 | strings] | length' 3
check "found by cargo pkgid from the lockfile, without the network" \
    called cargo pkgid --offline --manifest-path "${CASE}/work/Cargo.toml" outside@0.1.0
check "but not for the workspace's own packages" not_called_with cargo pkgid work@0.1.0
check "nor registry packages" not_called_with cargo pkgid serde@1.0.0
check "nor an unused patch" not_called_with cargo pkgid unused@0.1.0
vet_case
path_lockfile "${CASE}/work/Cargo.lock"
run vet.sh PARAM_RUN_RECORD=true
check "a path package cargo pkgid can't find is left out" succeeded
check "of the record, which keeps the rest" \
    json_is "${CASE}/out/cargo-vet.run-record.json" '[.inputs[] | select(.role == "manifest") | .path] | join(",")' "${CASE}/work/Cargo.toml"
for table in WORKSPACE PACKAGE; do
    vet_case
    mkdir -p "${CASE}/work/audit-store"
    echo "[cargo-vet]" > "${CASE}/work/audit-store/config.toml"
    run vet.sh PARAM_RUN_RECORD=true "STUB_${table}_METADATA={\"vet\":{\"store\":{\"path\":\"audit-store\"}}}"
    check "records the store ${table,,} metadata sets, which cargo vet reads" \
        json_is "${CASE}/out/cargo-vet.run-record.json" '[.inputs[] | select(.role == "store") | .path] | join(" ")' "${CASE}/work/audit-store/config.toml"
done
vet_case
mkdir -p "${CASE}/work/given"
echo "[cargo-vet]" > "${CASE}/work/given/config.toml"
run vet.sh PARAM_RUN_RECORD=true PARAM_STORE_PATH=given 'STUB_WORKSPACE_METADATA={"vet":{"store":{"path":"audit-store"}}}'
check "store_path wins over metadata, as --store-path does" \
    json_is "${CASE}/out/cargo-vet.run-record.json" '[.inputs[] | select(.role == "store") | .path] | join(" ")' "${CASE}/work/given/config.toml"
vet_case
run vet.sh STUB_VET=fail PARAM_JUNIT=true
check "unvetted crates fail the step" failed
check "naming them" said "unvetted: smallvec 1.6.0, missing safe-to-deploy"
check "JUnit has a failed case for each" file_has "${CASE}/out/junit/cargo-vet.xml" 'classname="cargo-vet.unvetted" name="smallvec 1.6.0"><failure message="missing criteria: safe-to-deploy"'
vet_case
run vet.sh STUB_VET=fail PARAM_REPORT_ONLY=true PARAM_RUN_RECORD=true
check "report_only passes" succeeded
check "the run record says findings-reported" json_is "${CASE}/out/cargo-vet.run-record.json" .outcome findings-reported
vet_case
run vet.sh STUB_VET=error PARAM_REPORT_ONLY=true PARAM_RUN_RECORD=true
check "a cargo vet that can't run fails even with report_only" failed
check "with its error" said "You must run 'cargo vet init'"
check "the run record says error" json_is "${CASE}/out/cargo-vet.run-record.json" .outcome error
vet_case
run vet.sh
run vet.sh STUB_VET=badarg
check "a cargo vet that stops before writing a report fails" failed
check "rather than read the last run's report" said "ERROR: cargo vet did not complete (exit code 2)"
check "with its error" said "unexpected argument"
vet_case
run vet.sh PARAM_FROZEN=true PARAM_MANIFEST_PATH=Cargo.toml PARAM_STORE_PATH=supply-chain "PARAM_FEATURES=a,b" \
    PARAM_NO_DEFAULT_FEATURES=true PARAM_NO_ALL_FEATURES=true PARAM_FILTER_GRAPH='include(name(app))'
check "passes the options after the subcommand, with --locked for frozen" \
    called cargo-vet vet check --manifest-path Cargo.toml --store-path supply-chain --locked --frozen --features "a b" \
    --no-default-features --no-all-features --filter-graph 'include(name(app))' --output-format json --output-file "${CASE}/out/cargo-vet.json"
vet_case
run vet.sh PARAM_EXTRA_ARGS=--output-format=human
check "refuses --output-format in extra_args" failed
for word in "--store-path=lenient" "--store-path lenient" "--manifest-path other/Cargo.toml" \
    "--cargo-arg=--manifest-path=other/Cargo.toml" "--cargo-arg=--manifest-path --cargo-arg=other/Cargo.toml"; do
    vet_case
    run vet.sh "PARAM_EXTRA_ARGS=${word}"
    check "refuses ${word} in extra_args, which the run record wouldn't follow" failed
    check "naming the parameter to use" said "use the $([[ "${word}" == --store* ]] && echo store_path || echo manifest_path) parameter"
    check "before running cargo vet" not_called_with cargo-vet vet check
done
vet_case
run vet.sh "PARAM_EXTRA_ARGS=--cargo-arg=--offline"
check "passes other arguments for cargo" called_with cargo-vet vet check --cargo-arg=--offline
vet_case
run vet.sh "PATH=$(path_without cargo)"
check "needs cargo" failed
check "saying so" said "cargo is not on the PATH"

# --- tree_forbid and tree_expect
TREE_DEFAULTS=(PARAM_MANIFEST_PATH= PARAM_MANIFEST_PATHS= PARAM_PACKAGE= PARAM_WORKSPACE=false PARAM_FEATURES= PARAM_ALL_FEATURES=false
    PARAM_NO_DEFAULT_FEATURES=false PARAM_TARGET=all PARAM_EDGES= PARAM_LOCKED=true PARAM_OFFLINE=false PARAM_FROZEN=false
    PARAM_EXCEPTION= PARAM_OUTPUT_DIR=/will/be/set PARAM_JUNIT=false PARAM_REPORT_ONLY=false PARAM_RUN_RECORD=false)
# tree_case: a workspace whose one member, work, is the root of every graph,
# and an empty map of cargo tree's answers.
tree_case() {
    new_case
    echo "[package]" > "${CASE}/work/Cargo.toml"
    echo "# lockfile" > "${CASE}/work/Cargo.lock"
    : > "${CASE}/tree.map"
    set_default "PARAM_OUTPUT_DIR=${CASE}/out"
    set_default "STUB_TREE_MAP=${CASE}/tree.map"
}
# tree_output NAME LINE...: writes what cargo tree prints to CASE/NAME, a
# LINE per line, with | for the tab between a package and its features.
tree_output() {
    local file="${CASE}/$1"
    shift
    : > "${file}"
    # Bash 4.0 calls an empty "$@" unbound under set -u.
    if [[ $# -gt 0 ]]; then
        printf '%s\n' "$@" | tr '|' '\t' > "${file}"
    fi
}
# tree_answer PATTERN [NAME [CODE]]: cargo tree prints CASE/NAME and exits
# with CODE (0) when " ARGS " matches PATTERN, the first such line winning.
tree_answer() {
    printf '%s\t%s\t%s\n' "$1" "${2:+${CASE}/$2}" "${3:-0}" >> "${CASE}/tree.map"
}
# The graph of work: crates whose names a family pattern must tell apart,
# a proc macro with and without a path source, a repeated subtree, a git and
# an alternative registry source, and index twice, the second time (as a
# build dependency) with the writer feature.
tree_graph() {
    tree_output graph.txt \
        "0work v0.1.0 (${CASE}/work)|default" \
        "1acme-sys v1.0.0|" \
        "1acmes v2.0.0|" \
        "1serde v1.0.200|default,derive,std" \
        "2serde_derive v1.0.200 (proc-macro)|default" \
        "3proc-macro2 v1.0.80|proc-macro" \
        "2proc-macro2 v1.0.80|proc-macro (*)" \
        "1index v0.1.0 (${CASE}/work/crates/index)|default" \
        "1local-macro v0.2.0 (proc-macro) (${CASE}/work/macro)|" \
        "1itoa v1.0.11 (https://github.com/dtolnay/itoa?tag=1.0.11#8f392032)|" \
        "1alt v0.1.0 (my-registry)|" \
        "1index v0.1.0 (${CASE}/work/crates/index)|default,writer"
}

DEFAULTS=("${TREE_DEFAULTS[@]}" PARAM_REPORT_NAME=tree-forbid PARAM_FORBIDDEN_PACKAGES= PARAM_FORBIDDEN_FEATURES=
    PARAM_ONLY_IF_REACHABLE= PARAM_ONLY_IF_REACHABLE_FROM= PARAM_PRESET= PARAM_PRESET_TIER=standard PARAM_PRESET_WAIVERS=
    PARAM_UNUSED_WAIVERS=warn PARAM_UNRESOLVED_EVIDENCE=warn)

begin "tree_forbid"
tree_case
tree_graph
tree_answer '*' graph.txt
run tree_forbid.sh "PARAM_FORBIDDEN_PACKAGES=acme acme-*" PARAM_EXCEPTION=boundary:server PARAM_RUN_RECORD=true PARAM_JUNIT=true
check "a forbidden package fails the step" failed
check "reading the whole graph, for every target" \
    called cargo tree --target all --locked --prefix depth --format $'{p}\t{f}' --color never
check "matching a family pattern against the whole name: acme-* is acme-sys" said "forbidden: acme-sys@1.0.0 (acme-*), reached by work v0.1.0 -> acme-sys v1.0.0"
check "and not acmes" not_said "forbidden: acmes"
check "saying how many" said "ERROR: cargo tree's graph holds 1 forbidden packages or features."
REPORT="${CASE}/out/tree-forbid.json"
check "the report names the violation and the path to it" \
    json_is "${REPORT}" '.violations[0] | "\(.rule) \(.package) \(.path | join(" > "))"' "acme-* acme-sys@1.0.0 work v0.1.0 > acme-sys v1.0.0"
check "and the exceptions it guards" json_is "${REPORT}" '.exceptions | join(" ")' "boundary:server"
check "and keeps what cargo tree printed" cmp -s "${CASE}/out/tree-forbid.tree.txt" "${CASE}/graph.txt"
check "with its SHA-256 among the calls" json_is "${REPORT}" '.runs[0].sha256' "$(sha256sum "${CASE}/graph.txt" | awk '{ print $1 }')"
check "and the lockfile's" json_is "${REPORT}" '.lockfile.sha256' "$(sha256sum "${CASE}/work/Cargo.lock" | awk '{ print $1 }')"
check "reads a path source relative to the working directory" json_is "${REPORT}" '.nodes[] | select(.name == "index") | .source' crates/index
check "a proc macro with a path source" json_is "${REPORT}" '.nodes[] | select(.name == "local-macro") | "\(.kind) \(.proc_macro) \(.source)"' "path true macro"
check "a git source" json_is "${REPORT}" '.nodes[] | select(.name == "itoa") | .key' "git:itoa@1.0.11"
check "and another registry's" json_is "${REPORT}" '.nodes[] | select(.name == "alt") | .key' "alt@0.1.0"
check "each package once, a repeated one included" json_is "${REPORT}" '[.nodes[] | select(.name == "proc-macro2")] | length' 1
check "with every feature set it has" json_is "${REPORT}" '.nodes[] | select(.name == "index") | .features | map(join(",")) | join(" ")' "default default,writer"
check "JUnit has a case per pattern, the one that matched failing" \
    file_has "${CASE}/out/junit/tree-forbid.xml" '<testcase classname="tree-forbid.package" name="acme-*"><failure message="forbidden: acme-sys@1.0.0">work v0.1.0 -&gt; acme-sys v1.0.0</failure>'
check "and the other passing" file_has "${CASE}/out/junit/tree-forbid.xml" '<testcase classname="tree-forbid.package" name="acme"></testcase>'
RECORD="${CASE}/out/tree-forbid.run-record.json"
check "the run record says findings" json_is "${RECORD}" '"\(.command) \(.outcome)"' "tree_forbid findings"
check "names cargo as the tool" json_is "${RECORD}" '.tool.version' "cargo 1.99.0 (stand-in)"
check "with the exceptions" json_is "${RECORD}" '.exceptions | join(" ")' "boundary:server"
check "the lockfile and manifest" json_is "${RECORD}" '[.inputs[].role] | join(" ")' "lockfile manifest"
check "and the graph cargo tree printed among the reports" json_is "${RECORD}" '[.reports[].path | split("/")[-1]] | join(" ")' "tree-forbid.tree.txt tree-forbid.json tree-forbid.xml"
tree_case
tree_graph
tree_answer '*' graph.txt
run tree_forbid.sh "PARAM_FORBIDDEN_FEATURES=index:writer serde:no-std" PARAM_REPORT_ONLY=true PARAM_RUN_RECORD=true
check "a forbidden feature on any occurrence of the crate is found" said "forbidden: path:index@0.1.0 with feature writer (index:writer), reached by work v0.1.0 -> index v0.1.0"
check "report_only passes" succeeded
check "with a warning" said "WARN: cargo tree's graph holds 1 forbidden packages or features."
check "the run record says findings-reported" json_is "${CASE}/out/tree-forbid.run-record.json" .outcome findings-reported
tree_case
tree_graph
tree_answer '*' graph.txt
run tree_forbid.sh "PARAM_FORBIDDEN_PACKAGES=acme-sy? s*de" "PARAM_FORBIDDEN_FEATURES=*:derive*"
check "? matches one character, * any run, on both sides of crate:feature" \
    test "$(grep -c '^  forbidden:' <<< "${OUTPUT}")" -eq 3
tree_case
tree_graph
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_FORBIDDEN_PACKAGES=nothing-like-it PARAM_PACKAGE=work PARAM_EDGES=no-dev "PARAM_FEATURES=a b" \
    PARAM_ALL_FEATURES=true PARAM_TARGET= PARAM_OFFLINE=true
check "passes when nothing forbidden is there" succeeded
check "saying so" said "Passed: cargo tree's graph holds no forbidden package or feature."
check "with the selection's options" called cargo tree -p work --features a,b --all-features --edges no-dev --offline --locked \
    --prefix depth --format $'{p}\t{f}' --color never
tree_case
run tree_forbid.sh PARAM_FORBIDDEN_PACKAGES=x PARAM_FROZEN=true PARAM_TARGET=x86_64-unknown-linux-gnu
check "frozen stands for locked and offline" called_with cargo tree --frozen --target x86_64-unknown-linux-gnu

begin "tree_forbid: a graph that can't be read"
tree_case
tree_output partial.txt "0work v0.1.0 (${CASE}/work)|"
tree_answer '*' partial.txt 101
run tree_forbid.sh PARAM_FORBIDDEN_PACKAGES=acme PARAM_REPORT_ONLY=true PARAM_RUN_RECORD=true
check "a cargo tree that fails (a stale lockfile under --locked) fails the step, even with report_only" failed
check "rather than read what it printed as a graph without acme" said "ERROR: cargo tree failed (exit code 101), so there is no graph to check."
check "with cargo's error" said "needs to be updated but --locked was passed"
check "an error run record with cargo tree's exit code" json_is "${CASE}/out/tree-forbid.run-record.json" '"\(.outcome) \(.exit_code)"' "error 101"
check "and the call that failed" json_is "${CASE}/out/tree-forbid.run-record.json" '.arguments[:4] | join(" ")' "tree --target all --locked"
check "listing cargo's log" json_is "${CASE}/out/tree-forbid.run-record.json" '[.reports[].path | split("/")[-1]] | join(" ")' "tree-forbid.tree.txt tree-forbid.cargo.log"
for broken in empty garbage depth source root; do
    tree_case
    case "${broken}" in
        empty) tree_output out.txt ;;
        garbage) tree_output out.txt "0work v0.1.0 (${CASE}/work)|" "1[build-dependencies]" ;;
        depth) tree_output out.txt "0work v0.1.0 (${CASE}/work)|" "2acme v1.0.0|" ;;
        source) tree_output out.txt "0work v0.1.0 (${CASE}/work)|" "1acme v1.0.0 (a source cargo never prints)|" ;;
        root) tree_output out.txt "0elsewhere v0.1.0 (/elsewhere)|" "1acme v1.0.0|" ;;
    esac
    tree_answer '*' out.txt
    run tree_forbid.sh PARAM_FORBIDDEN_PACKAGES=nothing-like-it PARAM_REPORT_ONLY=true PARAM_RUN_RECORD=true
    check "output cargo tree shouldn't print (${broken}) fails the step, even with report_only" failed
    check "with an error run record" json_is "${CASE}/out/tree-forbid.run-record.json" .outcome error
done
check "naming a graph that starts elsewhere" said "ERROR: cargo tree's graph starts at elsewhere v0.1.0, which is not a member of the workspace."
tree_case
tree_output out.txt "0work v0.1.0 (${CASE}/work)|" "1acme v1.0.0|"
tree_answer '*' out.txt
run tree_forbid.sh PARAM_FORBIDDEN_PACKAGES=acme PARAM_PACKAGE=server
check "and one that doesn't start at package" failed
check "saying so" said "ERROR: cargo tree's graph starts at work v0.1.0, not at server."
tree_case
tree_output out.txt "0work v0.1.0 (${CASE}/work)|" "1[build-dependencies]"
tree_answer '*' out.txt
run tree_forbid.sh PARAM_FORBIDDEN_PACKAGES=x
check "a line that doesn't parse is named" said "ERROR: cargo tree printed a line this command cannot read: 1[build-dependencies]"
for bad in "PARAM_FORBIDDEN_PACKAGES=" "PARAM_FORBIDDEN_PACKAGES=a/b" "PARAM_FORBIDDEN_FEATURES=writer" "PARAM_EDGES=features" \
    "PARAM_PACKAGE=https://example.test/x" "PARAM_ONLY_IF_REACHABLE_FROM=server" "PARAM_WORKSPACE=true PARAM_PACKAGE=server"; do
    tree_case
    # shellcheck disable=SC2086 # some cases set two parameters
    run tree_forbid.sh PARAM_FORBIDDEN_PACKAGES=x ${bad}
    check "refuses ${bad#PARAM_}" failed
    check "before running cargo tree" not_called_with cargo tree
done

begin "tree_forbid: only_if_reachable"
tree_case
tree_output server.txt "0server v0.1.0 (${CASE}/work)|" "1http v1.0.0|"
tree_graph
tree_answer '* -p server *' server.txt
tree_answer '* --workspace *' graph.txt
run tree_forbid.sh PARAM_WORKSPACE=true PARAM_FORBIDDEN_FEATURES=index:writer PARAM_ONLY_IF_REACHABLE=index \
    PARAM_ONLY_IF_REACHABLE_FROM=server STUB_MEMBERS=. PARAM_RUN_RECORD=true PARAM_JUNIT=true
check "is skipped when the package isn't reachable from the binary" succeeded
check "saying so" said "Skipped: index is not in the graph of server, so nothing was checked."
check "without reading the workspace's graph" not_called_with cargo tree --workspace
check "the report says skipped, with the reason" json_is "${CASE}/out/tree-forbid.json" '"\(.verdict): \(.reason)"' \
    "skipped: index is not in the graph of server, so the check does not apply"
check "JUnit skips the check" file_has "${CASE}/out/junit/tree-forbid.xml" '<skipped message="index is not in the graph of server, so the check does not apply"/>'
check "and the run record says skipped, not passed" json_is "${CASE}/out/tree-forbid.run-record.json" .outcome skipped
check "naming the call that decided it" json_is "${CASE}/out/tree-forbid.run-record.json" '.arguments[:3] | join(" ")' "tree -p server"
tree_case
tree_output server.txt "0server v0.1.0 (${CASE}/work)|" "1index v0.1.0 (${CASE}/work/crates/index)|default"
tree_graph
tree_answer '* -p server *' server.txt
tree_answer '* --workspace *' graph.txt
run tree_forbid.sh PARAM_WORKSPACE=true PARAM_FORBIDDEN_FEATURES=index:writer PARAM_ONLY_IF_REACHABLE=index \
    PARAM_ONLY_IF_REACHABLE_FROM=server
check "and runs when it is, on the workspace's unified features" failed
check "finding the feature" said "forbidden: path:index@0.1.0 with feature writer (index:writer)"

begin "tree_forbid: presets"
# A catalog with a rule of every kind, in two presets, so these tests don't
# follow the real catalog's rules, which change as the ecosystem does.
FIXTURE_CATALOG="${ROOT}/tests/fixtures/presets/catalog.json"
FIXTURE_PRESETS=$(cat "${FIXTURE_CATALOG}")
set_default "SCRIPT_TREE_PRESETS_JSON=${FIXTURE_PRESETS}"
tree_case
tree_graph
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-a PARAM_FORBIDDEN_PACKAGES=acmes PARAM_RUN_RECORD=true PARAM_JUNIT=true
check "a preset's violations fail the step" failed
check "naming the preset, its revision and tier first" said "Preset test-a (Test A), revision 3, standard tier: 6 rules."
check "a forbidden package, with the rule's ID and the path" said "forbidden: acme-sys@1.0.0 (T-FORBID-ACME), reached by work v0.1.0 -> acme-sys v1.0.0"
check "why it matters" said "    why: acme is not allowed here."
check "and how to fix it, for this preset" said "    fix: Fix it the A way."
check "and a note for a client on its path, naming it" said "    note (work): The A note for work."
check "but not a note whose clients aren't there" not_said "Never shown."
check "a forbidden feature" said "forbidden: path:index@0.1.0 with feature writer (T-FORBID-WRITER), reached by work v0.1.0 -> index v0.1.0"
check "a crate without a feature it requires" said "missing: git:itoa@1.0.11 without feature fast (T-REQUIRE-ITOA-FAST), reached by work v0.1.0 -> itoa v1.0.11"
check "a package required beside another" said "missing: guard (T-REQUIRE-GUARD), required with alt@0.1.0, reached by work v0.1.0 -> alt v0.1.0"
check "with the parameters' own rules beside them" said "forbidden: acmes@2.0.0 (acmes), reached by work v0.1.0 -> acmes v2.0.0"
check "the strict tier's rules aren't checked at the standard tier" not_said "T-STRICT-PROC-MACRO"
check "each broken rule is an error with its reason" said "ERROR: T-FORBID-ACME: acme is not allowed here. Found: acme-sys@1.0.0."
check "saying what a requirement found" said "ERROR: T-REQUIRE-GUARD: alt needs guard beside it. Found: alt@0.1.0 without guard."
check "and where the rules are documented" said "ERROR: Each rule's fix is in the log above, and in https://example.test/presets.md."
check "the summary counts the preset's rules and the parameters' apart" \
    said "ERROR: cargo tree's graph breaks 4 rule(s) of preset test-a (revision 3, standard tier), with 4 violation(s), and holds 1 forbidden packages or features."
REPORT="${CASE}/out/tree-forbid.json"
check "the report names the preset, its tier and the catalog's SHA-256" json_is "${REPORT}" '.preset | "\(.name) \(.tier) \(.revision) \(.catalog_sha256)"' \
    "test-a standard 3 $(sha256sum "${FIXTURE_CATALOG}" | awk '{ print $1 }')"
check "and every rule's status" json_is "${REPORT}" '[.rules[] | "\(.id)=\(.status)"] | join(" ")' \
    "acmes=failed T-FORBID-ACME=failed T-FORBID-WRITER=failed T-REQUIRE-SERDE-STD=passed T-REQUIRE-ITOA-FAST=failed T-REQUIRE-GUARD=failed T-REQUIRE-NOTHERE=not-applicable"
check "a preset violation carries its reason and fix" json_is "${REPORT}" '.violations[] | select(.rule == "T-FORBID-ACME") | "\(.source) \(.kind) \(.pattern) \(.reason) \(.remedy)"' \
    "preset package acme-* acme is not allowed here. Fix it the A way."
check "and the notes that apply" json_is "${REPORT}" '.violations[] | select(.rule == "T-FORBID-ACME") | .notes | map("\(.via | join(",")): \(.text)") | join("; ")' \
    "work: The A note for work."
check "a parameter's has none" json_is "${REPORT}" '.violations[] | select(.rule == "acmes") | "\(.source) \(.reason)"' "parameter null"
check "JUnit has a case per preset rule, by ID, with the reason" file_has "${CASE}/out/junit/tree-forbid.xml" \
    '<testcase classname="tree-forbid.preset.test-a" name="T-FORBID-ACME"><failure message="acme is not allowed here. Found: acme-sys@1.0.0.">forbidden: acme-sys@1.0.0 (T-FORBID-ACME), reached by work v0.1.0 -&gt; acme-sys v1.0.0'
check "and the fix" file_has "${CASE}/out/junit/tree-forbid.xml" 'fix: Fix it the A way.'
check "and the notes for the clients on its path" file_has "${CASE}/out/junit/tree-forbid.xml" 'note (work): The A note for work.</failure>'
check "a rule that doesn't apply is skipped, saying why" file_has "${CASE}/out/junit/tree-forbid.xml" \
    '<testcase classname="tree-forbid.preset.test-a" name="T-REQUIRE-NOTHERE"><skipped message="not applicable: no package in the graph matches nothere"/>'
check "a parameter's case is as before" file_has "${CASE}/out/junit/tree-forbid.xml" \
    '<testcase classname="tree-forbid.package" name="acmes"><failure message="forbidden: acmes@2.0.0">work v0.1.0 -&gt; acmes v2.0.0</failure>'
RECORD="${CASE}/out/tree-forbid.run-record.json"
check "the run record names the preset and the rules it checked" json_is "${RECORD}" '.preset | "\(.name) \(.tier) \(.revision) \(.rules | join(","))"' \
    "test-a standard 3 T-FORBID-ACME,T-FORBID-WRITER,T-REQUIRE-SERDE-STD,T-REQUIRE-ITOA-FAST,T-REQUIRE-GUARD,T-REQUIRE-NOTHERE"
check "and counts every violation" json_is "${RECORD}" '.counts | "\(.violations) \(.waived) \(.unused_waivers)"' "5 0 0"

tree_case
tree_graph
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-b
check "another preset checks its own rules" said "forbidden: alt@0.1.0 (T-B-ALT), reached by work v0.1.0 -> alt v0.1.0"
check "a shared rule with that preset's fix" said "    fix: Fix it the B way."
check "and not the other preset's rules" not_said "T-FORBID-WRITER"
check "or a note for another preset" not_said "The A note for work."
check "a rule limited to versions passes other versions" not_said "(T-B-OLD-ACMES)"
check "with the preset alone, the summary has no parameters" said "ERROR: cargo tree's graph breaks 2 rule(s) of preset test-b (revision 1, standard tier), with 2 violation(s)."

begin "tree_forbid: coverage and versions"
# acme-core and acme-util are only beneath acme-sys, which T-FORBID-ACME
# forbids too, and acmes is there at a version T-B-OLD-ACMES forbids and one
# it doesn't.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1acme-sys v1.0.0|" "2acme-core v1.0.0|" "3acme-util v1.0.0|" \
    "1acmes v1.5.0|" "1acmes v2.0.0|" "1serde v1.0.200|std"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-b PARAM_RUN_RECORD=true PARAM_JUNIT=true
check "a forbidden package beneath another is covered, not reported" \
    said "covered, only beneath acme-sys@1.0.0: acme-core@1.0.0 (T-FORBID-ACME), acme-util@1.0.0 (T-FORBID-ACME)"
check "the one above it is" said "forbidden: acme-sys@1.0.0 (T-FORBID-ACME)"
check "and a rule limited to versions finds the version it names" said "forbidden: acmes@1.5.0 (T-B-OLD-ACMES)"
check "and not the other" not_said "forbidden: acmes@2.0.0"
check "the count leaves out what is covered" said "breaks 2 rule(s) of preset test-b (revision 1, standard tier), with 2 violation(s)."
REPORT="${CASE}/out/tree-forbid.json"
check "the report lists what is covered, and by what" json_is "${REPORT}" \
    '[.covered[] | "\(.package) \(.covered_by | map("\(.package)=\(.rule)") | join(","))"] | join("; ")' \
    "acme-core@1.0.0 acme-sys@1.0.0=T-FORBID-ACME; acme-util@1.0.0 acme-sys@1.0.0=T-FORBID-ACME"
check "and counts it per rule" json_is "${REPORT}" '.rules[] | select(.id == "T-FORBID-ACME") | "\(.status) \(.violations) \(.covered)"' "failed 1 2"
check "the run record counts it" json_is "${CASE}/out/tree-forbid.run-record.json" '.counts | "\(.violations) \(.covered)"' "2 2"
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1acme-sys v1.0.0|" "2acme-core v1.0.0|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-b "PARAM_PRESET_WAIVERS=T-FORBID-ACME via work: reviewed" PARAM_JUNIT=true
check "waiving the package above accepts what it covers" succeeded
check "listing it" said "waived: acme-sys@1.0.0 (T-FORBID-ACME) via work: reviewed"
check "JUnit skips the rule, with the waiver's reason" file_has "${CASE}/out/junit/tree-forbid.xml" \
    '<testcase classname="tree-forbid.preset.test-b" name="T-FORBID-ACME"><skipped message="waived via work: reviewed"/>'
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1acme-sys v1.0.0|" "2acme-core v1.0.0|" "1acme-core v1.0.0|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-b
check "a package also reached another way isn't covered" said "forbidden: acme-core@1.0.0 (T-FORBID-ACME)"

begin "tree_forbid: preset waivers"
tree_case
tree_graph
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-a PARAM_PRESET_TIER=strict PARAM_REPORT_ONLY=true PARAM_RUN_RECORD=true PARAM_JUNIT=true \
    "PARAM_PRESET_WAIVERS=$(printf '%s\n' '# Reviewed with the security team.' '' '  T-FORBID-ACME: acme-sys is a test double  ' \
        'T-STRICT-PROC-MACRO via serde_derive: compile-time only' "T-REQUIRE-ITOA-FAST via work: itoa's fast path isn't needed")"
check "the strict tier checks the standard rules and its own" said "Preset test-a (Test A), revision 3, strict tier: 7 rules."
check "lists the waivers" said "  waiver: T-STRICT-PROC-MACRO via serde_derive: compile-time only"
check "a waiver without via accepts every violation of its rule" said "waived: acme-sys@1.0.0 (T-FORBID-ACME): acme-sys is a test double"
check "one with via, a package whose every direct dependent it names" \
    said "waived: git:itoa@1.0.11 (T-REQUIRE-ITOA-FAST) via work: itoa's fast path isn't needed"
check "but not one with another dependent, saying which" \
    said "not waived: the waiver for T-STRICT-PROC-MACRO covers it only via serde_derive, but it is also a direct dependency of serde."
check "which still fails" said "forbidden: proc-macro2@1.0.80 (T-STRICT-PROC-MACRO)"
check "a waiver that accepted nothing is reported" \
    said "WARN: preset_waivers waives T-STRICT-PROC-MACRO via serde_derive, which accepted no violation in any graph this step checked."
check "with report_only, broken rules are warnings" said "WARN: T-FORBID-WRITER: The writer must not ship. Found: path:index@0.1.0 with writer."
REPORT="${CASE}/out/tree-forbid.json"
check "the report lists what was waived, and why" json_is "${REPORT}" '[.waived[] | "\(.rule) \(.package) \(.waiver.reason)"] | join("; ")' \
    "T-FORBID-ACME acme-sys@1.0.0 acme-sys is a test double; T-REQUIRE-ITOA-FAST git:itoa@1.0.11 itoa's fast path isn't needed"
check "and a waived rule's status" json_is "${REPORT}" '.rules[] | select(.id == "T-FORBID-ACME") | .status' waived
check "and why a waiver didn't apply" json_is "${REPORT}" '.violations[] | select(.rule == "T-STRICT-PROC-MACRO") | .waiver_gap | "\(.via) \(.other_dependents)"' \
    '["serde_derive"] ["serde"]'
check "and which waivers were used" json_is "${REPORT}" '[.waivers[] | "\(.rule)=\(.used)"] | join(" ")' \
    "T-FORBID-ACME=true T-STRICT-PROC-MACRO=false T-REQUIRE-ITOA-FAST=true"
check "JUnit skips a waived rule, with the waiver's reason" file_has "${CASE}/out/junit/tree-forbid.xml" \
    '<testcase classname="tree-forbid.preset.test-a" name="T-FORBID-ACME"><skipped message="waived: acme-sys is a test double"/>'
RECORD="${CASE}/out/tree-forbid.run-record.json"
check "the run record keeps each waiver, with its reason and whether it was used" json_is "${RECORD}" \
    '[.preset.waivers[] | "\(.rule) \(.via) \(.used)"] | join("; ")' "T-FORBID-ACME null true; T-STRICT-PROC-MACRO [\"serde_derive\"] false; T-REQUIRE-ITOA-FAST [\"work\"] true"
check "and counts the waived and unused" json_is "${RECORD}" '.counts | "\(.violations) \(.waived) \(.unused_waivers)"' "3 2 1"
check "says findings-reported" json_is "${RECORD}" '.outcome' findings-reported
tree_case
tree_graph
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-a PARAM_PRESET_TIER=strict \
    "PARAM_PRESET_WAIVERS=$(printf '%s\n' 'T-FORBID-ACME: test double' 'T-FORBID-WRITER: reviewed' 'T-REQUIRE-ITOA-FAST: reviewed' \
        'T-REQUIRE-GUARD: reviewed' 'T-STRICT-PROC-MACRO via serde*: compile-time only')"
check "every violation waived passes" succeeded
check "saying so" said "Passed: cargo tree's graph breaks no rule of preset test-a (revision 3, strict tier)."
check "a via pattern covers every dependent it matches" said "waived: proc-macro2@1.0.80 (T-STRICT-PROC-MACRO) via serde*: compile-time only"
check "the report counts them" json_is "${CASE}/out/tree-forbid.json" '.waived | length' 5

# A graph that breaks no rule, for the unused waivers.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1serde v1.0.200|std"
tree_answer '*' graph.txt
for level in allow warn deny; do
    run tree_forbid.sh PARAM_PRESET=test-a "PARAM_PRESET_WAIVERS=T-FORBID-ACME: was needed once" "PARAM_UNUSED_WAIVERS=${level}" PARAM_RUN_RECORD=true \
        PARAM_JUNIT=true
    case "${level}" in
        allow)
            check "unused_waivers allow passes an unused waiver" succeeded
            check "without a word" not_said "accepted no violation"
            check "or a JUnit case" not_file_has "${CASE}/out/junit/tree-forbid.xml" "tree-forbid.unused-waiver"
            ;;
        warn)
            check "warn passes it" succeeded
            check "with a warning" said "WARN: preset_waivers waives T-FORBID-ACME, which accepted no violation in any graph this step checked."
            check "and JUnit skips a case for it" file_has "${CASE}/out/junit/tree-forbid.xml" \
                '<testcase classname="tree-forbid.unused-waiver" name="T-FORBID-ACME"><skipped message="preset_waivers waives T-FORBID-ACME, which accepted no violation in any graph this step checked."/>'
            ;;
        deny)
            check "deny fails the step" failed
            check "with an error" said "ERROR: preset_waivers waives T-FORBID-ACME, which accepted no violation in any graph this step checked."
            check "saying why" said "ERROR: preset_waivers has 1 unused waivers, and unused_waivers is deny."
            check "and the run record says findings" json_is "${CASE}/out/tree-forbid.run-record.json" '"\(.outcome) \(.counts.unused_waivers)"' "findings 1"
            check "JUnit fails a case for it" file_has "${CASE}/out/junit/tree-forbid.xml" \
                '<testcase classname="tree-forbid.unused-waiver" name="T-FORBID-ACME"><failure message="preset_waivers waives T-FORBID-ACME, which accepted no violation in any graph this step checked.">'
            check "in a suite of its own" file_has "${CASE}/out/junit/tree-forbid.xml" '<testsuite name="tree-forbid-waivers" tests="1" failures="1" skipped="0">'
            ;;
    esac
done
check "a rule nothing in the graph matches is passed" json_is "${CASE}/out/tree-forbid.json" '.rules[] | select(.id == "T-FORBID-ACME") | .status' passed

# Several manifests: a waiver used in one isn't unused.
tree_case
mkdir -p "${CASE}/work/a" "${CASE}/work/b"
for m in a b; do
    echo "[package]" > "${CASE}/work/${m}/Cargo.toml"
    echo "# lockfile" > "${CASE}/work/${m}/Cargo.lock"
done
tree_output graph-a.txt "0a v0.1.0 (${CASE}/work/a)|" "1acme v1.0.0|"
tree_output graph-b.txt "0b v0.1.0 (${CASE}/work/b)|" "1serde v1.0.200|std"
tree_answer "* --manifest-path a/Cargo.toml *" graph-a.txt
tree_answer "* --manifest-path b/Cargo.toml *" graph-b.txt
run tree_forbid.sh PARAM_PRESET=test-a "PARAM_MANIFEST_PATHS=a/Cargo.toml b/Cargo.toml" "PARAM_PRESET_WAIVERS=T-FORBID-ACME via a: the a tool only" \
    PARAM_UNUSED_WAIVERS=deny PARAM_RUN_RECORD=true
check "a waiver used in one manifest's graph is used" succeeded
check "the index counts what each waived" json_is "${CASE}/out/tree-forbid.json" '[.selections[] | "\(.slug)=\(.waived)"] | join(" ")' "a=1 b=0"
check "and each report says whether it used the waiver there" json_is "${CASE}/out/tree-forbid-b.json" '.waivers[0].used' false
check "the run record says it was used" json_is "${CASE}/out/tree-forbid.run-record.json" '.preset.waivers[0].used' true

# A skipped selection judges no waiver.
tree_case
tree_output server.txt "0server v0.1.0 (${CASE}/work)|" "1http v1.0.0|"
tree_answer '* -p server *' server.txt
run tree_forbid.sh PARAM_PRESET=test-a PARAM_WORKSPACE=true PARAM_ONLY_IF_REACHABLE=index PARAM_ONLY_IF_REACHABLE_FROM=server \
    STUB_MEMBERS=. "PARAM_PRESET_WAIVERS=T-FORBID-ACME: test double" PARAM_UNUSED_WAIVERS=deny PARAM_RUN_RECORD=true PARAM_JUNIT=true
check "a skipped check with a preset is skipped" succeeded
check "without calling its waivers unused" not_said "accepted no violation"
check "its rules are skipped" json_is "${CASE}/out/tree-forbid.json" '[.rules[].status] | unique | join(" ")' skipped
check "and JUnit says why" file_has "${CASE}/out/junit/tree-forbid.xml" \
    '<testcase classname="tree-forbid.preset.test-a" name="T-FORBID-ACME"><skipped message="index is not in the graph of server, so the check does not apply"/>'
check "the run record doesn't say whether the waiver was used" json_is "${CASE}/out/tree-forbid.run-record.json" '"\(.outcome) \(.preset.waivers[0].used)"' "skipped null"

begin "tree_forbid: coverage between rules"
# client's rule covers the T-C-PRIM-* rules, and nothing else: backend
# beneath it is another rule's violation, waiver or not.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1client v1.0.0|" "2backend v1.0.0|" "3rng v0.1.0|" "2hashy v0.1.0|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-c PARAM_PRESET_TIER=strict "PARAM_PRESET_WAIVERS=T-C-CLIENT: reviewed" PARAM_RUN_RECORD=true
check "a waiver of one rule doesn't accept another rule's violation beneath it" failed
check "which is reported" said "forbidden: backend@1.0.0 (T-C-BACKEND), reached by work v0.1.0 -> client v1.0.0 -> backend v1.0.0"
check "and not as covered" not_said "covered, only beneath client@1.0.0: backend"
check "the waiver accepts its own rule's package" said "waived: client@1.0.0 (T-C-CLIENT): reviewed"
REPORT="${CASE}/out/tree-forbid.json"
check "and covers the rules its covers names, beneath it" json_is "${REPORT}" \
    '[.covered[] | "\(.package) \(.rule) \(.covered_by | map("\(.package)=\(.rule)") | join(","))"] | join("; ")' \
    "hashy@0.1.0 T-C-PRIM-HASH client@1.0.0=T-C-CLIENT; rng@0.1.0 T-C-PRIM-RNG client@1.0.0=T-C-CLIENT"
check "each rule's status" json_is "${REPORT}" '[.rules[] | select(.id | test("CLIENT|BACKEND|PRIM")) | "\(.id)=\(.status)"] | join(" ")' \
    "T-C-CLIENT=waived T-C-BACKEND=failed T-C-PRIM-HASH=covered T-C-PRIM-RNG=covered"
check "the summary counts only the uncovered violation" said "breaks 1 rule(s) of preset test-c (revision 1, strict tier), with 1 violation(s)."
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1backend v1.0.0|" "2hashy v0.1.0|" "3rng v0.1.0|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-c PARAM_PRESET_TIER=strict
check "a rule without covers covers only its own: what backend brings in is reported" \
    said "forbidden: hashy@0.1.0 (T-C-PRIM-HASH), reached by work v0.1.0 -> backend v1.0.0 -> hashy v0.1.0"
check "while a rule whose covers names another covers it" said "covered, only beneath hashy@0.1.0: rng@0.1.0 (T-C-PRIM-RNG)"
run tree_forbid.sh PARAM_PRESET=test-c PARAM_PRESET_TIER=strict "PARAM_PRESET_WAIVERS=T-C-BACKEND: reviewed"
check "so waiving backend leaves hashy failing" said "forbidden: hashy@0.1.0 (T-C-PRIM-HASH)"
check "with backend waived" said "waived: backend@1.0.0 (T-C-BACKEND): reviewed"

# A workspace member that another member also depends on is a root of the
# graph: a waiver scoped with via to its dependents doesn't accept it.
tree_case
mkdir -p "${CASE}/work/acme"
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|" "1acme v0.1.0 (${CASE}/work/acme)|" "" "0acme v0.1.0 (${CASE}/work/acme)|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-a PARAM_WORKSPACE=true "STUB_MEMBERS=. acme" "PARAM_PRESET_WAIVERS=T-FORBID-ACME via work: only work's use"
check "a via waiver doesn't accept a package that is also a root" said "forbidden: path:acme@0.1.0 (T-FORBID-ACME)"
check "saying why" said "    not waived: the waiver for T-FORBID-ACME covers it only via work, but it is also a root of the graph."
check "the report says so" json_is "${CASE}/out/tree-forbid.json" '.violations[] | select(.rule == "T-FORBID-ACME") | .waiver_gap.root' true
run tree_forbid.sh PARAM_PRESET=test-a PARAM_WORKSPACE=true "STUB_MEMBERS=. acme" "PARAM_PRESET_WAIVERS=T-FORBID-ACME: a vendored copy"
check "a waiver without via does" said "waived: path:acme@0.1.0 (T-FORBID-ACME): a vendored copy"

# The same name and version from two sources are two packages: what the
# path copy brings in isn't the registry copy's.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1client v1.0.0 (${CASE}/work/vendor/client)|" "2hashy v0.1.0|" \
    "1client v1.0.0|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-c PARAM_PRESET_TIER=strict
check "a package beneath one source's copy belongs to that copy" said "covered, only beneath path:client@1.0.0: hashy@0.1.0 (T-C-PRIM-HASH)"
check "not to the other's" not_said "covered, only beneath client@1.0.0:"

begin "tree_forbid: review and evidence"
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1dbclient v1.0.0|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-c PARAM_JUNIT=true
check "a review rule fails the step" failed
check "saying it needs review" said "review: dbclient@1.0.0 (T-C-REVIEW), reached by work v0.1.0 -> dbclient v1.0.0"
check "and what to decide" said "    fix: Decide whether it logs in with a password."
check "the error says review" said "ERROR: T-C-REVIEW (review): dbclient hashes passwords when it has one. Found: dbclient@1.0.0."
check "and JUnit" file_has "${CASE}/out/junit/tree-forbid.xml" \
    '<testcase classname="tree-forbid.preset.test-c" name="T-C-REVIEW"><failure message="Review: dbclient hashes passwords when it has one. Found: dbclient@1.0.0.">'
run tree_forbid.sh PARAM_PRESET=test-c "PARAM_PRESET_WAIVERS=T-C-REVIEW: client certificates only"
check "a waiver records the decision" succeeded
check "listing it" said "waived: dbclient@1.0.0 (T-C-REVIEW): client certificates only"

tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1module-sys v1.0.0|" "2hashy v0.1.0|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-c PARAM_RUN_RECORD=true PARAM_JUNIT=true
check "an evidence rule doesn't fail the step" succeeded
check "listing what it found" said "evidence: module-sys@1.0.0 (T-C-EVIDENCE), reached by work v0.1.0 -> module-sys v1.0.0"
check "and what to show" said "    show: That the binary links the certified module."
check "with a warning" said "WARN: T-C-EVIDENCE needs evidence from outside the graph (module-sys@1.0.0): what to show is in the log above."
check "and in the summary" said "Evidence from outside the graph is still needed for T-C-EVIDENCE."
REPORT="${CASE}/out/tree-forbid.json"
check "the report lists it as evidence, not a violation" json_is "${REPORT}" '"\(.violations | length) \(.evidence | map(.package) | join(","))"' "0 module-sys@1.0.0"
check "with the rule's status" json_is "${REPORT}" '.rules[] | select(.id == "T-C-EVIDENCE") | "\(.status) \(.evidence)"' "evidence-required 1"
check "JUnit skips it, saying what to show" file_has "${CASE}/out/junit/tree-forbid.xml" \
    '<testcase classname="tree-forbid.preset.test-c" name="T-C-EVIDENCE"><skipped message="evidence required: The graph does not show which module module-sys links. Found: module-sys@1.0.0. Show: That the binary links the certified module."/>'
check "the run record counts it" json_is "${CASE}/out/tree-forbid.run-record.json" '"\(.outcome) \(.counts.evidence) \(.counts.violations)"' "passed 1 0"
run tree_forbid.sh PARAM_PRESET=test-c PARAM_PRESET_TIER=strict
check "an evidence rule covers nothing: a strict rule's package beneath it is reported" said "forbidden: hashy@0.1.0 (T-C-PRIM-HASH)"
run tree_forbid.sh PARAM_PRESET=test-c "PARAM_PRESET_WAIVERS=T-C-EVIDENCE: the release's build log, kept with it"
check "a waiver records where the evidence is" said "waived: module-sys@1.0.0 (T-C-EVIDENCE): the release's build log, kept with it"
check "with no warning" not_said "needs evidence"
check "and the rule waived" json_is "${CASE}/out/tree-forbid.json" '.rules[] | select(.id == "T-C-EVIDENCE") | .status' waived
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1serde v1.0.200|std"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-c
check "an evidence rule with nothing to find doesn't apply" json_is "${CASE}/out/tree-forbid.json" '.rules[] | select(.id == "T-C-EVIDENCE") | .status' not-applicable
# unresolved_evidence deny, for a release gate: evidence no waiver records
# fails the step.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1module-sys v1.0.0|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-c PARAM_UNRESOLVED_EVIDENCE=deny PARAM_RUN_RECORD=true PARAM_JUNIT=true
check "unresolved_evidence deny fails the step on evidence no waiver records" failed
check "with an error for the rule" said "ERROR: T-C-EVIDENCE needs evidence from outside the graph (module-sys@1.0.0): what to show is in the log above."
check "saying why it failed" \
    said "ERROR: Evidence from outside the graph is still needed for T-C-EVIDENCE, and unresolved_evidence is deny: waive each rule with where its evidence is kept."
check "the rule still asks for evidence" json_is "${CASE}/out/tree-forbid.json" '.rules[] | select(.id == "T-C-EVIDENCE") | .status' evidence-required
check "JUnit fails its case" file_has "${CASE}/out/junit/tree-forbid.xml" \
    '<testcase classname="tree-forbid.preset.test-c" name="T-C-EVIDENCE"><failure message="evidence required: The graph does not show which module module-sys links. Found: module-sys@1.0.0. Show: That the binary links the certified module.">'
check "the run record says findings" json_is "${CASE}/out/tree-forbid.run-record.json" '"\(.outcome) \(.counts.evidence) \(.counts.violations)"' "findings 1 0"
run tree_forbid.sh PARAM_PRESET=test-c PARAM_UNRESOLVED_EVIDENCE=deny PARAM_REPORT_ONLY=true PARAM_RUN_RECORD=true
check "with report_only it passes" succeeded
check "warning" said "WARN: T-C-EVIDENCE needs evidence from outside the graph (module-sys@1.0.0)"
check "and the run record says findings-reported" json_is "${CASE}/out/tree-forbid.run-record.json" .outcome findings-reported
run tree_forbid.sh PARAM_PRESET=test-c PARAM_UNRESOLVED_EVIDENCE=deny "PARAM_PRESET_WAIVERS=T-C-EVIDENCE: the release's build log, kept with it"
check "a waiver that records where the evidence is passes it" succeeded

begin "tree_forbid: versions and pre-releases"
# T-C-RC forbids rcpkg >=1.0.0-rc.2, <1.0.0, and T-C-OLD oldpkg <1.0.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1rcpkg v1.0.0-rc.10|" "1rcpkg v1.0.0-rc.1|" "1rcpkg v1.0.0-alpha|" "1rcpkg v1.0.0|" \
    "1oldpkg v1.0.0-beta.1|" "1oldpkg v1.0.0+build.5|" "1oldpkg v0.9.9|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-c
check "numeric pre-release identifiers compare as numbers: rc.10 is after rc.2" said "forbidden: rcpkg@1.0.0-rc.10 (T-C-RC)"
check "rc.1 is before it" not_said "rcpkg@1.0.0-rc.1 "
check "alpha is before rc" not_said "rcpkg@1.0.0-alpha"
check "and a release is after its pre-releases" not_said "forbidden: rcpkg@1.0.0 "
check "a pre-release is before its release: 1.0.0-beta.1 is below 1.0" said "forbidden: oldpkg@1.0.0-beta.1 (T-C-OLD)"
check "build metadata doesn't count: 1.0.0+build.5 is 1.0.0" not_said "oldpkg@1.0.0+build.5"
check "an older release is found" said "forbidden: oldpkg@0.9.9 (T-C-OLD)"

begin "tree_forbid: what a rule accepts"
# T-D-LIB forbids lib, lib-sys and tls unless lib-sys, there or beneath, has
# its fips feature, with lib-sys itself only beneath lib or tls.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1lib v1.0.0|fips" "2lib-sys v1.0.0|fips" "3prim v0.1.0|" \
    "1tls v1.0.0|" "2lib v1.0.0|fips (*)" "2lib-sys v1.0.0|fips (*)"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-d PARAM_JUNIT=true
check "a feature that puts a library on the module accepts it, and what builds on it" succeeded
check "its rule passes" json_is "${CASE}/out/tree-forbid.json" '.rules[] | select(.id == "T-D-LIB") | "\(.status) \(.violations)"' "passed 0"
run tree_forbid.sh PARAM_PRESET=test-d PARAM_PRESET_TIER=strict
check "an accepted package covers nothing beneath it" said "forbidden: prim@0.1.0 (T-D-PRIM), reached by work v0.1.0 -> lib v1.0.0 -> lib-sys v1.0.0 -> prim v0.1.0"
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1lib v1.0.0|" "2lib-sys v1.0.0|other" "1tls v1.0.0|" "2lib v1.0.0| (*)"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-d
check "without the feature it is forbidden" said "forbidden: lib@1.0.0 (T-D-LIB), reached by work v0.1.0 -> lib v1.0.0"
check "and so is what builds on it" said "forbidden: tls@1.0.0 (T-D-LIB)"
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1tls v1.0.0|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-d
check "and so is one that doesn't use the crate at all, as on another platform" said "forbidden: tls@1.0.0 (T-D-LIB)"
# Two contexts of lib-sys, one of them without the feature: each package is
# judged where it is.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1lib v1.0.0|fips" "2lib-sys v1.0.0|fips" "1helper v0.1.0|" "2lib v1.0.0|" "3lib-sys v1.0.0|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-d
check "a context without the feature is forbidden, with its own path" \
    said "forbidden: lib@1.0.0 (T-D-LIB), reached by work v0.1.0 -> helper v0.1.0 -> lib v1.0.0"
run tree_forbid.sh PARAM_PRESET=test-d "PARAM_PRESET_WAIVERS=T-D-LIB via helper: build time only"
check "and a via waiver counts only the dependents that break the rule" succeeded
check "listing it" said "waived: lib@1.0.0 (T-D-LIB) via helper: build time only"
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1lib v1.0.0|fips" "2lib-sys v1.0.0|fips" "1ssh-sys v1.0.0|" "2lib-sys v1.0.0|fips (*)"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-d
check "the crate with the feature is still forbidden beneath a package the rule doesn't name" \
    said "forbidden: lib-sys@1.0.0 (T-D-LIB), reached by work v0.1.0 -> ssh-sys v1.0.0 -> lib-sys v1.0.0"
check "alone" said "breaks 1 rule(s) of preset test-d (revision 1, standard tier), with 1 violation(s)."
run tree_forbid.sh PARAM_PRESET=test-d "PARAM_PRESET_WAIVERS=T-D-LIB via lib: x"
check "which a waiver for an accepted dependent doesn't accept" \
    said "    not waived: the waiver for T-D-LIB covers it only via lib, but it is also a direct dependency of ssh-sys."
run tree_forbid.sh PARAM_PRESET=test-d "PARAM_PRESET_WAIVERS=T-D-LIB via ssh-sys: links the module, checked with ldd"
check "and one for that package does" succeeded
# Only the lines that break the rule cover what is beneath them: a waiver of
# one context, or of one dependent, doesn't settle what an accepted one brings
# in, though it is the same package.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1lib v1.0.0|" "2lib-sys v1.0.0|" "2prim v0.1.0|" \
    "1helper v0.1.0|" "2lib v1.0.0|fips" "3lib-sys v1.0.0|fips" "3prim v0.1.0|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-d PARAM_PRESET_TIER=strict "PARAM_PRESET_WAIVERS=T-D-LIB: reviewed"
check "a waived context doesn't cover what is beneath an accepted one" said "forbidden: prim@0.1.0 (T-D-PRIM)"
check "though the waiver accepts the library" said "waived: lib@1.0.0 (T-D-LIB): reviewed"
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1lib v1.0.0|fips" "2lib-sys v1.0.0|fips" "3prim v0.1.0|" \
    "1ssh-sys v1.0.0|" "2lib-sys v1.0.0|fips (*)"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-d PARAM_PRESET_TIER=strict "PARAM_PRESET_WAIVERS=T-D-LIB via ssh-sys: reviewed"
check "and a waived dependent doesn't cover what is beneath an accepted one" said "forbidden: prim@0.1.0 (T-D-PRIM)"
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1tls v1.0.0|" "2lib-sys v1.0.0|" "1lib v1.0.0|fips" "2lib-sys v1.0.0|fips"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-d
check "a finding only beneath a flagged package is covered, though an accepted context is elsewhere" \
    json_is "${CASE}/out/tree-forbid.json" '"\([.violations[].package]) \([.covered[].package])"' '["tls@1.0.0"] ["lib-sys@1.0.0"]'
# Cargo's host and target builds of lib, with the same features: a repeated
# line can be either, so what builds on it is accepted only if both are.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1lib v1.0.0|" "2lib-sys v1.0.0|fips" "1helper v0.1.0|" "2lib v1.0.0|" "3other v0.1.0|" \
    "1tls v1.0.0|" "2lib v1.0.0| (*)"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-d
check "a build without the crate is forbidden" said "forbidden: lib@1.0.0 (T-D-LIB), reached by work v0.1.0 -> helper v0.1.0 -> lib v1.0.0"
check "and so is what may be built on it" said "forbidden: tls@1.0.0 (T-D-LIB)"
check "and the report holds none of the engine's own fields" \
    json_is "${CASE}/out/tree-forbid.json" '[.violations[], .covered[]] | map(has("lines") or has("hidden")) | any' false

# T-D-RAW allows raw-sys beneath raw only.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1raw v1.0.0|" "2raw-sys v1.0.0|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-d
check "a package is accepted beneath one allowed_via names" succeeded
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1raw v1.0.0|" "2raw-sys v1.0.0|" "1direct v1.0.0|" "2raw-sys v1.0.0| (*)"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-d
check "and flagged where another depends on it, naming that path" said "review: raw-sys@1.0.0 (T-D-RAW), reached by work v0.1.0 -> direct v1.0.0 -> raw-sys v1.0.0"
run tree_forbid.sh PARAM_PRESET=test-d "PARAM_PRESET_WAIVERS=T-D-RAW via direct: it only sets a build feature"
check "a via waiver names only the dependents that aren't allowed" succeeded

# T-D-CORE requires core's fips before 2.0, and T-D-LEGACY forbids feat's
# legacy before 1.5.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1core v1.9.0|std" "1core v2.0.0-dev.4|std" "1core v2.1.0|std" "1feat v1.4.0|legacy" "1feat v1.5.0|legacy"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-d
check "a feature required before a version is required there" said "missing: core@1.9.0 without feature fips (T-D-CORE)"
check "not in that version's pre-releases" not_said "core@2.0.0-dev.4"
check "nor after it" not_said "core@2.1.0"
check "a feature forbidden before a version is forbidden there" said "forbidden: feat@1.4.0 with feature legacy (T-D-LEGACY)"
check "and not after it" not_said "feat@1.5.0"
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1core v2.1.0|std"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-d
check "with no crate at those versions, a rule that requires a feature doesn't apply" \
    json_is "${CASE}/out/tree-forbid.json" '.rules[] | select(.id == "T-D-CORE") | .status' not-applicable

begin "tree_forbid: waivers for packages and versions"
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1acme v1.2.0|" "1acme-sys v1.0.0|" "1acme-new v0.1.0|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-b PARAM_JUNIT=true PARAM_RUN_RECORD=true "PARAM_PRESET_WAIVERS=$(printf '%s\n' \
    'T-FORBID-ACME for acme@1.2.0: reviewed at 1.2.0' 'T-FORBID-ACME for acme-s*, acme-x via work: only work uses it' 'T-FORBID-ACME for acme-old: gone')"
check "a waiver for some packages leaves the rule's others failing" failed
check "which it names" said "forbidden: acme-new@0.1.0 (T-FORBID-ACME)"
check "with what the waivers accept" said "    not waived: preset_waivers waives T-FORBID-ACME only for acme-old, acme-s*, acme-x, acme@1.2.0, not acme-new@0.1.0."
check "it lists them" said "  waiver: T-FORBID-ACME for acme-s*, acme-x via work: only work uses it"
check "one for a version accepts it" said "waived: acme@1.2.0 (T-FORBID-ACME) for acme@1.2.0: reviewed at 1.2.0"
check "one with for and via accepts what both name" said "waived: acme-sys@1.0.0 (T-FORBID-ACME) for acme-s*, acme-x via work: only work uses it"
check "and each is used or not by itself" \
    said "WARN: preset_waivers waives T-FORBID-ACME for acme-old, which accepted no violation in any graph this step checked. Remove it, or check its rule and the packages it names."
check "in the report too" json_is "${CASE}/out/tree-forbid.json" '[.waivers[] | "\(.for | join("+"))=\(.used)"] | join(" ")' \
    "acme@1.2.0=true acme-s*+acme-x=true acme-old=false"
check "with why the other isn't waived" json_is "${CASE}/out/tree-forbid.json" '.violations[0].waiver_gap | keys | join(",")' for
check "and the run record" json_is "${CASE}/out/tree-forbid.run-record.json" '[.preset.waivers[] | "\(.for | join("+"))=\(.used)"] | join(" ")' \
    "acme@1.2.0=true acme-s*+acme-x=true acme-old=false"
check "JUnit names the unused one" file_has "${CASE}/out/junit/tree-forbid.xml" 'classname="tree-forbid.unused-waiver" name="T-FORBID-ACME for acme-old"'
run tree_forbid.sh PARAM_PRESET=test-b PARAM_JUNIT=true "PARAM_PRESET_WAIVERS=$(printf '%s\n' \
    'T-FORBID-ACME for acme@1.2.0: reviewed at 1.2.0' 'T-FORBID-ACME for acme-*: test doubles')"
check "waivers that together name every package pass the rule" succeeded
check "and JUnit has each one's reason" file_has "${CASE}/out/junit/tree-forbid.xml" \
    'name="T-FORBID-ACME"><skipped message="waived for acme@1.2.0: reviewed at 1.2.0; waived for acme-*: test doubles"/>'
run tree_forbid.sh PARAM_PRESET=test-b "PARAM_PRESET_WAIVERS=$(printf '%s\n' 'T-FORBID-ACME for acme via other: x' 'T-FORBID-ACME for acme*: y')"
check "a package two waivers name is accepted when either accepts it" succeeded
check "by the one that does" said "waived: acme@1.2.0 (T-FORBID-ACME) for acme*: y"

# A via waiver of a forbidden feature counts the dependents of the contexts
# that have it.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1helper v0.1.0|" "2feat v1.4.0|legacy" "1other v0.1.0|" "2feat v1.4.0|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-d "PARAM_PRESET_WAIVERS=T-D-LEGACY via helper: build time only"
check "a via waiver counts only the dependents of the contexts with a forbidden feature" succeeded
run tree_forbid.sh PARAM_PRESET=test-d "PARAM_PRESET_WAIVERS=T-D-LEGACY via other: x"
check "and needs the one that has it" said "covers it only via other, but it is also a direct dependency of helper."

# T-D-EVIDENCE's waivers name the version their evidence is for.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1mod-sys v1.0.0|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-d PARAM_UNRESOLVED_EVIDENCE=deny "PARAM_PRESET_WAIVERS=T-D-EVIDENCE for mod-sys@1.0.0: certificate 1"
check "evidence for a version is accepted for that version" succeeded
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1mod-sys v1.0.1|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-d PARAM_UNRESOLVED_EVIDENCE=deny PARAM_JUNIT=true "PARAM_PRESET_WAIVERS=T-D-EVIDENCE for mod-sys@1.0.0: certificate 1"
check "and asked for again after an update" failed
check "saying so" said "ERROR: T-D-EVIDENCE needs evidence from outside the graph (mod-sys@1.0.1)"
check "and which version the waiver is for" said "    not waived: preset_waivers waives T-D-EVIDENCE only for mod-sys@1.0.0, not mod-sys@1.0.1."

begin "tree_forbid: the graph a preset checks"
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1serde v1.0.200|std"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=test-c
check "a preset on every target and dev-dependencies warns that it can find code that doesn't ship" \
    said "WARN: The preset checks every target (target: all), dev-dependencies included, so it can find code that doesn't ship."
check "saying how to check a release" said "WARN: For release evidence, run it once per delivered target (such as target: x86_64-unknown-linux-gnu), with edges: no-dev and the release's features."
run tree_forbid.sh PARAM_PRESET=test-c PARAM_TARGET=x86_64-unknown-linux-gnu
check "one target with dev-dependencies warns too" said "WARN: The preset checks target x86_64-unknown-linux-gnu, dev-dependencies included, so it can find code that doesn't ship."
run tree_forbid.sh PARAM_PRESET=test-c PARAM_TARGET=all PARAM_EDGES=no-dev
check "every target without them too" said "WARN: The preset checks every target (target: all), so it can find code that doesn't ship."
run tree_forbid.sh PARAM_PRESET=test-c PARAM_TARGET=x86_64-unknown-linux-gnu PARAM_EDGES=no-dev
check "one target without dev-dependencies doesn't" not_said "WARN: The preset checks"
run tree_forbid.sh PARAM_PRESET=test-c PARAM_TARGET= "PARAM_EDGES=normal,build"
check "nor does the host's target with edges that leave dev out" not_said "WARN: The preset checks"
run tree_forbid.sh PARAM_FORBIDDEN_PACKAGES=acme
check "the parameters alone don't warn" not_said "WARN: The preset checks"

begin "tree_forbid: preset parameters it refuses"
# refuses MESSAGE SETTING...: tree_forbid with preset test-a and SETTINGs
# stops with ERROR: MESSAGE, before cargo tree runs.
refuses() {
    local message=$1
    shift
    tree_case
    tree_graph
    tree_answer '*' graph.txt
    run tree_forbid.sh PARAM_PRESET=test-a "$@"
    check "refuses $*" said "ERROR: ${message}"
    check "before running cargo tree" not_called_with cargo tree
}
refuses "preset must be one of test-a, test-b, test-c, test-d, or empty, not 'nope'." PARAM_PRESET=nope
refuses "preset_tier must be standard or strict, not 'paranoid'." PARAM_PRESET_TIER=paranoid
refuses "unused_waivers must be allow, warn or deny, not 'off'." PARAM_UNUSED_WAIVERS=off
refuses "unresolved_evidence must be warn or deny, not 'allow'." PARAM_UNRESOLVED_EVIDENCE=allow
refuses "preset_tier is strict, but preset is empty." PARAM_PRESET= PARAM_PRESET_TIER=strict
refuses "preset_waivers is set, but preset is empty." PARAM_PRESET= "PARAM_PRESET_WAIVERS=T-FORBID-ACME: x"
refuses "forbidden_packages, forbidden_features and preset are all empty" PARAM_PRESET=
refuses "preset_waivers takes one waiver a line" "PARAM_PRESET_WAIVERS=T-FORBID-ACME acme is fine"
refuses "preset_waivers waives T-NOPE, which is not a rule of any preset." "PARAM_PRESET_WAIVERS=T-NOPE: x"
refuses "preset_waivers waives T-B-ALT, which is not a rule of preset test-a" "PARAM_PRESET_WAIVERS=T-B-ALT: x"
refuses "preset_waivers waives T-STRICT-PROC-MACRO, a strict-tier rule, but preset_tier is standard" "PARAM_PRESET_WAIVERS=T-STRICT-PROC-MACRO: x"
refuses "preset_waivers waives T-FORBID-ACME without a reason." "PARAM_PRESET_WAIVERS=T-FORBID-ACME:   "
refuses "preset_waivers waives T-FORBID-ACME twice." "PARAM_PRESET_WAIVERS=$(printf '%s\n' 'T-FORBID-ACME: one' 'T-FORBID-ACME via work: two')"
refuses "preset_waivers scopes T-REQUIRE-GUARD with via" "PARAM_PRESET_WAIVERS=T-REQUIRE-GUARD via work: x"
refuses "preset_waivers' via takes crate names" "PARAM_PRESET_WAIVERS=T-FORBID-ACME via a/b: x"
refuses "preset_waivers scopes T-REQUIRE-GUARD with for" "PARAM_PRESET_WAIVERS=T-REQUIRE-GUARD for guard: x"
refuses "preset_waivers' for takes crate names, with * and ? as wildcards, or name@version with a full version, such as aws-lc-fips-sys@0.13.11, separated by commas or spaces, not 'acme@1' (in T-FORBID-ACME)." \
    "PARAM_PRESET_WAIVERS=T-FORBID-ACME for acme@1: x"
refuses "preset_waivers' for takes crate names" "PARAM_PRESET_WAIVERS=T-FORBID-ACME for a/b: x"
refuses "preset_waivers names packages without their source: leave out path: (in T-FORBID-ACME)" "PARAM_PRESET_WAIVERS=T-FORBID-ACME for path:acme@1.0.0: x"
refuses "preset_waivers names packages without their source: leave out git: (in T-FORBID-ACME)" "PARAM_PRESET_WAIVERS=T-FORBID-ACME via work, git:acme: x"
refuses "preset_waivers takes one waiver a line" "PARAM_PRESET_WAIVERS=T-FORBID-ACME for: x"
refuses "preset_waivers takes one waiver a line" "PARAM_PRESET_WAIVERS=T-FORBID-ACME of acme: x"
refuses "preset_waivers waives T-FORBID-ACME twice." "PARAM_PRESET_WAIVERS=$(printf '%s\n' 'T-FORBID-ACME for acme: one' 'T-FORBID-ACME: two')"
refuses "preset_waivers waives T-FORBID-ACME twice." "PARAM_PRESET_WAIVERS=$(printf '%s\n' 'T-FORBID-ACME: one' 'T-FORBID-ACME for acme: two')"
refuses "preset_waivers waives T-FORBID-ACME twice for acme." "PARAM_PRESET_WAIVERS=$(printf '%s\n' 'T-FORBID-ACME for acme, acme-sys: one' 'T-FORBID-ACME for acme via work: two')"
refuses "preset_waivers waives T-D-EVIDENCE without a version." PARAM_PRESET=test-d "PARAM_PRESET_WAIVERS=T-D-EVIDENCE: x"
check "saying how to write it" said "  Write it as T-D-EVIDENCE for mod-sys@VERSION: reason, with the version the log shows and your evidence covers."
refuses "preset_waivers waives T-D-EVIDENCE without a version." PARAM_PRESET=test-d "PARAM_PRESET_WAIVERS=T-D-EVIDENCE for mod-sys: x"
refuses "preset_waivers waives T-D-EVIDENCE without a version." PARAM_PRESET=test-d "PARAM_PRESET_WAIVERS=T-D-EVIDENCE for mod-sys@1.0.0, mod-*: x"
refuses "The preset catalog was not loaded" SCRIPT_TREE_PRESETS_JSON=
refuses "The preset catalog was not loaded" "SCRIPT_TREE_PRESETS_JSON={}"
refuses "The shared helpers were not loaded" SCRIPT_TREE_RULES_LIB=

begin "tree_forbid: the orb's FIPS presets"
set_default "SCRIPT_TREE_PRESETS_JSON=${SCRIPT_TREE_PRESETS_JSON}"
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1rustls v0.23.46|aws_lc_rs,ring,std" \
    "2aws-lc-rs v1.19.0|aws-lc-sys,prebuilt-nasm" "3aws-lc-sys v0.47.0|prebuilt-nasm" "2ring v0.17.14|" \
    "1sqlx v0.9.1|default" "2sqlx-core v0.9.1|_tls-rustls-ring-webpki" "3rustls v0.23.46|aws_lc_rs,ring,std (*)"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-aws-lc PARAM_RUN_RECORD=true
check "fips-aws-lc fails rustls with ring and a non-FIPS aws-lc-rs" failed
check "for ring" said "ERROR: FIPS-BACKEND-RING: "
check "with the note for a client above it" said "    note (sqlx, sqlx-core): sqlx's tls-rustls feature means tls-rustls-ring: use tls-rustls-aws-lc-rs instead."
check "for aws-lc-rs without fips" said "missing: aws-lc-rs@1.19.0 without feature fips (FIPS-BUILD-AWS-LC-RS)"
check "and rustls without fips" said "missing: rustls@0.23.46 without feature fips (FIPS-BUILD-RUSTLS)"
check "pointing at the rule reference" said "docs/presets.md"
check "the run record names the catalog the orb ships" json_is "${CASE}/out/tree-forbid.run-record.json" '.preset.catalog_sha256' \
    "$(sha256sum "${SCRIPTS}/lib/tree_presets.json" | awk '{ print $1 }')"
for module in "aws-lc-rs v1.17.4|aws-lc-sys,fips,prebuilt-nasm" "aws-lc-rs v1.19.0|aws-lc-sys,fips,prebuilt-nasm"; do
    tree_case
    fips_sys=$([[ "${module}" == *1.17.4* ]] && echo "aws-lc-fips-sys v0.13.17" || echo "aws-lc-fips-sys v0.14.4")
    tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1rustls v0.23.46|aws-lc-rs,aws_lc_rs,fips,std" \
        "2${module}" "3${fips_sys}|default,fips" "3aws-lc-sys v0.47.0|prebuilt-nasm"
    tree_answer '*' graph.txt
    run tree_forbid.sh PARAM_PRESET=fips-aws-lc PARAM_JUNIT=true
    check "fips-aws-lc passes rustls on aws-lc-rs with fips (${fips_sys})" succeeded
    check "saying so" said "Passed: cargo tree's graph breaks no rule of preset fips-aws-lc (revision "
    check "and asking which module the build links, which the graph can't show" \
        said "evidence: ${fips_sys/ v/@} (FIPS-EVIDENCE-AWS-LC-MODULE)"
    check "with a warning" said "WARN: FIPS-EVIDENCE-AWS-LC-MODULE needs evidence from outside the graph (${fips_sys/ v/@})"
done
run tree_forbid.sh PARAM_PRESET=fips-aws-lc "PARAM_PRESET_WAIVERS=FIPS-EVIDENCE-AWS-LC-MODULE for aws-lc-fips-sys@0.14.4: the release's build log shows the certified module"
check "a waiver records where that evidence is" said "waived: aws-lc-fips-sys@0.14.4 (FIPS-EVIDENCE-AWS-LC-MODULE) for aws-lc-fips-sys@0.14.4: the release's build log shows the certified module"
check "with no warning" not_said "needs evidence"
run tree_forbid.sh PARAM_PRESET=fips-openssl
check "which fips-openssl fails" failed
check "for AWS-LC, once, with the crates beneath it covered" \
    said "covered, only beneath aws-lc-rs@1.19.0: aws-lc-fips-sys@0.14.4 (FIPS-BACKEND-AWS-LC), aws-lc-sys@0.47.0 (FIPS-BACKEND-AWS-LC)"
check "naming the rule" said "ERROR: FIPS-BACKEND-AWS-LC: "
check "an AWS-LC rule's evidence isn't asked for under fips-openssl" not_said "FIPS-EVIDENCE-AWS-LC-MODULE"

tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1openssl v0.10.82|default" "2openssl-sys v0.9.118|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-openssl
check "fips-openssl passes the openssl crate" succeeded
check "asking for the FIPS provider's evidence" said "evidence: openssl-sys@0.9.118 (FIPS-EVIDENCE-OPENSSL-PROVIDER)"
run tree_forbid.sh PARAM_PRESET=fips-aws-lc
check "which fips-aws-lc forbids" said "forbidden: openssl@0.10.82 (FIPS-BACKEND-OPENSSL)"
check "with openssl-sys covered by the same rule" said "covered, only beneath openssl@0.10.82: openssl-sys@0.9.118 (FIPS-BACKEND-OPENSSL)"
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1native-tls v0.2.18|" "2openssl v0.10.82|default" "3openssl-sys v0.9.118|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-aws-lc
check "native-tls's rule covers the OpenSSL beneath it, as its covers says" \
    said "covered, only beneath native-tls@0.2.18: openssl@0.10.82 (FIPS-BACKEND-OPENSSL), openssl-sys@0.9.118 (FIPS-BACKEND-OPENSSL)"
check "reporting native-tls" said "breaks 1 rule(s) of preset fips-aws-lc"

# openssl's aws-lc-fips feature builds it, and native-tls on it, on the
# module fips-aws-lc selects, but not a C library that links OpenSSL itself.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1native-tls v0.2.18|" "2openssl v0.10.83|aws-lc-fips,default" \
    "3openssl-sys v0.9.119|aws-lc-fips" "4aws-lc-fips-sys v0.14.6|default,ssl" "2openssl-sys v0.9.119|aws-lc-fips (*)"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-aws-lc
check "fips-aws-lc passes openssl and native-tls on AWS-LC's FIPS module" succeeded
check "asking for that module's evidence" said "evidence: aws-lc-fips-sys@0.14.6 (FIPS-EVIDENCE-AWS-LC-MODULE)"
run tree_forbid.sh PARAM_PRESET=fips-openssl
check "which fips-openssl forbids" said "forbidden: aws-lc-fips-sys@0.14.6 (FIPS-BACKEND-AWS-LC)"
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1openssl v0.10.83|aws-lc-fips,default" "2openssl-sys v0.9.119|aws-lc-fips" \
    "3aws-lc-fips-sys v0.14.6|default,ssl" "1ssh2 v0.9.6|" "2libssh2-sys v0.3.4|" "3openssl-sys v0.9.119|aws-lc-fips (*)"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-aws-lc
check "a C library beside it still needs a decision" \
    said "forbidden: openssl-sys@0.9.119 (FIPS-BACKEND-OPENSSL), reached by work v0.1.0 -> ssh2 v0.9.6 -> libssh2-sys v0.3.4 -> openssl-sys v0.9.119"

# aws-sigv4 signs with aws-lc-rs's FIPS build with one of its features.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1aws-sigv4 v1.7.1|aws-lc-rs-fips,sign-http" "2aws-lc-rs v1.20.0|fips" "3aws-lc-fips-sys v0.14.6|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-aws-lc
check "fips-aws-lc passes aws-sigv4 on aws-lc-rs's FIPS build" succeeded
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1aws-sigv4 v1.7.1|aws-lc-rs,sign-http" "2aws-lc-rs v1.20.0|fips" "3aws-lc-fips-sys v0.14.6|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-aws-lc
check "and flags it with the feature for the other build" said "review: aws-sigv4@1.7.1 (FIPS-AUTH-AWS-SIGV4)"

# rustls 0.24 has no fips feature: its provider's crate has it.
for features in "fips,std:succeeded" "aws-lc-sys,std:failed"; do
    tree_case
    tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1rustls v0.24.0-dev.4|std" "1rustls-aws-lc-rs v0.24.0-dev.4|${features%:*}" \
        "2aws-lc-rs v1.20.0|fips" "3aws-lc-fips-sys v0.14.6|" "3aws-lc-sys v0.48.0|" "2rustls v0.24.0-dev.4|std (*)"
    tree_answer '*' graph.txt
    run tree_forbid.sh PARAM_PRESET=fips-aws-lc
    check "fips-aws-lc judges rustls 0.24 by rustls-aws-lc-rs's features (${features%:*})" "${features#*:}"
done
check "naming the rule" said "missing: rustls-aws-lc-rs@0.24.0-dev.4 without feature fips (FIPS-BUILD-RUSTLS-AWS-LC-RS)"

# aws-lc-sys, the non-FIPS build, stays beneath aws-lc-rs in a FIPS graph.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1aws-lc-rs v1.20.0|fips" "2aws-lc-fips-sys v0.14.6|" "2aws-lc-sys v0.48.0|" \
    "1mls-rs-crypto-awslc v0.28.2|default,non-fips" "2aws-lc-rs v1.20.0|fips (*)" "2aws-lc-sys v0.48.0| (*)"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-aws-lc
check "fips-aws-lc flags a crate that uses aws-lc-sys itself" \
    said "review: aws-lc-sys@0.48.0 (FIPS-BACKEND-AWS-LC-SYS), reached by work v0.1.0 -> mls-rs-crypto-awslc v0.28.2 -> aws-lc-sys v0.48.0"

# The same crate version from two sources: only the registry copy enables
# private, so what the path copy brings in is no covered finding of it.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1cookie v0.18.1 (${CASE}/work/vendor/cookie)|" "2sha2 v0.11.2|" \
    "1cookie v0.18.1|private"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-aws-lc PARAM_PRESET_TIER=strict "PARAM_PRESET_WAIVERS=FIPS-PROTOCOL-COOKIES: reviewed"
check "a package beneath the copy without the feature isn't covered by the copy with it" \
    said "forbidden: sha2@0.11.2 (FIPS-PRIMITIVE-HASH), reached by work v0.1.0 -> cookie v0.18.1 -> sha2 v0.11.2"
check "so the cookie waiver doesn't pass it" failed

# One package in two feature contexts (resolver 2 builds a build
# dependency apart from the normal one): only the normal cookie enables
# private, so what the build cookie brings in isn't covered by it.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1cookie v0.18.1|private" "1helper v0.1.0|" "2cookie v0.18.1|" "3sha2 v0.11.2|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-aws-lc PARAM_PRESET_TIER=strict "PARAM_PRESET_WAIVERS=FIPS-PROTOCOL-COOKIES: reviewed"
check "a package beneath a context without the feature isn't covered by the context with it" \
    said "forbidden: sha2@0.11.2 (FIPS-PRIMITIVE-HASH), reached by work v0.1.0 -> helper v0.1.0 -> cookie v0.18.1 -> sha2 v0.11.2"
check "so the cookie waiver doesn't pass it" failed
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1cookie v0.18.1|private" "2sha2 v0.11.2|" "1helper v0.1.0|" "2cookie v0.18.1|private (*)"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-aws-lc PARAM_PRESET_TIER=strict "PARAM_PRESET_WAIVERS=FIPS-PROTOCOL-COOKIES: reviewed"
check "while beneath the context with it, it is covered, wherever that context repeats" succeeded
check "listing it" said "covered, only beneath cookie@0.18.1: sha2@0.11.2 (FIPS-PRIMITIVE-HASH)"

# A correct AWS-LC FIPS graph with a provider extension beside it: rustls-ccm
# adds AES-CCM cipher suites from RustCrypto, and a provider taken from git
# counts by its name.
for extra in "rustls-ccm" "rustls-wolfcrypt-provider"; do
    tree_case
    lines=("0work v0.1.0 (${CASE}/work)|default" "1rustls v0.23.46|aws-lc-rs,aws_lc_rs,fips,std" "2aws-lc-rs v1.19.0|aws-lc-sys,fips,prebuilt-nasm"
        "3aws-lc-fips-sys v0.14.4|default,fips")
    if [[ "${extra}" == rustls-ccm ]]; then
        lines+=("1rustls-ccm v0.2.1|" "2aes v0.9.4|" "2ccm v0.6.0|" "2rustls v0.23.46|aws-lc-rs,aws_lc_rs,fips,std (*)")
    else
        lines+=("1rustls-wolfcrypt-provider v0.1.0 (https://github.com/wolfSSL/rustls-wolfcrypt-provider#0123abcd)|"
            "2wolfssl-wolfcrypt v3.0.0 (https://github.com/wolfSSL/wolfssl#89abcdef)|aead" "2rustls v0.23.46|aws-lc-rs,aws_lc_rs,fips,std (*)")
    fi
    tree_output graph.txt "${lines[@]}"
    tree_answer '*' graph.txt
    for tier in standard strict; do
        run tree_forbid.sh PARAM_PRESET=fips-aws-lc "PARAM_PRESET_TIER=${tier}" \
            "PARAM_PRESET_WAIVERS=FIPS-EVIDENCE-AWS-LC-MODULE for aws-lc-fips-sys@0.14.4: the build log shows the certified module" PARAM_UNRESOLVED_EVIDENCE=deny
        check "fips-aws-lc at the ${tier} tier fails a correct FIPS graph with ${extra} beside it" failed
        if [[ "${extra}" == rustls-ccm ]]; then
            check "naming the provider extension" said "forbidden: rustls-ccm@0.2.1 (FIPS-BACKEND-RUSTLS-PROVIDERS)"
            if [[ "${tier}" == strict ]]; then
                check "with its RustCrypto ciphers covered by it" said "covered, only beneath rustls-ccm@0.2.1: aes@0.9.4 (FIPS-PRIMITIVE-SYMMETRIC), ccm@0.6.0 (FIPS-PRIMITIVE-SYMMETRIC)"
            fi
        else
            check "naming the provider from git" said "forbidden: git:rustls-wolfcrypt-provider@0.1.0 (FIPS-BACKEND-RUSTLS-PROVIDERS)"
            check "and the wolfCrypt library beneath it, which no rule above it covers" said "forbidden: git:wolfssl-wolfcrypt@3.0.0 (FIPS-BACKEND-OTHER)"
        fi
    done
done

# Cross-compiling, cargo builds a package for the host (here, beneath the
# cookie build dependency) and for the target as two nodes, with the same
# features but each with its own dependencies: sha2 is only beneath the host
# bridge, so beneath cookie, and the target bridge's edges aren't the host's.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1bridge v1.0.0|" "1cookie v0.18.1|private" "2bridge v1.0.0|" "3sha2 v0.11.2|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-aws-lc PARAM_PRESET_TIER=strict "PARAM_PRESET_WAIVERS=FIPS-PROTOCOL-COOKIES: reviewed"
check "two nodes of one package with the same features keep their own dependencies" succeeded
check "so what only the host one brings in is covered by the package above it" said "covered, only beneath cookie@0.18.1: sha2@0.11.2 (FIPS-PRIMITIVE-HASH)"
# And a repeated node, which cargo prints without its dependencies, has those
# of the node it repeats.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1bridge v1.0.0|" "2sha2 v0.11.2|" "1cookie v0.18.1|private" "2bridge v1.0.0| (*)"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-aws-lc PARAM_PRESET_TIER=strict "PARAM_PRESET_WAIVERS=FIPS-PROTOCOL-COOKIES: reviewed"
check "a repeated node's dependencies are those it repeats: sha2 is reached outside cookie" said "forbidden: sha2@0.11.2 (FIPS-PRIMITIVE-HASH), reached by work v0.1.0 -> bridge v1.0.0 -> sha2 v0.11.2"

# A waived client's rule covers the pure-Rust primitives beneath it, never
# another library: ring beneath russh or mongodb is ring's violation.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1russh v0.65.4|default,ring" "2ring v0.17.14|" "3getrandom v0.2.16|" \
    "2sha2 v0.11.2|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-aws-lc PARAM_PRESET_TIER=strict "PARAM_PRESET_WAIVERS=FIPS-PROTOCOL-SSH: reviewed with the assessor"
check "waiving russh doesn't accept the ring beneath it" failed
check "which is reported as ring's" said "forbidden: ring@0.17.14 (FIPS-BACKEND-RING), reached by work v0.1.0 -> russh v0.65.4 -> ring v0.17.14"
check "while russh's primitives are covered by its waiver" said "covered, only beneath russh@0.65.4: "
check "sha2 among them" said "sha2@0.11.2 (FIPS-PRIMITIVE-HASH)"
check "only ring breaks a rule" said "breaks 1 rule(s) of preset fips-aws-lc"
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1mongodb v3.10.2|default,rustls-tls" "2rustls v0.23.46|aws_lc_rs,fips,ring,std" \
    "3aws-lc-rs v1.19.0|aws-lc-sys,fips" "4aws-lc-fips-sys v0.14.4|default,fips" "3ring v0.17.14|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-aws-lc
check "the mongodb driver needs review" said "review: mongodb@3.10.2 (FIPS-AUTH-MONGODB)"
check "which fails the step until a waiver records it" said "ERROR: FIPS-AUTH-MONGODB (review): "
run tree_forbid.sh PARAM_PRESET=fips-aws-lc "PARAM_PRESET_WAIVERS=$(printf '%s\n' \
    'FIPS-AUTH-MONGODB: X.509 authentication only' 'FIPS-EVIDENCE-AWS-LC-MODULE for aws-lc-fips-sys@0.14.4: the build log')"
check "waiving the mongodb driver doesn't accept the ring beneath it" failed
check "which is reported as ring's" said "forbidden: ring@0.17.14 (FIPS-BACKEND-RING), reached by work v0.1.0 -> mongodb v3.10.2 -> rustls v0.23.46 -> ring v0.17.14"
check "with the driver waived" said "waived: mongodb@3.10.2 (FIPS-AUTH-MONGODB): X.509 authentication only"

# reqsign signs with pure-Rust crates in reqsign-core before 4.0, and since
# then only in the provider its default features add.
for case in "reqsign-core v3.3.4:said:forbidden: reqsign-core@3.3.4 (FIPS-AUTH-REQSIGN)" \
    "reqsign-core v4.0.0:not_said:FIPS-AUTH-REQSIGN" \
    "reqsign-crypto-rustcrypto v1.0.0:said:forbidden: reqsign-crypto-rustcrypto@1.0.0 (FIPS-AUTH-REQSIGN)"; do
    IFS=: read -r crate verb text <<< "${case}"
    tree_case
    tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1reqsign v0.21.0|" "2${crate}|"
    tree_answer '*' graph.txt
    run tree_forbid.sh PARAM_PRESET=fips-aws-lc
    check "fips-aws-lc judges ${crate}" "${verb}" "${text}"
done

# rusty-s3 signs with aws-lc-rs whenever that feature is on.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1rusty-s3 v0.12.0|rustcrypto"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-aws-lc
check "fips-aws-lc flags rusty-s3 on its RustCrypto backend" said "review: rusty-s3@0.12.0 (FIPS-AUTH-CLOUD-SIGNING)"
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1rusty-s3 v0.12.0|aws-lc-rs" "2aws-lc-rs v1.20.0|fips" "3aws-lc-fips-sys v0.14.6|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-aws-lc
check "and passes it on aws-lc-rs" succeeded

# ssh-key only parses keys without its cryptography's features, and beneath
# russh those are russh's own: one protocol's rule covers another's.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1ssh-key v0.7.1|alloc,default,ecdsa,rand_core,sha2,std"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-aws-lc
check "fips-aws-lc passes ssh-key when it only parses keys" succeeded
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1russh v0.66.2|aws-lc-rs" "2ssh-key v0.7.1|ed25519,p256"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-aws-lc
check "russh's rule covers the cryptography of the ssh-key beneath it" \
    said "covered, only beneath russh@0.66.2: ssh-key@0.7.1 with feature ed25519 (FIPS-PROTOCOL-SSH-KEYS), ssh-key@0.7.1 with feature p256 (FIPS-PROTOCOL-SSH-KEYS)"
check "so russh is the one violation" said "breaks 1 rule(s) of preset fips-aws-lc"

# zip's encryption is a default feature most programs never use: only the
# strict tier asks about it, and the decision settles the cipher beneath it.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1zip v9.10.1|aes-crypto,default,deflate" "2aes v0.9.4|" "2hmac v0.13.0|"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-openssl
check "the standard tier passes zip with its default features" succeeded
run tree_forbid.sh PARAM_PRESET=fips-openssl PARAM_PRESET_TIER=strict
check "the strict tier asks about zip's encryption" said "review: zip@9.10.1 with feature aes-crypto (FIPS-FORMAT-ARCHIVES)"
check "not about its cipher as well" said "covered, only beneath zip@9.10.1: aes@0.9.4 (FIPS-PRIMITIVE-SYMMETRIC), hmac@0.13.0 (FIPS-PRIMITIVE-MAC-KDF)"
run tree_forbid.sh PARAM_PRESET=fips-openssl PARAM_PRESET_TIER=strict "PARAM_PRESET_WAIVERS=FIPS-FORMAT-ARCHIVES for zip: the program never handles encrypted archives"
check "which one waiver settles" succeeded

# A hash with an implementation of its own depends on no other hash crate,
# so it needs its own entry; its note says when it is only a build's.
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1ahash v0.8.12|compile-time-rng" "2const-random v0.1.18|" "3const-random-macro v0.1.18 (proc-macro)|" "4tiny-keccak v2.0.2|shake"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_PRESET=fips-aws-lc PARAM_PRESET_TIER=strict
check "the strict tier forbids tiny-keccak" said "forbidden: tiny-keccak@2.0.2 (FIPS-PRIMITIVE-HASH)"
check "noting what const-random-macro uses it for" said "note (const-random-macro): "
check "and no error for it" not_said "ERROR: FIPS-AUTH-MONGODB"

begin "tree_forbid: FIPS provider edges, bindings and library families"
tree_case
tree_answer '*' graph.txt
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1rustls v0.24.0-dev.4|std"
run tree_forbid.sh PARAM_PRESET=fips-aws-lc
check "rustls 0.24 needs its provider" failed
check "names the missing provider" said "missing: rustls-aws-lc-rs (FIPS-BUILD-RUSTLS-AWS-LC-PROVIDER)"
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1rustls v0.24.0-dev.4|std" \
    "1rustls-openssl v0.4.2|" "2rustls v0.23.49|tls12"
run tree_forbid.sh PARAM_PRESET=fips-openssl
check "an OpenSSL provider for another rustls version is insufficient" failed
check "only the unmatched rustls is flagged" json_is "${CASE}/out/tree-forbid.json" '[.violations[].package] | join(" ")' "rustls@0.24.0-dev.4"
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1rustls v0.23.49|std" \
    "1rustls-openssl v0.4.2|" "2rustls v0.23.49|tls12"
run tree_forbid.sh PARAM_PRESET=fips-openssl
check "a provider for a different feature context does not count" failed
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1rustls v0.23.49|std" \
    "1rustls-openssl v0.4.2|" "2rustls v0.23.49|std (*)"
run tree_forbid.sh PARAM_PRESET=fips-openssl
check "a provider edge to a repeated rustls counts" succeeded
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1aws-lc-rs v1.20.0|aws-lc-sys,fips,non-fips"
run tree_forbid.sh PARAM_PRESET=fips-aws-lc
check "explicit non-fips conflicts with the required fips feature" failed
check "reports the conflict" said "FIPS-BUILD-AWS-LC-NON-FIPS"
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1ossl-sys v1.5.5|dynamic"
run tree_forbid.sh PARAM_PRESET=fips-openssl PARAM_UNRESOLVED_EVIDENCE=deny
check "direct ossl-sys needs evidence" failed
check "identifies the binding" said "evidence: ossl-sys@1.5.5 (FIPS-EVIDENCE-OPENSSL-PROVIDER)"
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1mundane v0.5.0|" "1crypto2 v0.1.2|" "1cryptography-rs v0.9.1|"
run tree_forbid.sh PARAM_PRESET=fips-aws-lc
check "bundled BoringSSL and independent libraries count without -sys crates" json_is "${CASE}/out/tree-forbid.json" \
    '[.violations[].package] | sort | join(" ")' "crypto2@0.1.2 cryptography-rs@0.9.1 mundane@0.5.0"
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1password-hash v0.6.1|" "1pqcrypto-traits v0.3.5|" "1rscrypto v0.16.1|default,std"
run tree_forbid.sh PARAM_PRESET=fips-openssl PARAM_PRESET_TIER=strict PARAM_EDGES=normal PARAM_JUNIT=true
check "traits and an inactive crypto feature do not count as implementations" succeeded
check "normal alone omits build edges" said "WARN: The selected edges omit part of the build."
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|default" "1pqcrypto-kyber v0.8.1|" "1bitcoin_hashes v1.2.0|" "1rscrypto v0.16.1|sha2"
run tree_forbid.sh PARAM_PRESET=fips-openssl PARAM_PRESET_TIER=strict PARAM_JUNIT=true
check "implementations still count" json_is "${CASE}/out/tree-forbid.json" '[.violations[].package] | sort | join(" ")' \
    "bitcoin_hashes@1.2.0 pqcrypto-kyber@0.8.1 rscrypto@0.16.1"
: > "${CASE}/tree.map"
tree_answer '*' graph.txt 101
run tree_forbid.sh PARAM_PRESET=fips-openssl PARAM_JUNIT=true PARAM_RUN_RECORD=true
check "an unsuccessful rerun fails" failed
check "without stale JSON" absent "${CASE}/out/tree-forbid.json"
check "or a stale JUnit result" absent "${CASE}/out/junit/tree-forbid.xml"
check "the error record identifies the preset" json_is "${CASE}/out/tree-forbid.run-record.json" '.preset.name' fips-openssl

DEFAULTS=("${TREE_DEFAULTS[@]}" PARAM_REPORT_NAME=tree-expect PARAM_INVERT= PARAM_DEPTH=1 PARAM_EXPECTED= PARAM_IF_ABSENT=fail)

begin "tree_expect"
tree_case
tree_graph
tree_output paste.txt "0paste v1.0.15 (proc-macro)|" "1utoipa-axum v0.2.0|" "1serde v1.0.200|default (*)"
tree_answer '* -i paste *' paste.txt
tree_answer '*' graph.txt
printf '%s\n' "0work v0.1.0 (${CASE}/work)|default" "1paste v1.0.15 (proc-macro)|" | tr '|' '\t' >> "${CASE}/graph.txt"
run tree_expect.sh PARAM_INVERT=paste "PARAM_EXPECTED=paste@1.0.15, utoipa-axum@0.2.0 serde@1.0.200" PARAM_EXCEPTION=RUSTSEC-2024-0436 \
    PARAM_RUN_RECORD=true PARAM_JUNIT=true
check "passes when the inverted tree is exactly the expected set, in any order" succeeded
check "reading whether the subject is there from the full graph" called cargo tree --target all --locked --prefix depth --format $'{p}\t{f}' --color never
check "then the tree around it, down to depth, without deduplication, which can hide a package within depth" \
    called cargo tree --target all --locked -i paste --depth 1 --no-dedupe --prefix depth --format $'{p}\t{f}' --color never
check "saying so" said "Passed: cargo tree's graph around paste is the expected one."
check "keeping both graphs" exists "${CASE}/out/tree-expect.graph.txt"
check "the report lists the nodes" json_is "${CASE}/out/tree-expect.json" '[.nodes[].key] | join(" ")' "paste@1.0.15 serde@1.0.200 utoipa-axum@0.2.0"
check "the run record names the call that decided" json_is "${CASE}/out/tree-expect.run-record.json" '.arguments[4:8] | join(" ")' "-i paste --depth 1"
check "and the exceptions" json_is "${CASE}/out/tree-expect.run-record.json" '.exceptions[0]' RUSTSEC-2024-0436
tree_case
tree_graph
printf '%s\n' "0work v0.1.0 (${CASE}/work)|default" "1paste v1.0.15 (proc-macro)|" | tr '|' '\t' >> "${CASE}/graph.txt"
tree_output paste.txt "0paste v1.0.15 (proc-macro)|" "1utoipa-axum v0.2.0|" "1new-consumer v0.3.0|"
tree_answer '* -i paste@1.0.15 *' paste.txt
tree_answer '*' graph.txt
run tree_expect.sh PARAM_INVERT=paste@1.0.15 "PARAM_EXPECTED=paste@1.0.15 utoipa-axum@0.2.0 path:gone@0.1.0" PARAM_JUNIT=true
check "a new dependent, and one that's gone, fail the step" failed
check "listing them" said "  missing: path:gone@0.1.0"
check "both kinds" said "  unexpected: new-consumer@0.3.0"
check "saying how many" said "ERROR: cargo tree's graph around paste@1.0.15 is not the expected one: 1 missing, 1 unexpected."
check "in the report" json_is "${CASE}/out/tree-expect.json" '"\(.missing | join(",")) \(.unexpected | join(","))"' "path:gone@0.1.0 new-consumer@0.3.0"
check "and JUnit" file_has "${CASE}/out/junit/tree-expect.xml" '<failure message="missing: path:gone@0.1.0; unexpected: new-consumer@0.3.0">'
for absent in fail pass; do
    tree_case
    tree_graph
    tree_answer '* -i paste *' "" 101
    tree_answer '*' graph.txt
    run tree_expect.sh PARAM_INVERT=paste "PARAM_EXPECTED=paste@1.0.15" "PARAM_IF_ABSENT=${absent}" PARAM_RUN_RECORD=true PARAM_REPORT_ONLY=true
    check "a subject not in the full graph, with if_absent ${absent}, is read from that graph, not from cargo tree -i's error" \
        not_called_with cargo tree -i paste
    check "and the report says absent" json_is "${CASE}/out/tree-expect.json" '"\(.present) \(.verdict)"' "false $([[ "${absent}" == fail ]] && echo failed || echo passed)"
    check "the run record too" json_is "${CASE}/out/tree-expect.run-record.json" '"\(.outcome) \(.counts.absent)"' \
        "$([[ "${absent}" == fail ]] && echo findings-reported || echo passed) 1"
done
check "if_absent pass says so" said "Passed: paste is not in the graph, which if_absent: pass accepts."
tree_case
tree_graph
tree_answer '*' graph.txt
run tree_expect.sh PARAM_INVERT=paste "PARAM_EXPECTED=paste@1.0.15"
check "if_absent fail fails when the edge disappears" failed
check "saying so" said "ERROR: cargo tree's graph around paste is not the expected one: paste is not in the graph."
tree_case
tree_graph
tree_output webpki.txt "0webpki-roots v0.26.11|" "1webpki-roots v1.0.10|"
printf '%s\n' "0other v0.1.0 (${CASE}/work)|" "1webpki-roots v0.26.11|" | tr '|' '\t' > "${CASE}/workspace.txt"
tree_answer '* -p webpki-roots@0.26.11 *' webpki.txt
tree_answer '* --workspace *' workspace.txt
run tree_expect.sh PARAM_PACKAGE=webpki-roots@0.26.11 PARAM_EDGES=normal "PARAM_EXPECTED=webpki-roots@0.26.11 webpki-roots@1.0.10"
check "a workspace graph that starts at a package outside the workspace fails" failed
check "saying so" said "ERROR: cargo tree's graph starts at other v0.1.0, which is not a member of the workspace."
tree_case
tree_output webpki.txt "0webpki-roots v0.26.11|" "1webpki-roots v1.0.10|"
printf '%s\n' "0work v0.1.0 (${CASE}/work)|" "1webpki-roots v0.26.11|" | tr '|' '\t' > "${CASE}/workspace.txt"
tree_answer '* -p webpki-roots@0.26.11 *' webpki.txt
tree_answer '* --workspace *' workspace.txt
run tree_expect.sh PARAM_PACKAGE=webpki-roots@0.26.11 PARAM_EDGES=normal "PARAM_EXPECTED=webpki-roots@0.26.11 webpki-roots@1.0.10"
check "runs forward from package" succeeded
check "finding the package in the workspace's graph first" called_with cargo tree --workspace --edges normal
check "then reading its tree" called_with cargo tree -p webpki-roots@0.26.11 --edges normal --depth 1

begin "tree_expect: {root} and several manifests"
tree_case
mkdir -p "${CASE}/work/fuzz/a" "${CASE}/work/fuzz/b"
for m in a b; do
    echo "[package]" > "${CASE}/work/fuzz/${m}/Cargo.toml"
    echo "# lockfile" > "${CASE}/work/fuzz/${m}/Cargo.lock"
    tree_output "graph-${m}.txt" "0${m} v0.1.0 (${CASE}/work/fuzz/${m})|" "1libfuzzer-sys v0.4.13|"
    tree_output "inverted-${m}.txt" "0libfuzzer-sys v0.4.13|" "1${m} v0.1.0 (${CASE}/work/fuzz/${m})|"
    tree_answer "* --manifest-path fuzz/${m}/Cargo.toml * -i libfuzzer-sys *" "inverted-${m}.txt"
    tree_answer "* --manifest-path fuzz/${m}/Cargo.toml *" "graph-${m}.txt"
done
run tree_expect.sh "PARAM_MANIFEST_PATHS=fuzz/*/Cargo.toml" PARAM_INVERT=libfuzzer-sys "PARAM_EXPECTED=libfuzzer-sys@0.4.13 {root}" \
    PARAM_JUNIT=true PARAM_RUN_RECORD=true
check "{root} is each manifest's own package" succeeded
check "resolved per manifest" json_is "${CASE}/out/tree-expect-fuzz-b.json" '.expected | join(" ")' "libfuzzer-sys@0.4.13 path:b@0.1.0"
check "an index lists them" json_is "${CASE}/out/tree-expect.json" '[.selections[] | "\(.slug) \(.verdict)"] | join(", ")' "fuzz-a passed, fuzz-b passed"
check "JUnit has a suite each" file_has "${CASE}/out/junit/tree-expect.xml" '<testsuite name="tree-expect-fuzz-a"'
check "the run record lists every lockfile" json_is "${CASE}/out/tree-expect.run-record.json" '[.inputs[] | select(.role == "lockfile")] | length' 2
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|" "1x v1.0.0|" "" "0tool v0.1.0 (${CASE}/work/tool)|" "1x v1.0.0|"
tree_output inverted.txt "0x v1.0.0|" "1work v0.1.0 (${CASE}/work)|" "1tool v0.1.0 (${CASE}/work/tool)|"
tree_answer '* -i x *' inverted.txt
tree_answer '*' graph.txt
mkdir -p "${CASE}/work/tool"
run tree_expect.sh PARAM_WORKSPACE=true PARAM_INVERT=x "PARAM_EXPECTED=x@1.0.0 {root}" "STUB_MEMBERS=. tool"
check "{root} with a workspace's several roots fails" failed
check "saying why" said "{root} needs a selection with one root package"
tree_case
tree_output graph.txt "0work v0.1.0 (${CASE}/work)|" "1x v1.0.0|" "" "0tool v0.1.0 (${CASE}/work/tool)|"
tree_answer '*' graph.txt
mkdir -p "${CASE}/work/tool" "${CASE}/work/other"
run tree_expect.sh PARAM_WORKSPACE=true PARAM_INVERT=x "PARAM_EXPECTED=x@1.0.0" "STUB_MEMBERS=. tool other"
check "a workspace graph that leaves out a member fails" failed
check "naming it" said "it leaves out other@0.1.0"
for bad in "PARAM_EXPECTED=" "PARAM_EXPECTED=paste" "PARAM_EXPECTED=crates:x@1.0.0" "PARAM_DEPTH=one" "PARAM_IF_ABSENT=maybe" "PARAM_INVERT=a@b@c"; do
    tree_case
    run tree_expect.sh PARAM_INVERT=x PARAM_EXPECTED=x@1.0.0 "${bad}"
    check "refuses ${bad#PARAM_}" failed
    check "before running cargo tree" not_called_with cargo tree
done
tree_case
run tree_expect.sh PARAM_INVERT=x PARAM_EXPECTED=x@1.0.0 "PATH=$(path_without cargo)"
check "needs cargo" failed
check "saying so" said "ERROR: cargo is not on the PATH"

# Linux refuses to start a program with any one argument (or environment
# string) over 128 KiB: exit 126, "Argument list too long". A graph of some
# 700 packages passed that as one jq argument, so the step failed before it
# decided anything.
begin "tree_forbid and tree_expect: a graph over 128 KiB"
ARG_LIMIT=131072
# big_graph NAME ROOT COUNT PAD FEATURES: writes CASE/NAME, a tree from ROOT
# (a line without its depth) to COUNT packages p<n><PAD> v1.0.0 at depth 1,
# each with FEATURES features of 24 characters, and a hub v1.0.0 below the
# first of them.
big_graph() {
    awk -v root="$2" -v count="$3" -v pad="$4" -v features="$5" 'BEGIN {
        list = ""
        for (f = 1; f <= features; f++) list = list (f > 1 ? "," : "") sprintf("feature-%016d", f)
        print "0" root
        for (i = 1; i <= count; i++) {
            printf "1p%04d%s v1.0.0\t%s\n", i, pad, list
            if (i == 1) print "2hub v1.0.0\t"
        }
    }' > "${CASE}/$1"
}
# big_inverted NAME COUNT PAD: writes CASE/NAME, the tree inverted from hub,
# with the same COUNT packages as its dependents.
big_inverted() {
    awk -v count="$2" -v pad="$3" 'BEGIN {
        print "0hub v1.0.0\t"
        for (i = 1; i <= count; i++) printf "1p%04d%s v1.0.0\t\n", i, pad
    }' > "${CASE}/$1"
}
# json_size FILE FILTER: the size, in bytes, of FILTER's compact output.
json_size() { jq -c "$2" "$1" | wc -c; }
# Names of 80 characters, so the node list, the violations and the list of
# unexpected packages each pass the limit on their own.
LONG=$(printf -- '-%079d' 0)
DEFAULTS=("${TREE_DEFAULTS[@]}" PARAM_REPORT_NAME=tree-forbid PARAM_FORBIDDEN_PACKAGES= PARAM_FORBIDDEN_FEATURES=
    PARAM_ONLY_IF_REACHABLE= PARAM_ONLY_IF_REACHABLE_FROM= PARAM_PRESET= PARAM_PRESET_TIER=standard PARAM_PRESET_WAIVERS=
    PARAM_UNUSED_WAIVERS=warn PARAM_UNRESOLVED_EVIDENCE=warn)
tree_case
big_graph graph.txt "work v0.1.0 (${CASE}/work)"$'\tdefault' 2000 "${LONG}" 4
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_FORBIDDEN_PACKAGES=nothing-like-it PARAM_JUNIT=true PARAM_RUN_RECORD=true
check "tree_forbid passes a graph whose node list is over 128 KiB (exit ${RC})" test "${RC}" -eq 0
check "without running into the limit" not_said "Argument list too long"
check "its report lists every package" json_is "${CASE}/out/tree-forbid.json" '.nodes | length' 2002
check "a list over the limit" test "$(json_size "${CASE}/out/tree-forbid.json" .nodes)" -gt "${ARG_LIMIT}"
check "and the run record says passed" json_is "${CASE}/out/tree-forbid.run-record.json" '"\(.outcome) \(.counts.nodes)"' "passed 2002"
tree_case
big_graph graph.txt "work v0.1.0 (${CASE}/work)"$'\tdefault' 2000 "${LONG}" 4
tree_answer '*' graph.txt
run tree_forbid.sh "PARAM_FORBIDDEN_PACKAGES=p*" "PARAM_FORBIDDEN_FEATURES=p*:feature-*1" PARAM_JUNIT=true PARAM_RUN_RECORD=true
check "and fails one with a forbidden package in it (exit ${RC})" test "${RC}" -eq 1
check "saying how many" said "ERROR: cargo tree's graph holds 4000 forbidden packages or features."
check "its report lists every violation" json_is "${CASE}/out/tree-forbid.json" '.violations | length' 4000
check "a list over the limit" test "$(json_size "${CASE}/out/tree-forbid.json" .violations)" -gt "${ARG_LIMIT}"
check "JUnit has the failing cases, whose paths are over the limit too" \
    test "$(grep -c '<failure' "${CASE}/out/junit/tree-forbid.xml")" -eq 2 -a "$(wc -c < "${CASE}/out/junit/tree-forbid.xml")" -gt "${ARG_LIMIT}"
check "and the run record says findings" json_is "${CASE}/out/tree-forbid.run-record.json" '"\(.outcome) \(.counts.violations)"' "findings 4000"
tree_case
big_graph graph.txt "work v0.1.0 (${CASE}/work)"$'\tdefault' 2000 "${LONG}" 4
tree_answer '*' graph.txt
run tree_forbid.sh "PARAM_FORBIDDEN_PACKAGES=p*" PARAM_REPORT_ONLY=true PARAM_ONLY_IF_REACHABLE=hub
check "with report_only and only_if_reachable, it reports them and passes (exit ${RC})" test "${RC}" -eq 0
check "saying so" said "WARN: report_only is true, so this step passes."

DEFAULTS=("${TREE_DEFAULTS[@]}" PARAM_REPORT_NAME=tree-expect PARAM_INVERT= PARAM_DEPTH=1 PARAM_EXPECTED= PARAM_IF_ABSENT=fail)
tree_case
big_graph graph.txt "work v0.1.0 (${CASE}/work)"$'\tdefault' 2000 "${LONG}" 4
big_inverted inverted.txt 2000 "${LONG}"
tree_answer '* -i hub *' inverted.txt
tree_answer '*' graph.txt
run tree_expect.sh PARAM_INVERT=hub PARAM_EXPECTED=hub@1.0.0 PARAM_JUNIT=true PARAM_RUN_RECORD=true
check "tree_expect fails an inverted tree of 2000 unexpected dependents (exit ${RC})" test "${RC}" -eq 1
check "saying how many" said "ERROR: cargo tree's graph around hub is not the expected one: 2000 unexpected."
check "its report lists them" json_is "${CASE}/out/tree-expect.json" '.unexpected | length' 2000
check "a list over the limit" test "$(json_size "${CASE}/out/tree-expect.json" .unexpected)" -gt "${ARG_LIMIT}"
check "JUnit's message names them all" test "$(wc -c < "${CASE}/out/junit/tree-expect.xml")" -gt "${ARG_LIMIT}"
check "and the run record says findings" json_is "${CASE}/out/tree-expect.run-record.json" '"\(.outcome) \(.counts.unexpected)"' "findings 2000"
# Short names, so expected can list every package within an environment
# variable's own limit, and 40 features each, so the node list is still over
# it.
tree_case
big_graph graph.txt "work v0.1.0 (${CASE}/work)"$'\tdefault' 1500 "" 40
tree_answer '* -p work *' graph.txt
tree_answer '* --workspace *' graph.txt
EXPECTED=$(printf 'p%04d@1.0.0 ' $(seq 1 1500))
run tree_expect.sh PARAM_PACKAGE=work PARAM_DEPTH=2 "PARAM_EXPECTED={root} hub@1.0.0 ${EXPECTED}" PARAM_JUNIT=true PARAM_RUN_RECORD=true
check "and passes a forward tree that is exactly the expected one (exit ${RC})" test "${RC}" -eq 0
check "saying so" said "Passed: cargo tree's graph around work is the expected one."
check "its report lists every package" json_is "${CASE}/out/tree-expect.json" '"\(.nodes | length) \(.expected | length)"' "1502 1502"
check "a list over the limit" test "$(json_size "${CASE}/out/tree-expect.json" .nodes)" -gt "${ARG_LIMIT}"
check "and the run record says passed" json_is "${CASE}/out/tree-expect.run-record.json" .outcome passed

# The run record's inputs and reports grow with the workspace: 600 members,
# with long paths, make a list of inputs over the limit.
DEFAULTS=("${TREE_DEFAULTS[@]}" PARAM_REPORT_NAME=tree-forbid PARAM_FORBIDDEN_PACKAGES= PARAM_FORBIDDEN_FEATURES=
    PARAM_ONLY_IF_REACHABLE= PARAM_ONLY_IF_REACHABLE_FROM= PARAM_PRESET= PARAM_PRESET_TIER=standard PARAM_PRESET_WAIVERS=
    PARAM_UNUSED_WAIVERS=warn PARAM_UNRESOLVED_EVIDENCE=warn)
tree_case
MEMBERS=""
for ((i = 1; i <= 600; i++)); do
    dir=$(printf 'members/member-%04d%s' "${i}" "${LONG}")
    mkdir -p "${CASE}/work/${dir}"
    echo "[package]" > "${CASE}/work/${dir}/Cargo.toml"
    MEMBERS+=" ${dir}"
done
{
    printf '0work v0.1.0 (%s)\t\n' "${CASE}/work"
    printf '1hub v1.0.0\t\n'
} > "${CASE}/graph.txt"
tree_answer '*' graph.txt
run tree_forbid.sh PARAM_FORBIDDEN_PACKAGES=nothing-like-it PARAM_RUN_RECORD=true "STUB_MEMBERS=.${MEMBERS}"
check "a workspace of 600 members passes (exit ${RC})" test "${RC}" -eq 0
check "with its run record written, which is only a warning when jq can't start" \
    exists "${CASE}/out/tree-forbid.run-record.json"
check "listing every manifest" json_is "${CASE}/out/tree-forbid.run-record.json" '[.inputs[] | select(.role == "manifest")] | length' 601
check "a list over the limit" test "$(json_size "${CASE}/out/tree-forbid.run-record.json" .inputs)" -gt "${ARG_LIMIT}"

# --- the helpers
begin "helpers"
LIB_TEST() {
    OUTPUT=$(PATH="${STUBS}:${PATH}" bash -c 'set -euo pipefail; eval "${SCRIPT_RUST_SECURITY_LIB}"; '"$1" 2>&1)
    RC=$?
}
# rs_db_files_match, against databases holding things git status wouldn't
# open, under a timeout, since opening a FIFO or /dev/zero never returns.
db_match() {
    # shellcheck disable=SC2016 # expanded by the helper's shell
    OUTPUT=$(timeout 30 bash -c 'eval "${SCRIPT_RUST_SECURITY_LIB}"; rs_db_files_match "$1"' _ "$1" 2>&1)
    RC=$?
}
new_case
for kind in fifo devzero; do
    make_db "${CASE}/${kind}" 1
    if [[ "${kind}" == fifo ]]; then
        mkfifo "${CASE}/${kind}/crates/smallvec/pipe"
    else
        ln -s /dev/zero "${CASE}/${kind}/crates/smallvec/zero"
    fi
    db_match "${CASE}/${kind}"
    check "rs_db_files_match doesn't open an untracked ${kind} (exit ${RC})" succeeded
    check "and says the files differ" said false
done
make_db "${CASE}/linked" 1
ln -s RUSTSEC-2021-0003.md "${CASE}/linked/crates/smallvec/latest.md"
"${REAL_GIT}" -C "${CASE}/linked" add -A && "${REAL_GIT}" -C "${CASE}/linked" -c user.name=t -c user.email=t@example.test commit -q -m link
db_match "${CASE}/linked"
check "a committed symbolic link matches its commit, hashed as a link" said true
ln -sfn /etc/hostname "${CASE}/linked/crates/smallvec/latest.md"
db_match "${CASE}/linked"
check "and one pointed elsewhere doesn't" said false
for target in /etc/hostname /etc ../../.git/config; do
    rm -rf "${CASE}/outward"
    make_db "${CASE}/outward" 1
    ln -s "${target}" "${CASE}/outward/crates/smallvec/outward.md"
    "${REAL_GIT}" -C "${CASE}/outward" add -A && "${REAL_GIT}" -C "${CASE}/outward" -c user.name=t -c user.email=t@example.test commit -q -m outward
    db_match "${CASE}/outward"
    check "a committed link to ${target}, whose contents no commit holds, is a difference" said false
done
# shellcheck disable=SC2016 # expanded by the helpers
LIB_TEST 'rs_list features "a, b,,c  \${X}"; printf "<%s>" "${RS_LIST[@]}"' X=d
check "rs_list splits on commas and spaces" said "<a><b><c>"
# shellcheck disable=SC2016 # expanded by the helpers
OUTPUT=$(X=d PATH="${STUBS}:${PATH}" bash -c 'set -euo pipefail; eval "${SCRIPT_RUST_SECURITY_LIB}"; rs_list features "a \${X}"; printf "<%s>" "${RS_LIST[@]}"' 2>&1)
check "and expands variables" said "<a><d>"
# shellcheck disable=SC2016 # expanded by the helpers' shell
LIB_TEST 'rs_list features "$(printf "a\nb")"'
check "rs_list refuses newlines" failed
LIB_TEST 'rs_output relative/dir name'
check "rs_output refuses a relative output_dir" failed
LIB_TEST "rs_output ${WORK}/o '../x'"
check "rs_output refuses a report_name that is a path" failed
LIB_TEST "rs_output ${WORK}/o 'café'"
check "and one with a letter outside ASCII, in any locale" failed
LIB_TEST 'rs_env_var_name digest_env_var café'
check "rs_env_var_name refuses a name with a letter outside ASCII, in any locale" said "ERROR: digest_env_var must name an environment variable"
LIB_TEST "rs_output ${WORK}/o/ name; echo \"\${RS_BASE}\""
check "rs_output drops a trailing slash" said "${WORK}/o/name"
# shellcheck disable=SC2016 # expanded by the helper
LIB_TEST 'X=/x; unset NOPE; for p in "~/a" "\$X/b" "\${X}c" "\${NOPE:-/d}/e" "\$CARGO_HOME/f" "\${CARGO_HOME}"; do printf "<%s>" "$(HOME=/h; unset CARGO_HOME; rs_expand_path "$p")"; done'
check "rs_expand_path expands db-path as cargo-deny does" said "</h/a></x/b></xc></d/e></h/.cargo/f></h/.cargo>"
# shellcheck disable=SC2016 # expanded by the helper
LIB_TEST 'unset NOPE; rs_expand_path "\$NOPE/x" || echo unset-fails; rs_expand_path "\${bad-name}" || echo malformed-fails; rs_expand_path "\${X" || echo unbalanced-fails'
check "and fails where cargo-deny fails" said "unset-fails"
check "on malformed and unbalanced references too" said "malformed-fails"
check "and unbalanced braces" said "unbalanced-fails"
# shellcheck disable=SC2016 # expanded by the helper
LIB_TEST 'for u in "HTTPS://Mirror.Example:0443" "https://mirror.example:08080/db" "https://mirror.example:0/db/"; do printf "<%s>" "$(rs_url_key "$u")"; done'
check "rs_url_key normalizes URLs as cargo-deny names databases" said "<https://mirror.example/><https://mirror.example:8080/db><https://mirror.example:0/db/>"
LIB_TEST 'rs_bool sarif yes'
check "rs_bool refuses anything but true and false" said "ERROR: sarif must be true or false, not 'yes'."
LIB_TEST "rs_words extra_args '--a \"b c\" '\\''d'\\'''; printf '<%s>' \"\${RS_WORDS[@]}\""
check "rs_words splits like the shell, without expanding" said "<--a><b c><d>"
# shellcheck disable=SC2016 # passed to the helpers as text
LIB_TEST 'rs_words extra_args "--a \$(id)"'
check "rs_words refuses \$(...)" said "has a \$(...) or backtick outside quotes"
LIB_TEST "rs_junit ${WORK}/j/empty.xml suite '[]'"
check "rs_junit writes a passing case when there are no findings" file_has "${WORK}/j/empty.xml" 'tests="1" failures="0" skipped="0"'
check "a well-formed one" python3 -c 'import sys, xml.dom.minidom; xml.dom.minidom.parse(sys.argv[1])' "${WORK}/j/empty.xml"
LIB_TEST "rs_junit ${WORK}/j/odd.xml 'a\"b' '[{\"classname\":\"c\",\"name\":\"<&>\\\"'\\''\",\"status\":\"failed\",\"message\":\"m\",\"detail\":\"x]]>y\"}]'"
check "and escapes what XML needs escaped" python3 -c 'import sys, xml.dom.minidom; d = xml.dom.minidom.parse(sys.argv[1]); assert d.getElementsByTagName("testcase")[0].getAttribute("name") == "<&>\"'"'"'"' "${WORK}/j/odd.xml"

begin "run records follow schemas/run-record.v1.json"
mapfile -t RECORDS < <(find "${WORK}" -name '*.run-record.json' | sort)
check "the tests wrote run records for every command" test "$(for f in "${RECORDS[@]}"; do jq -r .command "${f}"; done | sort -u | tr '\n' ' ')" \
    = "audit audit_bin deny licenses sbom tree_expect tree_forbid verify_auditable vet "
OUTPUT=$(python3 -I - "${ROOT}/schemas/run-record.v1.json" "${RECORDS[@]}" 2>&1 << 'PY'
import json, sys
try:
    import jsonschema
except ImportError:
    sys.exit("jsonschema is not installed: pip install jsonschema")
schema = json.load(open(sys.argv[1]))
jsonschema.Draft202012Validator.check_schema(schema)
validator = jsonschema.Draft202012Validator(schema)
bad = 0
for path in sys.argv[2:]:
    for error in validator.iter_errors(json.load(open(path))):
        bad += 1
        print(f"{path}: {'/'.join(map(str, error.absolute_path))}: {error.message}")
sys.exit(1 if bad else 0)
PY
)
RC=$?
check "all ${#RECORDS[@]} of them" succeeded

echo
if [[ "${FAILURES}" -gt 0 ]]; then
    echo "${FAILURES} check(s) failed"
    exit 1
fi
echo "ok: every check passed"
