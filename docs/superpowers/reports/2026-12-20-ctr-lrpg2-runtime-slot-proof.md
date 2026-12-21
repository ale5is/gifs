# CTR LRPG2 runtime slot proof — blocked

Date: 2026-12-21

## Result

**No candidate track was runtime-verified.** The clean retail disc reached the Sony presentation screen, confirming the emulator/BIOS control. It is not a Gasmoxian image and does not contain the Gasmoxian selector. The isolated official Gasmoxian XDELTA, pre-LRPG2 Gasmoxian builds, and new LRPG2 image all failed before that selector. Therefore no race ID or battle ID could be selected or loaded individually. Do not promote any mapping.

The detailed boot comparison and live GDB state are in [the DuckStation boot diagnostic](2026-12-21-ctr-lrpg2-duckstation-boot-diagnostic.md).

Output image SHA-256: `363d96c22682016920e1d955446b2e6c93ce4f5099f87f74926a127e99d0ae7f`.

## Per-slot evidence

| Candidate index | Display name | Candidate game level ID | Mode | VRM entry | LEV entry | Mapping status | Runtime result |
|---:|---|---:|---|---:|---:|---|---|
| 0 | NEON PARADISE | 0 | race | 0 | 1 | `inferred` | Not tested: selector never reached |
| 1 | CHASQUI RALLY | 1 | race | 8 | 9 | `inferred` | Not tested: selector never reached |
| 2 | COUNTRY SPEEDWAY | 2 | race | 16 | 17 | `inferred` | Not tested: selector never reached |
| 3 | MARIO CIRCUIT 1 | 3 | race | 24 | 25 | `inferred` | Not tested: selector never reached |
| 4 | DIWALI | 4 | race | 32 | 33 | `inferred` | Not tested: selector never reached |
| 5 | SNOWY VALLEY | 5 | race | 40 | 41 | `inferred` | Not tested: selector never reached |
| 6 | THE DAIRY TRACK | 6 | race | 48 | 49 | `inferred` | Not tested: selector never reached |
| 7 | DRACULAS CASTLE | 7 | race | 56 | 57 | `inferred` | Not tested: selector never reached |
| 8 | PEPSI CITY | 8 | race | 64 | 65 | `inferred` | Not tested: selector never reached |
| 9 | SPECTER STATION | 9 | race | 72 | 73 | `inferred` | Not tested: selector never reached |
| 10 | SLIDE COLISEUM TURBO | 10 | race | 80 | 81 | `inferred` | Not tested: selector never reached |
| 11 | ACID LAKE | 11 | race | 88 | 89 | `inferred` | Not tested: selector never reached |
| 12 | BIG FOREST | 12 | race | 96 | 97 | `inferred` | Not tested: selector never reached |
| 13 | GARDEN SPEEDWAY | 13 | race | 104 | 105 | `inferred` | Not tested: selector never reached |
| 14 | NEONSTADION | 14 | race | 112 | 113 | `inferred` | Not tested: selector never reached |
| 15 | SIDS HOUSE | 15 | race | 120 | 121 | `inferred` | Not tested: selector never reached |
| 16 | TOASTY TERRACE | 16 | race | 128 | 129 | `inferred` | Not tested: selector never reached |
| 17 | CROW FOREST | 17 | race | 136 | 137 | `inferred` | Not tested: selector never reached |
| 18 | ICY TRACK | 18 | battle | 144 | 145 | `inferred` | Not tested: selector never reached |

## Interpretation

- These are manifest candidates, not confirmed runtime IDs or names.
- All 19 `mapping_status` values remain `inferred`; none is `verified` or `rejected`.
- Slot 145 remains battle-only content in the separate LGP integration; it is not part of these 19 LRPG2 race candidates.
- No screenshots are embedded or committed; local emulator evidence remains under the ignored `.superpowers/sdd/2026-12-20-ctr-lrpg2-track-importer/` directory.
