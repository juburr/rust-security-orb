#!/usr/bin/env python3
"""Check a strict tree_forbid report against one release selection and an evidence file.

Run in the same trusted job and Cargo working directory, after tree_forbid succeeds.
The release system must authenticate the evidence and check the deployed module.
"""

import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys


PROVIDERS = {
    "fips-aws-lc": ("FIPS-EVIDENCE-AWS-LC-MODULE", "aws-lc-fips-sys"),
    "fips-openssl": ("FIPS-EVIDENCE-OPENSSL-PROVIDER", "openssl-sys"),
}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def digest(path):
    with path.open("rb") as stream:
        sha = hashlib.sha256()
        for chunk in iter(lambda: stream.read(65536), b""):
            sha.update(chunk)
        return sha.hexdigest()


def check_reports(args, record, graph, report_path, tree_path):
    require(record["command"] == graph["command"] == "tree_forbid"
            and record["outcome"] == graph["verdict"] == "passed"
            and record["exit_code"] == 0, "unsuccessful or skipped step")
    counts = record["counts"]
    require(counts["selections"] == 1
            and all(counts[k] == 0 for k in ("violations", "skipped", "unused_waivers", "evidence"))
            and graph["violations"] == graph["evidence"] == [],
            "incomplete selection or outstanding decisions")
    require(graph["only_if_reachable"] is None and graph["manifest"] is None and len(graph["runs"]) == 1,
            "expected one unconditional selection in the working directory")
    for policy in (record["preset"], graph["preset"]):
        require(policy["name"] == args.preset and policy["tier"] == "strict"
                and policy["catalog_sha256"] == args.catalog, "unexpected preset, tier or catalog")
    require(record["preset"]["revision"] == graph["preset"]["revision"], "inconsistent policy revision")
    require(all(w["used"] is True for w in record["preset"]["waivers"]), "unused waiver")

    reports = {Path(item["path"]).resolve(): item["sha256"] for item in record["reports"]}
    require(all(reports.get(p) == digest(p) for p in (report_path, tree_path)), "report digest mismatch")
    inputs = record["inputs"]
    require({"manifest", "lockfile"} <= {item["role"] for item in inputs}
            and all(digest(Path(item["path"])) == item["sha256"] for item in inputs),
            "missing or changed manifest or lockfile")
    lock = graph["lockfile"]
    require(lock["sha256"] == digest(Path(lock["path"])), "wrong lockfile")


def check_selection(args, record, run, tree_path, name):
    selection = ["tree", "-p", args.package]
    if args.features:
        selection.extend(["--features", args.features])
    if args.no_default_features:
        selection.append("--no-default-features")
    selection.extend(["--target", args.target, "--edges"])
    fmt = ["--prefix", "depth", "--format", "{p}\t{f}", "--color", "never"]
    locked_modes = (["--locked"], ["--offline", "--locked"], ["--frozen"])
    require(run["role"] == "graph" and run["exit_code"] == 0 and run["sha256"] == digest(tree_path)
            and run["arguments"] == record["arguments"]
            and any(run["arguments"] == selection + ["no-dev"] + flags + fmt for flags in locked_modes),
            "expected the exact locked package, target, features and no-dev edges")

    # Reconstruct from approved inputs. Never execute the command text in a report.
    def cargo_tree(edges):
        return subprocess.check_output(["cargo"] + selection + [edges, "--frozen"] + fmt)

    require(cargo_tree("no-dev") == tree_path.read_bytes(), "the current graph differs from the report")
    normal = cargo_tree("normal,no-proc-macro").decode().splitlines()
    roots = [line for line in normal if line.startswith("0")]
    require(len(roots) == 1 and roots[0].startswith("0" + args.package + " v"), "unexpected root")
    # Path and git sources carry an extra parenthesis before the feature delimiter.
    expected = re.compile(r"^[1-9][0-9]*" + re.escape(name + " v" + args.version) + r"\t")
    require(any(expected.match(line) for line in normal), "expected registry binding absent from normal dependencies")


def check_evidence(path, waived, waivers, rule, binding):
    entries = [entry for entry in waived if entry["rule"] == rule]
    require(len(entries) == 1 and entries[0]["package"] == binding
            and entries[0]["waiver"]["for"] == [binding], "expected a single, exact binding waiver")
    waiver = entries[0]["waiver"]
    require(dict(waiver, used=True) in waivers, "binding waiver missing from run record")
    require(path.is_file() and path.stat().st_size > 0, "missing external evidence file")
    references = [word for word in waiver["reason"].split() if word.startswith("sha256=")]
    require(references == ["sha256=" + digest(path)], "waiver must reference this evidence digest exactly once")


def check(args):
    rule, name = PROVIDERS[args.preset]
    require(args.target and args.target != "all", "specify one delivered target")
    require(re.fullmatch(r"[A-Za-z0-9_-]+", args.package), "expected one package name")
    require(re.fullmatch(r"[a-f0-9]{64}", args.catalog), "expected a pinned catalog SHA-256")
    require(re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+(?:[-+][0-9A-Za-z.+-]+)?", args.version),
            "pass an exact binding version")
    binding = name + "@" + args.version
    base = str(args.base.resolve())
    report_path = Path(base + ".json")
    tree_path = Path(base + ".tree.txt")
    record = json.loads(Path(base + ".run-record.json").read_bytes())
    graph = json.loads(report_path.read_bytes())
    check_reports(args, record, graph, report_path, tree_path)
    check_selection(args, record, graph["runs"][0], tree_path, name)
    check_evidence(args.evidence, graph["waived"], record["preset"]["waivers"], rule, binding)
    print(f"Graph and evidence reference agree for {args.package} on {args.target} ({binding}).")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base", type=Path, help="path to report without .json")
    parser.add_argument("--preset", required=True, choices=PROVIDERS)
    parser.add_argument("--package", required=True)
    parser.add_argument("--target", required=True)
    parser.add_argument("--catalog", required=True, help="approved catalog SHA-256")
    parser.add_argument("--version", required=True, help="approved sys crate version")
    parser.add_argument("--features", default="", help="exact comma-separated Cargo features")
    parser.add_argument("--no-default-features", action="store_true")
    parser.add_argument("--evidence", required=True, type=Path, help="independently approved evidence file")
    try:
        check(parser.parse_args())
    except (ValueError, KeyError, IndexError, TypeError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(f"Release check failed: {error}")
