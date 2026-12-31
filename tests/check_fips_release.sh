#!/usr/bin/env bash
# Run after the graph job has populated Cargo's cache for tests/fixtures/crypto.
# To populate it locally, run cargo fetch --locked --manifest-path tests/fixtures/crypto/Cargo.toml.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "${ROOT}"
guard="${ROOT}/scripts/verify_fips_release.py"
dir=$(mktemp -d)
trap 'rm -rf "${dir}"' EXIT
fixture=tests/fixtures/crypto
package=rso-crypto-fixture
target=x86_64-unknown-linux-gnu
catalog=$(sha256sum src/scripts/lib/tree_presets.json | cut -d ' ' -f1)
echo "Test fixture only. No attestation." > "${dir}/evidence"
echo "Other evidence." > "${dir}/different"
sha=$(sha256sum "${dir}/evidence" | cut -d ' ' -f1)

reject() {
    local message=$1
    shift
    if python3 -I "${guard}" "$@" > "${dir}/failure.log" 2>&1 || ! grep -Fq "Release check failed: ${message}" "${dir}/failure.log"; then
        echo "ERROR: Expected release check to fail with '${message}'." >&2
        cat "${dir}/failure.log" >&2
        exit 1
    fi
}

check_case() {
    local name=$1 workspace=$2 preset=$3 features=$4 version=$5 binding rule waiver=""
    local base="${dir}/${name}/tree-forbid"
    if [[ ${preset} == fips-aws-lc ]]; then
        rule=FIPS-EVIDENCE-AWS-LC-MODULE
        binding=aws-lc-fips-sys
    else
        rule=FIPS-EVIDENCE-OPENSSL-PROVIDER
        binding=openssl-sys
    fi
    if [[ ${name} != absent ]]; then
        waiver="${rule} for ${binding}@${version}: fixture sha256=${sha}"
    fi
    local mode=(offline=true) defaults=()
    if [[ ${name} == openssl ]]; then
        mode=(frozen=true no_default_features=true)
        defaults=(--no-default-features)
    fi
    # All four graphs pass discovery. The release check additionally needs
    # the expected binding on a normal dependency path to the application.
    bash tests/run_command.sh tree_forbid "working_dir=${workspace}" "package=${package}" \
        "features=${features}" "preset=${preset}" preset_tier=strict "preset_waivers=${waiver}" \
        edges=no-dev "target=${target}" run_record=true junit=true "${mode[@]}" \
        unused_waivers=deny unresolved_evidence=deny "output_dir=${dir}/${name}" \
        > "${dir}/${name}.log" 2>&1 || { cat "${dir}/${name}.log" >&2; exit 1; }

    local options=("${base}" --package "${package}" --features "${features}" --preset "${preset}"
        --catalog "${catalog}" --version "${version}" --target "${target}" --evidence "${dir}/evidence" "${defaults[@]}")
    (
        cd "${workspace}"
        if [[ ${name} == absent || ${name} == build-only ]]; then
            reject "expected registry binding absent" "${options[@]}"
        else
            python3 -I "${guard}" "${options[@]}"
            reject "waiver must reference this evidence digest" "${options[@]}" --evidence "${dir}/different"
            reject "expected the exact locked package" "${options[@]}" --target aarch64-unknown-linux-gnu
            reject "expected the exact locked package" "${options[@]}" --features ring
            reject "unexpected preset, tier or catalog" "${options[@]}" --catalog "${sha}"
            reject "expected registry binding absent" "${options[@]}" --version 0.0.1
            echo "changed" >> "${base}.tree.txt"
            reject "report digest mismatch" "${options[@]}"
        fi
    )
}

check_case aws "${fixture}" fips-aws-lc fips 0.14.4
check_case openssl "${fixture}" fips-openssl openssl 0.9.118
check_case absent "${fixture}" fips-aws-lc '' 0.14.4

# Keep the same locked packages and move the dependency to build.rs.
build="${dir}/builder"
mkdir -p "${build}/src"
cp "${fixture}/Cargo.lock" "${build}/"
cp "${fixture}/src/main.rs" "${build}/src/"
sed 's/^\[dependencies\]$/[build-dependencies]/' "${fixture}/Cargo.toml" > "${build}/Cargo.toml"
echo 'fn main() {}' > "${build}/build.rs"
check_case build-only "${build}" fips-openssl openssl 0.9.118
echo "FIPS release checks passed."
