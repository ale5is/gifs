# CTR LRGP2 Track Importer Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a reproducible local-only importer that replaces the 19 approved retail track payload slots in a personalized CTR NTSC-U image while preserving the clean BIN and Gasmoxian LGP IDs 20/21 plus BIGFILE entries 608–611.

**Architecture:** Keep the importer independent from the existing Gasmoxian `plugins/plugin.py` append-only flow. It verifies source provenance, extracts the patched source into a disposable workspace, validates each LEV/VRM pair, replaces only explicitly approved existing BIGFILE paths, rebuilds and re-extracts the output, then verifies all protected entries and hashes. Static game code establishes that indices 1–137 (step 8) are the LEV entries for race IDs 0–17, while index 145 is the Nitro Court battle-map LEV (ID 18). Runtime tests must confirm all 19 display-name/payload mappings; the battle map is tested through battle setup, not the race selector.

**Tech Stack:** Python 3 standard library, existing CTR-tools `bigtool.exe`, existing XDelta3/pyxdelta toolchain, `unittest`, JSON manifests; use the project's existing PowerShell launcher conventions only for later orchestration.

**Spec:** `docs/superpowers/specs/2026-12-20-ctr-lrpg2-hybrid-design.md`

## Global Constraints

- Target only CTR NTSC-U `SCUS-94426`.
- Verify retail BIN SHA-256 `F780BF2331476AABFC00772FA758B12DD95EBFBC907968132CBD3CDD4E2C07C0` and patch SHA-256 `917ABDF79AE8EDEAE3DBE26FE85EDC8E3AE60E360D2118E44A9616F0A7140500` before applying.
- Expected reconstructed patched source BIN SHA-256: `B74C0CE0153C69572A410F72753C0F845401FAE01276EE8E0A3843265218DA7B`.
- Never modify the user-supplied clean BIN or source patch; all transformations occur in a fresh disposable output/work directory.
- Replace existing track payloads in place; do not append LRGP2 tracks and do not allocate IDs 22–40 or BIGFILE entries 612–649.
- Preserve Gasmoxian IDs 20/21 and BIGFILE entries 608–611 byte-for-byte; do not modify the existing `plugins/plugin.py` append-only behavior.
- Do not commit or publish ROM/BIN/CUE files, XDelta patches, extracted LEV/VRM assets, account keys, or other proprietary payloads.
- Candidate source slots are zero-based BIGFILE LEV entry indices: `1, 9, 17, 25, 33, 41, 49, 57, 65, 73, 81, 89, 97, 105, 113, 121, 129, 137, 145`; all name-to-payload mapping statuses start as `inferred`.
- Race mapping formula: `bigfile_entry_index = 8 * levelID + LVI_LEV`, where `LVI_LEV = 1`; indices `1..137` in steps of eight map to race IDs `0–17`.
- Index 145 is `BI_BATTLETRACKS + LVI_LEV`, corresponding to Nitro Court (level ID 18), a battle map. It is not selectable in the current Gasmoxian race selector; verify it through battle setup.
- Preserve all pre-existing local changes and screenshot/evidence files; never use broad staging, reset, checkout, cleanup, or force-push.

## Review Focus

- Wrong source BIN or XDelta input: reject before creating/replacing output; test both mismatched hashes.
- A malformed or truncated LEV/VRM pair: reject the pair and leave the output image untouched; test short headers, missing mate, and invalid structural offsets.
- A duplicate, out-of-range, or unapproved BIGFILE slot: reject before rebuilding; test duplicate slots, slot 145's `battle` classification, and any slot outside the 19-item allowlist.
- A failed BIGFILE rebuild or index shift: reject the image; re-extract and compare all protected indices, including the four LGP entries.
- A partially written or pre-existing output: never overwrite it implicitly; test refusal and verify clean-BIN hash remains unchanged.

---

### Task 1: Freeze the source and slot manifest contract

**Files:**
- Create: `tools/lrpg2_tracks/manifest.schema.json`
- Create: `tools/lrpg2_tracks/source_profiles.json`
- Create: `tools/lrpg2_tracks/tracks.manifest.json`
- Test: `launcher/tests/test_lrpg2_track_importer.py`

**Interfaces:**
- Consumes: the audited source hashes, 19 names, 19 source BIGFILE slots, and extracted LEV/VRM pair metadata from the local audit package.
- Produces: schema version `1`; each track record has `track_id`, `display_name`, `bigfile_entry_index_0based` (LEV), `vrm_entry_index_0based` (LEV minus one), `game_level_id`, `mode` (`race` or `battle`), source `bigfile_paths`, `lev` and `vrm` objects (`size`, `sha256`, `base_size`, `base_sha256`, `package_path`), `mapping_status` (`inferred`, `runtime-confirmed`, or `rejected`), parser validation metadata, and `evidence`.
- Source profile identifies NTSC-U `SCUS-94426`, clean BIN hash, patch hash, expected patched-source BIN hash, and the separate target profile (612 BIGFILE entries plus exact protected hashes for entries 608–611). It must not contain local absolute paths or proprietary asset bytes.

- [x] **Step 1: Write failing schema/profile tests**

Test names: `test_source_profile_pins_ntsc_u_hashes`, `test_manifest_requires_exact_track_count_and_unique_slots`, `test_manifest_rejects_unknown_mapping_status`, `test_manifest_marks_slot_145_as_battle_not_race`.

- [x] **Step 2: Run the focused tests and verify they fail**

Run: `python -m unittest discover -s launcher/tests -p 'test_lrpg2_track_importer.py' -v`
Expected: FAIL because the schema/profile and test module do not yet exist.

- [x] **Step 3: Add the versioned JSON schema and source profile**

Encode exactly 19 candidate records and the audited slot allowlist. Keep the candidate display-name mapping explicitly `inferred`; do not promote slot 145 based on naming/order alone.

- [x] **Step 4: Run the focused tests**

Run: `python -m unittest discover -s launcher/tests -p 'test_lrpg2_track_importer.py' -v`
Expected: PASS for valid profile/schema fixtures and rejection of malformed/duplicate records.

- [x] **Step 5: Commit the schema and tests**

Stage only `tools/lrpg2_tracks/manifest.schema.json`, `tools/lrpg2_tracks/source_profiles.json`, `tools/lrpg2_tracks/tracks.manifest.json`, and `launcher/tests/test_lrpg2_track_importer.py`.

### Task 2: Implement safe source intake and deterministic extraction

**Files:**
- Create: `tools/lrpg2_tracks/import_tracks.py`
- Modify: `launcher/tests/test_lrpg2_track_importer.py`

**Interfaces:**
- Produces `verify_source(bin_path: Path, patch_path: Path, profile: dict) -> SourceVerification`.
- Produces `extract_source(source_bin: Path, patch_path: Path, work_dir: Path, tools: ToolPaths, keep_patched_disc: bool = True) -> ExtractedSource`.
- CLI: `python tools/lrpg2_tracks/import_tracks.py verify --source-bin <path> --patch <path>` and `... extract --source-bin <path> --patch <path> --work-dir <new-empty-path> --bigtool <path> --xdelta <path>`, plus either `--dumpsxiso <path>` or `--python <bundled-python-with-pydumpsxiso>`.
- `ToolPaths` carries explicit executable paths; no implicit downloads, PATH mutation, or remote fetches. The bundled Python/pydumpsxiso backend is used when the launcher package lacks `dumpsxiso.exe`.

- [x] **Step 1: Add failing intake tests**

Test names: `test_verify_source_accepts_exact_profile`, `test_verify_source_rejects_wrong_bin_hash`, `test_verify_source_rejects_wrong_patch_hash`, `test_extract_refuses_nonempty_work_dir`, `test_extract_never_writes_to_source_bin`.

- [x] **Step 2: Run tests and verify they fail**

Run: `python -m unittest discover -s launcher/tests -p 'test_lrpg2_track_importer.py' -v`
Expected: FAIL on missing intake functions.

- [x] **Step 3: Implement hash-first source verification and isolated extraction**

Verify both source hashes before launching XDelta3. Apply the patch only to a new output file under the caller-provided empty work directory; verify the reconstructed BIN hash. Extract with explicit `dumpsxiso` or bundled `pydumpsxiso`, then extract BIGFILE using the explicit `bigtool` path and confirm `bigfile/` plus `bigfile.txt` exist. Build mode may delete the reconstructed source BIN after successful extraction to reduce peak disk use; standalone extraction retains it by default. Never modify the input BIN or patch.

- [x] **Step 4: Run intake tests**

Run: `python -m unittest discover -s launcher/tests -p 'test_lrpg2_track_importer.py' -v`
Expected: PASS, including unchanged source-file hashes after extraction.

- [x] **Step 5: Commit source intake**

Stage only `tools/lrpg2_tracks/import_tracks.py` and `launcher/tests/test_lrpg2_track_importer.py`.

### Task 3: Validate track pairs and replace only approved BIGFILE slots

**Files:**
- Modify: `tools/lrpg2_tracks/import_tracks.py`
- Modify: `tools/lrpg2_tracks/manifest.schema.json`
- Modify: `launcher/tests/test_lrpg2_track_importer.py`

**Interfaces:**
- Produces `validate_track_pair(lev_path: Path, vrm_path: Path, expected: dict) -> TrackValidation`.
- Produces `replace_track_slots(target_bigfile_root: Path, manifest: dict, track_assets: Path) -> ReplacementReport`.
- Produces `verify_protected_entries(before: Path, after: Path, protected_indices: tuple[int, ...]) -> None`.
- The allowlist is the 19 audited source slots only. Existing Gasmoxian appended entries 608–611 are protected and must not be repurposed.

- [x] **Step 1: Add failing pair/slot tests**

Test names: `test_pair_requires_lev_and_vrm`, `test_pair_checks_size_and_sha256`, `test_pair_rejects_truncated_headers_and_invalid_offsets`, `test_replacement_rejects_duplicate_or_unapproved_slot`, `test_replacement_keeps_slot_145_in_battle_mode`, `test_replacement_preserves_lgp_entries_608_to_611`.

- [x] **Step 2: Run tests and verify they fail**

Run: `python -m unittest discover -s launcher/tests -p 'test_lrpg2_track_importer.py' -v`
Expected: FAIL on missing validation/replacement behavior.

- [x] **Step 3: Implement structural validation and in-place replacement**

Validate file pairing, nonzero lengths, expected hashes, safe relative paths, and structural bounds before copying. LEV pointer target zero is permitted as valid base-relative data; only targets outside the level-data region are rejected. Source BIGFILE paths are recorded and checked against the source image. The personalized target BIGFILE may have an unknown signature and generic `file_XXXX.bin` extraction names; in that case, replace by the manifest's explicit zero-based VRM/LEV indices, never by guessed path concatenation. Keep slot 145 tagged `mode: battle`, `game_level_id: 18`; do not expose it in the race selector. Snapshot all target entries before replacement and verify every non-target entry, especially protected entries 608–611, after the rebuilt BIGFILE is re-extracted.

- [x] **Step 4: Run pair and slot tests**

Run: `python -m unittest discover -s launcher/tests -p 'test_lrpg2_track_importer.py' -v`
Expected: PASS, including unchanged bytes for protected entries and rejection of slot 145 without evidence.

- [x] **Step 5: Commit pair validation and replacement**

Stage only the importer, schema, and focused tests.

### Task 4: Rebuild, re-extract, and produce an auditable local package

**Files:**
- Modify: `tools/lrpg2_tracks/import_tracks.py`
- Create: `tools/lrpg2_tracks/README.md`
- Modify: `launcher/tests/test_lrpg2_track_importer.py`

**Interfaces:**
- Produces `build_image(source_bin: Path, patch_path: Path, target_bin: Path, output_dir: Path, tools: ToolPaths) -> PackageReport`; source assets are extracted internally from the verified source patch.
- Produces a local `import-report.json` with input hashes, target module pin, replaced target entry indices, output BIN/CUE hashes, protected-entry verification, and per-track mapping status. It contains no absolute paths or timestamps.
- CLI: `python tools/lrpg2_tracks/import_tracks.py build --source-bin <path> --patch <path> --target-bin <personalized-gasmoxian-bin> --output-dir <new-path> --bigtool <path> --xdelta <path> --mkpsxiso <path>`, plus either `--dumpsxiso <path>` or `--python <bundled-python-with-pydumpsxiso>`.

- [x] **Step 1: Add failing package-integrity tests**

Test names: `test_build_refuses_existing_output`, `test_build_reextracts_and_verifies_bigfile`, `test_build_manifest_is_deterministic`, `test_build_reports_protected_lgp_entries`, `test_build_does_not_emit_proprietary_assets_to_repo`.

- [x] **Step 2: Run tests and verify they fail**

Run: `python -m unittest discover -s launcher/tests -p 'test_lrpg2_track_importer.py' -v`
Expected: FAIL on missing build/report behavior.

- [x] **Step 3: Implement atomic package output and independent verification**

Build only in a fresh staging directory. Extract the separate target BIN, verify its NTSC-U descriptor, 612-entry BIGFILE, and protected entries 608–611, then snapshot all 612 entries. Replace only the 38 approved VRM/LEV payload entries by explicit index, rebuild BIGFILE and the BIN/CUE, re-extract, and verify all 19 pair hashes plus byte identity of every non-target entry. Atomically publish the completed personalized image into a new output directory. Emit a deterministic manifest; exclude timestamps and machine-specific absolute paths from its content hash.

- [x] **Step 4: Run focused and existing regression tests**

Run: `python -m unittest discover -s launcher/tests -p 'test_lrpg2_track_importer.py' -v`
Run: `python -m unittest discover -s launcher/tests -p 'test_*.py' -v`
Expected: PASS. If an existing test fails, report the exact failure and do not alter unrelated local work to make it pass.

- [x] **Step 5: Commit the package builder and documentation**

Stage only `tools/lrpg2_tracks/import_tracks.py`, `tools/lrpg2_tracks/README.md`, `launcher/tests/test_lrpg2_track_importer.py`, and `tools/lrpg2_tracks/manifest.schema.json`.

### Task 5: Runtime slot proof and mapping promotion

**Files:**
- Modify: `tools/lrpg2_tracks/source_profiles.json`
- Modify: `tools/lrpg2_tracks/README.md`
- Create: `docs/superpowers/reports/2026-12-20-ctr-lrpg2-runtime-slot-proof.md`

**Interfaces:**
- Consumes: the locally built personalized image, DuckStation NTSC-U profile (8 MiB RAM, existing project CPU overclock), and actual screenshots/logs.
- Produces: a per-slot evidence record for race level IDs 0–17 and a separate battle-mode evidence record for level ID 18/Nitro Court. Mapping statuses are promoted only with actual selector/load evidence.

- [x] **Step 1: Confirm the active DuckStation/GServer process ownership and paths**

Do not attach to, stop, or reconfigure any pre-existing process. If a session is already running, identify whether it is the exact CTR test session before interacting.

- [ ] **Step 2: Test candidate levels individually**

Use the personalized image and test race IDs 0–17 in DuckStation's Gasmoxian track selector. Test ID 18 separately through the game's battle setup. Capture real screenshots and logs for selector text, level load, and gameplay; inspect screenshots for expected content and cross-check process/log evidence. Static parsing or a non-black frame is not a pass.

- [x] **Step 3: Record each result and update only supported mappings**

Promote only runtime-proven mappings. Keep slot 145 classified as battle content and never advertise it as a race. Mark failed mappings `rejected`; keep untested entries `inferred`.

- [x] **Step 4: Verify the clean source BIN and existing LGP integration remain intact**

Compare the original BIN hash and protected BIGFILE entry hashes against the recorded baseline.

- [x] **Step 5: Commit only the mapping report and metadata**

Runtime result: no per-track selector or gameplay was reached. The 19-slot report therefore keeps every mapping `inferred`; see `docs/superpowers/reports/2026-12-20-ctr-lrpg2-runtime-slot-proof.md` and `docs/superpowers/reports/2026-12-21-ctr-lrpg2-duckstation-boot-diagnostic.md`. The newly confirmed PS1 queue-release race is handled as a separate prerequisite in `docs/superpowers/plans/2026-12-21-ctr-ps1-async-queue-release.md`; it does not change LRPG2 mapping metadata.

The reports were committed locally in `55d1fb4`; no mapping metadata changed because no candidate was runtime-verified. Step 2 remains blocked, so the overall runtime-proof task is not complete.

Stage the report and profile only. Do not commit screenshots containing proprietary game assets or any ROM/patch/extracted asset.

## Out of scope for this plan

GServer/ENet protocol changes, two-client race integration, LRGP2 account/shop/challenge features, public hosting, Android host administration, and CI release packaging. Those are separate plans after the importer and slot proof pass. No game-side loader/menu changes are authorized by this plan unless runtime evidence demonstrates they are necessary; any such change requires a revised spec and plan first.\n
