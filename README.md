<div align="center">

<img src="assets/logos/rust-security-orb-512px.png" width="256" alt="Rust Security Orb logo: a rust-orange gear wearing a shield with a green check mark, circled by an orbit ring, under a build, scan and deploy pipeline, above the words rust-security-orb, safer builds, brighter tomorrows, in a round dark badge">

# Rust Security for CircleCI and GitHub Actions

### Check Rust dependencies and shipped binaries against RustSec, your policy and your supply chain, in CircleCI or GitHub Actions.

Install checksum-verified [cargo-audit](https://github.com/rustsec/rustsec/tree/main/cargo-audit), [cargo-deny](https://github.com/EmbarkStudios/cargo-deny), [cargo-auditable](https://github.com/rust-secure-code/cargo-auditable) and friends, and gate builds on what they find, as orb commands or GitHub Actions:<br>
advisories, licences, banned crates and sources, what may and may not be in each build's dependency graph, the dependency list embedded in each binary you ship, SBOMs and supply-chain audits.<br>
Your tools' own configs are the policy · SARIF, JUnit and run records · Works offline · Strict SHA-512 verification by default · No `sudo`

[![CircleCI Build Status](https://circleci.com/gh/juburr/rust-security-orb.svg?style=shield "CircleCI Build Status")](https://circleci.com/gh/juburr/rust-security-orb)
[![GitHub Actions Status](https://github.com/juburr/rust-security-orb/actions/workflows/actions.yml/badge.svg?branch=main "GitHub Actions Status")](https://github.com/juburr/rust-security-orb/actions/workflows/actions.yml)
[![CircleCI Orb Version](https://badges.circleci.com/orbs/juburr/rust-security-orb.svg)](https://circleci.com/developer/orbs/orb/juburr/rust-security-orb)
[![GitHub License](https://img.shields.io/badge/license-MIT-lightgrey.svg)](LICENSE)
[![CircleCI Community](https://img.shields.io/badge/community-CircleCI%20Discuss-343434.svg)](https://discuss.circleci.com/c/ecosystem/orbs)

![CircleCI orb and GitHub Actions](https://img.shields.io/badge/CI-CircleCI%20%7C%20GitHub%20Actions-F97316?style=for-the-badge)
![RustSec advisories](https://img.shields.io/badge/RustSec-advisories-CE422B?style=for-the-badge&logo=rust&logoColor=white)
![amd64 and arm64](https://img.shields.io/badge/arch-amd64%20%7C%20arm64-0EA5E9?style=for-the-badge&logo=linux&logoColor=white)
![SHA-512 verified by default](https://img.shields.io/badge/SHA--512-strict%20by%20default-16A34A?style=for-the-badge)
![No sudo required](https://img.shields.io/badge/sudo-not%20required-DB2777?style=for-the-badge)

**[Quick Start](#-quick-start)** · **[Features](#-why-rust-security-orb)** · **[Recipes](#-recipes)** · **[Commands](#-commands)** · **[GitHub Actions](#-github-actions)** · **[Reports](#-reports-and-evidence)** · **[Security](#-secure-by-design)** · **[Network Access](#-network-access)**

<sub>An unofficial, community-maintained CircleCI orb and set of GitHub Actions. [Contributions are welcome!](#-contributing)</sub>

</div>

<br>

## ✨ Why rust-security-orb?

<table>
<tr>
<td width="33%" valign="top">
🛡️ <b>Advisories, licences, bans, sources</b><br><br>
<code>audit</code> checks <code>Cargo.lock</code> against the RustSec advisory database, and <code>deny</code> runs every cargo-deny check against your <code>deny.toml</code>. Findings fail the step with each tool's own exit semantics; <code>report_only</code> reports them instead.
</td>
<td width="33%" valign="top">
📦 <b>Check what you ship</b><br><br>
<code>auditable_build</code> embeds each binary's resolved dependency list, <code>verify_auditable</code> proves it survived stripping and packaging, and <code>audit_bin</code> checks the binary itself, not a lockfile that covers every feature set and target at once.
</td>
<td width="33%" valign="top">
📜 <b>Your configs are the policy</b><br><br>
<code>deny.toml</code>, <code>.cargo/audit.toml</code> and <code>supply-chain/</code> stay where they are, with the meaning they already have. The orb adds no exception file of its own, and <code>require_ignore_reasons</code> holds every ignore in <code>deny.toml</code> to having a reason.
</td>
</tr>
<tr>
<td width="33%" valign="top">
🧾 <b>Reports and evidence</b><br><br>
Each tool's native JSON and SARIF 2.1.0, JUnit for CircleCI's Tests tab or any JUnit reader, CycloneDX SBOMs, a licence inventory, and a run record per check: tool checksums, database commit, lockfile hash, arguments and counts.
</td>
<td width="33%" valign="top">
✈️ <b>Offline and air-gapped</b><br><br>
Fetch the advisory database once per workflow, or import a copy you staged, and check without network access. A database too old to trust fails the step unless you say otherwise. Installs can come from your own mirror.
</td>
<td width="33%" valign="top">
🔐 <b>Verified tools, amd64 and arm64</b><br><br>
Every tool is checked against a SHA-512 this orb pins: release binaries for x86_64 and Arm, and verified crate archives built with <code>cargo install --locked</code> where upstream ships none. Versions it can't verify are refused.
</td>
</tr>
</table>

### 🧩 The Orb vs. a Hand-Rolled Script

| | Scripting it yourself | With the orb |
| --- | --- | --- |
| **Installing the tools** | `cargo install` each one on every run (minutes each), or download a release and trust it | `rust-security/install` downloads release binaries, or builds verified crate archives, checks each against a pinned SHA-512, caches them and puts them on the `PATH` |
| **Telling findings from failures** | cargo-audit exits 1 for both; cargo-deny's exit code is a bitmask of failed checks; cargo-vet exits 255 for both | Each command reads the tool's report: findings fail unless `report_only` is true, and a tool that couldn't run always fails the step |
| **One advisory database** | Each tool fetches its own copy, at its own time, into its own directory | `fetch_advisory_db` puts one copy where both tools read it, to persist and import in later jobs, with its commit in every run record |
| **SARIF and JUnit** | cargo-deny's SARIF exits 0 whatever it finds; JUnit means writing a converter | Every reporting command writes SARIF (where the tool can), JUnit on request, and stores both |
| **Shipped binaries** | Hope the lockfile matches what the binary links, and that strip kept the audit data | `verify_auditable` reads the data back from the final file, and `audit_bin` checks that file |
| **Graph boundaries and exception premises** | `cargo tree \| grep` steps, where a resolve failure, `grep`'s exit code or a `SIGPIPE` reads as "nothing forbidden" | `tree_forbid` and `tree_expect` check cargo tree's own exit code, parse every line, and fail closed |
| **FIPS 140 dependency hygiene** | A ban list kept by hand, which can't say "aws-lc-rs, but only with fips", misses the client that hashes passwords in pure Rust, and fails without saying why | `tree_forbid`'s `fips-aws-lc` and `fips-openssl` presets: maintained rules for other cryptographic libraries, FIPS builds and clients' own cryptography, each failure with its reason, fix and client notes, the evidence the graph can't give, and waivers that need a reason |

## 🔄 How It Works

```mermaid
flowchart LR
    gh["GitHub releases<br/>or your mirror"] --> sha{"SHA-512<br/>verified?"}
    crates["crates.io archives,<br/>built with --locked"] --> sha
    sha -- yes --> tools["Tools<br/>on PATH"]
    sha -- no --> stop["install fails"]
    db["RustSec advisory DB<br/>fetched or imported"] --> audit["audit / audit_bin"]
    db --> deny["deny"]
    tools --> audit
    tools --> deny
    lock["Cargo.lock +<br/>deny.toml"] --> audit
    lock --> deny
    build["auditable_build"] --> bin["Shipped binary"]
    bin --> verify["verify_auditable"]
    bin --> audit
    audit --> reports["JSON · SARIF · JUnit<br/>run record"]
    deny --> reports
    verify --> sbom["CycloneDX SBOM"]

    classDef install fill:#0EA5E9,stroke:#0369A1,color:#FFFFFF
    classDef tool fill:#CE422B,stroke:#7C2D12,color:#FFFFFF
    classDef good fill:#16A34A,stroke:#14532D,color:#FFFFFF
    classDef bad fill:#DC2626,stroke:#7F1D1D,color:#FFFFFF
    class gh,crates,sha,tools install
    class audit,deny,build,verify tool
    class db,lock,bin,reports,sbom good
    class stop bad
```

`rust-security/install` downloads each tool's release for the executor's architecture (or, for the tools that publish no binaries, the crate's source archive) and installs it only if it matches the SHA-512 this orb pins for that version, in the default `strict` mode. `fetch_advisory_db` puts the RustSec advisory database where cargo-deny reads it and exports its path for cargo-audit. `audit` and `deny` check the lockfile and the dependency graph against it and your configs, and each writes the tool's JSON, SARIF and, on request, JUnit and a run record to `output_dir`, which is stored as job artifacts even when the step fails. `auditable_build` builds binaries that carry their dependency list, `verify_auditable` checks that the shipped files still do and turns it into an SBOM, and `audit_bin` audits them.

## 🚀 Quick Start

### CircleCI

Add the orb, install the tools, check the project. Copy this into `.circleci/config.yml`:

```yaml
version: 2.1

orbs:
  rust-security: juburr/rust-security-orb@0.5.0

jobs:
  security:
    docker:
      - image: cimg/rust:1.99
    steps:
      - checkout
      # cargo-audit, cargo-deny and cargo-auditable, verified.
      - rust-security/install
      - rust-security/fetch_advisory_db
      - rust-security/audit:
          no_fetch: true
          junit: true
      - rust-security/deny:
          junit: true

workflows:
  security:
    jobs:
      - security
```

`fetch_advisory_db` fetches the RustSec advisory database once, `audit` checks `Cargo.lock` against that copy, and `deny` runs cargo-deny's advisories, bans, licences and sources checks against your `deny.toml`. Each fails the job on what it finds, and stores its reports under `rust-security-reports/` in the job's artifacts, with JUnit in the Tests tab.

### GitHub Actions

```yaml
name: Security

on: push

permissions:
  contents: read

jobs:
  security:
    runs-on: ubuntu-24.04
    steps:
      - uses: actions/checkout@v7
      # cargo-audit, cargo-deny and cargo-auditable, verified.
      - uses: juburr/rust-security-orb/actions/install@v0.5.0
      - uses: juburr/rust-security-orb/actions/fetch_advisory_db@v0.5.0
      - uses: juburr/rust-security-orb/actions/audit@v0.5.0
        with:
          no_fetch: "true"
      - uses: juburr/rust-security-orb/actions/deny@v0.5.0
```

Each check fails the job on what it finds and uploads its reports from `/tmp/rust-security-reports` as a workflow artifact, even when it fails. GitHub's runners come with Rust, which `deny` and the tools built from crates use. See [GitHub Actions](#-github-actions) for how the actions map to the orb's commands.

`deny` needs a `deny.toml` in the project, since cargo-deny's default config allows no licence at all. `cargo deny init` writes one with every option documented; start from that, list the licences you accept, and set `[graph] targets` to the targets you ship (see [Check Every Shipped Configuration](#check-every-shipped-configuration)).

> [!IMPORTANT]
> This orb is at 0.x, so a minor release may still change a command or parameter. Pin the orb version so it only changes when you decide. Each tool's version is pinned by the install command's defaults, so it changes only with the orb.

## 🍳 Recipes

### Adopt the Checks Gradually

A project with findings it hasn't triaged yet can see them without failing builds:

```yaml
- rust-security/deny:
    report_only: true
```

With `report_only`, findings are printed, written to every report and marked `findings-reported` in the run record, and the step passes with a warning. A tool that can't run at all, such as cargo-deny with a `deny.toml` it can't parse, still fails the step: no report is not a clean report. Turn `report_only` off once the findings are fixed or justified in `deny.toml`.

### Check Every Shipped Configuration

Rust resolves a different dependency graph for each feature set and target, so check the graph you ship, not the default build. Run the same job once per shipped configuration with a matrix:

```yaml
jobs:
  deny:
    parameters:
      features:
        type: string
      target:
        type: string
    docker:
      - image: cimg/rust:1.99
    steps:
      - checkout
      - rust-security/install:
          tools: cargo-deny
      - rust-security/deny:
          no_default_features: true
          features: << parameters.features >>
          target: << parameters.target >>
          report_name: deny-<< parameters.features >>-<< parameters.target >>

workflows:
  security:
    jobs:
      - deny:
          matrix:
            parameters:
              features: ["tls-rustls", "tls-openssl"]
              target: ["x86_64-unknown-linux-gnu", "aarch64-unknown-linux-gnu"]
```

- **Bans are a boundary statement per configuration.** Two backends that must never ship in the same binary can't be expressed in one `deny.toml`, but they can be one config each: the rustls build's config bans `openssl-sys`, and the OpenSSL build's bans `rustls`. Give each configuration its own `config_path`, and a build that pulls in the other backend fails its bans check.
- **Limit the graph to the targets you build.** By default cargo-deny checks every crate Cargo resolves, including dependencies only Windows or Fuchsia would use, so an advisory against one fails a Linux-only product. List what you ship in `deny.toml`:

  ```toml
  [graph]
  targets = ["x86_64-unknown-linux-gnu", "aarch64-unknown-linux-gnu"]
  ```

- **Mind workspace feature unification.** Cargo unifies features across everything one `cargo build` builds. A crate checked on its own (`cargo build -p app`) can have a cleaner graph than the same crate in a workspace-wide release build, which links the union of every member's features. Check the resolution your release build performs: `workspace: true` checks every member together, and `exclude` leaves out members you don't ship.
- **A lockfile is a superset.** `Cargo.lock` lists the crates of every configuration at once. For anything you distribute, also audit the binary itself (next recipe).

### Audit What You Ship

Build with cargo auditable, check the final file after stripping and packaging, and audit that file:

```yaml
steps:
  - checkout
  - rust-security/install:
      tools: cargo-audit cargo-auditable rust-audit-info auditable2cdx
  - rust-security/fetch_advisory_db
  - rust-security/auditable_build:
      extra_args: --release --locked
  - run:
      name: Package
      command: |
        mkdir -p dist
        cp target/release/myapp dist/
        strip dist/myapp
  - rust-security/verify_auditable:
      binaries: dist/myapp
      cyclonedx: true
  - rust-security/audit_bin:
      binaries: dist/*
      require_auditable: true
      no_fetch: true
```

cargo auditable embeds the resolved dependency list in a `.dep-v0` section of each binary it links, at a cost of a few kilobytes. GNU `strip` keeps it; `llvm-strip`, `strip --strip-section-headers` and some packers remove it without a word, which is why `verify_auditable` reads it back from the file you ship and fails when it is gone. With `cyclonedx`, it also writes a CycloneDX SBOM of exactly what that binary links. `audit_bin` then checks each binary against the advisory database: a binary built without the vulnerable feature passes even when the lockfile lists the crate.

Reading the section back doesn't need rust-audit-info, which has to be built from source with cargo. With `decoder: native`, `verify_auditable` and `audit_bin` read it with the orb's own decoder, a short Python program that needs only `python3` and reads ELF binaries of any architecture, so the job that checks a release needs neither Rust nor a build: a machine executor, or the image the binary ships in. It writes exactly the bytes rust-audit-info writes (the orb's CI compares the two on amd64 and arm64 builds), and with either decoder the list must have the shape cargo auditable writes (packages, exactly one root, dependencies that point at packages), or the binary fails. The default, `auto`, takes rust-audit-info when the install command installed it and the native decoder otherwise. The native decoder doesn't read PE, Mach-O or WebAssembly files; use rust-audit-info for those.

```yaml
jobs:
  verify-release:
    machine:
      image: ubuntu-2204:current
    steps:
      - attach_workspace:
          at: /tmp/workspace
      - rust-security/install:
          tools: cargo-audit
      - rust-security/fetch_advisory_db
      - rust-security/verify_auditable:
          binaries: /tmp/workspace/dist/*
          decoder: native
      - rust-security/audit_bin:
          binaries: /tmp/workspace/dist/*
          require_auditable: true
          decoder: native
          no_fetch: true
```

### Check Several Workspaces Under One Policy

Fuzz targets, test harnesses and tools often live in standalone workspaces, each with its own `Cargo.lock`, under the one `deny.toml` and `.cargo/audit.toml` at the repository root. One step checks them all:

```yaml
steps:
  - checkout
  - rust-security/install:
      tools: cargo-audit cargo-deny
  - rust-security/fetch_advisory_db
  - rust-security/audit:
      lockfiles: Cargo.lock fuzz/*/Cargo.lock crates/diff-tests/Cargo.lock
      no_fetch: true
      junit: true
  - rust-security/deny:
      manifest_paths: fuzz/*/Cargo.toml crates/diff-tests/Cargo.toml
      offline: true
      locked: true
      allow: license-not-encountered
      junit: true
```

Each lockfile or manifest is checked on its own, with the same parameters, and every one is checked before the step fails. Its reports are named after its path: `fuzz/parse/Cargo.lock` gets `cargo-audit-fuzz-parse.json` (and `.sarif`, `.log`), and the working directory's own gets `-root`. `<report_name>.json` is an index of them, with each input's SHA-256, outcome and counts; JUnit has one test suite per input; and one run record lists them all as inputs. Two paths that would get the same report name fail the step. `audit` lets only the first lockfile's audit fetch the database. cargo-deny 0.20 fetches it for every check unless `offline` is true, so fetch it once with `fetch_advisory_db` and set `offline`, as above, which also means cargo's cache must hold each workspace's crates (`cargo fetch --locked` in each, or a `deny` without `offline` first). Workspaces that need different parameters, such as the root workspace with `workspace: true`, take a step of their own.

### Fetch the Advisory Database Once per Workflow

Fetch the database in one job, persist it, and have every later job check against that very copy:

```yaml
jobs:
  fetch-advisories:
    docker:
      - image: cimg/rust:1.99
    steps:
      - rust-security/fetch_advisory_db:
          archive: /tmp/workspace/advisory-db.tar.gz
      - persist_to_workspace:
          root: /tmp/workspace
          paths: [advisory-db.tar.gz]
  check:
    docker:
      - image: cimg/rust:1.99
    steps:
      - checkout
      - attach_workspace:
          at: /tmp/workspace
      - rust-security/install
      - rust-security/fetch_advisory_db:
          import: /tmp/workspace/advisory-db.tar.gz
      - rust-security/audit:
          no_fetch: true
      - run:
          name: Fetch Dependencies
          command: cargo fetch --locked
      - rust-security/deny:
          offline: true
```

The database lands where cargo-deny looks without configuration (`$CARGO_HOME/advisory-dbs/<name>-<hash of the URL>`), and `RUSTSEC_ADVISORY_DB` points `audit` and `audit_bin` at the same directory. `no_fetch` stops cargo-audit from updating it. cargo-deny 0.20 has no option that skips only the database fetch, so `offline` keeps it from updating the copy, and `cargo fetch` beforehand gives its `cargo metadata` the crates it then can't download. The archive keeps the git history, so the database's age is known wherever it is imported.

### Run Without Network Access

On a runner that can't reach the internet, every input has to be staged:

1. **Tools**: install from an internal mirror of GitHub releases with `download_base_url` (an Artifactory or Nexus remote repository of `https://github.com`). What the mirror serves is still checked against the orb's checksums. The three tools built from source need crates.io, or a [source replacement](https://doc.rust-lang.org/cargo/reference/source-replacement.html) for it in `.cargo/config.toml`; install them where the network is available and keep them in the cache, or skip them.
2. **Advisory database**: `fetch_advisory_db` with `import` pointing at a copy you staged: a git checkout of the database, or an `archive` written by an earlier `fetch_advisory_db`. A private mirror of the database works for `url` too, with `auth_header_env_var` naming the variable that holds its `Authorization` header.
3. **Checks**: `audit` and `audit_bin` with `no_fetch: true` and `no_yanked: true` (the yanked check queries the crates.io index), and `deny` and `licenses` with `offline: true` and `metadata_path` pointing at the output of `cargo metadata --format-version 1 --locked`, generated where the network was available.

Both tools refuse a database that is too old to trust when they can't fetch: `audit` fails when its newest commit is 90 days old or more, unless `allow_stale` is true, and cargo-deny fails past `deny.toml`'s `maximum-db-staleness` (90 days by default). Refresh the staged copy on a schedule rather than turning these off. The orb's CI runs exactly this with `github.com` and crates.io blocked, on a machine with no Rust toolchain.

Behind a proxy instead, set `HTTPS_PROXY` (and `NO_PROXY`) for the job: curl, git, cargo and both tools honour it. Cargo's own settings, such as `CARGO_HTTP_PROXY` and `CARGO_NET_GIT_FETCH_WITH_CLI`, apply to everything that runs cargo.

### Keep Exceptions Reviewed

The orb adds no exception file. Each tool already has one:

- **`deny.toml`** takes a reason with each ignore, and is the recommended home for reviewed exceptions, since the reason travels with the entry:

  ```toml
  [advisories]
  ignore = [
      { id = "RUSTSEC-2021-0003", reason = "SmallVec::insert_many is never called; upgrade tracked in ISSUE-123" },
  ]
  ```

  With `require_ignore_reasons: true`, `deny` fails when an ignore that applied has no reason, or one of only spaces, and lists it. It reads cargo-deny's own report of the ignores it applied, so only entries that matched an advisory count.
- **`.cargo/audit.toml`** takes bare advisory IDs under `[advisories] ignore`, with no field for a reason. Teams that need justified exceptions should keep them in `deny.toml` and run `deny`'s advisories check, or keep a comment above each entry by convention.

An ignore that no longer matches anything is a latent hole: if its advisory ever matches again, say for another version, it is accepted without a review. cargo-deny reports those itself (`advisory-not-detected`, under `unused-ignored-advisory`, which `deny` lists by advisory ID). cargo-audit doesn't, so `audit` and `audit_bin` take `unused_ignores: warn` (report them) or `deny` (fail on them):

```yaml
- rust-security/audit:
    lockfiles: Cargo.lock fuzz/*/Cargo.lock
    no_fetch: true
    unused_ignores: deny
```

cargo audit's report doesn't say which ignores it applied, so the step audits each lockfile once more, offline, with a copy of the config that has no ignores (and `extra_args` without `--ignore`): an ignore is used when its advisory's ID matches a finding there. Its own report is left as it is. One `.cargo/audit.toml` often covers several lockfiles, and an ignore is legitimately unused in those without its crate, so it counts as unused only when no lockfile the step audits has a finding for it: name every lockfile the config covers in `lockfiles`, since with one lockfile, every ignore that belongs to another is reported. cargo-audit matches ignores by advisory ID only, never by alias, so an ignore written as a CVE or GHSA ID ignores nothing; it is reported as unused, with the RUSTSEC ID to ignore instead. `<report_name>.ignores.json` lists every ignore with where it comes from and which lockfiles it matched in, and for an unused one, what the advisory database now says of its advisory (its package, patched and unaffected versions, and whether it was withdrawn), which is usually why it stopped matching. A config the step can't rewrite exactly (an inline `advisories = { ... }` table, a multiline or escaped string, anything but strings in the array) fails it, rather than skip the check.

Neither tool has expiry dates for exceptions, so the orb doesn't invent one: a field only this orb understood would tie every adopter to it.

### Guard Boundaries and Exception Premises in the Graph

`deny.toml` bans whole crates by exact name, for the one graph its run resolves. Two kinds of rule need more, and `tree_forbid` and `tree_expect` check them against the graph `cargo tree` resolves for exactly the selection you name, with no policy file of their own: the parameters are the rule. (`tree_forbid`'s presets, below, are rules the orb maintains for you.)

**Boundaries**: "the server binary never links an HTTP client, a worker-only crate, or a crate family we're replacing":

```yaml
- rust-security/tree_forbid:
    report_name: boundary-server
    exception: boundary:server
    package: server
    edges: no-dev
    all_features: true
    forbidden_packages: >-
      reqwest reqwest-* hyper-tls native-tls ureq curl curl-*
      ingest replication index-writer
    forbidden_features: index:writer
- rust-security/tree_forbid:
    report_name: boundary-workspace-index
    workspace: true
    edges: no-dev
    all_features: true
    forbidden_features: index:writer
    only_if_reachable: index
    only_if_reachable_from: server
```

`*` matches any run of characters and `?` any one, against the whole name, so `curl-*` is `curl-sys` but not `curly`: a family is `curl curl-*`. A forbidden feature counts on every occurrence of its crate, since a build dependency's copy can have other features than the normal one. `package` picks the graph `cargo build -p server` resolves; `workspace` picks the one `cargo build --workspace` does, where cargo unifies a shared crate's features across every member, so a feature only `worker` enables is compiled into `server` too. The second step checks that, but only when `server` reaches `index` at all; otherwise it is reported as skipped, never as passed. `target` defaults to `all`, so a crate behind a `cfg` the CI host doesn't match still counts. Each violation is reported with the path from the root to it.

**Exception premises**: an ignored advisory or a licence exception was reviewed for one shape of the graph, and should be reviewed again when that shape changes:

```yaml
- rust-security/tree_expect:
    report_name: premise-paste
    exception: RUSTSEC-2024-0436
    workspace: true
    all_features: true
    invert: paste
    depth: 1
    expected: paste@1.0.15 utoipa-axum@0.2.0
- rust-security/tree_expect:
    report_name: premise-libfuzzer-licence
    exception: licence:NCSA
    manifest_paths: fuzz/*/Cargo.toml
    invert: libfuzzer-sys
    depth: 1
    expected: "libfuzzer-sys@0.4.13 {root}"
```

`expected` is the exact set of packages within `depth` of the subject (`invert`, or `package` forward), compared as a set: a new dependent, a changed version, or a dependent gone fails it, listing what is missing and what is unexpected. Write a registry package as `name@version`, a path package as `path:name@version`, a git one as `git:name@version`, and `{root}` for the selection's root package, which lets one expectation cover several standalone workspaces. When the subject isn't in the graph at all, `if_absent` decides: `fail` (the default: the reviewed edge is gone, so review the exception, or drop it) or `pass`, for a premise whose healthy state is "absent", such as an advisory's crate that only a disabled backend would link (`tree_forbid` says the same more directly). Whether the subject is there is read from the full graph of the same selection, never from `cargo tree -i`'s error, whose exit code is the same as for a graph that didn't resolve.

Both commands run `cargo tree --locked` by default, check its exit code before reading its output, parse every line (one that doesn't parse is an error, as is a graph that doesn't start where the selection says), and fail closed: a stale lockfile, a wrong `manifest_path` or a typo in `package` stops the step even with `report_only`. `exception` names what each check is a premise of, in its JSON report and run record. Each keeps what `cargo tree` printed (`<report_name>.tree.txt`, and `.graph.txt` or `.reachability.txt` for the full graph they also read), so an assessor sees exactly what was evaluated.

### Check a FIPS 140 Build's Cryptography

Each preset assumes a project policy that selects one module. It checks Cargo's resolved dependencies for signs of other implementations, missing FIPS build features and cases requiring external evidence. It cannot determine linkage or validate an application. Check the same package, target and features the release build uses. Include build dependencies with `edges: no-dev` so the graph includes build helpers such as `openssl-src`.

```yaml
- rust-security/tree_forbid:
    report_name: fips-server
    package: server
    target: x86_64-unknown-linux-gnu
    edges: no-dev
    preset: fips-aws-lc
    unresolved_evidence: deny
    unused_waivers: deny
    junit: true
    run_record: true
```

With `target: all` (the default) or dev-dependencies in the graph, the step warns that it can find code that doesn't ship: useful for discovery, but a release's evidence comes from one run per delivered target. A release gate also sets `unresolved_evidence: deny`, so the step fails until a waiver records where the evidence the graph can't give is kept (see below).

**Before releasing**, require the actual build and runtime checks to succeed. Keep a fresh report directory for each run. Require a successful step and a new run record with `outcome: passed`, one selection, no skips, no unused waivers, no unresolved evidence and the expected catalog digest. A graph verdict only describes violations. A run record's exit code belongs to Cargo.

A graph without the selected provider can pass even with `unresolved_evidence: deny`. The option only handles requests triggered by dependencies present in the graph. Build tools alone can also pull a provider into the graph. For a binary that requires a particular binding, [verify its presence on normal dependency paths](#verify-the-release-graph-and-evidence-reference) and check the final binary and deployed module.

Pick the preset for your module:

| Preset | For | Forbids | Requires | Asks for evidence of |
| --- | --- | --- | --- | --- |
| `fips-aws-lc` | AWS-LC's FIPS module, through `aws-lc-rs` (usually as rustls's provider) or `openssl` with its `aws-lc-fips` feature | `ring`, OpenSSL and `native-tls` (unless `openssl`'s `aws-lc-fips` feature is on), BoringSSL, libsodium, other rustls providers and libraries | `aws-lc-rs` and `rustls` with their `fips` features, wherever they are in the graph (for rustls 0.24, `rustls-aws-lc-rs`'s) | which AWS-LC module the build links (`FIPS-EVIDENCE-AWS-LC-MODULE`) |
| `fips-openssl` | The system's OpenSSL with its FIPS provider, through `openssl`, `native-tls` or rustls with `rustls-openssl` | `ring`, AWS-LC, BoringSSL, libsodium, other rustls providers and libraries, and `openssl-src` on the build graph (normally pulled in by `vendored`) | `rustls-openssl` wherever rustls is in the graph | that OpenSSL runs a validated FIPS provider (`FIPS-EVIDENCE-OPENSSL-PROVIDER`) |

Both presets also flag well-known clients that authenticate, sign or encrypt outside the module, nearly all in pure Rust: PostgreSQL's SCRAM password exchange (tokio-postgres, sqlx), MySQL's and MongoDB's, NATS NKeys, AWS request signing (`aws-sigv4`, unless its `aws-lc-rs-fips` feature is on) and other cloud clients' (`rust-s3`, `rusty-s3`, `reqsign`, Azure and Google Cloud credentials), NTLM and Kerberos, SASL SCRAM, JWTs, PASETO and OpenID Connect tokens in pure Rust, one-time passwords, WebAuthn, DKIM, update signatures (`minisign-verify`, which Tauri's updater uses), SSH (`russh`, `thrussh`, `ssh-key`'s cryptography), OpenPGP (rPGP, and Sequoia's backends outside the module), age, Noise (`snow`'s built-in resolvers), WireGuard, WebRTC's DTLS and SRTP, end-to-end encrypted messaging, desktop keyring sessions, SQLCipher, PKCS#12 key stores, and signed or private cookies. [docs/presets.md](docs/presets.md) lists every rule, with why it matters, how to fix it, its references, the crate versions its claims were checked against, and notes for the common clients it reaches through, generated from the catalog the command reads.

A violation is reported with the path to it, why it matters, how to fix it and the notes for the clients above it, in the log, the JSON report, JUnit and the run record:

```text
  forbidden: ring@0.17.14 (FIPS-BACKEND-RING), reached by server v0.1.0 -> sqlx v0.9.1 -> sqlx-core v0.9.1 -> rustls v0.23.46 -> ring v0.17.14
    why: ring implements its own cryptography and has no FIPS 140 validation.
    fix: Switch the crate that depends on ring to its aws-lc-rs backend: ...
    note (sqlx, sqlx-core): sqlx's tls-rustls feature means tls-rustls-ring: use tls-rustls-aws-lc-rs instead.
ERROR: FIPS-BACKEND-RING: ring implements its own cryptography and has no FIPS 140 validation. Found: ring@0.17.14.
```

For rustls 0.23 on AWS-LC, enable `fips` on rustls and aws-lc-rs. For rustls 0.24, enable it on rustls-aws-lc-rs and use the matching provider explicitly. Each provider crate must depend on the matching rustls version with the same features. Check each resolved version and feature set separately because Cargo may build a dependency in several contexts. A matching provider edge still leaves the application responsible for selecting that provider.

Each rule has a disposition. Most deny: a violation fails the step until it is fixed or waived. A review rule flags a crate whose use the graph can't judge, such as a database client that runs its pure-Rust password exchange only when it is given a password: it fails the step (`review:` in the log) until it is fixed, or a waiver records the decision. An evidence rule lists what the graph can't show (`evidence:`, with what to show) and warns; a waiver records where that evidence is kept. With `unresolved_evidence: deny`, which a release gate should set, evidence no waiver records fails the step, and the run record says `findings`; with `warn`, the default, the step passes and the run record's `counts.evidence` says how much is still to show.

A crate that only another flagged crate brings in is reported as covered by it, not as a violation of its own, when that crate's rule covers it: every rule covers its own findings, a client's or library's rule covers the pure-Rust primitives beneath it, and `FIPS-BACKEND-NATIVE-TLS` covers the OpenSSL it brings in. So `russh` is one violation, not twenty, and removing or waiving it settles the primitives beneath it, but never another rule's library: `ring` beneath a waived `russh` or `mongodb` is still `ring`'s violation.

`preset_tier: strict` adds rules against implementations of cryptographic algorithms outside the module (RustCrypto's hashes, ciphers, MACs and signatures, and others such as `tiny-keccak`, `secp256k1` and `blst`) and random number sources (`getrandom`, `rand`'s ChaCha), and asks for a decision on file formats that can be encrypted (`zip`, 7z, PDF, Office documents), whose crates link a cipher most programs never use. Those are in most graphs for reasons other than security, such as `sha2` for a migration checksum or `getrandom` for a hash seed, so the strict tier expects waivers. A waiver accepts a rule's violations, by rule ID, with a reason. `for` limits it to the packages it names, at one version with `name@version`, and `via` to a package whose every direct dependent it names, as cargo-deny's `wrappers` do:

```yaml
    preset: fips-aws-lc
    preset_tier: strict
    preset_waivers: |
      # Reviewed with the security team, 2026-11.
      FIPS-AUTH-POSTGRES-SCRAM: clients authenticate with TLS certificates, so SCRAM never runs
      FIPS-PRIMITIVE-HASH via postgres-protocol, tokio-postgres-rustls: SCRAM and its channel binding, accepted above
      FIPS-PRIMITIVE-CHACHA via rand: rand makes no secret values; keys and tokens come from aws_lc_rs::rand
      FIPS-PRIMITIVE-RANDOM via rand: as above
      FIPS-BACKEND-OTHER for cryptoxide: hashes cache keys; nothing relies on it for security
      FIPS-EVIDENCE-AWS-LC-MODULE for aws-lc-fips-sys@0.14.6: the release's build log shows the certified module, kept with the release
```

A rule that lists several libraries, such as `FIPS-BACKEND-OTHER`, is waived for all of them without `for`, so name the one you reviewed; a rule can have several waivers, each with its own `for`. Evidence about AWS-LC's module holds for one version of `aws-lc-fips-sys`, which identifies the source it bundles, so a waiver of `FIPS-EVIDENCE-AWS-LC-MODULE` must name that version, and an update asks for the evidence again.

A waived violation passes, and is listed with its reason in the JSON report, as a skipped JUnit case and in the run record. A waiver for a rule the preset doesn't check at its tier, or without a reason, fails the step, and one that accepted nothing is reported (`unused_waivers`: `allow`, `warn` by default, or `deny`). A violation a waiver doesn't cover says why: which packages its `for` names, which other package depends on it, or that it is a root of the graph itself, such as a workspace member another member also depends on. Waivers are yours to write: the presets hold the rules every user of a module shares, and your own policy, such as crates your organization forbids beyond them, goes in `forbidden_packages`, `forbidden_features` or cargo-deny's `[bans]`.

Which module a build links is decided when it is built, not by the graph. `aws-lc-fips-sys` builds its bundled AWS-LC source (AWS-LC FIPS 4.3.0 in 0.14.6, 3.1.0 in 0.13.11) unless it is pointed at a separately built module, and a certificate covers one exact version built as its security policy says, such as AWS-LC FIPS 4.0.0 (certificate #5596, the static module) or 3.1.0 (#5314). A bundled source of a certified version isn't by itself the validated module: the security policy also says how to build it. So `FIPS-EVIDENCE-AWS-LC-MODULE` asks you to show it, for example by building the certified module and pointing `aws-lc-fips-sys` at it with `AWS_LC_FIPS_SYS_SYSTEM_DIR` and matching generated bindings (0.14.4 and 0.14.6 require FIPS module generation 4 or later), and checking `awslc_version_string()` and `aws_lc_rs::try_fips_mode()` in the shipped binary. Likewise, whether OpenSSL loads a validated FIPS provider is the system's configuration, which `FIPS-EVIDENCE-OPENSSL-PROVIDER` asks you to show.

A preset reads the dependency graph. It can't tell whether the program selects the FIPS provider at run time (check `aws_lc_rs::try_fips_mode()`, or `ClientConfig::fips()` and `ServerConfig::fips()`, at startup; for OpenSSL, confirm provider loading and approved services in the right context, as `EVP_default_properties_is_fips_enabled` only checks the default property), whether a crate it permits is used for a security purpose, or what a C library a `-sys` crate links (libpq, librdkafka, libssh2, libcurl) does inside, with whichever backend it was built on. The lists of providers and libraries can't be complete. With `aws-lc-rs`'s `fips` feature, the non-FIPS `aws-lc-sys` can stay in the graph beside `aws-lc-fips-sys`, so `fips-aws-lc` accepts it beneath `aws-lc-rs` and `openssl-sys` and flags it for review beneath anything else. Passing is one piece of evidence for an assessment, not a FIPS 140 validation: pair it with a check of the shipped binary. Each preset has a revision, raised whenever its rules change what they check, and the run record names it with the SHA-256 of the catalog, so an assessor can tell exactly which rules a build passed. A new rule can fail a build that passed before, so read the release notes when you update the orb.

#### Verify the Release Graph and Evidence Reference

The optional [release verifier](scripts/verify_fips_release.py) supports one named package in the default manifest, one target and a registry binding of `aws-lc-fips-sys` or `openssl-sys`. Copy the script from the reviewed revision of this repository, or use a pinned checkout. It runs separately from the orb and Action.

1. Independently verify the evidence for the artifact, target and deployed configuration, including its issuer and contents. Keep the approved catalog digest and binding version in reviewed release configuration.
2. Run the example above with `preset_tier: strict`, `locked: true`, `report_only: false` and the release features. Include an exact evidence waiver such as `FIPS-EVIDENCE-AWS-LC-MODULE for aws-lc-fips-sys@VERSION: release record sha256=DIGEST`. Replace `VERSION` and `DIGEST` with the binding version and the verified file's 64 lowercase hex digits. For OpenSSL, use `FIPS-EVIDENCE-OPENSSL-PROVIDER for openssl-sys@VERSION`. Waiver text is literal.
3. After the step succeeds, run the verifier in the same trusted job and Cargo working directory. Pass the report path without its extension. For a build with `features: fips`, run

   ```bash
   python3 -I scripts/verify_fips_release.py /tmp/rust-security-reports/fips-server \
     --preset fips-aws-lc --package server --target x86_64-unknown-linux-gnu \
     --features fips --version "$APPROVED_BINDING_VERSION" \
     --catalog "$APPROVED_CATALOG_SHA256" --evidence "$VERIFIED_EVIDENCE_FILE"
   ```

Use the exact comma-separated feature list or omit `--features` for defaults. Add `--no-default-features` when applicable. The script checks the run record, report and input hashes, repeats the locked graph with `--frozen`, then checks for the binding with `--edges normal,no-proc-macro`. It matches the waiver to the file digest. It cannot authenticate the file, establish linkage or prove which services the application uses.

### Keep Evidence for an Assessor

`run_record: true` writes `<report_name>.run-record.json` next to the reports: what ran (the tool's path, version, SHA-512 and how the orb installed it, and the same for auditable2cdx and rust-audit-info when `verify_auditable` and `audit_bin` run them as well, or for the native decoder, `python3` and the decoder's SHA-256), on what (the SHA-256 of the lockfile, the configs, the workspace's `Cargo.toml` files and those of path packages outside it, such as a `path` dependency in a sibling directory or a `[patch]` path, and for `deny`, `licenses` and `sbom` those packages' licence files (`LICENSE*`, `COPYING*` and `license-file`), which the tools read, the advisory database's URL, commit and commit time, and whether its files are exactly that commit's (a `db_path` checkout with local changes isn't), the arguments, which carry the feature set, target and workspace selection; URLs in either lose any credentials, query and fragment; for `tree_forbid`'s `preset`, its revision and tier, the catalog's SHA-256, the rules checked and each waiver with its reason), with what result (the outcome, the tool's exit code, counts by check and severity), in which CI job (the CircleCI job or GitHub Actions run) and what it wrote (each report's SHA-256). It follows [`schemas/run-record.v1.json`](schemas/run-record.v1.json). Store it with the release, or attest it to the image or binary it describes with [cosign-orb](https://github.com/juburr/cosign-orb)'s `attest`, so the answer to "what exactly was checked?" doesn't depend on rerunning the job.

### Inventory Licences for Legal Review

```yaml
- rust-security/licenses:
    all_features: true
```

`licenses` writes every crate in the graph with its licences, as `licenses.json` and `licenses.tsv` (a crate-by-licence matrix that opens in a spreadsheet). It never fails on what it finds; the pass/fail licence check is `deny`'s, against `deny.toml`. Inventory the feature set and target you ship, or `all_features` for everything a release could link.

## 🧰 Commands

Run `install` before the other commands in the same job. Each reporting command writes to `output_dir` (default `/tmp/rust-security-reports`) and stores it as job artifacts under `rust-security-reports/`, even when the step fails. Give each run in a job its own `report_name`, so they don't overwrite each other's reports: it is also in the step's name, such as `cargo deny check bans (deny-fuzz)`, and each step logs the whole command it runs. In a job with several reporting commands, set `store_artifacts: false` on each and end the job with [`store_reports`](#rust-securitystore_reports), so each report is uploaded once.

### `rust-security/install`

Installs the tools named in `tools`, each verified against the orb's checksum table, through that tool's own install command (below). cargo-audit, cargo-deny, cargo-auditable and cargo-cyclonedx publish Linux binaries, downloaded for amd64 or arm64 from `uname -m`. cargo-vet, rust-audit-info and auditable2cdx publish none for current releases, so their crate archives are verified and built with `cargo install --locked`, which needs cargo and takes a few minutes; the install record then says `source-built`.

| Parameter | Default | Description |
| --- | --- | --- |
| `tools` | `cargo-audit,cargo-deny,cargo-auditable` | The tools to install, separated by commas or spaces: `cargo-audit`, `cargo-deny`, `cargo-auditable`, `cargo-cyclonedx`, `cargo-vet`, `rust-audit-info`, `auditable2cdx`. An unknown name fails the step. |
| `cargo_audit_version`, `cargo_deny_version`, `cargo_auditable_version`, `cargo_cyclonedx_version`, `cargo_vet_version`, `rust_audit_info_version`, `auditable2cdx_version` | `0.22.2`, `0.20.2`, `0.7.7`, `0.5.9`, `0.10.2`, `0.5.4`, `0.1.0` | Each tool's version, used when `tools` names it. |
| `install_path` | `$HOME/bin` | Absolute path of the directory to install into, writable without root. Created if needed, and added to `PATH` for later steps when it isn't already on it. |
| `verify_checksums` | `strict` | `strict`, `known_versions` or `false`, for every tool. See [Checksum Verification](#-checksum-verification). |
| `caching` | `true` | Cache each tool's verified download between jobs, keyed by tool, version, CPU architecture and home directory. A cached file is verified again before it is used. For the tools built from source, the archive is cached and built in each job. |
| `download_base_url` | *(empty)* | An `https://` mirror of GitHub releases to download the prebuilt tools from, in place of `https://github.com`, serving the same paths. What it serves is still verified. Credentials (`user:password@`), a query and a fragment are refused, since they would show in the log. A mirror that needs a login gets the `.netrc` entry for its host; see [Mirrors That Need a Login](#-mirrors-that-need-a-login). |

### `rust-security/install_<tool>`

`install_cargo_audit`, `install_cargo_deny`, `install_cargo_auditable`, `install_cargo_cyclonedx`, `install_cargo_vet`, `install_rust_audit_info` and `install_auditable2cdx` install one tool each, as `install` does, and take `version`, `install_path`, `verify_checksums` and `caching` with the same meaning (the four prebuilt tools also take `download_base_url`). Use one to install a tool at a version of its own, or in a job that needs only that tool.

Each leaves `.<tool>.install.json` next to the binary, naming the version, the verified asset, its SHA-512, the method (`prebuilt` or `source-built`) and the binary's SHA-512. The other commands read it: when the tool they find first on the `PATH` isn't the binary an install command verified, such as a copy that came with the image, they warn, and its run record has no install record.

### `rust-security/fetch_advisory_db`

Fetches the RustSec advisory database (a shallow git clone), or imports a copy staged earlier, into the directory cargo-deny reads by default, and exports `RUSTSEC_ADVISORY_DB` for `audit` and `audit_bin`. Whether fetched or imported, the copy is dated by its newest commit, so both tools judge its age the same way. Needs git.

| Parameter | Default | Description |
| --- | --- | --- |
| `url` | `https://github.com/RustSec/advisory-db` | The database's git repository, or an internal mirror of it, over `https`, with a path of plain ASCII and no `.` or `..` segments, and a host that is a name or an IPv4 address written as four decimal numbers. Use the URL `deny.toml`'s `db-urls` names, if it names one: cargo-deny's directory is named after it. A database whose newest commit is dated in the future fails the step, since neither tool could tell it is stale. |
| `import` | *(empty)* | Import instead of fetching: a directory holding the database's git checkout, or a `.tar.gz` that `archive` wrote. Needs no network access. Its files must be exactly its newest commit's, since run records name that commit, compared with an index rebuilt from that commit, so a sparse checkout or an assume-unchanged file can't hide a difference. A copy cloned over https must be a copy of `url`, since cargo-deny reads it as `url`'s database. It must be self-contained, plain files and directories: a symbolic link anywhere in it (which git, or the tools reading advisories, could follow outside it, even when committed), a FIFO, socket or device (which git or the tools would block on), a `commondir` (a linked worktree's), objects borrowed from another repository (`git clone --reference` or `--shared`), or a submodule (a git repository inside it, or a submodule in its commit, whose config git would run commands from and whose changes it can hide), fails the step. |
| `db_dir` | `$CARGO_HOME/advisory-dbs` | Where to put the database, under its URL-derived name. cargo-deny reads another directory only if `deny.toml`'s `db-path` names it. |
| `archive` | *(empty)* | Also write the database, git history included, to this `.tar.gz`, to persist to the workspace or store. The copy's git config keeps only what a checkout needs, with credentials stripped from remote URLs, so an imported copy's credentials (an `http.extraHeader`, `http.proxy` or `url.*.insteadOf`) and commands (`core.fsmonitor`, per-worktree config, hooks) reach neither the archive nor the installed copy. A path inside the database's own directory, or that directory itself, is refused, since the archive would hold itself, and so is an existing directory. |
| `auth_header_env_var` | *(empty)* | *Name* of the environment variable holding an `Authorization` header value (`Bearer <token>` or `Basic <base64>`) for a private mirror. It reaches git through its environment, never its command line, and is never printed. |

### `rust-security/audit`

Checks a `Cargo.lock` with `cargo audit`. Fails on vulnerabilities, and on the warning kinds `deny` (or the `[output] deny` list in `.cargo/audit.toml`) denies, unless `report_only` is true. Always fails when cargo audit can't complete, exits non-zero without reporting anything, or can't check for yanked crates while `deny` covers them (it only warns otherwise), and when the lockfile lists no packages (cargo audit takes any TOML file without a package list for an empty lockfile, and passes it). cargo audit reads its policy, such as ignores, from `.cargo/audit.toml` in `working_dir` or `$CARGO_HOME/audit.toml`.

| Parameter | Default | Description |
| --- | --- | --- |
| `working_dir` | `.` | Directory to run in. |
| `lockfile` | `Cargo.lock` | The lockfile to audit. It must exist: the step fails rather than let cargo audit generate one. |
| `lockfiles` | *(empty)* | Several lockfiles to audit instead, separated by commas, spaces or newlines; shell patterns such as `crates/*/fuzz/Cargo.lock` are expanded, and one that matches nothing fails the step. See [Check Several Workspaces Under One Policy](#check-several-workspaces-under-one-policy). |
| `db_path` | *(empty)* | The advisory database. Defaults to the one `fetch_advisory_db` exported, or else cargo audit's own, `$CARGO_HOME/advisory-db`. |
| `no_fetch` | `false` | Use the database without updating it. cargo audit checks a database's age only when it fetches, so `audit` then applies cargo audit's 90-day rule itself, as it does when `.cargo/audit.toml` sets `[database] fetch = false` (or `database.fetch = false`; an inline `database = { ... }` table fails the step, since its settings would go unchecked). |
| `allow_stale` | `false` | Accept a database whose newest commit is 90 days old or more. |
| `deny` | *(empty)* | Warning kinds that fail like vulnerabilities: `unmaintained`, `unsound`, `yanked`, or `warnings` for all three. |
| `target_arch`, `target_os` | *(empty)* | Report only vulnerabilities that affect these architectures or operating systems, such as `x86_64` and `linux`. |
| `no_yanked` | `false` | Skip the yanked-crate check, which queries the crates.io index (cargo-audit 0.22.2 and later). |
| `unused_ignores` | `allow` | What to do about an ignore that matches no finding, with the levels of cargo-deny's `unused-ignored-advisory`: `allow` doesn't check, `warn` reports it, `deny` fails the step. See [Keep Exceptions Reviewed](#keep-exceptions-reviewed). |
| `extra_args` | *(empty)* | More `cargo audit` arguments, split like shell words; nothing in them is run as shell code. `--json` and `--format` are refused, and so are `--no-fetch`, `--db` and `--stale` (`-n`, `-d`): use `no_fetch`, `db_path` and `allow_stale`, which the staleness check and run record follow. `--deny` (`-D`) is refused too: use `deny`, which the counts and JUnit report follow. Only options and their values are taken: cargo audit would read any other word as a subcommand, such as `bin`, or its argument, and audit something else. |
| `output_dir`, `report_name`, `sarif`, `junit`, `report_only`, `run_record`, `store_artifacts` | | See [Reports and Evidence](#-reports-and-evidence). `report_name` defaults to `cargo-audit`. |

### `rust-security/audit_bin`

Checks built binaries with `cargo audit bin`, which reads the dependency list cargo auditable embedded in each. Each binary is audited on its own, with its own JSON and SARIF report (`<report_name>-<binary>.json`), listed in an index, `<report_name>.json`, with each binary's SHA-256. A binary cargo audit can't read fails the step even with `report_only`.

| Parameter | Default | Description |
| --- | --- | --- |
| `binaries` | *required* | The binaries to audit, separated by spaces or commas. Shell patterns such as `dist/*` are expanded, and everything they match must be a binary (`target/release/*` also matches directories and `.d` files); a pattern that matches nothing fails the step. Name the files you ship, after stripping and packaging. |
| `require_auditable` | `false` | Count a binary without cargo-auditable data as a finding: without it, cargo audit can only guess a binary's dependencies from its panic messages. A binary whose data doesn't decode, or doesn't have the shape cargo auditable writes, counts too. |
| `decoder` | `auto` | What reads the data for `require_auditable`, as for `verify_auditable`. |
| `working_dir`, `db_path`, `no_fetch`, `allow_stale`, `deny`, `target_arch`, `target_os`, `no_yanked`, `unused_ignores`, `extra_args` | | As for `audit`. An ignore is unused when no binary has a finding for it. |
| `output_dir`, `report_name`, `sarif`, `junit`, `report_only`, `run_record`, `store_artifacts` | | See [Reports and Evidence](#-reports-and-evidence). `report_name` defaults to `cargo-audit-bin`. |

### `rust-security/deny`

Runs `cargo deny check` against the project's `deny.toml`: advisories, bans, licences and sources. Fails when a check finds errors, as `deny.toml` configures them, unless `report_only` is true; always fails when cargo deny can't complete, such as with a `deny.toml` it can't parse or a database older than `maximum-db-staleness` it may not fetch. Needs cargo-deny 0.20.0 or later.

| Parameter | Default | Description |
| --- | --- | --- |
| `checks` | *(all four)* | The checks to run, separated by commas or spaces: `advisories`, `bans`, `licenses`, `sources`. |
| `config_path` | *(empty)* | The config to use. Defaults to the first `deny.toml`, `.deny.toml` or `.cargo/deny.toml` in the manifest's directory or above. A path that doesn't exist fails the step, where cargo deny would fall back to its default config. |
| `manifest_path` | *(empty)* | The `Cargo.toml` to check, relative to `working_dir`. |
| `manifest_paths` | *(empty)* | Several `Cargo.toml` files to check instead, each with the same config and parameters, separated by commas, spaces or newlines; shell patterns are expanded. See [Check Several Workspaces Under One Policy](#check-several-workspaces-under-one-policy). |
| `metadata_path` | *(empty)* | Check this saved `cargo metadata --format-version 1` output instead of running cargo metadata. Not with `manifest_paths`. |
| `features`, `all_features`, `no_default_features` | | The feature set to check. |
| `target` | *(empty)* | Check only this target triple's dependencies. `deny.toml`'s `[graph] targets` lists several. |
| `workspace`, `exclude`, `exclude_dev` | `false`, *(empty)*, `false` | Check every workspace member, leave members out, leave out dev-dependencies. |
| `offline` | `false` | Fetch nothing: no database update (use `fetch_advisory_db`), and cargo metadata from cargo's cache only. With `[bans.std-replacements]` in `deny.toml`, run `cargo deny fetch std-replacement` earlier in the job: without that data cargo deny skips the check, and the step fails rather than pass without it. |
| `locked`, `frozen` | `false` | Fail when `Cargo.lock` is out of date; `frozen` is `locked` and `offline`. |
| `allow`, `warn`, `deny` | *(empty)* | Diagnostic codes or levels to allow, warn on or deny, separated by commas or spaces. Prefer `deny.toml`, where a reason can go with them. |
| `require_ignore_reasons` | `false` | Fail when an advisory or yanked crate ignored in `deny.toml` has no reason, or a blank one. |
| `audit_compatible_output` | `false` | Also write the advisories in cargo audit's JSON format, to `<report_name>.audit.json`. |
| `working_dir`, `extra_args` | | As for `audit`. `--format` is refused in `extra_args`, and so is `--audit-compatible-output`: use `audit_compatible_output`, which keeps that report. `extra_args` takes only options and their values, since cargo deny would read any other word as a check to run: use `checks`. |
| `output_dir`, `report_name`, `sarif`, `junit`, `report_only`, `run_record`, `store_artifacts` | | See [Reports and Evidence](#-reports-and-evidence). `report_name` defaults to `cargo-deny`. |

### `rust-security/licenses`

Writes a licence inventory of every crate in the graph with `cargo deny list`, as `<report_name>.json` and `<report_name>.tsv`. It reports and never gates.

| Parameter | Default | Description |
| --- | --- | --- |
| `formats` | `json,tsv` | `json`, `tsv` or both. |
| `layout` | `crate` | `crate` lists the licences of each crate; `license` lists the crates under each licence. |
| `working_dir`, `manifest_path`, `config_path`, `metadata_path`, `features`, `all_features`, `no_default_features`, `target`, `offline`, `locked` | | As for `deny`. |
| `output_dir`, `report_name`, `run_record`, `store_artifacts` | | See [Reports and Evidence](#-reports-and-evidence). `report_name` defaults to `licenses`. |

### `rust-security/auditable_build`

Runs `cargo auditable build` (or `install`, or `rustc`), which builds as cargo does and embeds each binary's resolved dependency list. It decides no build options: `extra_args` passes them all to cargo. It runs the `cargo-auditable` on the `PATH` directly, as cargo would, so neither an `auditable` alias in a `.cargo/config.toml` nor another `cargo-auditable` in `$CARGO_HOME/bin` can take its place.

| Parameter | Default | Description |
| --- | --- | --- |
| `subcommand` | `build` | `build`, `install` or `rustc`. |
| `extra_args` | *(empty)* | The cargo arguments, such as `--release --locked -p app --features tls-rustls --target x86_64-unknown-linux-musl`, split like shell words; nothing in them is run as shell code. |
| `working_dir` | `.` | Directory to build in. |

### `rust-security/verify_auditable`

Reads each binary's embedded dependency list back, writes it as `<report_name>-<binary>.audit.json`, and fails when a binary has none, it doesn't decode, or it doesn't have the shape cargo auditable writes: packages, exactly one root, and dependencies that are indices into the packages. Every binary is checked before the step fails, and the index, `<report_name>.json`, lists each with its SHA-256 and names the decoder.

| Parameter | Default | Description |
| --- | --- | --- |
| `binaries` | *required* | The binaries to check, separated by spaces or commas; shell patterns are expanded. Name the final files. |
| `decoder` | `auto` | What reads each `.dep-v0` section. `rust-audit-info`; `native`, the orb's own decoder, which needs only `python3` (no cargo, no build), reads ELF binaries of any architecture and writes exactly what rust-audit-info writes; or `auto`, which takes a rust-audit-info the install command verified, or else `native`, or else an unverified rust-audit-info, with a warning. `native` reads ELF only, and fails the step on another format. The run record names the decoder, and for `native`, `python3` with the decoder's SHA-256. |
| `cyclonedx` | `false` | Also write a CycloneDX 1.3 SBOM of each binary, from its embedded list, with `auditable2cdx`, to `<report_name>-<binary>.cdx.json`. |
| `working_dir` | `.` | Directory the binaries are relative to. |
| `output_dir`, `report_name`, `junit`, `run_record`, `store_artifacts` | | See [Reports and Evidence](#-reports-and-evidence). `report_name` defaults to `auditable`. |

### `rust-security/sbom`

Writes CycloneDX SBOMs of a workspace from Cargo's metadata with `cargo cyclonedx`, one per member (or per binary), into `output_dir/<report_name>/`, under each member's path in the workspace. cargo cyclonedx updates an out-of-date `Cargo.lock` as it reads it, so by default the lockfile is checked first and an out-of-date one fails the step. SBOMs an earlier run left in `output_dir/<report_name>/` (`*.cdx.json` and `*.cdx.xml`) are deleted first, so the stored artifacts are this run's. Only the SBOMs cargo cyclonedx writes in the step are taken: one already there stays, even when it is dated in the future, as a cache made where the clock ran ahead can leave it. For an SBOM of exactly what one binary links, use `verify_auditable` with `cyclonedx`.

| Parameter | Default | Description |
| --- | --- | --- |
| `format` | `json` | `json` or `xml`. |
| `spec_version` | `1.5` | CycloneDX `1.3`, `1.4` or `1.5`. |
| `describe` | `crate` | `crate`, `binaries` or `all-cargo-targets`. |
| `features`, `all_features`, `no_default_features` | | The feature set to describe. |
| `target` | *(empty)* | The target triple to describe, or `all`. Defaults to the job's `CARGO_BUILD_TARGET`, which cargo cyclonedx would use, passed as `--target` so the run record names it, or else the host's. A `CARGO_BUILD_TARGET` is ignored when this is set. |
| `top_level` | `false` | List only direct dependencies. |
| `locked` | `true` | Fail when `Cargo.lock` is missing or out of date. |
| `offline` | `false` | Use only cargo's cache. |
| `working_dir`, `manifest_path`, `extra_args` | | As for `deny`. `--manifest-path` is refused in `extra_args`: use `manifest_path`, whose workspace members this command collects the SBOMs from. |
| `output_dir`, `report_name`, `run_record`, `store_artifacts` | | See [Reports and Evidence](#-reports-and-evidence). `report_name` defaults to `sbom`. |

### `rust-security/vet`

Runs `cargo vet check`: every third-party crate must be covered by an audit, an imported audit or an exemption in the project's `supply-chain/` store. Fails when vetting fails, unless `report_only` is true; always fails when cargo vet can't run, such as without a store (`cargo vet init` creates one).

| Parameter | Default | Description |
| --- | --- | --- |
| `store_path` | *(empty)* | The store. Defaults to the store path in `Cargo.toml`'s `[package.metadata.vet]` or `[workspace.metadata.vet]`, or else `supply-chain` in the workspace root, as cargo vet does. |
| `locked` | `true` | Use the imports recorded in `imports.lock`, so cargo vet fetches nothing itself and never rewrites the store. Without it, a check that fails used imported audits that cargo vet doesn't write to `imports.lock`, so the run record can't hash them, and the step warns. |
| `frozen` | `false` | Also keep cargo metadata off the network. |
| `features`, `no_default_features`, `no_all_features` | | The feature set. cargo vet checks every feature unless `no_all_features` is true. |
| `filter_graph` | *(empty)* | A `--filter-graph` expression, such as `exclude(eq(is_dev_only(true)))`. |
| `working_dir`, `manifest_path`, `extra_args` | | As for `deny`. `--store-path` and `--manifest-path` are refused in `extra_args`, and so is `--manifest-path` passed to cargo with `--cargo-arg`: use `store_path` and `manifest_path`, which the run record follows. |
| `output_dir`, `report_name`, `junit`, `report_only`, `run_record`, `store_artifacts` | | See [Reports and Evidence](#-reports-and-evidence). `report_name` defaults to `cargo-vet`. |

### `rust-security/tree_forbid`

Fails when the dependency graph `cargo tree` resolves for a selection holds a forbidden package, or a package with a forbidden feature enabled, or breaks a rule of the `preset` it names. Writes `<report_name>.tree.txt` (what cargo tree printed) and `<report_name>.json` (the parsed packages, every rule with its status, each violation with the path from the root to it and, for a preset's rule, its reason, fix and client notes, what waivers accepted, what a flagged crate above it covers, what needs evidence from outside the graph, and the exceptions). A graph cargo tree can't resolve, or output this command can't parse, fails the step even with `report_only`. Each report's `verdict` is its own graph's; the step's exit status and the run record's `outcome` and `counts` also count what fails the whole step, such as unused waivers with `unused_waivers: deny` and evidence no waiver records with `unresolved_evidence: deny`, so automation should read those. Needs cargo. See [Guard Boundaries and Exception Premises in the Graph](#guard-boundaries-and-exception-premises-in-the-graph) and [Check a FIPS 140 Build's Cryptography](#check-a-fips-140-builds-cryptography).

| Parameter | Default | Description |
| --- | --- | --- |
| `forbidden_packages` | *(empty)* | Crate names that must not be in the graph, separated by commas, spaces or newlines. `*` matches any run of characters and `?` any one, against the whole name. |
| `forbidden_features` | *(empty)* | Features that must not be enabled, as `crate:feature`, with the same wildcards on both sides, such as `rpc-kit:transport-*-client*`. Every occurrence of the crate counts. |
| `preset` | *(empty)* | A set of named rules the orb maintains to check as well: `fips-aws-lc` or `fips-openssl`. See [docs/presets.md](docs/presets.md). |
| `preset_tier` | `standard` | `standard`, or `strict`, which adds the preset's strict rules. |
| `preset_waivers` | *(empty)* | Violations of the preset's rules to accept, decisions its review rules need, or where the evidence its evidence rules ask for is kept, a line each: `RULE-ID: reason`. After the ID, `for PACKAGE[@VERSION][, ...]` limits it to the packages (and version) it names, and `via PACKAGE[, ...]` accepts a package only where every direct dependent that breaks the rule is one `via` names and it isn't a root of the graph (with both, `for` first). A waiver of `FIPS-EVIDENCE-AWS-LC-MODULE` must name the version. Lines starting with `#` are comments; nothing is expanded. |
| `unresolved_evidence` | `warn` | Evidence a preset's evidence rule asks for that no waiver records: `warn` reports it and passes, `deny` fails the step, as a release gate should. |
| `unused_waivers` | `warn` | A waiver that accepted nothing: `allow`, `warn` or `deny` (fails the step). With `warn` or `deny`, JUnit has a `<report_name>-waivers` suite with a skipped or failed case for each. |
| `only_if_reachable`, `only_if_reachable_from` | *(empty)* | Run the check only when the package `only_if_reachable` names is in the graph of `only_if_reachable_from` (or of the selection), with the same features, target and edges. Otherwise the check is skipped, and the JSON report, JUnit and run record (`outcome: skipped`) say so. |
| `package`, `workspace` | *(empty)*, `false` | The graph's root: a package (`cargo tree -p`, as `name` or `name@version`), every workspace member together (`--workspace`), or the manifest's package. |
| `features`, `all_features`, `no_default_features` | | The feature set. |
| `target` | `all` | The target whose dependencies count; `all` covers every one. Empty is the host's. With a `preset`, check each delivered target: `all`, or dev-dependencies in `edges`, makes it warn. |
| `edges` | *(empty)* | The dependency kinds to follow: `all`, `normal`, `build`, `dev`, `no-normal`, `no-build`, `no-dev`, `no-proc-macro`. Defaults to cargo tree's (normal, build and dev). |
| `locked`, `offline`, `frozen` | `true`, `false`, `false` | As for `deny`, but `locked` defaults to `true`. |
| `exception` | *(empty)* | The exceptions or boundaries the check guards, such as `RUSTSEC-2023-0071` or `boundary:server`, carried into the JSON report and the run record. |
| `working_dir`, `manifest_path`, `manifest_paths` | | As for `deny`. With `manifest_paths`, each manifest gets its own reports and an index lists them. |
| `output_dir`, `report_name`, `junit`, `report_only`, `run_record`, `store_artifacts` | | See [Reports and Evidence](#-reports-and-evidence). `report_name` defaults to `tree-forbid`. JUnit has a test case per pattern and per preset rule; a waived rule, one that doesn't apply, or one that only asks for evidence is skipped with the reason (evidence fails instead with `unresolved_evidence: deny`). |

### `rust-security/tree_expect`

Fails unless a depth-bounded tree from `cargo tree` is exactly the expected set of packages. Writes `<report_name>.tree.txt` and `<report_name>.graph.txt` (the tree compared, and the full graph the subject's presence was read from) and `<report_name>.json` (the parsed packages, `missing`, `unexpected`, and the exceptions). Fails closed as `tree_forbid` does. Needs cargo.

| Parameter | Default | Description |
| --- | --- | --- |
| `invert` | *(empty)* | The package to invert the tree on (`cargo tree -i`), as `name` or `name@version`: the tree lists what depends on it. Empty, the tree runs forward from `package`, or the manifest's package. |
| `depth` | *required* | How many levels to compare (`--depth`); `1` is the subject and its direct dependents or dependencies. A package is within `depth` when some path to it is, so cargo tree runs with `--no-dedupe` (by default it expands a shared dependency only where it first meets it, which can hide what lies below a shorter path to it); its output lists every path, so keep `depth` small. |
| `expected` | *required* | Every package the tree holds, the subject included: `name@version` (registry), `path:name@version`, `git:name@version`, and `{root}` for the selection's root package. Quote a YAML value that starts with `{root}`. |
| `if_absent` | `fail` | When the subject isn't in the graph: `fail`, or `pass`. |
| `package`, `workspace`, `features`, `all_features`, `no_default_features`, `target`, `edges`, `locked`, `offline`, `frozen`, `exception`, `working_dir`, `manifest_path`, `manifest_paths` | | As for `tree_forbid`. |
| `output_dir`, `report_name`, `junit`, `report_only`, `run_record`, `store_artifacts` | | See [Reports and Evidence](#-reports-and-evidence). `report_name` defaults to `tree-expect`. JUnit has a test case per manifest. |

### `rust-security/store_reports`

Stores `output_dir` as job artifacts under `rust-security-reports/`, even when an earlier step failed. Each reporting command stores `output_dir` after itself by default, so a job with several of them uploads the shared directory once per command, each time with more in it. Turn that off on each and store the reports once, at the end:

```yaml
steps:
  - rust-security/deny:
      store_artifacts: false
      report_name: deny-app
  - rust-security/deny:
      manifest_path: fuzz/Cargo.toml
      store_artifacts: false
      report_name: deny-fuzz
  - rust-security/audit:
      store_artifacts: false
  - rust-security/store_reports
```

JUnit results need nothing of the kind: each command stores only its own `junit/<report_name>.xml`.

| Parameter | Default | Description |
| --- | --- | --- |
| `output_dir` | `/tmp/rust-security-reports` | The `output_dir` the reporting commands wrote into. |
| `store_artifacts` | `true` | Store `output_dir`. A job that takes a `store_artifacts` setting of its own can pass it here, after setting `store_artifacts: false` on each reporting command. |

String parameters expand environment variables, such as `${CIRCLE_SHA1}`, except `output_dir`, `report_name` and `install`'s `tools`, which CircleCI reads when it compiles the config, before the job's environment exists. In `extra_args` and the lists, that happens before the value is split, so quote a variable that may hold spaces.

## ⚡ GitHub Actions

Each of the orb's commands has a GitHub Action of the same name. The actions run the same scripts as the orb, so they check the same things the same way, and take the same inputs with the same defaults.

| Action | Orb command |
| --- | --- |
| `juburr/rust-security-orb/actions/install@v0.5.0` | [`rust-security/install`](#rust-securityinstall) |
| `juburr/rust-security-orb/actions/install_cargo_audit@v0.5.0`, `install_cargo_deny`, `install_cargo_auditable`, `install_cargo_cyclonedx`, `install_cargo_vet`, `install_rust_audit_info`, `install_auditable2cdx` | [`rust-security/install_<tool>`](#rust-securityinstall_tool) |
| `juburr/rust-security-orb/actions/fetch_advisory_db@v0.5.0` | [`rust-security/fetch_advisory_db`](#rust-securityfetch_advisory_db) |
| `juburr/rust-security-orb/actions/audit@v0.5.0` | [`rust-security/audit`](#rust-securityaudit) |
| `juburr/rust-security-orb/actions/audit_bin@v0.5.0` | [`rust-security/audit_bin`](#rust-securityaudit_bin) |
| `juburr/rust-security-orb/actions/deny@v0.5.0` | [`rust-security/deny`](#rust-securitydeny) |
| `juburr/rust-security-orb/actions/licenses@v0.5.0` | [`rust-security/licenses`](#rust-securitylicenses) |
| `juburr/rust-security-orb/actions/auditable_build@v0.5.0` | [`rust-security/auditable_build`](#rust-securityauditable_build) |
| `juburr/rust-security-orb/actions/verify_auditable@v0.5.0` | [`rust-security/verify_auditable`](#rust-securityverify_auditable) |
| `juburr/rust-security-orb/actions/sbom@v0.5.0` | [`rust-security/sbom`](#rust-securitysbom) |
| `juburr/rust-security-orb/actions/vet@v0.5.0` | [`rust-security/vet`](#rust-securityvet) |
| `juburr/rust-security-orb/actions/tree_forbid@v0.5.0` | [`rust-security/tree_forbid`](#rust-securitytree_forbid) |
| `juburr/rust-security-orb/actions/tree_expect@v0.5.0` | [`rust-security/tree_expect`](#rust-securitytree_expect) |
| `juburr/rust-security-orb/actions/store_reports@v0.5.0` | [`rust-security/store_reports`](#rust-securitystore_reports) |

To upload the advisories to GitHub code scanning (the job needs `permissions: security-events: write`), point the upload at the SARIF report:

```yaml
      - uses: juburr/rust-security-orb/actions/deny@v0.5.0
        with:
          report_only: "true"
      - uses: github/codeql-action/upload-sarif@v4
        with:
          sarif_file: /tmp/rust-security-reports/cargo-deny.sarif
          category: cargo-deny
```

To persist the advisory database for later jobs, as [Fetch the Advisory Database Once per Workflow](#fetch-the-advisory-database-once-per-workflow) does with CircleCI's workspace, upload `fetch_advisory_db`'s `archive` with `actions/upload-artifact`, download it in the later jobs, and pass it to their `fetch_advisory_db` as `import`.

How they differ from the orb's commands:

- **Versions.** An action is referenced by the repository's release tag, such as `v0.5.0`, the same tag the orb is published from. There is no moving major tag yet. For the strongest pinning, use the tag's commit SHA: `juburr/rust-security-orb/actions/deny@<sha> # v0.5.0`.
- **Inputs are strings.** Write booleans and numbers quoted, such as `report_only: "true"` or `depth: "1"`. The scripts check every boolean and enum themselves.
- **Environment variables.** The orb expands `$NAME` in its parameters with the CircleCI CLI, which GitHub's runners don't have, so the actions take values as they are. Use GitHub's expressions instead, such as `binaries: ${{ runner.temp }}/dist/*`.
- **Artifacts.** A command that stores artifacts uploads `output_dir` with [`actions/upload-artifact`](https://github.com/actions/upload-artifact), even when the step fails, as an artifact named `rust-security-reports-<report_name>-` and a random suffix, since artifact names must be unique in a workflow run; `store_reports` names it after `output_dir`'s last directory instead. Give `store_reports` `if: always()`, so it uploads after a failed check. There is no Tests tab: JUnit files are in `output_dir/junit/`, for any JUnit report action.
- **Run records** name the GitHub Actions run (its URL, commit and job) where the orb's name the CircleCI job.
- **Caching.** `caching` stores each tool's verified download (or crate archive) with [`actions/cache`](https://github.com/actions/cache), with the same key ingredients as the orb. The cache is restored before the install and saved right after it, and what it restores is verified again. It counts toward the repository's GitHub Actions cache storage.
- **Exports.** What a command exports to later steps (the install path on the `PATH`, `fetch_advisory_db`'s `RUSTSEC_ADVISORY_DB`) is passed on through `GITHUB_PATH` and `GITHUB_ENV`.
- **`no_output_timeout`** is CircleCI's, and the install actions that build from crates have none; set `timeout-minutes` on the job or step instead.
- **Runners.** CI installs every tool on GitHub-hosted `ubuntu-24.04` and `ubuntu-24.04-arm` runners and builds and checks an auditable binary on both, installs the prebuilt tools from the cache with the download hosts blocked, runs every check on the fixture as on CircleCI, offline too, and validates every report the actions uploaded.

The actions are composite actions in [`actions/`](actions), next to the orb's source. Each passes its inputs to the orb's script as environment variables, never pasting them into a script, and [`actions/run_script.sh`](actions/run_script.sh) gives the script what CircleCI would: a `BASH_ENV` file for the values it hands to later steps, which it then passes on through `GITHUB_PATH` and `GITHUB_ENV`.

## 📄 Reports and Evidence

| Parameter | Default | Description |
| --- | --- | --- |
| `output_dir` | `/tmp/rust-security-reports` | Absolute path of the directory for the reports. |
| `report_name` | *(per command)* | The reports' file name, without extension. |
| `sarif` | `true` | Also write `<report_name>.sarif`, SARIF 2.1.0 (`audit`, `audit_bin`, `deny`). |
| `junit` | `false` | Also write `junit/<report_name>.xml` and store it with `store_test_results`, for CircleCI's Tests tab. On GitHub it is uploaded with `output_dir`. |
| `report_only` | `false` | Report findings without failing the step. A tool that can't complete still fails it. |
| `run_record` | `false` | Also write `<report_name>.run-record.json`. |
| `store_artifacts` | `true` | Store `output_dir` as artifacts under `rust-security-reports/` (on GitHub, a workflow artifact), even when the step fails. With several reporting commands in a job, set it to `false` on each and end the job with `store_reports`. |

| Report | Written by |
| --- | --- |
| Native JSON | `audit`, `audit_bin` (cargo audit's `--json`), `deny` (cargo-deny's JSON diagnostics, one per line, `.jsonl`), `licenses`, `verify_auditable`, `vet` |
| Unused ignores | `audit` and `audit_bin` with `unused_ignores`: `<report_name>.ignores.json` |
| Index | `audit` with `lockfiles`, `deny` with `manifest_paths`, `audit_bin` and `verify_auditable`: `<report_name>.json`, listing each input with its SHA-256, its report and its result |
| SARIF 2.1.0 | `audit`, `audit_bin`, `deny`. cargo-deny's SARIF output exits 0 whatever it finds, so `deny` writes it in a second, offline pass after the JSON pass has decided. |
| JUnit XML | `audit`, `audit_bin`, `deny`, `vet`: one test case per finding, so the Tests tab lists each advisory with its crate (for `deny`, an ignore in `deny.toml` that matched nothing by its advisory ID, or its crate for a yanked crate). Errors fail; warnings that don't fail the step are skipped, and a clean run has one passing case. `verify_auditable`: one test case per binary. |
| CycloneDX | `sbom`, and `verify_auditable` with `cyclonedx` |
| Licence inventory | `licenses` (JSON and TSV) |
| Dependency graph | `tree_forbid` and `tree_expect`: what `cargo tree` printed (`.tree.txt`, and `.graph.txt` or `.reachability.txt`), and a JSON report of the parsed packages and the verdict; for `tree_forbid` with a `preset`, every rule's status, each violation's reason, fix and client notes, what waivers accepted, and what is covered by a forbidden crate above it |
| Run record | every reporting command except `fetch_advisory_db` and `store_reports`, with `run_record` (see [Keep Evidence for an Assessor](#keep-evidence-for-an-assessor)) |

## 🔒 Secure by Design

- **Least Privilege**: Installs to a user-owned directory by default, with no `sudo` usage anywhere in this orb. Everything runs as the job's user, on the executor, with nothing in a container.
- **Integrity**: SHA-512 checksum validation of every tool, on by default and failing closed: a version this orb has no checksum for is refused before anything is downloaded, a download or crate archive that doesn't match is never installed, and the commands warn when the tool they find on the `PATH` isn't the one an install command verified. See [Checksum Verification](#-checksum-verification).
- **Fail closed**: a tool that can't complete fails the step even with `report_only`, and so do a lockfile with no packages, a `config_path` that doesn't exist, a binary pattern that matches nothing, and an advisory database too old to trust.
- **Confidentiality**: No command needs a secret. The one credential the orb handles, a private advisory mirror's `Authorization` header, is read from the environment variable `auth_header_env_var` names and reaches git through its environment, never a command line or the log. `extra_args` and the lists are split without running anything in them, so a value that reached one through an environment variable, such as a branch name, can't run a command.
- **Privacy**: No usage data of any kind is collected or shipped back to the orb developer.

> [!IMPORTANT]
> **Info for security teams:** see [Network Access](#-network-access) for every host the orb contacts, and what turns each off.

## 💻 Supported Platforms

Linux executors on `x86_64` (amd64) and `aarch64`/`arm64` (arm64), including CircleCI [Arm resource classes](https://circleci.com/docs/using-arm/). macOS and Windows executors aren't supported yet: `install` fails on them rather than install a binary that can't run. The arm64 releases of cargo-audit and cargo-cyclonedx link glibc (2.18 and 2.34 or newer), so on arm64 they need a glibc-based image such as `cimg/rust`; on Alpine and other musl-based arm64 images, their install fails before downloading anything. The other release binaries are static, and the tools built from crates build wherever cargo runs. CI runs every command on `cimg/rust` (Docker, amd64), installs every tool and builds an auditable binary on an Arm Docker executor, and runs the offline checks, the native decoder's on both builds included, on a machine executor with no Rust toolchain. The GitHub Actions run on GitHub-hosted `ubuntu-24.04` and `ubuntu-24.04-arm` runners (see [GitHub Actions](#-github-actions)).

The commands need bash 4 or newer, `jq`, `git` (for `fetch_advisory_db` and to date a database), `awk`, `tar`, `gzip`, `xz` (cargo-auditable and cargo-cyclonedx ship `.tar.xz` archives), `curl` or `wget`, and the standard coreutils, including `mktemp`, `realpath`, `sha256sum` and `sha512sum`. `deny`, `licenses`, `sbom`, `vet`, `tree_forbid`, `tree_expect` and `auditable_build` run cargo (`deny` and `licenses` don't with `metadata_path`), and installing cargo-vet, rust-audit-info or auditable2cdx needs cargo and a C linker. The native `.dep-v0` decoder of `verify_auditable` and `audit_bin` needs `python3` (3.8 or newer, standard library only) instead. `cimg/rust` has all of them.

The cache is keyed by tool, version, executor architecture and home directory, so amd64 and arm64 jobs never share a cached download. On executors whose `PATH` doesn't already include `install_path` (for example, machine executors), `install` adds it for later steps through `BASH_ENV`.

## 🔑 Mirrors That Need a Login

`download_base_url` points the install at an internal mirror, such as an Artifactory remote repository. When the mirror needs a login, the install takes it from the entry for the mirror's host in the `.netrc` file (`NETRC`, or `~/.netrc`), which an earlier step writes, such as from a context's variables. Artifactory takes an access token as the password.

```yaml
- run:
    name: Log In to the Mirror
    command: |
      umask 077
      printf 'machine %s login %s password %s\n' artifactory.example.com "${ARTIFACTORY_USER}" "${ARTIFACTORY_TOKEN}" >> ~/.netrc
```

`printf` is a shell builtin, so the token never reaches a command line.

How the login is kept to the mirror:

- **One entry, in a private file.** The install copies the first complete entry for the mirror's host, alone, into a file only the job's user can read, and gives that file to curl. curl never reads the rest of your `.netrc`: not a `default` entry, not an entry without a password (curl 7.76.0 to 8.11.1 could send a password on to a host the server redirects to, CVE-2024-11053 and CVE-2025-0167, when the `.netrc` held either), and not a token for another host, such as `github.com`.
- **Only for the mirror.** curl gets the file only for URLs under the mirror. Downloads from anywhere else get no login.
- **Never past a redirect.** When the mirror redirects a download to another host, such as the cloud storage an Artifactory keeps its files in, that host gets no login, even when a `~/.curlrc` says `location-trusted`.
- **curl only.** wget reads every entry in `~/.netrc` and can't be limited to one, so an install that would send a mirror login with wget fails and asks for curl.
- **Out of the log.** The log names the `.netrc` file and the host, never the login. A `.netrc` other users can read is reported.

An entry the install can't use as curl would, one without a login or password or with a quoted value, is reported, and the mirror is then asked without a login. A mirror that refuses a download without one is reported with the entry it needs.

## 🔐 Checksum Verification

The install commands check each download against a SHA-512 lookup table built into the orb, with one entry per tool, version and architecture (or one per version for a crate archive, which is the same on every architecture). The `verify_checksums` parameter controls what happens:

| Value | Version in the orb's table | Version not in the table |
| --- | --- | --- |
| `strict` (default) | ✅ Verified; install fails on mismatch | ⛔ Install fails before anything is downloaded |
| `known_versions` | ✅ Verified; install fails on mismatch | ⚠️ Installed **unverified**, with a warning |
| `false` | ⚠️ Not verified | ⚠️ Installed **unverified** |

Each tool's `src/install/<tool>/install_hash.sh -v <version>` makes its table entries. Before printing them, it checks the download against what upstream publishes for it:

| Tool | Versions in the table | Installed from | Checked against before an entry is added |
| --- | --- | --- | --- |
| cargo-audit | 0.22.0 – 0.22.2 | GitHub release binary | Nothing: upstream publishes no checksums, signatures or provenance, so the entries are **checksum-only** (the release as GitHub served it over HTTPS when the entry was made) |
| cargo-deny | 0.20.2 | GitHub release binary | The `.sha256` published with each asset |
| cargo-auditable | 0.7.5 – 0.7.7 | GitHub release binary | The `.sha256` published with each asset |
| cargo-cyclonedx | 0.5.8, 0.5.9 | GitHub release binary | The `.sha256` published with each asset, and GitHub's build attestation for it when `gh` is installed |
| cargo-vet | 0.10.1, 0.10.2 | crates.io archive, built with `cargo install --locked` | The SHA-256 in the crates.io index; yanked versions are refused |
| rust-audit-info | 0.5.4 | crates.io archive, built with `cargo install --locked` | The SHA-256 in the crates.io index; yanked versions are refused |
| auditable2cdx | 0.1.0 | crates.io archive, built with `cargo install --locked` | The SHA-256 in the crates.io index; yanked versions are refused |

A build from a crate archive also depends on the crates its `Cargo.lock` pins, which cargo checks against the checksums in that lockfile; the binary it builds can't be checked against a checksum, which is why its install record says `source-built`. If you pin a version newer than this orb's table, `strict` fails until the orb is upgraded. Upgrade the orb (or open a PR adding the checksums) rather than opting out.

## 🌐 Network Access

Hosts to allow (HTTPS, port 443) when running on a locked-down, self-hosted runner, and what turns each off:

| Host | Needed by | Purpose | Not contacted when |
| --- | --- | --- | --- |
| `github.com` | `install` (cargo-audit, cargo-deny, cargo-auditable, cargo-cyclonedx); `fetch_advisory_db`; `audit` and `audit_bin`; `deny` | Release downloads; the RustSec advisory database, which cargo-audit and cargo-deny also update themselves; cargo-deny's `std-replacement-data` repository | `download_base_url` is set; `fetch_advisory_db` imports, or `url` names a mirror; `audit` and `audit_bin` run with `no_fetch`; `deny` runs with `offline` |
| `release-assets.githubusercontent.com`, `objects.githubusercontent.com` | `install`, for the same tools | Where GitHub redirects release downloads | `download_base_url` is set |
| `index.crates.io` | `install` (cargo-vet, rust-audit-info, auditable2cdx); `audit` and `audit_bin`; `deny`, `licenses`, `sbom`, `vet`, `auditable_build`, `tree_forbid`, `tree_expect` | crates.io's index: resolving dependencies, and yanked-crate checks | The crates come from a [source replacement](https://doc.rust-lang.org/cargo/reference/source-replacement.html); `audit` and `audit_bin` run with `no_yanked`; `deny` and `licenses` run with `offline` or `metadata_path`; `sbom`, `tree_forbid` and `tree_expect` with `offline` |
| `static.crates.io` | `install` (the same three); `deny`, `licenses`, `sbom`, `vet`, `auditable_build`, `tree_forbid`, `tree_expect` | Crate archives, for builds and for `cargo metadata` and `cargo tree` | As for `index.crates.io`, or when cargo's cache already holds the crates |
| The hosts in `supply-chain/config.toml`'s `[imports]` | `vet` with `locked: false` | Audits imported from other organizations | `locked` is `true` (the default) |
| `circleci-tasks-prod.s3.us-east-1.amazonaws.com` | The install commands with `caching: true` (the default), on CircleCI cloud with self-hosted runners | CircleCI's cache storage, used by the built-in `restore_cache` and `save_cache` steps (see the [runner FAQ](https://circleci.com/docs/guides/execution-runner/runner-faqs/#what-connectivity-is-required)) | `caching` is `false` |
| GitHub's cache and artifact storage | The install actions with `caching: true`, through `actions/cache`; the reporting actions with `store_artifacts: true`, through `actions/upload-artifact`, on self-hosted GitHub runners | The tools' verified downloads, and the reports (see GitHub's [self-hosted runner communication](https://docs.github.com/en/actions/reference/runners/self-hosted-runners#requirements-for-communication-with-github)) | `caching` and `store_artifacts` are `false` |

Hosts you configure, contacted only by the commands that take them:

| Host | Needed by | Purpose |
| --- | --- | --- |
| The mirror in `download_base_url` | The install commands of the four prebuilt tools | Release downloads, in place of GitHub |
| The repository in `url`, and the `db-urls` in `deny.toml` | `fetch_advisory_db`; `deny` without `offline` | An internal mirror of the advisory database |
| The registry a source replacement names | Everything that runs cargo | crates.io's index and archives, in place of crates.io |

`HTTPS_PROXY` and `NO_PROXY` apply to every tool. The [offline recipe](#run-without-network-access) runs every check with none of these hosts reachable.

## 🗺️ Not Yet Included

- **`unsafe_report`** with cargo-geiger: its counts change with features and targets, it is marked experimental, needs a newer Rust than the other tools and OpenSSL to build, and runs `cargo clean`, which throws away the job's build. It will come when an inventory of `unsafe` can be made reliable enough to read.
- **`summarize`** (a Markdown table of findings for a PR comment): the JSON, SARIF and JUnit reports carry the same information for now.
- **A signed advisory database bundle**: `fetch_advisory_db`'s `archive`, with its commit in every run record, is the shareable snapshot; sign or attest it with [cosign-orb](https://github.com/juburr/cosign-orb) (`sign_blob`) to share one vetted copy across an organization.
- **Installing for another architecture** (an `arch: amd64 | arm64` override on the install commands, for copying a verified tool into a multi-arch image build): the architecture, the smoke test that runs the installed binary and the cache key all come from the executor, in install code every juburr orb shares, so the change belongs there, made once for the whole family. Until then, install on an executor of the image's architecture (an [Arm resource class](https://circleci.com/docs/using-arm/) for arm64).
- **Rule catalogs of your own** in the presets' format, with IDs, reasons and fixes: the orb adds no policy format for you to maintain. Your own rules go in `forbidden_packages` and `forbidden_features`, or `deny.toml`'s `[bans]`, whose `reason` field cargo-deny reports.
- **Presets for other modules**, such as BoringSSL's FIPS module (BoringCrypto) or wolfSSL's: the catalog takes one preset per module, and each needs the same research into which crates and features build the validated module.
- **macOS executors**.

## 🤝 Contributing

This is an unofficial, community-maintained orb, and contributions are welcome! Bug reports, feature ideas and pull requests all help.

- **Found a bug or have an idea?** [Open an issue](https://github.com/juburr/rust-security-orb/issues).
- **Need a newer tool release?** Generate its checksums with `src/install/<tool>/install_hash.sh -v <version>`, paste them into the `sha512sums` table in that tool's `src/install/<tool>/install.sh`, update the default version in the tool's `install_<tool>` command and in `install`, and open a pull request. The script checks the download against what upstream publishes before printing anything; cargo-audit publishes nothing to check against, so its entries need `-c NONE` and are checksum-only. It needs bash 4 or newer, `curl`, `jq` (for the crates), and the standard coreutils, including `sha256sum` and `sha512sum`.
- **Before opening a pull request**, run the checks CI runs. The tests run offline; `tests/commands_test.sh` needs `jq` and Python's `jsonschema`. `circleci orb validate` checks the packed orb against the CircleCI API, so it needs network access.

  ```bash
  yamllint .
  shellcheck src/scripts/*.sh src/scripts/lib/*.sh src/install/*/*.sh tests/*.sh
  for t in tests/*_test.sh; do bash "$t" || break; done
  circleci orb pack src > orb.yml && circleci orb validate orb.yml
  ```

## 🎨 Logo

Need the logo for a slide deck, blog post, or internal developer portal? PNGs with transparent backgrounds are in [`assets/logos`](assets/logos): [64](assets/logos/rust-security-orb-64px.png) · [128](assets/logos/rust-security-orb-128px.png) · [256](assets/logos/rust-security-orb-256px.png) · [512](assets/logos/rust-security-orb-512px.png) · [1024](assets/logos/rust-security-orb-1024px.png) px

## 📜 License

[MIT](LICENSE) © 2026 Justin Burr

<br>

<div align="center">
  <img src="assets/logos/rust-security-orb-128px.png" width="64" alt="Rust Security Orb logo">
  <br>
  <sub>Safer builds, brighter tomorrows. If this orb helps your team, a ⭐ helps others find it.</sub>
  <br>
  <sub><a href="#rust-security-for-circleci-and-github-actions">Back to top ↑</a></sub>
</div>
