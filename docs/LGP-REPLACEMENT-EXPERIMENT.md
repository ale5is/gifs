# LGP retail-track replacement experiment

Status: image build and structural verification passed; interactive track-load verification is still in progress.

## Scope

This is the deliberately temporary first phase of the LGP integration. It replaces two existing retail track slots so the LGP assets can be tested through Gasmoxian's normal retail loading path. It does **not** append tracks and is not the final additive-track design.

| Retail track ID | Retail asset path | LGP track | BIGFILE entries |
|---:|---|---|---:|
| 3 | `levels/tracks/island1/1P` | Hasty Hedges | 24 (VRM), 25 (LEV) |
| 4 | `levels/tracks/temple1/1P` | Wumpa World | 32 (VRM), 33 (LEV) |

Only the 1P LEV/VRM pairs are replaced. The 2P, 4P and relic variants remain retail. BIGFILE stays at 608 entries; no appended records are introduced. Existing Gasmoxian custom IDs 20 and 21 are not repurposed.

## Verified build

- Input: clean CTR NTSC-U BIN, SHA-256 `F780BF2331476AABFC00772FA758B12DD95EBFBC907968132CBD3CDD4E2C07C0`.
- Output: `CTR-Gasmoxian-LGP-Replace.bin`, 607,352,256 bytes.
- Output SHA-256: `DAA2ECE35C3CAC7D3A865B4369C34545F584507E13A1E9BDAAFDCE707475939E`.
- CTR-tools: r14.
- Gasmoxian module: 576,056 bytes, within the reserved 0xA0000-byte module window.
- BIGFILE: 602 retail entries remain byte-identical; four LGP records are replaced; overlays 230 and 232 are rebuilt; total remains 608.
- The original input BIN was re-hashed after the build and remained unchanged.

The build now verifies the final ISO by extracting only its four required root files, rather than dumping the entire image. `Verify-GasmoxianBigfile.ps1` reads BIGFILE records directly through CTRFramework, checks all untouched retail entries against the captured manifest, checks the four LGP asset hashes, and verifies that both overlays differ from retail and match their staged section outputs. This avoids a second full-disc extraction and reduces temporary disk use.

The BIN, CUE and `build-result.json` are local test artifacts and are intentionally not committed; the ROM and track assets are not included in this repository.

## Runtime test

DuckStation was launched with the existing 8 MiB RAM, shared-memory export and 4x CPU overclock configuration. The local GServer and GClient started, and GClient attached to the emulator's shared memory. It reached the server-selection state and is waiting for the user to choose **PRIVATE SERVER**. Actual Hasty Hedges/Wumpa World track loading has not yet been confirmed.

## Additive phase after the replacement test

The eventual goal remains to keep all 18 retail tracks and add the 18 LGP tracks. Gasmoxian currently sends a 5-bit `trackID`, so the existing protocol can represent only 32 identities; 36 total tracks require a coordinated host/client protocol extension and a logical-ID-to-asset mapping. Keep this additive work separate from the temporary replacement slots above. The existing three-page, eight-items-per-page track menu is already large enough for 18 entries, but the wire identity and loader mapping still need to be extended.
