# CTR LRGP2-Compatible Tracks and Online Host — Design

## Intent

Build an independent, reproducible path for importing the 19 custom LEV/VRM track pairs found in the locally audited `NEWUPDATE.xdelta`, then make those tracks selectable in a local CTR online session. The target is Crash Team Racing NTSC-U (`SCUS-94426`) running in DuckStation. The longer-term goal is a user-controlled online host that starts only when players need it and can later be administered from Android.

The existing `ctr-online-customtracks` project already contains a separate Gasmoxian/OnlineCTR port for Hasty Hedges and Wumpa World (track IDs 20/21, BIGFILE entries 608–611), a Windows launcher, PS1 loader work, and a GServer/GClient workflow. This design is additive: it must not silently replace or destabilize that existing LGP integration. The new 19-track import and its compatibility work are isolated behind their own manifest, validation and selection path until runtime evidence supports integration.

## Goals

1. Reproduce extraction of the 19 audited track pairs from a user-supplied source image/patch without committing copyrighted ROM images, XDelta patches, or extracted track assets.
2. Preserve exact source provenance with a versioned manifest, SHA-256 hashes, slot IDs, and explicit confidence for each inferred name-to-slot mapping.
3. Reject malformed or mismatched LEV/VRM data before packaging, using strict structural validation in addition to hashes and parser checks.
4. Confirm boot and actual in-game loading/selection for the proposed slots before treating the mapping as supported.
5. Reuse the existing Gasmoxian GServer/ENet implementation as the first local-host baseline where protocol compatibility is demonstrated; isolate LRGP2-only messages and features.
6. Prove the smallest useful online path first: room join, track selection, two clients, and a completed race.
7. Keep all existing LGP track functionality, original user BINs, and unrelated branches/files intact.

## Non-goals for the first milestone

- Reimplementing LRGP2's complete account, shop, challenge, MMR, or progression services.
- Replacing the Gasmoxian executable/module with the LRGP2 executable/module wholesale.
- Uploading ROMs, XDelta files, extracted proprietary assets, account keys, or user credentials to GitHub or CI artifacts.
- Releasing a public Internet server before local two-client tests and network hardening pass.
- Building the Android administration app before the local server lifecycle and protocol are stable.
- Treating static parsing, a successful process start, or a non-black screenshot alone as proof that a race works.

## Approaches considered

### A. Replace the existing Gasmoxian game/server stack with LRGP2

This would follow the LRGP2 client and overlay more literally, but the audit found that the LRGP2 full patch changes executable, audio, and many disc resources; it is not a drop-in extension of the existing Gasmoxian image. The LRGP2 Windows client also has account-key handling and hardcoded remote endpoints. Replacing the current stack would discard working project-specific Gasmoxian changes and expand the security and compatibility surface. Rejected.

### B. Port all LRGP2 networking and services before importing tracks

This could eventually reproduce more LRGP2 features, but it couples content conversion, account services, and online protocol before the game can load the tracks. It also requires implementing shop/challenge/MMR behavior that is not needed to prove a custom-track race. Rejected for the first milestones.

### C. Hybrid, isolated content importer plus staged Gasmoxian host compatibility

Keep the existing Gasmoxian project and LGP integration intact. Add a standalone local-only 19-track import pipeline with manifest/hash/strict validation. Independently verify the game-side slot mapping. Reuse GServer for the basic room and track-selection messages only after packet-level and runtime compatibility checks; put LRGP2 extensions behind separate modules and defer them. This minimizes regression risk and produces independently testable deliverables. **Selected and approved by the user in the conversation.**

### Approved content-layout decision (2026-12-20)

The user explicitly approved replacing the 19 retail track payloads in the *personalized output image* with the 19 LRGP2 track payloads. The clean source BIN remains untouched. This is an in-place replacement of existing BIGFILE track slots, not an append operation: do not allocate IDs 22–40 or BIGFILE entries 612–649. Preserve the existing Gasmoxian LGP integration exactly: IDs 20/21 and appended entries 608–611 remain unchanged. The original retail BIN and all source inputs remain available as the rollback source.

The source image and destination image are separate inputs. The clean retail BIN plus `NEWUPDATE.xdelta` are used only to reconstruct and extract the 19 source track pairs in a disposable workspace. A separate, already-personalized Gasmoxian BIN is the destination; it must have 612 BIGFILE entries and the known Hasty Hedges/Wumpa World payload hashes at entries 608–611. The importer writes a new output BIN/CUE and never modifies either input. This prevents importing the source patch's executable/module wholesale over the project's current Gasmoxian build.

This approval fixes the content strategy, but it does **not** prove the inferred display-name-to-slot mapping. Source slot numbers here are zero-based BIGFILE entry indices (they identify the LEV entry, not the ordinal count of files). The candidate source LEV indices are `1, 9, 17, 25, 33, 41, 49, 57, 65, 73, 81, 89, 97, 105, 113, 121, 129, 137, 145`. Static game code confirms that race LEVs use `BI_ARCADETRACKS + levelID*8 + LVI_LEV`, so indices `1..137` in steps of eight map to race level IDs `0–17`. `BI_BATTLETRACKS` begins at index `144`; index `145` is its first LEV entry and is a battle-map payload, not race ID 18. The nineteenth LRGP2 asset must therefore be treated as a battle-map replacement and tested through battle setup, not added to the race selector. All name-to-payload mappings still require runtime evidence before being marked `runtime-confirmed`.

## Constraints and evidence baseline

- Game target: NTSC-U `SCUS-94426`; DuckStation test profile uses 8 MiB RAM and the existing project-specific CPU overclock configuration.
- The source audit reconstructed a test BIN from the retail base and `NEWUPDATE.xdelta`; the patch and BIN are user-owned local inputs and must remain outside Git.
- The 19 candidate track names and slot numbers were recovered from the LRGP2 overlay and BIGFILE ordering. The name-to-slot mapping is inferred, not yet proven in gameplay; slot 145 may be a battle arena rather than a race track.
- The 19 pairs were extracted into a temporary local audit package and their hashes/structural parsing were checked. This does not prove runtime compatibility or full CTR Native AP validation.
- Static inspection of GServer indicates basic ENet room join and normal track-selection handling, but no LRGP2 shop (`CG_SHOP`) implementation. Runtime compatibility with the LRGP2 client/game has not been demonstrated.
- Follow-up source audit confirms the first online baseline should be the existing Gasmoxian/OnlineCTR PS1 module with its matching GClient and GServer, not the LRGP2 Windows client. Gasmoxian's room-message framing differs from LRGP2 `CG_JOINROOM` (2 bytes versus 48 bytes); its basic `CG_TRACK` path carries the native track/lap selection. The GServer currently relays track IDs without a race/battle range allowlist, which must be added and tested in the later host milestone.
- Static engine mapping is now established: `DECOMP_LOAD_GetBigfileIndex` computes race LEV index as `BI_ARCADETRACKS + levelID*8 + LVI_LEV`; `BI_ARCADETRACKS=0`, `LVI_LEV=1`, and LOD1 offset is zero. Therefore indices `1,9,...,137` map to race IDs `0–17`. `BI_BATTLETRACKS` begins at 144, so index 145 is Nitro Court (level ID 18), a battle map. The current Gasmoxian track selector hides IDs above Turbo Track except its custom IDs 20/21; the nineteenth LRGP2 payload must be verified via battle setup, not treated as another race.
- LRGP2 client protocol notes include a 48-byte `CG_JOINROOM`, a 3-byte `CG_TRACK`, and a 91-byte `CG_SHOP`. Account name/key fields are sensitive; do not log or commit keys. Only the basic join/track subset is in first scope.
- Existing repository documentation describes a separate two-track LGP port using IDs 20/21 and entries 608–611. Those identifiers and files must not be repurposed for the new 19-track path without an explicit verified compatibility decision.
- The current local worktree contains user changes in seven tracked files and eight untracked screenshot/evidence files. These are protected; no reset, checkout, cleanup, or overwrite is allowed as part of this design task.
- At design time, `GServer.exe` and DuckStation are running from the existing CTR launcher session. They must not be stopped or reconfigured without a test-specific need and a verified process path.
- The GitHub repository is `ale5is/gifs`; the local worktree is on `work/ctr-online-customtracks`. The checked-out upstream-tracking ref is stale relative to the current remote branch tip, so synchronize/reconcile before any push. Do not force-push.

## Proposed architecture

### 1. Local source intake

The user supplies a retail BIN/CUE and the matching patch locally. The importer verifies the base-image SHA-256 and patch SHA-256 against an explicit source profile, applies the patch in a disposable work directory, and extracts only the required BIGFILE entries. It never modifies the source BIN. The 19 LRGP2 track pairs replace their approved existing retail BIGFILE slots only in the personalized output image; they are not appended as new entries. Paths and hashes are recorded in a local manifest; sensitive or copyrighted source payloads remain untracked and excluded from CI.

The destination is a separate personalized Gasmoxian BIN/CUE, not the reconstructed source image. Its 612-entry BIGFILE is extracted and snapshotted before replacement. CTR-tools reports generic `file_XXXX.bin` names for this modified BIGFILE signature, so destination replacement is by the explicitly audited zero-based BIGFILE indices; source BIGFILE paths remain in the manifest as provenance. The rebuilt destination is re-extracted and every non-target entry, especially entries 608–611, must remain byte-identical.

### 2. Track manifest and validation

Represent each track with a stable ID, display name, source BIGFILE slot, LEV/VRM relative paths, byte lengths, SHA-256 hashes, provenance, and mapping status (`inferred`, `runtime-confirmed`, or `rejected`). Keep the manifest schema versioned. Pairing rules must verify the expected VRM/LEV adjacency and reject duplicate slots, missing files, path traversal, truncated files, hash mismatches, and unsupported extensions.

Run independent checks in layers: source hashes; BIGFILE slot and pair consistency; CTRFramework/CTR-tools parse; strict LEV/VRM structural validation (pointer map, geometry, collision/navigation, checkpoints/spawns and texture references where the validator supports them); and final package re-hash. A generic parser failure is diagnostic, not by itself proof of game incompatibility. Do not silently downgrade a strict validation failure.

### 3. Game-side slot compatibility

Before online integration, build a local test image from the user's clean base and verify the candidate slots one by one in DuckStation. Record the exact slot/track ID, title or selector evidence, load result, and screenshot. The importer must not assume that the LRGP2 overlay's inferred display-name ordering is the game engine's actual track ID mapping. Track 145 is held out until confirmed as a race-capable level.

The existing LGP IDs 20/21 and BIGFILE entries 608–611 remain untouched. The approved LRGP2 content path reuses the existing retail track IDs/slots 0–18 only after each slot-to-level mapping is runtime-confirmed. If the new track set needs a game-side loader or menu patch, it gets a separate feature guard and explicit ID/slot table; no changes to the existing LGP table are allowed without tests proving both paths. Slot 145 must not be treated as a race until gameplay confirms it.

### 4. Local ENet host

Use the existing Gasmoxian PS1 module with its matching GClient and GServer as the initial baseline for basic room hosting. Do not substitute the LRGP2 Windows client: its `CG_JOINROOM` framing is incompatible with Gasmoxian's room-message framing. First capture and test the exact packet framing for the subset needed by the game: room join and track selection. The host must reject malformed lengths, invalid room IDs, race IDs outside `0–17`, unsupported battle IDs, unexpected message types, and oversized peer input. Keep LRGP2 account/shop/challenge messages disabled or explicitly rejected until their behavior and authentication are designed. Never persist or print account keys.

Bind the first test host to loopback (`127.0.0.1`) only. Add LAN/public binding only after the local test passes and a separate configuration explicitly requests it. For any firewall rule, constrain it to the verified project executable and required port/profile; do not modify firewall rules for other apps or projects. The user has explicitly authorized CTR-project firewall prompts only.

### 5. Launcher and lifecycle

Keep content import and host lifecycle separate. The launcher should validate all required files before starting anything, start server before emulator/client, record exact PID plus executable path and arguments, and stop only processes it created after revalidating those identities. It must not attach to or kill unrelated DuckStation/GServer instances. A later on-demand host manager can reuse this lifecycle contract; Android control is deferred.

### 6. Verification and evidence

Automated tests cover manifest schema, deterministic extraction, hash mismatch, malformed/truncated LEV/VRM, slot/pair mapping, packet lengths/types, room boundaries, and process ownership. Runtime gates are separate: game boot; visible non-black menu/selector; track load; two-client room; track selection synchronization; completed race. Capture actual screenshots and inspect them with OCR/image analysis for expected UI text and visible game content. Compare against logs and process state; a non-black image alone is not a pass.

## Milestones

1. **Runtime slot proof:** verify boot and candidate slot/track IDs in DuckStation; resolve or reject the 19-name mapping, with special handling for slot 145.
2. **Importer:** implement deterministic local extraction, manifest, hash checks, strict structural validation, and reproducible local package output.
3. **Basic local host:** verify and implement the ENet room-join and track-selection subset with loopback-only binding.
4. **Integrated two-player race:** prove both clients see the same room/track and complete a race; retain screenshots, logs, and exact build hashes.
5. **LRGP2 extensions:** only after the basic race works, design account/authentication, shop, challenges, and MMR as separate protocol modules.
6. **Remote hosting and Android administration:** define secure remote binding, firewall scope, authentication, idle shutdown, and phone control after local stability.
7. **CI and release:** run reproducible source-only CI; use private/local inputs for proprietary assets; publish tools/manifests/docs without redistributing ROMs, patches, credentials, or extracted copyrighted content.

## Acceptance criteria

- Re-running the importer with the same inputs produces identical manifest and package hashes.
- No original BIN, XDelta, account key, or extracted proprietary track asset is committed or uploaded as a public artifact.
- Every accepted track has a verified pair, provenance, hashes, and a runtime-confirmed slot; inferred/rejected tracks are visibly distinguished.
- The personalized image replaces only the approved existing retail track payload slots; the clean source BIN is byte-identical, and IDs 20/21 plus BIGFILE entries 608–611 are unchanged.
- Existing Hasty Hedges/Wumpa World support (IDs 20/21, entries 608–611) remains unchanged and its existing tests continue to pass.
- The local host accepts only the documented basic protocol subset and rejects malformed/unsupported packets without crashing or leaking credentials.
- A two-client DuckStation session completes a race with matching track selection; screenshots show the expected selector and gameplay, and logs/process evidence corroborate it.
- The host binds loopback by default and does not change firewall rules outside the CTR project scope.

## Decisions left to the builder

- Choose the smallest implementation language/runtime that fits the existing Windows launcher and CI toolchain; prefer existing project dependencies over introducing a new framework.
- Decide whether the strict LEV/VRM verifier is wrapped from the audited CTR Native AP source or implemented as a narrow project-owned validator, after reviewing licensing and build portability.
- Choose the manifest serialization format (JSON is the default) and schema migration policy.
- Choose the precise test harness for ENet packet tests based on the actual GServer source and available build workflow.
- Keep any unavoidable compatibility assumptions explicit in the manifest and test reports; do not infer them from naming/order alone.

## Operational rules

- Read project instructions and inspect `git status` before every implementation batch.
- Preserve all pre-existing local changes and evidence. Commit only explicitly selected paths; never use broad `git add .`.
- Push functional checkpoints to a dedicated secondary branch after reconciling the remote; never force-push or overwrite another branch.
- Clean only generated files proven reproducible and no longer needed, after verifying unique work is committed/backed up. Never delete source inputs, original evidence, or active-session files.
- Check running processes, workers, and queued operations before declaring a task inactive or complete.
- For runtime tests, capture real screenshots and inspect for expected UI/game content; report failures and inconclusive evidence honestly.\n
