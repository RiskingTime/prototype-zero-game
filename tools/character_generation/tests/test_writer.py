"""Writer-owned fail-closed checks supplement the unchanged reviewer suite."""
import contextlib
import copy
import importlib.util
import io
import json
from pathlib import Path
import shutil
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
SPEC = importlib.util.spec_from_file_location("cg0_writer_cli", HERE.parent / "cli.py")
CLI = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(CLI)


class WriterChecks(unittest.TestCase):
    def setUp(self):
        self.bundle = json.loads((HERE / "acceptance/valid_fixture_bundle.json").read_text())
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.base = Path(self.tmp.name)
        shutil.copytree(HERE / "acceptance/sources", self.base / "sources")
        self.character = self.bundle["characters"][0]

    def run_cli(self, command="validate", *extra):
        bundle = self.base / "bundle.json"
        bundle.write_text(json.dumps(self.bundle))
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = CLI.main([command, "--bundle", str(bundle), *extra])
        return code, json.loads(out.getvalue())

    def check_code(self, expected, path):
        code, report = self.run_cli()
        self.assertEqual(code, 1)
        self.assertEqual({(d["code"], d["path"]) for d in report["diagnostics"]}, {(expected, path)})

    def test_changed_reference_locator_rejected(self):
        self.character["reference_manifest"][0]["source_uri"] += "/unapproved"
        self.check_code("REFERENCE_INELIGIBLE", "/characters/0/reference_manifest/0")

    def test_composite_requires_own_permission(self):
        self.character["reference_manifest"][0]["is_composite"] = True
        self.bundle["catalogue"]["assets"][0]["is_composite"] = True
        self.bundle["catalogue"]["permissions"] = []
        self.check_code("COMPOSITE_REFERENCE", "/characters/0/reference_manifest/0")

    def test_declared_sprite_metadata(self):
        self.character["appearance"]["sprite_metadata"] = {
            "width": 127, "height": 128, "transparent": True, "facings": ["S"],
            "expected_facing_count": 1, "foot_anchor": [64, 120]}
        self.check_code("SPRITE_METADATA", "/characters/0/appearance/sprite_metadata/width")

    def test_parent_asset_association(self):
        self.character["asset_associations"][0]["parent_asset_id"] = "asset.fixture.body"
        self.check_code("LINEAGE_MISSING", "/characters/0/asset_associations/0/parent_asset_id")

    def test_undeclared_actual_reference(self):
        r = copy.deepcopy(self.character["reference_manifest"][0])
        r["purpose"] = "style"
        self.character["generation"]["lineage_ids"] = ["lineage.fixture.one"]
        self.bundle["catalogue"]["lineage"] = [{
            "lineage_id": "lineage.fixture.one", "asset_id": "asset.fixture.wren.portrait",
            "version": "v1", "character_id": "fixture_wren", "appearance_revision": 1,
            "brief_id":"brief.fixture.wren", "parent_asset_id":None, "parent_asset_version":None,
            "actual_inputs":[r], "transforms":[], "exact_prompt":None, "generator":None,
            "settings":None, "seed":None, "source_sha256":None, "export_sha256":None}]
        self.check_code("UNDECLARED_INPUT", "/catalogue/lineage/0/actual_inputs/0")

    def test_identical_duplicate_character(self):
        self.bundle["characters"].append(copy.deepcopy(self.character))
        self.check_code("DUPLICATE_ID", "/characters/2/character_id")

    def test_exact_allowlist_and_stale_entry(self):
        repo = self.base / "repo"
        for rel in ("tools/character_generation/catalogue.v1.json", "tools/character_generation/known_drift.v1.json",
                    "godot/scripts/character_options.gd", "godot/scripts/encounter_rules.gd"):
            dest = repo / rel
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / rel, dest)
        script = repo / "godot/scripts/encounter_rules.gd"
        original = script.read_text()
        script.write_text(original.replace('Options.starting_scores("Wizard")', "[2, 4, 3, 7, 9]"))
        allow = repo / "tools/character_generation/known_drift.v1.json"
        row = {"unit":"W", "expected": dict(zip(CLI.ATTRS,[2,4,3,9,7])),
               "actual":dict(zip(CLI.ATTRS,[2,4,3,7,9]))}
        allow.write_text(json.dumps({"schema_version":"cg-known-drift-1","entries":[row]}))
        code, report = self.run_cli("drift", "--repo-root", str(repo))
        self.assertEqual(code,0)
        self.assertEqual(report["diagnostics"],[{"code":"KNOWN_LEGACY_DRIFT","path":"/drift/units/W","severity":"info"}])
        script.write_text(original)
        code, report = self.run_cli("drift", "--repo-root", str(repo))
        self.assertEqual(code,1)
        self.assertEqual(report["diagnostics"],[{"code":"STALE_DRIFT_ALLOWLIST","path":"/drift/allowlist/0","severity":"error"}])


if __name__ == "__main__":
    unittest.main()
