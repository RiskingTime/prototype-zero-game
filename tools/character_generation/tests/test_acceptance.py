"""Stage 26 / CG-0 independent acceptance tests (reviewer: Claude). Reissue 4, 16 Dec 2026.

Written against tools/character_generation/CONTRACT.md at commit
4975429c776ecf00d8a17e4462b1a8ad61c350ce and the committed schemas (schema/character-1.json,
schema/bundle-1.json). Standard library only. Commit this file and tests/acceptance/ unchanged.

Run (contract discovery command, from the repository root):

    python3 -m unittest discover -s tools/character_generation/tests -p "test_*.py"

Most cases call cli.main(argv) in-process with socket.socket, socket.create_connection and
socket.getaddrinfo patched to raise AssertionError (P1, C2). Exit-code cases also run
`python3 -I tools/character_generation/cli.py ...` from the repository root as a subprocess.
Reissue 4 changes only the reference-locator cases (Codex review conflict 2, head 9f6672b):
a permission must match the manifest's exact locator, so a manifest-only locator change is
REFERENCE_INELIGIBLE, and the stale-approval case now moves asset, permission and manifest
together. Fixtures are unchanged from reissue 3.

Negative cases assert the exact (code, severity, path) diagnostic set (C7). Readiness
reasons are compared as (code, path) sets. Message text is never asserted.

Reviewer readings of the contract that these tests depend on (reported to the writer with the
reissue; challenge any of them before committing rather than editing this file):
  R1  A relative source_manifest path resolves from the directory that holds the bundle file.
  R2  The report's top-level authorization_reasons is the sorted union of the reasons of every
      requested brief, plus NO_BRIEF when no brief is requested.
  R3  Each brief carries "fixture": true/false (true exactly in mode "fixture").
  R4  A DERIVED provenance source must be catalogue:<collection>/<id> naming the field's own
      value; otherwise PROVENANCE_INVALID at the provenance entry.
  R5  A template referenced from a member of the wrong type (for example a portrait_style
      profile in sprite_template_id) is INCOMPATIBLE_TEMPLATE at that member.
  R6  A classless character's individual_scores without EXPLICIT/ESTABLISHED sourced provenance
      is INFERRED_SCORES only (not also MISSING_PROVENANCE); with sourced provenance any
      in-range scores are valid and need not total 25.
  R7  A brief's authorization_ready means its own authorization_reasons list is empty.
Not covered here because the contract leaves the expected pointer or record format open:
COMPOSITE_REFERENCE, SPRITE_METADATA, LINEAGE_MISSING, UNDECLARED_INPUT, KNOWN_LEGACY_DRIFT
and STALE_DRIFT_ALLOWLIST (no allowlist entry format), and identical-content duplicate
characters. Codex's own tests remain responsible for them until the contract pins them.
"""
import contextlib
import copy
import hashlib
import importlib.util
import io
import json
import os
import random
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
TOOL = ROOT / "tools" / "character_generation"
CLI = TOOL / "cli.py"
FIXTURES = Path(__file__).resolve().parent / "acceptance"
ATTRS = ["STR", "DEX", "CON", "INT", "WIS"]
REPORT_KEYS = {"schema_version", "command", "ok", "diagnostics", "runtime_eligibility", "authorization_ready",
               "authorization_reasons", "briefs", "drift"}
BRIEF_KEYS = {"brief_id", "character_id", "fixture", "generation_authorized", "authorization_ready",
              "authorization_reasons", "spec_sha256", "reference_manifest_sha256", "derived_scores", "character"}
CLASS_HEADER = ["Class template ID", "Class", "Key attributes", "STR", "DEX", "CON", "INT", "WIS", "Total",
                "Status", "Runtime source", "Notes"]
W, I = "/characters/0", "/characters/1"          # fixture_wren (Knight), fixture_ida (classless)
A = W + "/generation/authorization"
R = W + "/reference_manifest/0"


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")


def sha(data):
    return hashlib.sha256(data).hexdigest()


def esc(token):
    return token.replace("~", "~0").replace("/", "~1")


def load(name):
    return json.loads((FIXTURES / name).read_text(encoding="utf-8"))


def spec_digest(character):
    return sha(canonical({k: v for k, v in character.items() if k != "generation"}))


def reseal(bundle, index=0):
    """Recompute the fixture approval digests so only the intended defect remains."""
    character = bundle["characters"][index]
    auth = character["generation"]["authorization"]
    auth["spec_sha256"] = spec_digest(character)
    auth["reference_manifest_sha256"] = sha(canonical(character["reference_manifest"]))
    return bundle


def without_ida_brief(bundle):
    bundle["characters"][1]["generation"].update({"brief_id": None, "requested_outputs": []})
    return bundle


def err(code, path):
    return (code, "error", path)


def _load_cli():
    added = [p for p in (str(ROOT), str(TOOL)) if p not in sys.path]
    sys.path[:0] = added
    try:
        spec = importlib.util.spec_from_file_location("cg0_cli_under_test", CLI)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module
    finally:
        for p in added:
            sys.path.remove(p)


@contextlib.contextmanager
def no_network():
    def refuse(*_args, **_kwargs):
        raise AssertionError("CG-0 must not use the network")
    saved = socket.socket, socket.create_connection, socket.getaddrinfo
    socket.socket = socket.create_connection = socket.getaddrinfo = refuse
    try:
        yield
    finally:
        socket.socket, socket.create_connection, socket.getaddrinfo = saved


class Cg0Case(unittest.TestCase):
    maxDiff = None
    cli = None

    @classmethod
    def setUpClass(cls):
        if not CLI.is_file():
            raise AssertionError("tools/character_generation/cli.py is missing")
        if Cg0Case.cli is None:
            out, err_ = io.StringIO(), io.StringIO()
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err_), no_network():
                Cg0Case.cli = _load_cli()
            if out.getvalue() or err_.getvalue():
                raise AssertionError("importing cli.py must not print")

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="cg0_acceptance_"))
        shutil.copytree(FIXTURES / "sources", self.tmp / "sources")

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    # ------------------------------------------------------------------ running
    def main(self, *args):
        """In-process cli.main(argv) with sockets blocked; returns (exit, report, raw bytes)."""
        stdout = io.TextIOWrapper(io.BytesIO(), encoding="utf-8", newline="")
        stderr = io.StringIO()
        saved = sys.stdout, sys.stderr
        sys.stdout, sys.stderr = stdout, stderr
        try:
            with no_network():
                try:
                    code = self.cli.main([str(a) for a in args])
                except SystemExit as exc:
                    code = exc.code
        finally:
            sys.stdout, sys.stderr = saved
        stdout.flush()
        raw = stdout.buffer.getvalue()
        report = json.loads(raw.decode("utf-8")) if raw.strip() else None
        return code, report, raw

    def subprocess(self, *args):
        proc = subprocess.run([sys.executable, "-I", "tools/character_generation/cli.py", *map(str, args)],
                              cwd=ROOT, capture_output=True, timeout=120)
        return proc.returncode, proc.stdout, proc.stderr.decode("utf-8", "replace")

    def write(self, bundle, name="bundle.json"):
        path = self.tmp / name
        path.write_text(json.dumps(bundle, indent=2, ensure_ascii=False), encoding="utf-8")
        return path

    def run_cmd(self, command, bundle, *extra):
        return self.main(command, "--bundle", self.write(bundle), *extra)

    # ------------------------------------------------------------------ assertions
    def assert_report(self, report, command, raw=None):
        self.assertIsInstance(report, dict)
        self.assertEqual(set(report), REPORT_KEYS)
        self.assertEqual(report["schema_version"], "cg-report-1")
        self.assertEqual(report["command"], command)
        diags = [(d["code"], d["severity"], d["path"]) for d in report["diagnostics"]]
        self.assertEqual(diags, sorted(set(diags), key=lambda d: (d[0], d[2], d[1])),
                         "diagnostics sorted by (code, path, severity) without duplicates")
        for d in report["diagnostics"]:
            self.assertLessEqual(set(d), {"code", "severity", "path", "message"})
            self.assertIn(d["severity"], ("error", "info"))
            self.assertRegex(d["code"], r"^[A-Z][A-Z0-9_]*$")
            self.assertTrue(d["path"] == "" or d["path"].startswith("/"), "paths are JSON pointers")
        reasons = [(r["code"], r["path"]) for r in report["authorization_reasons"]]
        self.assertEqual(reasons, sorted(set(reasons)))
        for r in report["authorization_reasons"]:
            self.assertLessEqual(set(r), {"code", "path", "message"})
        self.assertIs(report["ok"], not any(d["severity"] == "error" for d in report["diagnostics"]))
        if raw is not None:
            self.assertTrue(raw.endswith(b"\n") and not raw.endswith(b"\n\n"), "one trailing newline")

            def sorted_keys(pairs):
                keys = [k for k, _ in pairs]
                self.assertEqual(keys, sorted(keys), "report keys are sorted")
                return dict(pairs)
            text = raw.decode("utf-8")
            self.assertEqual(json.loads(text, object_pairs_hook=sorted_keys), report)
            self.assertNotIn(str(self.tmp), text, "no host paths in the report")
            self.assertNotIn(str(ROOT), text, "no host paths in the report")
        return report

    def diag_set(self, report):
        return {(d["code"], d["severity"], d["path"]) for d in report["diagnostics"]}

    def reason_set(self, items):
        return {(r["code"], r["path"]) for r in items}

    def assert_exact(self, bundle, expected, command="validate"):
        code, report, raw = self.run_cmd(command, bundle)
        self.assert_report(report, command, raw)
        self.assertEqual(self.diag_set(report), set(expected))
        self.assertEqual(code, 1 if any(s == "error" for _, s, _ in expected) else 0)
        if command == "compile" and code:
            self.assertEqual(report["briefs"], [])
        return report

    def compile_ok(self, bundle):
        code, report, raw = self.run_cmd("compile", bundle)
        self.assert_report(report, "compile", raw)
        self.assertEqual(code, 0, report["diagnostics"])
        for b in report["briefs"]:
            self.assertEqual(set(b), BRIEF_KEYS)
            pairs = [(r["code"], r["path"]) for r in b["authorization_reasons"]]
            self.assertEqual(pairs, sorted(set(pairs)))
            self.assertIs(b["authorization_ready"], not pairs)                       # R7
            if b["fixture"]:
                self.assertIs(b["generation_authorized"], False)
        return report

    def brief(self, report, brief_id="brief.fixture.wren"):
        found = [b for b in report["briefs"] if b["brief_id"] == brief_id]
        self.assertEqual(len(found), 1, report["briefs"])
        return found[0]

    def wren_reasons(self, bundle):
        return self.reason_set(self.brief(self.compile_ok(bundle))["authorization_reasons"])


# ====================================================================== interface (P1, P2, P11, P15)
class Interface(Cg0Case):
    def test_valid_fixture_validates_with_the_full_report_shape(self):
        code, report, raw = self.run_cmd("validate", load("valid_fixture_bundle.json"))
        self.assert_report(report, "validate", raw)
        self.assertEqual(code, 0)
        self.assertEqual(report["diagnostics"], [])
        self.assertEqual(report["briefs"], [], "validate never emits briefs")
        self.assertEqual(report["drift"], [])
        self.assertIs(report["authorization_ready"], False)
        self.assertEqual(self.reason_set(report["authorization_reasons"]),
                         {("BUDGET_CAP_MISSING", I + "/generation/authorization")})

    def test_valid_local_snapshot_with_class_templates_csv(self):
        code, report, raw = self.run_cmd("validate", load("valid_local_snapshot_bundle.json"))
        self.assert_report(report, "validate", raw)
        self.assertEqual(code, 0, report["diagnostics"])
        self.assertEqual(report["diagnostics"], [])
        self.assertEqual(report["runtime_eligibility"], {})
        self.assertEqual(self.reason_set(report["authorization_reasons"]), {("NO_BRIEF", "/characters")})
        self.assertIs(report["authorization_ready"], False)

    def test_info_only_and_ready_draft_exits_zero_with_gate(self):
        bundle = without_ida_brief(load("valid_fixture_bundle.json"))
        for command in ("validate", "compile"):
            with self.subTest(command=command):
                code, report, raw = self.run_cmd(command, bundle, "--require-authorization-ready")
                self.assert_report(report, command, raw)
                self.assertEqual(code, 0, report["diagnostics"])
                self.assertIs(report["ok"], True)
                self.assertIs(report["authorization_ready"], True)
                self.assertEqual(report["authorization_reasons"], [])

    def test_gate_adds_one_auth_not_ready(self):
        bundle = load("valid_fixture_bundle.json")
        for command in ("validate", "compile"):
            with self.subTest(command=command):
                code, report, raw = self.run_cmd(command, bundle, "--require-authorization-ready")
                self.assert_report(report, command, raw)
                self.assertEqual(code, 1)
                self.assertEqual(self.diag_set(report), {err("AUTH_NOT_READY", "/characters")})
                self.assertEqual(report["briefs"], [])
                self.assertEqual(self.reason_set(report["authorization_reasons"]),
                                 {("BUDGET_CAP_MISSING", I + "/generation/authorization")})

    def test_missing_or_malformed_bundle_is_schema_invalid_at_root(self):
        bad = self.tmp / "bad.json"
        bad.write_text("{not json", encoding="utf-8")
        for path in (self.tmp / "missing.json", bad):
            for command in ("validate", "compile"):
                with self.subTest(path=path.name, command=command):
                    code, report, raw = self.main(command, "--bundle", path)
                    self.assert_report(report, command, raw)
                    self.assertEqual(code, 1)
                    self.assertEqual(self.diag_set(report), {err("SCHEMA_INVALID", "")})
                    self.assertEqual(report["briefs"], [])

    def test_subprocess_exit_codes_and_stdout(self):
        good = self.write(without_ida_brief(load("valid_fixture_bundle.json")), "good.json")
        broken = self.write({"schema_version": "cg-bundle-1"}, "broken.json")
        cases = [(("validate", "--bundle", good), 0), (("compile", "--bundle", good), 0),
                 (("validate", "--bundle", broken), 1), (("compile", "--bundle", broken), 1),
                 (("drift", "--bundle", FIXTURES / "valid_local_snapshot_bundle.json", "--repo-root", ROOT), 0)]
        for args, expected in cases:
            with self.subTest(args=args[0] + " " + Path(str(args[2])).name):
                code, out, stderr = self.subprocess(*args)
                self.assertEqual(code, expected, stderr)
                report = json.loads(out.decode("utf-8"))
                self.assertEqual(set(report), REPORT_KEYS)
                self.assertTrue(out.endswith(b"\n") and not out.endswith(b"\n\n"))

    def test_argument_errors_exit_2(self):
        bundle = self.write(load("valid_fixture_bundle.json"))
        cases = [(), ("no-such-command",), ("validate",), ("validate", bundle),
                 ("validate", "--bundle", bundle, "--out", self.tmp / "x.json"),
                 ("validate", "--bundle", bundle, "--catalogue", TOOL / "catalogue.v1.json"),
                 ("compile", "--bundle", bundle, "--allowlist", TOOL / "known_drift.v1.json"),
                 ("drift", "--bundle", bundle), ("drift", "--repo-root", ROOT)]
        for args in cases:
            with self.subTest(args=[Path(str(a)).name for a in args]):
                code, _, stderr = self.subprocess(*args)
                self.assertEqual(code, 2, stderr)
                self.assertTrue(stderr.strip(), "usage goes to stderr")

    def test_reports_are_byte_identical_utf8_and_write_nothing(self):
        path = self.write(load("valid_fixture_bundle.json"))
        before = sorted(str(p) for p in self.tmp.rglob("*"))
        tool_before = sorted(str(p) for p in TOOL.rglob("*") if "__pycache__" not in p.parts)
        first = self.main("compile", "--bundle", path)
        second = self.main("compile", "--bundle", path)
        sub = self.subprocess("compile", "--bundle", path)
        self.assertEqual(first[0], 0)
        self.assertEqual(first[2], second[2])
        self.assertEqual(first[2], sub[1], "in-process and subprocess output are identical")
        self.assertIn("café".encode("utf-8"), first[2], "UTF-8 output without ASCII escapes")
        self.assertEqual(sorted(str(p) for p in self.tmp.rglob("*")), before)
        self.assertEqual(sorted(str(p) for p in TOOL.rglob("*") if "__pycache__" not in p.parts), tool_before)


# ====================================================================== compile and briefs (P11, P18)
class Compile(Cg0Case):
    def test_briefs_sorted_with_exact_fields(self):
        bundle = load("valid_fixture_bundle.json")
        report = self.compile_ok(bundle)
        self.assertEqual([b["brief_id"] for b in report["briefs"]], ["brief.fixture.ida", "brief.fixture.wren"])
        wren, ida = bundle["characters"]
        b = self.brief(report)
        self.assertEqual(b["character_id"], "fixture_wren")
        self.assertIs(b["fixture"], True)                                            # R3
        self.assertIs(b["generation_authorized"], False)
        self.assertIs(b["authorization_ready"], True)
        self.assertEqual(b["authorization_reasons"], [])
        self.assertEqual(b["spec_sha256"], spec_digest(wren))
        self.assertEqual(b["spec_sha256"], wren["generation"]["authorization"]["spec_sha256"])
        self.assertEqual(b["reference_manifest_sha256"], sha(canonical(wren["reference_manifest"])))
        knight = next(c for c in bundle["catalogue"]["classes"] if c["class_id"] == "class.knight")
        self.assertEqual(b["derived_scores"], knight["starting_scores"])
        ib = self.brief(report, "brief.fixture.ida")
        self.assertIsNone(ib["derived_scores"])
        self.assertIs(ib["authorization_ready"], False)
        self.assertEqual(self.reason_set(ib["authorization_reasons"]),
                         {("BUDGET_CAP_MISSING", I + "/generation/authorization")})
        self.assertEqual(self.reason_set(report["authorization_reasons"]),               # R2
                         {("BUDGET_CAP_MISSING", I + "/generation/authorization")})

    def test_compiled_character_is_the_canonical_record(self):
        bundle = load("valid_fixture_bundle.json")
        report = self.compile_ok(bundle)
        for index, brief_id in ((0, "brief.fixture.wren"), (1, "brief.fixture.ida")):
            source = bundle["characters"][index]
            character = self.brief(report, brief_id)["character"]
            self.assertNotIn("starting_scores", character["gameplay"])
            for key in ("schema_version", "character_id", "revision", "original_description", "identity",
                        "gameplay", "appearance", "field_provenance", "reference_manifest", "asset_associations"):
                self.assertEqual(character[key], source[key], key)

    def test_any_error_compiles_no_briefs(self):
        bundle = load("valid_fixture_bundle.json")
        bundle["characters"][1]["gameplay"]["trade_profile_id"] = "trade.fixture.missing"
        report = self.assert_exact(bundle, {err("UNKNOWN_REFERENCE", I + "/gameplay/trade_profile_id")}, "compile")
        self.assertEqual(report["briefs"], [])

    def test_snapshot_mode_owner_authorization(self):
        bundle = without_ida_brief(load("valid_fixture_bundle.json"))
        bundle["mode"] = "local_snapshot"
        bundle["characters"][0]["generation"]["authorization"].update(
            {"approver": "project-owner", "approver_kind": "owner"})
        report = self.compile_ok(bundle)
        b = self.brief(report)
        self.assertIs(b["fixture"], False)
        self.assertIs(b["authorization_ready"], True)
        self.assertIs(b["generation_authorized"], True)
        self.assertIs(report["authorization_ready"], True)

    def test_snapshot_mode_not_ready_is_not_authorized(self):
        bundle = without_ida_brief(load("valid_fixture_bundle.json"))
        bundle["mode"] = "local_snapshot"
        bundle["characters"][0]["generation"]["authorization"].update(
            {"approver": None, "approver_kind": "owner"})
        b = self.brief(self.compile_ok(bundle))
        self.assertEqual(self.reason_set(b["authorization_reasons"]), {("APPROVER_MISSING", A + "/approver")})
        self.assertIs(b["generation_authorized"], False)

    def test_legacy_starting_scores_never_compile(self):
        bundle = load("valid_fixture_bundle.json")
        bundle["characters"][0]["gameplay"]["starting_scores"] = dict(
            bundle["catalogue"]["classes"][0]["starting_scores"])
        self.assert_exact(bundle, {err("STORED_SCORES", W + "/gameplay/starting_scores")}, "compile")


# ====================================================================== schema and identity
class SchemaAndIdentity(Cg0Case):
    def test_unknown_field(self):
        for pointer in ("/extra", W + "/identity/favourite_colour", "/catalogue/items/0/weight"):
            with self.subTest(pointer=pointer):
                bundle = load("valid_fixture_bundle.json")
                parent, key = pointer.rsplit("/", 1)
                node = bundle
                for part in parent.split("/")[1:]:
                    node = node[int(part)] if isinstance(node, list) else node[part]
                node[key] = "x"
                self.assert_exact(bundle, {err("UNKNOWN_FIELD", pointer)})

    def test_required_field_points_at_missing_member(self):
        cases = {W + "/identity/occupation": lambda c: (c["identity"].pop("occupation"),
                                                         c["field_provenance"].pop("/identity/occupation")),
                 W + "/generation/authorization": lambda c: c["generation"].pop("authorization"),
                 W + "/gameplay/individual_scores": lambda c: c["gameplay"].pop("individual_scores")}
        for pointer, mutate in cases.items():
            with self.subTest(pointer=pointer):
                bundle = load("valid_fixture_bundle.json")
                mutate(bundle["characters"][0])
                self.assert_exact(bundle, {err("REQUIRED_FIELD", pointer)})

    def test_schema_invalid_at_offending_member(self):
        cases = {"/mode": ("mode", "production"),
                 W + "/revision": ("revision", 0),
                 W + "/generation/requested_outputs": ("requested", ["portrait", "portrait"]),
                 R + "/sha256": ("sha", "ABC")}
        for pointer, (kind, value) in cases.items():
            with self.subTest(pointer=pointer):
                bundle = load("valid_fixture_bundle.json")
                wren = bundle["characters"][0]
                {"mode": lambda: bundle.__setitem__("mode", value),
                 "revision": lambda: wren.__setitem__("revision", value),
                 "requested": lambda: wren["generation"].__setitem__("requested_outputs", value),
                 "sha": lambda: wren["reference_manifest"][0].__setitem__("sha256", value)}[kind]()
                self.assert_exact(bundle, {err("SCHEMA_INVALID", pointer)})

    def test_duplicate_ids_point_at_the_later_copy(self):
        def brief(b):
            b["characters"][1]["generation"]["brief_id"] = "brief.fixture.wren"

        def alias(b):
            b["characters"][0]["aliases"] = ["the baker"]
            reseal(b)

        def append(collection, index):
            return lambda b: b["catalogue"][collection].append(copy.deepcopy(b["catalogue"][collection][index]))
        cases = {I + "/generation/brief_id": brief, I + "/aliases/0": alias,
                 "/catalogue/items/2/item_id": append("items", 0),
                 "/catalogue/templates/5/profile_id": append("templates", 2),
                 "/catalogue/trade_profiles/2/trade_profile_id": append("trade_profiles", 1),
                 "/catalogue/spells/1/spell_id": append("spells", 0),
                 "/catalogue/loadouts/1/loadout_id": append("loadouts", 0)}
        for pointer, mutate in cases.items():
            with self.subTest(pointer=pointer):
                bundle = load("valid_fixture_bundle.json")
                mutate(bundle)
                self.assert_exact(bundle, {err("DUPLICATE_ID", pointer)})

    def test_revision_conflict(self):
        bundle = load("valid_fixture_bundle.json")
        twin = copy.deepcopy(bundle["characters"][0])
        twin["original_description"] = "A different description under the same revision."
        twin["generation"] = {"brief_id": None, "requested_outputs": [], "authorization": None,
                              "attempts": [], "lineage_ids": []}
        bundle["characters"].append(twin)
        self.assert_exact(bundle, {err("REVISION_CONFLICT", "/characters/2/character_id")})

    def test_unknown_references_including_case_and_space_variants(self):
        cases = {W + "/gameplay/class_id": ["class.necromancer", "Class.Knight", " class.knight"],
                 W + "/gameplay/loadout_id": ["loadout.fixture.missing"],
                 W + "/gameplay/trade_profile_id": ["trade.fixture.none "],
                 W + "/gameplay/holdings/0/item_id": ["item.fixture.SWORD"],
                 W + "/gameplay/spell_ids/0": ["spell.fixture.missing"],
                 W + "/appearance/portrait_style_profile_id": ["tmpl.fixture.missing"],
                 "/catalogue/loadouts/0/holdings/0/item_id": ["item.fixture.missing"],
                 R + "/asset_id": ["asset.fixture.missing", "Asset.Fixture.Body"]}
        for pointer, values in cases.items():
            for value in values:
                with self.subTest(pointer=pointer, value=value):
                    bundle = load("valid_fixture_bundle.json")
                    node, parts = bundle, pointer.split("/")[1:]
                    for part in parts[:-1]:
                        node = node[int(part)] if isinstance(node, list) else node[part]
                    last = parts[-1]
                    if isinstance(node, list):
                        if int(last) < len(node):
                            node[int(last)] = value
                        else:
                            node.append(value)
                    else:
                        node[last] = value
                    self.assert_exact(bundle, {err("UNKNOWN_REFERENCE", pointer)})

    def test_no_over_suppression_across_characters(self):
        bundle = load("valid_fixture_bundle.json")
        bundle["characters"][0]["gameplay"]["class_id"] = "class.necromancer"
        bundle["characters"][1]["gameplay"]["trade_profile_id"] = "trade.fixture.missing"
        bundle["catalogue"]["items"].append({"item_id": "item.fixture.sword"})
        self.assert_exact(bundle, {err("UNKNOWN_REFERENCE", W + "/gameplay/class_id"),
                                   err("UNKNOWN_REFERENCE", I + "/gameplay/trade_profile_id"),
                                   err("DUPLICATE_ID", "/catalogue/items/2/item_id")})


# ====================================================================== classes and scores (P5, P6)
class ClassesAndScores(Cg0Case):
    def mutate_class(self, index, **changes):
        bundle = load("valid_fixture_bundle.json")
        bundle["catalogue"]["classes"][index]["starting_scores"].update(changes)
        return bundle

    def test_class_total(self):
        self.assert_exact(self.mutate_class(0, STR=10), {err("CLASS_TOTAL", "/catalogue/classes/0/starting_scores")})

    def test_attribute_range_without_class_total(self):
        for value in (11, 0, True, "9", 8.5):
            with self.subTest(value=value):
                self.assert_exact(self.mutate_class(3, INT=value),
                                  {err("ATTRIBUTE_RANGE", "/catalogue/classes/3/starting_scores/INT")})

    def test_class_template_drift_for_valid_but_different_scores(self):
        self.assert_exact(self.mutate_class(0, STR=8, CON=8),
                          {err("CLASS_TEMPLATE_DRIFT", "/catalogue/classes/0/starting_scores")})
        legacy_wizard = self.mutate_class(3, INT=7, WIS=9)
        self.assertEqual(legacy_wizard["catalogue"]["classes"][3]["class_id"], "class.wizard")
        self.assert_exact(legacy_wizard, {err("CLASS_TEMPLATE_DRIFT", "/catalogue/classes/3/starting_scores")})

    def test_class_order_or_membership_drift(self):
        swapped = load("valid_fixture_bundle.json")
        classes = swapped["catalogue"]["classes"]
        classes[0], classes[1] = classes[1], classes[0]
        self.assert_exact(swapped, {err("CLASS_TEMPLATE_DRIFT", "/catalogue/classes")})
        missing = load("valid_fixture_bundle.json")
        missing["catalogue"]["classes"].pop()
        self.assert_exact(missing, {err("CLASS_TEMPLATE_DRIFT", "/catalogue/classes")})

    def test_key_attribute_mismatch(self):
        bundle = load("valid_fixture_bundle.json")
        bundle["catalogue"]["classes"][9]["key_attributes"] = ["WIS", "INT"]
        self.assert_exact(bundle, {err("KEY_ATTRIBUTE_MISMATCH", "/catalogue/classes/9/key_attributes")})

    def test_stored_scores_for_classed_character(self):
        for member in ("starting_scores", "individual_scores"):
            with self.subTest(member=member):
                bundle = load("valid_fixture_bundle.json")
                wren = bundle["characters"][0]
                wren["gameplay"][member] = dict(bundle["catalogue"]["classes"][0]["starting_scores"])
                if member == "individual_scores":
                    wren["field_provenance"]["/gameplay/individual_scores"] = {
                        "classification": "EXPLICIT", "source": "fixture:owner-description", "reason": None}
                self.assert_exact(bundle, {err("STORED_SCORES", W + "/gameplay/" + member)})

    def test_inferred_scores_for_classless_character(self):
        legacy = load("valid_fixture_bundle.json")
        legacy["characters"][1]["gameplay"]["starting_scores"] = {a: 5 for a in ATTRS}
        self.assert_exact(legacy, {err("INFERRED_SCORES", I + "/gameplay/starting_scores")})
        for provenance in (None, {"classification": "PROPOSED", "source": None, "reason": "guess"}):
            with self.subTest(provenance=provenance):
                bundle = load("valid_fixture_bundle.json")
                ida = bundle["characters"][1]
                ida["gameplay"]["individual_scores"] = {a: 5 for a in ATTRS}
                if provenance:
                    ida["field_provenance"]["/gameplay/individual_scores"] = provenance
                self.assert_exact(bundle, {err("INFERRED_SCORES", I + "/gameplay/individual_scores")})   # R6

    def test_sourced_individual_scores_need_not_total_25(self):
        bundle = load("valid_fixture_bundle.json")
        ida = bundle["characters"][1]
        ida["gameplay"]["individual_scores"] = {"STR": 3, "DEX": 4, "CON": 4, "INT": 5, "WIS": 6}
        ida["field_provenance"]["/gameplay/individual_scores"] = {
            "classification": "ESTABLISHED", "source": "fixture:continuity-row-2", "reason": None}
        self.assert_exact(bundle, set())
        ida["gameplay"]["individual_scores"]["STR"] = 11
        self.assert_exact(bundle, {err("ATTRIBUTE_RANGE", I + "/gameplay/individual_scores/STR")})

    def test_derived_scores_follow_the_class_template(self):
        bundle = load("valid_fixture_bundle.json")
        wren = bundle["characters"][0]
        wren["gameplay"]["class_id"] = "class.ranger"
        bundle["catalogue"]["loadouts"][0]["class_id"] = "class.ranger"
        reseal(bundle)
        b = self.brief(self.compile_ok(bundle))
        self.assertEqual(b["derived_scores"], {"STR": 7, "DEX": 7, "CON": 4, "INT": 3, "WIS": 4})


# ====================================================================== templates
class Templates(Cg0Case):
    def test_incompatible_ancestry_or_gender(self):
        for field, value in (("ancestry", "Elf"), ("gender", "Male")):
            with self.subTest(field=field):
                bundle = load("valid_fixture_bundle.json")
                bundle["characters"][0]["identity"][field] = value
                self.assert_exact(bundle, {err("INCOMPATIBLE_TEMPLATE", W + "/appearance/sprite_template_id"),
                                           err("INCOMPATIBLE_TEMPLATE", W + "/appearance/anatomy_profile_id")})

    def test_incompatible_fitting_method(self):
        bundle = load("valid_fixture_bundle.json")
        bundle["characters"][0]["appearance"]["fitting_method"] = "modular"
        self.assert_exact(bundle, {err("INCOMPATIBLE_TEMPLATE", W + "/appearance/sprite_template_id")})

    def test_template_of_the_wrong_type(self):
        bundle = load("valid_fixture_bundle.json")
        wren = bundle["characters"][0]
        wren["appearance"]["sprite_template_id"] = "tmpl.fixture.portrait_style"
        wren["field_provenance"]["/appearance/sprite_template_id"]["source"] = "catalogue:templates/tmpl.fixture.portrait_style"
        self.assert_exact(bundle, {err("INCOMPATIBLE_TEMPLATE", W + "/appearance/sprite_template_id")})   # R5

    def test_template_not_approved(self):
        for status in ("Planned", "Rejected", ""):
            with self.subTest(status=status):
                bundle = load("valid_fixture_bundle.json")
                bundle["catalogue"]["templates"][3]["status"] = status                        # clothing
                self.assert_exact(bundle, {err("TEMPLATE_INELIGIBLE", W + "/appearance/clothing_profile_id"),
                                           err("TEMPLATE_INELIGIBLE", I + "/appearance/clothing_profile_id")})


# ====================================================================== provenance (P18 amended)
class Provenance(Cg0Case):
    def test_missing_provenance_for_required_fields(self):
        for field in ("/identity/name", "/identity/ancestry", "/identity/gender", "/gameplay/class_id",
                      "/gameplay/loadout_id", "/gameplay/trade_profile_id", "/appearance/sprite_template_id"):
            with self.subTest(field=field):
                bundle = load("valid_fixture_bundle.json")
                del bundle["characters"][0]["field_provenance"][field]
                self.assert_exact(bundle, {err("MISSING_PROVENANCE", W + field)})

    def test_sourced_classification_without_source(self):
        for classification in ("EXPLICIT", "ESTABLISHED", "DERIVED"):
            with self.subTest(classification=classification):
                bundle = load("valid_fixture_bundle.json")
                bundle["characters"][0]["field_provenance"]["/identity/name"] = {
                    "classification": classification, "source": None, "reason": None}
                self.assert_exact(bundle, {err("MISSING_SOURCE", W + "/field_provenance/~1identity~1name/source")})

    def test_provenance_invalid(self):
        def unresolved_with_value(p):
            p["/identity/occupation"] = {"classification": "UNRESOLVED", "source": None, "reason": "undecided"}

        def proposed_without_reason(p):
            p["/identity/life_stage"] = {"classification": "PROPOSED", "source": None, "reason": None}

        def unresolved_without_reason(p):
            p["/identity/voice_direction"] = {"classification": "UNRESOLVED", "source": None, "reason": None}

        def derived_other_id(p):
            p["/appearance/sprite_template_id"]["source"] = "catalogue:templates/tmpl.fixture.portrait_style"

        def derived_not_catalogue(p):
            p["/appearance/sprite_template_id"]["source"] = "fixture:owner-description"
        cases = {"/identity/occupation": unresolved_with_value, "/identity/life_stage": proposed_without_reason,
                 "/identity/voice_direction": unresolved_without_reason,
                 "/appearance/sprite_template_id": derived_other_id}
        cases_extra = [("/appearance/sprite_template_id", derived_not_catalogue)]                     # R4
        for field, mutate in list(cases.items()) + cases_extra:
            with self.subTest(field=field, case=mutate.__name__):
                bundle = load("valid_fixture_bundle.json")
                mutate(bundle["characters"][0]["field_provenance"])
                self.assert_exact(bundle, {err("PROVENANCE_INVALID", W + "/field_provenance/" + esc(field))})

    def test_provenance_has_classification_source_reason_only(self):
        bundle = load("valid_fixture_bundle.json")
        bundle["characters"][0]["field_provenance"]["/identity/name"] = {
            "label": "EXPLICIT", "source": "fixture:owner-description"}
        report = self.assert_exact(bundle, {
            err("REQUIRED_FIELD", W + "/field_provenance/~1identity~1name/classification"),
            err("REQUIRED_FIELD", W + "/field_provenance/~1identity~1name/reason"),
            err("UNKNOWN_FIELD", W + "/field_provenance/~1identity~1name/label")})
        self.assertFalse(report["ok"])


# ====================================================================== source manifest (P10, P17)
class SourceManifest(Cg0Case):
    def test_snapshot_hash_mismatch(self):
        bundle = load("valid_local_snapshot_bundle.json")
        bundle["source_manifest"][0]["sha256"] = "0" * 64
        self.assert_exact(bundle, {err("SNAPSHOT_HASH_MISMATCH", "/source_manifest/0/sha256")})

    def test_hash_covers_the_actual_bytes(self):
        path = self.tmp / "sources" / "class_templates.csv"
        path.write_bytes(path.read_bytes() + b"\n")
        self.assert_exact(load("valid_local_snapshot_bundle.json"),
                          {err("SNAPSHOT_HASH_MISMATCH", "/source_manifest/1/sha256")})

    def test_csv_header_mismatch(self):
        bundle = load("valid_local_snapshot_bundle.json")
        bundle["source_manifest"][0]["expected_header"] = ["character_id", "name", "role"]
        self.assert_exact(bundle, {err("CSV_HEADER_MISMATCH", "/source_manifest/0/expected_header")})

    def test_class_templates_header_is_pinned_by_contract(self):
        lowered = [h.lower() for h in CLASS_HEADER]
        data = (",".join(lowered) + "\n").encode("utf-8")
        (self.tmp / "sources" / "renamed.csv").write_bytes(data)
        bundle = load("valid_local_snapshot_bundle.json")
        bundle["source_manifest"][1].update({"path": "sources/renamed.csv", "sha256": sha(data),
                                             "expected_header": lowered})
        self.assert_exact(bundle, {err("CSV_HEADER_MISMATCH", "/source_manifest/1/expected_header")})

    def test_missing_source_file(self):
        bundle = load("valid_local_snapshot_bundle.json")
        bundle["source_manifest"][0]["path"] = "sources/absent.csv"
        self.assert_exact(bundle, {err("MISSING_SOURCE", "/source_manifest/0/path")})

    def test_absolute_or_escaping_paths(self):
        outside = self.tmp.parent / ("cg0_outside_" + self.tmp.name + ".csv")
        outside.write_bytes(b"character_id,name,narrative_role\n")
        self.addCleanup(lambda: outside.unlink(missing_ok=True))
        for value in (str(outside), "../" + outside.name, "C:\\sources\\continuity.csv",
                      "\\\\server\\share\\continuity.csv", "sources/../../" + outside.name):
            with self.subTest(path=value):
                bundle = load("valid_local_snapshot_bundle.json")
                bundle["source_manifest"][0].update({"path": value, "sha256": sha(outside.read_bytes())})
                report = self.assert_exact(bundle, {err("ABSOLUTE_PATH", "/source_manifest/0/path")})
                self.assertNotIn(outside.name, json.dumps(report).replace(value, ""))

    def test_absolute_asset_association_path(self):
        bundle = load("valid_fixture_bundle.json")
        bundle["characters"][0]["asset_associations"][0]["path"] = "/srv/assets/wren.png"
        reseal(bundle)
        self.assert_exact(bundle, {err("ABSOLUTE_PATH", W + "/asset_associations/0/path")})


# ====================================================================== private sources (C5, P8)
class PrivateSources(Cg0Case):
    SECRETS = {"/characters/0/original_description": "Ask wren.owner@example.org for the notes.",
               "/characters/0/identity/occupation": "https://docs.google.com/document/d/fixture/edit",
               "/characters/0/reference_manifest/0/source_uri": "https://drive.google.com/file/d/x/view",
               "/characters/1/field_provenance/~1identity~1name/source": "1AbCdEfGhIjKlMnOpQrStUvWx9yZ",
               "/characters/1/identity/voice_direction": "https://chatgpt.com/library/fixture"}

    def put(self, bundle, pointer, value):
        node, parts = bundle, [p.replace("~1", "/").replace("~0", "~") for p in pointer.split("/")[1:]]
        for part in parts[:-1]:
            node = node[int(part)] if isinstance(node, list) else node[part]
        node[parts[-1]] = value

    def test_private_content_rejected_in_fixture_mode_without_echo(self):
        for pointer, secret in self.SECRETS.items():
            with self.subTest(pointer=pointer):
                bundle = load("valid_fixture_bundle.json")
                self.put(bundle, pointer, secret)
                if pointer.startswith(W):
                    reseal(bundle)
                code, report, raw = self.run_cmd("validate", bundle)
                self.assertEqual(code, 1)
                self.assertIn(err("PRIVATE_SOURCE", pointer), self.diag_set(report))
                self.assertEqual({d for d in self.diag_set(report) if d[0] == "PRIVATE_SOURCE"},
                                 {err("PRIVATE_SOURCE", pointer)})
                self.assertNotIn(secret.encode("utf-8"), raw, "private value must not be echoed")

    def test_private_source_applies_to_fixture_mode_only(self):
        bundle = without_ida_brief(load("valid_fixture_bundle.json"))
        bundle["mode"] = "local_snapshot"
        bundle["characters"][0]["generation"]["authorization"].update(
            {"approver": "project-owner", "approver_kind": "owner"})
        bundle["characters"][1]["original_description"] = "Ask ida.owner@example.org for the notes."
        self.assert_exact(bundle, set())

    def test_sha256_values_are_not_private_ids(self):
        code, report, _ = self.run_cmd("validate", load("valid_fixture_bundle.json"))
        self.assertEqual(code, 0, report["diagnostics"])

    def test_committed_acceptance_fixtures_contain_no_private_locators(self):
        patterns = [r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}", r"docs\.google\.com", r"drive\.google\.com",
                    r"chatgpt\.com", r"account_id="]
        for path in sorted(FIXTURES.rglob("*")):
            if path.is_file():
                text = path.read_text(encoding="utf-8")
                for pattern in patterns:
                    with self.subTest(file=path.name, pattern=pattern):
                        self.assertIsNone(re.search(pattern, text))


# ====================================================================== fixture authorization (P8, P17)
class FixtureAuthorization(Cg0Case):
    def case(self, mode, kind, approver):
        bundle = without_ida_brief(load("valid_fixture_bundle.json"))
        bundle["mode"] = mode
        bundle["characters"][0]["generation"]["authorization"].update({"approver_kind": kind, "approver": approver})
        return bundle

    def test_mode_and_approver_must_agree(self):
        cases = [("fixture", "owner", "fixture:reviewer", A + "/approver_kind"),
                 ("fixture", "owner", "project-owner", A + "/approver_kind"),
                 ("fixture", "fixture", "reviewer", A + "/approver"),
                 ("fixture", "fixture", "fixture:", A + "/approver"),
                 ("local_snapshot", "fixture", "fixture:reviewer", A + "/approver_kind"),
                 ("local_snapshot", "fixture", "project-owner", A + "/approver_kind"),
                 ("local_snapshot", "owner", "fixture:reviewer", A + "/approver")]
        for mode, kind, approver, pointer in cases:
            with self.subTest(mode=mode, kind=kind, approver=approver):
                self.assert_exact(self.case(mode, kind, approver), {err("FIXTURE_AUTHORIZATION", pointer)})

    def test_null_approver_is_a_readiness_reason_only(self):
        for mode, kind in (("fixture", "fixture"), ("local_snapshot", "owner")):
            with self.subTest(mode=mode):
                bundle = self.case(mode, kind, None)
                report = self.assert_exact(bundle, set())
                self.assertEqual(self.reason_set(report["authorization_reasons"]),
                                 {("APPROVER_MISSING", A + "/approver")})


# ====================================================================== authorization readiness (P3, P16)
class Readiness(Cg0Case):
    def test_null_authorization_is_budget_cap_missing_only(self):
        bundle = load("valid_fixture_bundle.json")
        report = self.compile_ok(bundle)
        self.assertEqual(self.reason_set(self.brief(report, "brief.fixture.ida")["authorization_reasons"]),
                         {("BUDGET_CAP_MISSING", I + "/generation/authorization")})

    def test_nonpositive_amount(self):
        for amount in (0, -5):
            with self.subTest(amount=amount):
                bundle = load("valid_fixture_bundle.json")
                bundle["characters"][0]["generation"]["authorization"]["amount"] = amount
                self.assertEqual(self.wren_reasons(bundle), {("BUDGET_CAP_MISSING", A + "/amount")})

    def test_missing_approval_evidence(self):
        bundle = load("valid_fixture_bundle.json")
        bundle["characters"][0]["generation"]["authorization"]["approval_evidence"] = None
        self.assertEqual(self.wren_reasons(bundle), {("MISSING_SOURCE", A + "/approval_evidence")})

    def test_stale_or_missing_digests(self):
        for member in ("spec_sha256", "reference_manifest_sha256"):
            for value in (None, "f" * 64):
                with self.subTest(member=member, value=value):
                    bundle = load("valid_fixture_bundle.json")
                    bundle["characters"][0]["generation"]["authorization"][member] = value
                    self.assertEqual(self.wren_reasons(bundle), {("STALE_APPROVAL", A + "/" + member)})

    def test_edit_after_approval_is_stale(self):
        bundle = load("valid_fixture_bundle.json")
        bundle["characters"][0]["appearance"]["hair"] = "long black hair"
        self.assertEqual(self.wren_reasons(bundle), {("STALE_APPROVAL", A + "/spec_sha256")})

    def test_reference_edit_after_approval_is_stale(self):
        # r4: an approved, otherwise valid reference change (the asset, its permission and the
        # manifest all move to the same new locator) made after the authorization digests were taken.
        bundle = load("valid_fixture_bundle.json")
        moved = "fixture://asset.fixture.body/copy"
        bundle["catalogue"]["assets"][0]["source_uri"] = moved
        bundle["catalogue"]["permissions"][0]["source_uri"] = moved
        bundle["characters"][0]["reference_manifest"][0]["source_uri"] = moved
        self.assertEqual(self.wren_reasons(bundle), {("STALE_APPROVAL", A + "/spec_sha256"),
                                                     ("STALE_APPROVAL", A + "/reference_manifest_sha256")})

    def test_unapproved_reference_locator_blocks_compilation(self):
        # r4: CONTRACT.md requires an exact approved locator. Changing only the manifest's locator
        # is an error, not a stale approval: compile fails with no briefs.
        bundle = load("valid_fixture_bundle.json")
        bundle["characters"][0]["reference_manifest"][0]["source_uri"] = "fixture://asset.fixture.body/copy"
        self.assert_exact(bundle, {err("REFERENCE_INELIGIBLE", R)}, command="compile")

    def test_authorization_for_another_brief(self):
        bundle = load("valid_fixture_bundle.json")
        bundle["characters"][0]["generation"]["authorization"]["brief_id"] = "brief.fixture.other"
        self.assertEqual(self.wren_reasons(bundle), {("STALE_APPROVAL", A + "/brief_id")})

    def test_generation_member_is_outside_the_spec_digest(self):
        bundle = load("valid_fixture_bundle.json")
        bundle["characters"][0]["generation"]["attempts"] = [{
            "attempt_id": "attempt.fixture.one", "tool": "fixture-tool", "unit": "fixture-credit",
            "amount": 4, "output_asset_id": None}]
        self.assertEqual(self.wren_reasons(bundle), set())

    def test_unresolved_consequential_fact(self):
        for field, member in (("/gameplay/trade_profile_id", ("gameplay", "trade_profile_id")),
                              ("/gameplay/loadout_id", ("gameplay", "loadout_id")),
                              ("/appearance/sprite_template_id", ("appearance", "sprite_template_id"))):
            with self.subTest(field=field):
                bundle = load("valid_fixture_bundle.json")
                wren = bundle["characters"][0]
                wren[member[0]][member[1]] = None
                wren["field_provenance"][field] = {"classification": "UNRESOLVED", "source": None,
                                                   "reason": "undecided"}
                reseal(bundle)
                self.assertEqual(self.wren_reasons(bundle),
                                 {("UNRESOLVED_CONSEQUENTIAL_FACT", W + "/field_provenance/" + esc(field))})

    def test_unresolved_incidental_aesthetics_do_not_block(self):
        bundle = load("valid_fixture_bundle.json")
        self.assertEqual(bundle["characters"][0]["field_provenance"]["/appearance/expression"]["classification"],
                         "UNRESOLVED")
        self.assertEqual(self.wren_reasons(bundle), set())

    def test_error_diagnostics_become_reasons_of_the_affected_brief(self):
        bundle = load("valid_fixture_bundle.json")
        bundle["catalogue"]["permissions"][0]["status"] = "Review required"
        code, report, raw = self.run_cmd("validate", bundle)
        self.assert_report(report, "validate", raw)
        self.assertEqual(code, 1)
        self.assertEqual(self.reason_set(report["authorization_reasons"]),
                         {("REFERENCE_INELIGIBLE", R), ("BUDGET_CAP_MISSING", I + "/generation/authorization")})

    def test_no_brief(self):
        bundle = load("valid_fixture_bundle.json")
        for character in bundle["characters"]:
            character["generation"].update({"brief_id": None, "requested_outputs": []})
        report = self.assert_exact(bundle, set(), "compile")
        self.assertEqual(report["briefs"], [])
        self.assertEqual(self.reason_set(report["authorization_reasons"]), {("NO_BRIEF", "/characters")})
        self.assertIs(report["authorization_ready"], False)
        code, gated, _ = self.run_cmd("compile", bundle, "--require-authorization-ready")
        self.assertEqual(code, 1)
        self.assertEqual(self.diag_set(gated), {err("AUTH_NOT_READY", "/characters")})


# ====================================================================== budget
class Budget(Cg0Case):
    def attempts(self, *rows):
        bundle = load("valid_fixture_bundle.json")
        bundle["characters"][0]["generation"]["attempts"] = [
            {"attempt_id": "attempt.fixture.%s" % "abcdef"[i], "tool": tool, "unit": unit, "amount": amount,
             "output_asset_id": None} for i, (tool, unit, amount) in enumerate(rows)]
        return bundle

    def test_attempts_within_cap(self):
        self.assert_exact(self.attempts(("fixture-tool", "fixture-credit", 6),
                                        ("fixture-tool", "fixture-credit", 4)), set())

    def test_budget_exceeded(self):
        self.assert_exact(self.attempts(("fixture-tool", "fixture-credit", 6),
                                        ("fixture-tool", "fixture-credit", 5)),
                          {err("BUDGET_EXCEEDED", W + "/generation/attempts")})

    def test_budget_unit_mismatch(self):
        self.assert_exact(self.attempts(("other-tool", "fixture-credit", 1)),
                          {err("BUDGET_UNIT_MISMATCH", W + "/generation/attempts/0/tool")})
        self.assert_exact(self.attempts(("fixture-tool", "fixture-credit", 1), ("fixture-tool", "usd", 1)),
                          {err("BUDGET_UNIT_MISMATCH", W + "/generation/attempts/1/unit")})


# ====================================================================== references (P7, P14)
class References(Cg0Case):
    def bundle(self, mutate):
        bundle = load("valid_fixture_bundle.json")
        mutate(bundle)
        return reseal(bundle)

    def test_reference_ineligible(self):
        perms = lambda b: b["catalogue"]["permissions"][0]
        ref = lambda b: b["characters"][0]["reference_manifest"][0]
        cases = {"no permission record": lambda b: b["catalogue"].__setitem__("permissions", []),
                 "review required": lambda b: perms(b).__setitem__("status", "Review required"),
                 "blank status": lambda b: perms(b).__setitem__("status", ""),
                 "permission for another version": lambda b: perms(b).__setitem__("version", "v2"),
                 "permission hash differs": lambda b: perms(b).__setitem__("sha256", "e" * 64),
                 "reference without hash": lambda b: ref(b).__setitem__("sha256", None),
                 "unregistered version": lambda b: ref(b).__setitem__("version", "v2"),
                 "reference locator differs": lambda b: ref(b).__setitem__("source_uri", "fixture://asset.fixture.body/copy"),
                 "permission locator differs": lambda b: perms(b).__setitem__("source_uri", "fixture://asset.fixture.body/copy")}
        for label, mutate in cases.items():
            with self.subTest(case=label):
                self.assert_exact(self.bundle(mutate), {err("REFERENCE_INELIGIBLE", R)})

    def test_reference_blocked(self):
        cases = {"permission Blocked": lambda b: b["catalogue"]["permissions"][0].__setitem__("status", "Blocked"),
                 "asset rejected": lambda b: b["catalogue"]["assets"][0].__setitem__("production_status", "rejected")}
        for label, mutate in cases.items():
            with self.subTest(case=label):
                self.assert_exact(self.bundle(mutate), {err("REFERENCE_BLOCKED", R)})

    def test_reference_scope(self):
        def purpose(b):
            b["characters"][0]["reference_manifest"][0]["purpose"] = "style"

        def subject(b):
            b["catalogue"]["permissions"][0]["scopes"] = [{"purpose": "anatomy", "subject_id": "fixture_ida"}]
        for mutate in (purpose, subject):
            with self.subTest(case=mutate.__name__):
                self.assert_exact(self.bundle(mutate), {err("REFERENCE_SCOPE", R)})

    def test_blocked_file_identity(self):
        def twin(b):
            body = b["catalogue"]["assets"][0]
            clone = dict(body, asset_id="asset.fixture.twin", source_uri="fixture://asset.fixture.twin")
            b["catalogue"]["assets"].append(clone)
            b["catalogue"]["permissions"].append({
                "asset_id": "asset.fixture.twin", "version": "v1", "sha256": body["sha256"], "status": "Blocked",
                "source_uri": "fixture://asset.fixture.twin", "approval_id": None, "scopes": []})
        self.assert_exact(self.bundle(twin), {err("BLOCKED_FILE_IDENTITY", R)})

    def test_one_finding_per_reference(self):
        def both(b):
            b["catalogue"]["permissions"][0]["status"] = "Blocked"
            b["characters"][0]["reference_manifest"][0]["purpose"] = "style"
        self.assert_exact(self.bundle(both), {err("REFERENCE_BLOCKED", R)})


# ====================================================================== asset associations
class Assets(Cg0Case):
    def test_missing_asset(self):
        bundle = load("valid_fixture_bundle.json")
        bundle["characters"][0]["asset_associations"][0]["asset_id"] = "asset.fixture.wren.absent"
        reseal(bundle)
        self.assert_exact(bundle, {err("MISSING_ASSET", W + "/asset_associations/0/asset_id")})

    def test_game_use_association_needs_an_approved_asset(self):
        bundle = load("valid_fixture_bundle.json")
        bundle["characters"][0]["asset_associations"][1]["state"] = "approved_game_use"
        reseal(bundle)
        self.assert_exact(bundle, {err("ASSET_INELIGIBLE", W + "/asset_associations/1")})


# ====================================================================== runtime eligibility (P4)
class RuntimeEligibility(Cg0Case):
    def eligibility(self, bundle):
        code, report, raw = self.run_cmd("validate", bundle)
        self.assert_report(report, "validate", raw)
        self.assertEqual(code, 0, report["diagnostics"])
        self.assertEqual(report["diagnostics"], [], "ineligibility adds no diagnostics")
        return report["runtime_eligibility"]

    def test_valid_fixture(self):
        self.assertEqual(self.eligibility(load("valid_fixture_bundle.json")),
                         {"fixture_wren": {"status": "ineligible", "reasons": ["NPC_HP_RULE_DEFERRED"]},
                          "fixture_ida": {"status": "not_requested", "reasons": []}})

    def test_cases(self):
        def role(index, value):
            return lambda b: b["characters"][index]["gameplay"].__setitem__("battle_role", value)

        def no_loadout(b):
            b["characters"][0]["gameplay"]["loadout_id"] = None
            del b["characters"][0]["field_provenance"]["/gameplay/loadout_id"]

        def loadout(member, value):
            return lambda b: b["catalogue"]["loadouts"][0].__setitem__(member, value)
        cases = [("player knight", [role(0, "player")], "fixture_wren", ("eligible", [])),
                 ("player without loadout", [role(0, "player"), no_loadout], "fixture_wren",
                  ("ineligible", ["NO_LOADOUT"])),
                 ("incomplete spells", [role(0, "player"), loadout("spell_definitions_complete", False)],
                  "fixture_wren", ("ineligible", ["CLASS_NOT_EXECUTABLE"])),
                 ("unknown equipment", [role(0, "player"), loadout("equipment_eligibility_ids", None)],
                  "fixture_wren", ("ineligible", ["CLASS_NOT_EXECUTABLE"])),
                 ("unknown spells", [role(0, "player"), loadout("spell_ids", None)],
                  "fixture_wren", ("ineligible", ["CLASS_NOT_EXECUTABLE"])),
                 ("enemy knight", [role(0, "enemy")], "fixture_wren", ("ineligible", ["NPC_HP_RULE_DEFERRED"])),
                 ("npc without loadout", [role(0, "npc"), no_loadout], "fixture_wren",
                  ("ineligible", ["NO_LOADOUT", "NPC_HP_RULE_DEFERRED"])),
                 ("classless player", [role(1, "player")], "fixture_ida", ("ineligible", ["NO_LOADOUT"])),
                 ("classless enemy", [role(1, "enemy")], "fixture_ida",
                  ("ineligible", ["NO_LOADOUT", "NPC_HP_RULE_DEFERRED"]))]
        for label, mutations, character, (status, reasons) in cases:
            with self.subTest(case=label):
                bundle = load("valid_fixture_bundle.json")
                for mutate in mutations:
                    mutate(bundle)
                reseal(bundle)
                self.assertEqual(self.eligibility(bundle)[character], {"status": status, "reasons": reasons})

    def test_class_alone_grants_no_spells(self):
        bundle = load("valid_fixture_bundle.json")
        report = self.compile_ok(bundle)
        self.assertEqual(self.brief(report)["character"]["gameplay"]["spell_ids"], [])


# ====================================================================== determinism (canonicalization)
class Determinism(Cg0Case):
    def shuffled(self, seed):
        bundle = without_ida_brief(load("valid_fixture_bundle.json"))
        rng = random.Random(seed)
        rng.shuffle(bundle["characters"])
        for name in ("templates", "assets", "items", "trade_profiles", "loadouts"):
            rng.shuffle(bundle["catalogue"][name])
        return bundle

    def test_shuffled_unordered_collections_give_identical_bytes(self):
        base = self.main("compile", "--bundle", self.write(without_ida_brief(load("valid_fixture_bundle.json")), "a.json"))
        self.assertEqual(base[0], 0, base[1] and base[1]["diagnostics"])
        for seed in (1, 2, 3):
            with self.subTest(seed=seed):
                code, _, raw = self.main("compile", "--bundle", self.write(self.shuffled(seed), "s.json"))
                self.assertEqual(code, 0)
                self.assertEqual(raw, base[2])

    def test_alias_order_does_not_change_the_digest(self):
        bundle = without_ida_brief(load("valid_fixture_bundle.json"))
        wren = bundle["characters"][0]
        wren["aliases"] = ["grey braid", "the gate"]
        reseal(bundle)                       # digest of the canonical (sorted) alias order
        first = self.brief(self.compile_ok(bundle))
        wren["aliases"] = ["the gate", "grey braid"]
        second = self.brief(self.compile_ok(bundle))
        self.assertEqual(first["spec_sha256"], second["spec_sha256"])
        self.assertEqual(second["character"]["aliases"], ["grey braid", "the gate"])
        self.assertEqual(first["authorization_reasons"], [])
        self.assertEqual(second["authorization_reasons"], [])

    def test_negative_pointers_use_submitted_order(self):
        bundle = load("valid_fixture_bundle.json")
        bundle["characters"].reverse()
        bundle["characters"][1]["gameplay"]["class_id"] = "class.necromancer"
        self.assert_exact(bundle, {err("UNKNOWN_REFERENCE", "/characters/1/gameplay/class_id")})


# ====================================================================== drift (C3, C4, P6)
class Drift(Cg0Case):
    def make_root(self):
        root = self.tmp / "repo"
        for rel in ("tools/character_generation/catalogue.v1.json", "tools/character_generation/known_drift.v1.json",
                    "tools/character_generation/schema/character-1.json",
                    "tools/character_generation/schema/bundle-1.json",
                    "godot/scripts/character_options.gd", "godot/scripts/encounter_rules.gd"):
            (root / rel).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / rel, root / rel)
        return root

    def edit(self, root, rel, old, new, count=1):
        path = root / rel
        text = path.read_text(encoding="utf-8")
        self.assertEqual(text.count(old), count, "test setup: %r not found in %s" % (old, rel))
        path.write_text(text.replace(old, new), encoding="utf-8")

    def drift(self, root, bundle=None):
        path = self.write(bundle if bundle is not None else load("valid_local_snapshot_bundle.json"), "drift.json")
        code, report, raw = self.main("drift", "--bundle", path, "--repo-root", root)
        self.assert_report(report, "drift", raw)
        self.assertEqual(report["briefs"], [])
        self.assertEqual(report["runtime_eligibility"], {})
        self.assertIs(report["authorization_ready"], False)
        self.assertEqual(report["authorization_reasons"], [])
        for d in report["drift"]:
            self.assertLessEqual({"code", "path", "expected", "actual"}, set(d))
        pairs = [(d["code"], d["path"]) for d in report["drift"]]
        self.assertEqual(pairs, sorted(pairs))
        return code, report

    def test_committed_allowlist_is_empty(self):
        self.assertEqual(json.loads((TOOL / "known_drift.v1.json").read_text(encoding="utf-8")),
                         {"schema_version": "cg-known-drift-1", "entries": []})

    def test_repository_sources_have_no_drift(self):
        code, report = self.drift(ROOT)
        self.assertEqual(code, 0, report["diagnostics"])
        self.assertEqual(report["diagnostics"], [])
        self.assertEqual(report["drift"], [])

    def test_isolated_copy_has_no_drift(self):
        code, report = self.drift(self.make_root())
        self.assertEqual((code, report["diagnostics"], report["drift"]), (0, [], []))

    def test_literal_hero_vector_equal_to_the_table_is_accepted(self):
        root = self.make_root()
        self.edit(root, "godot/scripts/encounter_rules.gd", 'Options.starting_scores("Knight")', "[9, 4, 7, 3, 2]")
        code, report = self.drift(root)
        self.assertEqual((code, report["diagnostics"]), (0, []))

    def test_legacy_hero_row_is_new_drift(self):
        for unit, name, legacy in (("W", "Wizard", "[2, 4, 3, 7, 9]"), ("C", "Cleric", "[4, 3, 6, 9, 3]")):
            with self.subTest(unit=unit):
                root = self.make_root()
                self.edit(root, "godot/scripts/encounter_rules.gd", 'Options.starting_scores("%s")' % name, legacy)
                code, report = self.drift(root)
                self.assertEqual(code, 1)
                self.assertEqual(self.diag_set(report), {err("LEGACY_DRIFT_NEW", "/drift/units/" + unit)})
                self.assertIn(("LEGACY_DRIFT_NEW", "/drift/units/" + unit),
                              {(d["code"], d["path"]) for d in report["drift"]})

    def test_bundle_catalogue_differing_from_the_canonical_table(self):
        bundle = load("valid_local_snapshot_bundle.json")
        bundle["catalogue"]["classes"][0]["starting_scores"].update({"STR": 8, "CON": 8})
        code, report = self.drift(self.make_root(), bundle)
        self.assertEqual(code, 1)
        self.assertEqual(self.diag_set(report), {err("CLASS_TEMPLATE_DRIFT", "/catalogue/classes/0/starting_scores")})

    def test_character_options_differing_from_the_table(self):
        root = self.make_root()
        self.edit(root, "godot/scripts/character_options.gd", '"Bard": [3, 7, 4, 4, 7]', '"Bard": [3, 7, 4, 5, 6]')
        code, report = self.drift(root)
        self.assertEqual(code, 1)
        self.assertIn("CLASS_TEMPLATE_DRIFT", {d["code"] for d in report["diagnostics"]})

    def test_canonical_catalogue_change_fails(self):
        root = self.make_root()
        path = root / "tools/character_generation/catalogue.v1.json"
        catalogue = json.loads(path.read_text(encoding="utf-8"))
        catalogue["classes"][6]["starting_scores"].update({"INT": 5, "WIS": 6})
        path.write_text(json.dumps(catalogue, indent=2), encoding="utf-8")
        code, report = self.drift(root)
        self.assertEqual(code, 1)
        self.assertFalse(report["ok"])

    def test_parse_failures_fail_closed(self):
        cases = {"/drift/character_options": [
                     ("godot/scripts/character_options.gd", "const STARTING_SCORES := {", "const STARTING_SCORE := {"),
                     ("godot/scripts/character_options.gd", '    "Archer": [3, 9, 4, 6, 3],',
                      '    "Archer": [3, 9, 4, 6, 3],\n    "Archer": [3, 9, 4, 6, 3],'),
                     ("godot/scripts/character_options.gd", '"Mage": [7, 3, 5, 7, 3]', '"Mage": [7, 3, 5, 7, 3 + 0]')],
                 "/drift/encounter_rules": [
                     ("godot/scripts/encounter_rules.gd", '_add("C", "Cleric", "hero"', '_add("X", "Cleric", "hero"'),
                     ("godot/scripts/encounter_rules.gd", 'Options.starting_scores("Archer")', "ARCHER_SCORES")]}
        for pointer, edits in cases.items():
            for rel, old, new in edits:
                with self.subTest(pointer=pointer, new=new[:40]):
                    root = self.make_root()
                    self.edit(root, rel, old, new)
                    code, report = self.drift(root)
                    self.assertEqual(code, 1)
                    self.assertIn(err("DRIFT_PARSE_ERROR", pointer), self.diag_set(report))
                    self.assertEqual({d[0] for d in self.diag_set(report)}, {"DRIFT_PARSE_ERROR"})

    def test_unreadable_allowlist_fails_closed(self):
        for content in ("{not json", '{"schema_version": "cg-known-drift-1"}', None):
            with self.subTest(content=content):
                root = self.make_root()
                path = root / "tools/character_generation/known_drift.v1.json"
                if content is None:
                    path.unlink()
                else:
                    path.write_text(content, encoding="utf-8")
                code, report = self.drift(root)
                self.assertEqual(code, 1)
                self.assertEqual(self.diag_set(report), {err("DRIFT_PARSE_ERROR", "/drift/allowlist")})

    def test_drift_never_edits_the_repository_root(self):
        root = self.make_root()
        before = {p: p.read_bytes() for p in root.rglob("*") if p.is_file()}
        self.drift(root)
        self.assertEqual({p: p.read_bytes() for p in root.rglob("*") if p.is_file()}, before)


# ====================================================================== repository checks (C1, C2, P9, P13)
class Repository(unittest.TestCase):
    def test_catalogue_matches_character_options(self):
        text = (ROOT / "godot/scripts/character_options.gd").read_text(encoding="utf-8")

        def const(name):
            match = re.search(r"^const %s := (\[[^\]]*\]|\{[^}]*\})" % name, text, re.S | re.M)
            self.assertIsNotNone(match, name)
            return json.loads(re.sub(r",\s*([\]}])", r"\1", match.group(1)))
        catalogue = json.loads((TOOL / "catalogue.v1.json").read_text(encoding="utf-8"))
        self.assertEqual(catalogue["attribute_order"], const("ATTRIBUTE_ORDER"))
        self.assertEqual([c["display_name"] for c in catalogue["classes"]], const("CLASSES"))
        keys, scores = const("CLASS_ATTRIBUTES"), const("STARTING_SCORES")
        for c in catalogue["classes"]:
            with self.subTest(cls=c["display_name"]):
                self.assertEqual(c["class_id"], "class." + c["display_name"].lower())
                self.assertEqual(c["key_attributes"], keys[c["display_name"]])
                self.assertEqual([c["starting_scores"][a] for a in ATTRS], scores[c["display_name"]])
                self.assertEqual(sum(c["starting_scores"].values()), 25)

    def test_battlefield_heroes_use_the_approved_templates(self):
        text = (ROOT / "godot/scripts/encounter_rules.gd").read_text(encoding="utf-8")
        catalogue = {c["display_name"]: [c["starting_scores"][a] for a in ATTRS]
                     for c in json.loads((TOOL / "catalogue.v1.json").read_text(encoding="utf-8"))["classes"]}
        rows = re.findall(r'_add\("(\w)",\s*"(\w+)",\s*"hero",\s*\d+,\s*(Options\.starting_scores\("(\w+)"\)|\[[\d,\s]+\])',
                          text)
        self.assertEqual(sorted((u, n) for u, n, _, _ in rows),
                         [("A", "Archer"), ("C", "Cleric"), ("K", "Knight"), ("W", "Wizard")])
        for unit, name, expr, ref in rows:
            with self.subTest(unit=unit):
                if ref:
                    self.assertEqual(ref, name)
                else:
                    self.assertEqual(json.loads(expr), catalogue[name])

    def test_workflow(self):
        path = ROOT / ".github/workflows/character-generation.yml"
        self.assertTrue(path.is_file(), ".github/workflows/character-generation.yml is missing")
        text = path.read_text(encoding="utf-8")
        for needle in ("workflow_dispatch", "godot-*", "tools/character_generation/**", "CHARACTER_GENERATION.md",
                       ".github/workflows/character-generation.yml", "godot/scripts/character_options.gd",
                       "godot/scripts/encounter_rules.gd", "contents: read", "3.12.12", "GITHUB_SHA",
                       "unittest discover", "tools/character_generation/tests", "test_*.py"):
            with self.subTest(needle=needle):
                self.assertIn(needle, text)
        self.assertNotIn("secrets.", text)
        self.assertNotRegex(text, r"pip3?\s+install", "standard library only")
        self.assertRegex(text, r"permissions:\s*\n\s*contents:\s*read\s*(\n|$)")

    def test_character_generation_doc_records_suppression(self):
        path = ROOT / "CHARACTER_GENERATION.md"
        self.assertTrue(path.is_file(), "CHARACTER_GENERATION.md is missing")
        self.assertRegex(path.read_text(encoding="utf-8").lower(), r"suppress")

    def test_standard_library_only_and_no_network_modules(self):
        sources = [p for p in TOOL.rglob("*.py") if "tests" not in p.relative_to(TOOL).parts]
        self.assertIn(CLI, sources, "tools/character_generation/cli.py is missing")
        local = {p.stem for p in sources}
        banned = {"socket", "ssl", "http", "urllib", "urllib3", "requests", "ftplib", "smtplib", "asyncio"}
        for path in sources:
            text = path.read_text(encoding="utf-8")
            names = set(re.findall(r"^\s*import\s+([\w.]+(?:\s*,\s*[\w.]+)*)", text, re.M))
            modules = {n.strip() for group in names for n in group.split(",")}
            modules |= set(re.findall(r"^\s*from\s+(\w[\w.]*)\s+import", text, re.M))
            for name in modules:
                top = name.split(".")[0]
                with self.subTest(file=path.name, module=name):
                    self.assertTrue(top in sys.stdlib_module_names or top in local or top == "tools",
                                    "not standard library")
                    self.assertNotIn(top, banned)
            self.assertNotRegex(text, r"\b(eval|exec)\s*\(", "no dynamic execution")


if __name__ == "__main__":
    unittest.main()
