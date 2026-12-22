CTR Gasmoxian Launcher - Windows x64

1. Extract the complete launcher ZIP. Keep build-info.json, Project, Toolchain,
   plugins and launcher files together in the release folder.
2. Run CTR-Gasmoxian-Launcher.exe, or Start-GasmoxianLauncher.bat if Windows
   blocks the EXE.
3. Select your own clean CTR NTSC-U BIN or a CUE that references one BIN.
   Multi-BIN CUE layouts are not supported.
4. Select your own `NEWUPDATE.xdelta`. It is required for the 19 LRPG2 entries
   already present in the Gasmoxian menu; the launcher does not distribute it.
5. Choose an output folder and run Prepare/Patch.

Before building, the launcher verifies build-info.json schema version 2:
- CI project commit and workflow run.
- SHA256 and size for all 15 PS1 sections.
- SHA256 and size for GClient.exe and GServer.exe.
- CTR-tools r14 package hash and the PS1 memory layout.
- Linked GASMODSC memory footprint from __mod_end in mod.elf, including BSS/padding.

The launcher then applies the official Gasmoxian XDELTA to a temporary copy of
the clean BIN. It never patches the original in place.

For custom tracks, it applies the complete Lolo Racing GP XDELTA to a temporary
copy of the same clean BIN, extracts the 1P Hasty Hedges and Wumpa World LEV/VRM
assets, and verifies their fixed SHA256 values. The XDELTA and assets are cached
locally beside the release package in cache/ and tracks/LGP1P/. The creator does
not specify redistribution permission; these files are not included in Git or
public release artifacts.

Before publishing the final BIN/CUE, the constructor verifies the rebuilt
BIGFILE: 608 base entries, 606 retail entries byte-identical, only overlays
230/232 rebuilt, and four LGP 1P assets appended at 608-611. It also verifies
the output CUE, the final BIN SHA256 and that the original BIN SHA256 is intact.

The launcher then verifies `NEWUPDATE.xdelta` against
`tools/lrpg2_tracks/source_profiles.json`, reconstructs the patched source disc
from the same clean retail BIN, and runs the LRPG2 importer against the verified
Gasmoxian+LGP intermediate image. It requires 612 final BIGFILE entries, all 38
LRPG2 LEV/VRM replacements, 574 non-target entries unchanged, and the four LGP
assets at 608-611 unchanged. The final output is published as one directory
rename under the selected output folder:
`CTR-Gasmoxian-LRPG2\CTR-Gasmoxian-LRPG2.bin` /
`CTR-Gasmoxian-LRPG2\CTR-Gasmoxian-LRPG2.cue`, accompanied by
`CTR-Gasmoxian-LRPG2\CTR-Gasmoxian-LRPG2-import-report.json`. The BIN, CUE and
report therefore become visible together; an existing version directory is
never overwritten. A missing or incorrect patch aborts
the build; an LGP-only intermediate image is never published or accepted by
PLAY. The original retail BIN and both source patches remain untouched.
The source-side legacy bigtool is paired with its pinned `CTRFramework.dll`;
the launcher places and verifies that dependency beside the executable before
the importer runs. After the base BIGFILE comparison, the launcher removes the
temporary extracted disc trees and official-patch intermediate, retaining only
the verified Gasmoxian+LGP BIN needed by the LRPG2 stage.
LRPG2 staging uses a short temporary directory on the same volume as the
output, avoiding Windows MAX_PATH failures in the legacy BIGFILE extractor;
that directory is removed after the import attempt.

PLAY configures DuckStation for CTR only, starts GServer, opens DuckStation with
fastboot, waits for its shared-memory mapping and then starts GClient. GClient
keeps its own PS1 boot/version gate. Select PRIVATE SERVER in the Gasmoxian menu.
On first PLAY, the host offers an optional persistent Windows Firewall rule scoped
to GServer.exe, the configured UDP port and the Private network profile only. It
requires explicit confirmation and Windows UAC; declining leaves firewall settings
unchanged and may allow Windows to show its normal app prompt.
When GClient exits, the host closes DuckStation so an orphaned black window is
not left behind.

Stop Session closes GClient, GServer and DuckStation after validating their
recorded PIDs and executable paths. ServerOnly can be used to host the server
without launching DuckStation or GClient.

The launcher does not include the commercial game, BIOS, LGP track assets or
`NEWUPDATE.xdelta`.
The first preparation needs Internet access and may take several minutes.
For disc extraction, the launcher downloads the pymkpsxiso 0.3.0 wheel only as
the source of the pydumpsxiso extension and its MSVC runtime DLL. It extracts
those two binaries without installing or importing the unstable pymkpsxiso
wrapper. Disc construction uses the separately pinned official mkpsxiso 2.30
executable.
Logs are stored under:
%LOCALAPPDATA%\PavoGasmoxianLauncher\logs\

The runtime build is not considered validated until DuckStation reaches the
Gasmoxian server selector and all 21 registered tracks (19 LRPG2 and two LGP)
can be selected and loaded in-game. The import report's `mapping_status` values
remain `inferred` until those runtime checks are completed.
