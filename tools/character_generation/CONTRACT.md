# CG-0 acceptance contract — Stage 26 (amended)

Status: normative implementation/test interface for offline CG-0. Owner-approved amended Stage 26 adds battlefield rules reconciliation and Return to the Oak documentation only. Nothing here authorizes a generator, paid spend, runtime export, a new gameplay route, merge or release.

## Previously agreed text (verbatim reviewer conditions)

The original C1–C8 and P1–P18 are reproduced here so writer and reviewer have the same record. The amended scope and the clarifications below govern where they conflict.

### C1–C8 (Claude verdict on revised CG-0)

- C1 workflow on push to godot-* touching CG tool/fixture/schema/workflow paths + workflow_dispatch; prints GITHUB_SHA; non-zero on any failure.
- C2 permissions contents: read; no secrets.*; pinned Python; stdlib or hash-pinned deps; sockets blocked in tests.
- C3 W/C drift via exact-value allowlist; new drift fails; stale entry fails.
- C4 parsing character_options.gd / encounter_rules.gd fails closed.
- C5 synthetic fixtures only; test rejects Drive/Docs IDs, chatgpt.com library/account links, emails; real-register runs use local snapshots cited by sha256.
- C6 character-1 carries class_id|null, loadout/trade refs, asset IDs+paths+sha256, anchors, aliases.
- C7 each negative fixture declares exact expected diagnostic set; assert set equality.
- C8 no changes under godot/, frozen v0.13, godot-windows.yml, releases; compiler deterministic, no LLM step.

### P1–P13 (Claude interface contract)

- P1 cli.main(argv)->int, report to stdout, no import side effects; tests run in-process with sockets blocked AND via `python3 -I` subprocess for exit codes (a socket block in the test process does not reach a subprocess).
- P2 severity ∈ {error, info}; ok == (exit 0) == no errors and gate satisfied if requested; info-only exits 0; DRIFT_PARSE_ERROR and SNAPSHOT_HASH_MISMATCH → exit 1 with diagnostic; exit 2 only for argv errors / unhandled exceptions.
- P3 Without --require-authorization-ready: readiness only in authorization_reasons, valid draft exits 0. With it: add one AUTH_NOT_READY error, exit 1. Publish reason codes (reuse underlying diagnostic codes + BUDGET_CAP_MISSING, APPROVER_MISSING, UNRESOLVED_CONSEQUENTIAL_FACT); order by (code, path).
- P4 runtime_eligibility = {character_id: {status: not_requested|eligible|ineligible, reasons: [sorted]}}. NPC_HP_RULE_DEFERRED for every battle-role NPC; NO_LOADOUT when class has no starting loadout; CLASS_NOT_EXECUTABLE when class lacks equipment-eligibility/spell definitions (drop it if always identical to NO_LOADOUT). Under current decisions no NPC battle role is eligible.
- P5 Approved table = committed catalogue.v1.json. Internally invalid template → CLASS_TOTAL / ATTRIBUTE_RANGE only; internally valid but different → CLASS_TEMPLATE_DRIFT; key list change → KEY_ATTRIBUTE_MISMATCH.
- P6 Publish allowlist file (e.g. known_drift.v1.json) with exact legacy W/C values; unit→class map only K/A/W/C; character_options.gd vs table → CLASS_TEMPLATE_DRIFT; real base sources must yield exactly two KNOWN_LEGACY_DRIFT and nothing else; future rules stage owns the allowlist update.
- P7 Unknown ID incl. case/whitespace variants → UNKNOWN_REFERENCE; row present but not Approved (incl. blank) → REFERENCE_INELIGIBLE; Blocked → REFERENCE_BLOCKED; purpose or subject mismatch → REFERENCE_SCOPE.
- P8 Fixture mode may reach authorization_ready=true (to test the gate positively) but every brief carries "fixture": true; fixture approver in snapshot mode or real approver in fixture mode → FIXTURE_AUTHORIZATION; PRIVATE_SOURCE applies to fixture mode.
- P9 Document suppression dependencies in CHARACTER_GENERATION.md; acceptance includes a no-over-suppression case (independent errors in two characters both reported).
- P10 Paths are RFC 6901 JSON Pointers from bundle root; REQUIRED_FIELD points at the missing member; CSV issues point at the source-manifest entry; no absolute paths in reports.
- P11 compile on invalid bundle → exit 1, briefs empty; stable serialization (sorted keys, UTF-8, one trailing newline).
- P12 Claude's acceptance tests use their own fixtures (two synthetic characters + in-code mutations) and never read negative_cases.json or your tests. If one cannot pass because of a contract ambiguity, report it; do not edit it.
- P13 No socket/ssl/http/urllib/requests imports in tools/character_generation (outside the test blocker); no `secrets.` in the workflow; state the pinned Python version; discovery via `python3 -m unittest discover -s tools/character_generation/tests -p "test_*.py"`.

### P14–P18 (Claude final contract confirmation)

- P14 permission for another version → REFERENCE_INELIGIBLE only; asset's own Blocked status → REFERENCE_BLOCKED only; BLOCKED_FILE_IDENTITY is for a different asset sharing a blocked hash or locator; one finding per root cause.
- P15 report may be written via sys.stdout or sys.stdout.buffer (tests capture both); UTF-8, one trailing newline.
- P16 authorization may be null; null budget.cap / authorization.approver → readiness reasons, not REQUIRED_FIELD; required keys present (nullable where stated).
- P17 fixture approvers "fixture:*"; CSV contract name "class_templates" with header "Class template ID,Class,Key attributes,STR,DEX,CON,INT,WIS,Total,Status,Runtime source,Notes".
- P18 field_provenance keyed by JSON Pointer relative to the character; {label, source} for EXPLICIT/ESTABLISHED/DERIVED, {label, reason} for PROPOSED/UNRESOLVED; DERIVED source "catalogue:<collection>/<id>". Field names in build_bundle() are normative; report any difference before committing.

## Binding amendments and precise test interface

These clarifications resolve ambiguities; they are not alterations to approved gameplay, the schema or generation policy. Reviewer should flag any remaining ambiguity before writing tests.

- C3/P6: after Stage 26 W/C reconcile to the approved table, the real sources yield no drift. Commit `known_drift.v1.json` as {"schema_version":"cg-known-drift-1","entries":[]}. A future exact-value entry is only usable for a known differing hero row; stale entries and unauthorized new drift are errors. Do not hardcode parallel runtime class arrays merely to satisfy a regex.
- C8: only the explicitly authorized Godot battlefield rules, tests and documentation changes are allowed; frozen browser, releases, Godot workflow and unrelated gameplay remain out. Return to the Oak is documentation only.
- P16/P18: committed `schema/character-1.json` and `schema/bundle-1.json` are normative. Use `generation.authorization.amount` (integer, nullable authorization, no budget.cap). Each provenance value has **classification, source, reason**, all keys present, latter two nullable. No `label` key. For classless individuals the schema permits sourced `gameplay.individual_scores` (no 25-total requirement); legacy `gameplay.starting_scores` always rejected. Classed characters derive starting scores only.
- P17: `class_templates` is source_manifest.kind, exact case-sensitive CSV header listed above as an array of column strings. Other declared source kinds, e.g. synthetic continuity, may use their own pinned expected_header.

### CLI and report

From repository root, exactly:

    python3 -I tools/character_generation/cli.py validate --bundle PATH [--require-authorization-ready]
    python3 -I tools/character_generation/cli.py compile --bundle PATH [--require-authorization-ready]
    python3 -I tools/character_generation/cli.py drift --bundle PATH --repo-root PATH

No --out, positional bundle, --catalogue or --allowlist flags. Drift reads PATH's catalogue; canonical table and allowlist are under the named repo root. Tests use importlib.util.spec_from_file_location on cli.py (or tools.character_generation.cli in-process), call main(list_of_args), capture stdout/stderr, restore monkeypatch; import never prints, writes or executes. Repository root can be an isolated temporary copy with the schema/catalogue/allowlist and the two GDScripts. Use argparse or equivalent; argument errors exit 2, usage to stderr, no required report. Malformed/unreadable bundle exits 1 with SCHEMA_INVALID at root. Unhandled internal exceptions exit 2. Drift parse and snapshot hash failures exit 1. All normal commands emit one sorted-key UTF-8 JSON document plus one newline to stdout; no output files or network.

Every normal report has these keys, including empty values:

    {"schema_version":"cg-report-1","command":"validate|compile|drift","ok":true,
     "diagnostics":[],"runtime_eligibility":{},"authorization_ready":false,
     "authorization_reasons":[],"briefs":[],"drift":[]}

Diagnostics are {"code":str,"severity":"error"|"info","path":str}; optional "message" (human wording not normative). Authorization reasons are {"code":str,"path":str}, optional message; no severity. Dedupe and sort by (code,path), severity for diagnostics. Only error diagnostics make ok false. Readiness requires a valid bundle, at least one requested production brief, and no authorization reasons for all requested briefs; no briefs is not ready (NO_BRIEF at /characters). Drift does not request authorization; readiness false, no authorization reasons, runtime map/briefs empty. Drift details are [{"code":str,"path":str,"expected":value,"actual":value}], sorted by (code,path); no absolute host paths. For validate/compile, drift empty. Error report exit 1. With --require-authorization-ready and readiness false, add exactly one AUTH_NOT_READY at /characters unless the bundle cannot be structurally read; otherwise valid drafts exit 0 even if not ready. Compile with any diagnostic error (including gate request) returns the same report shape with briefs []; validate never emits briefs. Compile with no errors emits one brief per non-null generation.brief_id with requested outputs, sorted by brief_id. Brief keys: brief_id, character_id, fixture (mode fixture), generation_authorized (false for fixtures; for real local snapshot true only if structurally valid and ready for that brief, never an execution authority), authorization_ready, authorization_reasons, spec_sha256, reference_manifest_sha256, derived_scores (class template, or null), character (canonical record without starting_scores). No generator payload requirement in CG-0; defer PROMPT_TOO_LONG until a prompt format is agreed.

### Diagnostics and exact path conventions

JSON pointers from bundle root; escape ~ to ~0 and / to ~1; root "". For missing key append that key to parent path. For source manifest use /source_manifest/i/<member>; report no host paths. Error codes unless explicitly info. The paths below use C=/characters/i and A=C/generation/authorization, R=C/reference_manifest/j, K=/catalogue/classes/i. Diagnostics are distinct from readiness reasons. Avoid cascades: stop a branch's dependent checks when its prerequisite is missing, structurally invalid, duplicate, or unresolved; retain independent sibling/character checks. Pointers use input array indices in diagnostics. Exact expected diagnostic sets compare (code,path) with severity; assertions on reason sets compare (code,path). Message text not normative.

| Code | Trigger and path |
|---|---|
| REQUIRED_FIELD | required member absent; pointer to missing member |
| UNKNOWN_FIELD | additional member forbidden by schema; pointer to member |
| SCHEMA_INVALID | malformed JSON/unreadable bundle at root; other schema type/enum/pattern/constraint failure at offending member (unless more specific code below) |
| DUPLICATE_ID | later repeat of stable ID (character id, alias, brief id or catalogue id; asset identity is id+version); pointer to later ID member |
| REVISION_CONFLICT | same (character_id, revision) different content; later character_id; use instead of DUPLICATE_ID for this cause |
| UNKNOWN_REFERENCE | exact ID link not in applicable known set, including case/space variants; pointer to referring member/item; no additional dependent compatibility error |
| CLASS_TOTAL | five valid integer scores sum !=25; K/starting_scores |
| ATTRIBUTE_RANGE | invalid/non-integer/out-of-range score including bool; pointer to offending score; no CLASS_TOTAL on malformed scores |
| CLASS_TEMPLATE_DRIFT | internally valid class template differs from canonical approved values, including class identity/name/order; K/starting_scores for value difference, /catalogue/classes for order/membership |
| KEY_ATTRIBUTE_MISMATCH | valid but different key-attribute list; K/key_attributes |
| STORED_SCORES | classed record submits starting_scores or individual_scores; C/gameplay/<member> |
| INFERRED_SCORES | classless record submits legacy starting_scores or unsourced individual_scores; C/gameplay/<member> |
| INCOMPATIBLE_TEMPLATE | known template incompatible ancestry/gender/fitting/type; C/appearance/<profile reference> |
| TEMPLATE_INELIGIBLE | a known planned/rejected/unapproved template; C/appearance/<profile reference> |
| MISSING_PROVENANCE | required consequential non-null field lacks provenance; C/<field pointer> |
| MISSING_SOURCE | sourced provenance has null source; C/field_provenance/<escaped field>/source; absent manifest file /source_manifest/i/path |
| PROVENANCE_INVALID | UNRESOLVED with non-null value; PROPOSED/UNRESOLVED without reason; other semantic label/source conflict; offending provenance entry |
| SNAPSHOT_HASH_MISMATCH | source bytes mismatch pinned sha256; /source_manifest/i/sha256 |
| CSV_HEADER_MISMATCH | actual CSV header or class_templates contract differs from expected header; /source_manifest/i/expected_header |
| ABSOLUTE_PATH | manifest or repository-relative asset path is absolute, drive-letter/UNC or escapes root via .. or symlink; offending path member; no dependent I/O |
| PRIVATE_SOURCE | fixture contains email, Google Drive/Docs URL or recognizable ID, ChatGPT library/account link or token, or private account locator; offending scalar pointer; do not echo value; fixture only |
| REFERENCE_BLOCKED | exact record explicitly Blocked or rejected production asset; R |
| REFERENCE_INELIGIBLE | known asset has no matching approved version/hash/permission, wrong version, unapproved status or missing hash; R |
| REFERENCE_SCOPE | exact approved identity exists but purpose/subject not permitted; R |
| BLOCKED_FILE_IDENTITY | different asset shares blocked hash or locator; R |
| COMPOSITE_REFERENCE | composite without its own separate approval; R |
| UNDECLARED_INPUT | actual lineage input not in the associated character's approved manifest; /catalogue/lineage/i/actual_inputs/j |
| MISSING_ASSET | associated asset identity absent from registry; C/asset_associations/j/asset_id |
| SPRITE_METADATA | invalid declared dimensions, facing/anchor metadata; offending sprite_metadata member; no pixel inspection |
| ASSET_INELIGIBLE | game-use association points to non-approved production status; C/asset_associations/j |
| LINEAGE_MISSING | required parent/lineage association absent or conflicting; offending parent/link field |
| FIXTURE_AUTHORIZATION | mode fixture with approver_kind owner or non-null approver not nonempty fixture:<name>; or mode local_snapshot with fixture kind or fixture:<name>; A/approver_kind for kind mismatch, A/approver for prefix mismatch (one root cause; kind takes precedence) |
| BUDGET_EXCEEDED | actual attempts exceed positive authorized amount; C/generation/attempts |
| BUDGET_UNIT_MISMATCH | attempt tool or unit differs from authorization; C/generation/attempts/j/<member> |
| AUTH_NOT_READY | requested gate not satisfied; /characters (one aggregate diagnostic) |
| DRIFT_PARSE_ERROR | required GDScript or allowlist unreadable or unexpected parser shape; /drift/character_options, /drift/encounter_rules or /drift/allowlist |
| LEGACY_DRIFT_NEW | hero effective values differ without exact allowlist entry; /drift/units/<K/A/W/C> |
| STALE_DRIFT_ALLOWLIST | entry no longer describes exact differing hero vs approved vector; /drift/allowlist/i |
| KNOWN_LEGACY_DRIFT (info) | exact differing hero allowed; /drift/units/<id>; none expected after amended Stage 26 |

For PRIVATE_SOURCE, reject strings containing an email address, Google Docs/Drive URL (docs.google.com or drive.google.com) or a bare Drive/Docs-like opaque ID (20+ URL-safe identifier characters with at least one digit and one letter, excluding known fixture IDs and SHA-256), or chatgpt.com/library and account_id= links. Synthetic fixture identifiers such as fixture_wren, item.fixture.sword and fixture:reviewer are permitted. Do not scan SHA-256 fields as private IDs.

For references, unknown asset id gets UNKNOWN_REFERENCE at R/asset_id; known id but a version without approval gets REFERENCE_INELIGIBLE at R. Precedence: exact Blocked > blocked cross-file identity > composite > ineligible > scope. Do not cascade for same reference. Permission matches exact identity including SHA256 and locator; purpose is enumerated schema value and subject_id is exact (identity requires same character); missing hash cannot pass. Do not rely on filename substring. A missing reference permission is an error, not an invented approval. Required provenance at minimum non-null identity/name, ancestry, gender, gameplay/class_id, loadout_id, trade_profile_id, appearance/sprite_template_id and non-null individual_scores. EXPLICIT/ESTABLISHED/DERIVED need non-null source; DERIVED catalogue source is catalogue:<collection>/<id> and compatible approved value. PROPOSED/UNRESOLVED need reason, and UNRESOLVED has null field value. Do not infer ancestry or class from portrait/role. Consequential unresolved readiness checks include class/loadout/trade/template, not incidental expression. Aliases are separate from canonical IDs. Budget validation applies only where authorization exists; null or zero budget and null approver are draft readiness reasons, not schema errors.

### Authorization reason codes

For each requested brief, collect relevant error diagnostics as readiness reasons (same code/path), plus:

| Reason code | Trigger / path |
|---|---|
| BUDGET_CAP_MISSING | authorization null at A; amount <=0 at A/amount |
| APPROVER_MISSING | null approver at A/approver |
| MISSING_SOURCE | null approval_evidence at A/approval_evidence |
| STALE_APPROVAL | digest null/mismatch or authorized brief_id differs; A/<affected member> |
| UNRESOLVED_CONSEQUENTIAL_FACT | consequential unresolved field; C/field_provenance/<escaped field> |
| NO_BRIEF | no requested production brief at /characters (aggregate only) |

Suppress checks dependent on null authorization. Null approver is only APPROVER_MISSING (not FIXTURE_AUTHORIZATION unless approver_kind itself violates mode). Structural errors remain diagnostics (and block compilation); readiness-only reasons do not invalidate a structurally and semantically valid draft without the explicit gate. Generation attempts do not alter the character spec digest; actual spending is never performed by these tools.

### Runtime eligibility (report only)

Map all character IDs to {"status":"not_requested"|"eligible"|"ineligible","reasons":[sorted string codes]}. battle_role none → not_requested, []; NPC/companion/enemy battle role → NPC_HP_RULE_DEFERRED (HP rules not approved); class present with no matching loadout → NO_LOADOUT; known loadout but null equipment_eligibility_ids, null spell_ids or spell_definitions_complete false → CLASS_NOT_EXECUTABLE. No duplicate reasons. Missing loadout suppresses class-executable check. Player battle role with present class and complete compatible loadout may be eligible for authoring; this is not runtime export or class/spell unlock. No classless battle-role character made executable implicitly; NO_LOADOUT if absent, NPC_HP_RULE_DEFERRED as applicable. Do not add diagnostics solely for ineligibility; class selection alone never grants spells, and future scroll possession rules remain deferred.

### Canonicalization, drift, offline CI

SHA-256 lower-case hex of UTF-8 json.dumps(value, sort_keys=True, separators=(",",":"), ensure_ascii=False), no newline for digest. spec_sha256 excludes generation; reference_manifest_sha256 covers reference manifest. Normalize only unordered record collections before both hashing and compilation: characters by character_id/revision, each catalogue collection by its stable ID (+version for assets/permissions; permission identity includes hash), source_manifest by kind/path, reference_manifest by asset_id/version/purpose/subject_id/hash, aliases and set-like ID lists by value. Preserve order of genuinely ordered vectors, path/sequence/attribute order, facings and key_attribute lists. For identical semantically unordered inputs shuffled as above, valid reports and compiled bytes identical; negative pointers refer to submitted order. Keep reference_manifest field order stable in the compiled canonical character. Reissue fixture digests accordingly. For in-process tests patch socket.socket, socket.create_connection (and getaddrinfo) to raise AssertionError; subprocess -I tests verify exit codes and stdout shape, not claim inherited blocker. CI .github/workflows/character-generation.yml: push branches godot-* with paths tools/character_generation/**, CHARACTER_GENERATION.md, .github/workflows/character-generation.yml, godot/scripts/character_options.gd, godot/scripts/encounter_rules.gd; workflow_dispatch; permissions contents: read; no secrets.*; pinned Python 3.12.12; stdlib only; print GITHUB_SHA; run tests using discovery, nonzero fails. Synthetic fixtures and local snapshot files only; reject private fixture content before any I/O. No calls to external providers.

Drift checks exactly the approved classes/order/case/keys/scores in canonical catalogue and character_options.gd. Read constant JSON-shaped literals with strict bounded parser (remove trailing commas if necessary); reject missing, duplicate, malformed or unexpected constructs instead of silently ignoring. Read exactly K/A/W/C hero calls to _add in encounter_rules.gd and map to classes Knight/Archer/Wizard/Cleric; accept either legacy integer literal vector or Options.starting_scores("Knight") (and corresponding named class), resolving from parsed character_options. No eval or dynamic execution. Check exact order/membership, class map and all five integers. Read allowlist under repo root; empty is normative after W/C correction. New drift fails, old stale allowlist fails, canonical catalogue change fails; parser failure DRIFT_PARSE_ERROR. Fixture drift tests use temporary repository roots; no edits to committed source. Drift output as above. Do not drive runtime export or generation.

## Stage boundary

CG-0 remains offline only. Stage 26 also implements explicitly approved CON initiative, Wizard INT/Cleric WIS and class-template reconciliation and records future Return to the Oak/Wolves at the Ford requirements. No runtime route, companion-control change, spell scroll implementation, creatures, animations or generation. Existing spell-enabled Mossgate Road/Causeway regressions remain. Review tests independently, commit unchanged, demonstrate failing baseline, implement, run CI, exact-head review and separate merge authorization.
