# Character generation — CG-0

Offline authoring only. See [normative contract](tools/character_generation/CONTRACT.md) and versioned [bundle](tools/character_generation/schema/bundle-1.json) and [character](tools/character_generation/schema/character-1.json) schemas. The canonical class table is catalogue.v1.json; no new runtime classes or spell unlocks. CG-0 produces deterministic structured briefs, not final portrait/sprite prompts or generation requests.

## Workflow

1. Record the original natural-language description and explicit, established, derived, proposed or unresolved field provenance. Stable IDs and appearance revisions are separate from aliases. Classed records derive starting scores; classless sourced individual scores need not total 25. Do not infer class or ancestry from a portrait or role.
2. Supply the catalogue and hashed local register exports, explicit compatible templates, asset associations and permission manifests. Verify approval for the exact asset ID, version, SHA-256, locator, purpose and subject. Block rejected assets and cross-file identities, do not assume composite approval. No external downloads or paid provider calls.
3. Run `python3 -I tools/character_generation/cli.py validate --bundle PATH`, then `compile --bundle PATH`. Use `--require-authorization-ready` to gate on all requested briefs. Fixtures are noncanonical and never generation-authorized. The local snapshot gate is evidence for human review, not authority to execute.
4. Run `python3 -I tools/character_generation/cli.py drift --bundle PATH --repo-root .`. The reconciled hero templates must match the approved table. The empty allowlist is intentional. A future exact entry has unit, expected and actual (five named integer scores); stale entries fail.
5. Run `python3 -m unittest discover -s tools/character_generation/tests -p "test_*.py"`. CI uses Python 3.12.12. No provider credentials, network calls or paid spend.

## Diagnostics and suppression

See CONTRACT.md for exact codes and pointer paths. Structural prerequisites suppress dependent semantic checks; missing or invalid scores suppress the total; invalid or unknown class/template IDs suppress dependent derivations. Duplicate catalogue rows suppress their own redundant checks. Missing/invalid reference identifiers or path prevent I/O and compatibility cascades; blocked identity takes precedence over ineligible and scope. Independent sibling and character errors are retained. Permission and provenance checks never assume missing approvals. A null authorization suppresses its dependent checks and reports missing cap; readiness reasons are separate from diagnostic errors. Invalid input cannot compile briefs. Canonical JSON digests exclude the generation member of the character specification and cover the complete planned reference manifest; actual input lineage is recorded separately.

## Boundaries and next gates

Runtime export and GDScript validator are a named future stage; NPC HP, six unimplemented class loadouts/eligibilities, scroll ownership, pixel inspection, prompt limits, pilot selection and reference verification remain deferred. All ten class templates remain authoritative. Before any production generation, resolve real register reference hashes, scopes and approval, obtain a separate budget and James's approval, and demonstrate reuse. Verify Ford support against the tested SHA. Preserve isolated regression fixtures separately from production character references.
