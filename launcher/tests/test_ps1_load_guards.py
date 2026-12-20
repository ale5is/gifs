import json
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
CUSTOM_LOADER = ROOT / "mods" / "Levels" / "PS1_TrackROM" / "src" / "LOAD_TenStages.c"
REFERENCE_LOADER = ROOT / "decompile" / "General" / "LOAD" / "LOAD_A45_TenStages.c"


class Ps1LoadGuardTests(unittest.TestCase):
    def test_ntsc_u_build_enables_ps1_rebuild_paths(self):
        config = json.loads((ROOT / "config.json").read_text(encoding="utf-8"))
        flags = config["compiler"]["ccflags"].split()
        self.assertIn("-DUSE_GASMOXIAN", flags)
        self.assertIn("-DREBUILD_PS1", flags)
        source = (ROOT / "mods/Levels/PS1_TrackROM/src/LOAD_TenStages.c").read_text(encoding="utf-8")
        self.assertIn("#ifndef REBUILD_PS1\n#define REBUILD_PS1\n#endif\n#include <common.h>", source)
        main_source = (ROOT / "rebuild_PS1/main.c").read_text(encoding="utf-8")
        self.assertIn('#include "../mods/Levels/PS1_TrackROM/src/LOAD_TenStages.c"', main_source)

    def test_ps1_build_skips_cutscene_audio_backup(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        guard = source.index("#ifndef REBUILD_PS1", source.index("case 0:"))
        call = source.index("Cutscene_VolumeBackup();", guard)
        end_guard = source.index("#endif", call)
        self.assertLess(guard, call)
        self.assertLess(call, end_guard)

    def test_gasmoxian_first_load_skips_copyright_vram(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        guard = source.index("#if !defined(REBUILD_PC) && !defined(USE_GASMOXIAN)", source.index("case 0:"))
        load = source.index("LOAD_VramFile(bigfile, 0x1fe", guard)
        display = source.index("MainInit_VRAMDisplay();", load)
        end_guard = source.index("#endif", display)
        self.assertLess(guard, load)
        self.assertLess(load, display)
        self.assertLess(display, end_guard)

    def test_custom_loader_keeps_reference_boot_guards(self):
        custom = CUSTOM_LOADER.read_text(encoding="utf-8")
        reference = REFERENCE_LOADER.read_text(encoding="utf-8")
        self.assertIn("#ifndef REBUILD_PS1", reference)
        self.assertIn("#if !defined(REBUILD_PC) && !defined(USE_GASMOXIAN)", reference)
        self.assertIn("#ifndef REBUILD_PS1", custom)
        self.assertIn("#if !defined(REBUILD_PC) && !defined(USE_GASMOXIAN)", custom)

    def test_gasmoxian_lobby_is_not_treated_as_adventure_hub(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        branch = source.index("else if(levelID >= GEM_STONE_VALLEY)")
        guard = source.rfind("#ifndef USE_GASMOXIAN", 0, branch)
        end_guard = source.index("#endif", branch)
        self.assertGreaterEqual(guard, 0)
        self.assertLess(branch, end_guard)

    def test_gasmoxian_lobby_selects_planet_overlay(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        guard = source.index("#ifdef USE_GASMOXIAN", source.index("case 3:"))
        lobby_check = source.index("if(gGT->levelID == GASMOXIAN_LOBBY_LEVEL_ID)", guard)
        planet_region = source.index("ovrRegion3 = 3;", lobby_check)
        fallback = source.index("// main menu + scrapbook, 230", planet_region)
        self.assertLess(guard, lobby_check)
        self.assertLess(lobby_check, planet_region)
        self.assertLess(planet_region, fallback)

    def test_gasmoxian_level_initialization_runs_after_lev_load(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        stage = source.index("case 7:")
        pointer_guard = source.index("Never dereference a missing, stale or out-of-RAM LEV pointer.", stage)
        set_level = source.index("gGT->level1 = lev;", stage)
        gasmoxian_guard = source.index("#ifdef USE_GASMOXIAN", set_level)
        init = source.index("Load_Gasmox(gGT, lev);", gasmoxian_guard)
        self.assertLess(pointer_guard, set_level)
        self.assertLess(set_level, gasmoxian_guard)
        self.assertLess(gasmoxian_guard, init)

    def test_ps1_audio_restore_and_mpk_icon_lookup_use_ps1_safe_paths(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        restore = source.index("Cutscene_VolumeRestore();")
        restore_guard = source.rfind("#ifndef REBUILD_PS1", 0, restore)
        restore_end = source.index("#endif", restore)
        self.assertGreaterEqual(restore_guard, 0)
        self.assertLess(restore, restore_end)

        ps1_icon_branch = source.index("#else", source.index("DecalGlobal_FindInMPK(piVar15, rdata.s_lightgreenon);"))
        scan = source.index("struct Icon* firstIcon = piVar15;", ps1_icon_branch)
        self.assertLess(ps1_icon_branch, scan)

    def test_prim_memory_uses_external_lobby_buffers_then_dynamic_race_buffers(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        custom = (ROOT / "decompile/General/AltMods/Gasmoxian/custom_tracks.h").read_text(encoding="utf-8")
        memory_setup = source[source.index("static void GASMOXIAN_InitExternalPrimMem"):source.index("// LOAD_TenStages")]
        stage_zero = source[source.index("case 0:"):source.index("case 1:")]
        stage_eight = source[source.index("case 8:"):source.index("case 9:")]
        self.assertIn("GASMOXIAN_PRIMMEM_BASE", memory_setup)
        self.assertIn("GASMOXIAN_PRIMMEM_SIZE", memory_setup)
        self.assertIn("GASMOXIAN_InitExternalPrimMem(gGT);", stage_zero)
        self.assertIn("DECOMP_MainInit_PrimMem(gGT, 0);", stage_eight)
        self.assertIn("GASMOXIAN_PRIMMEM_BASE      0x807A0000", custom)
        self.assertIn("GASMOXIAN_PRIMMEM_SIZE      0x0001E000", custom)
        self.assertIn("GASMOXIAN_MODULE_MAX_SIZE   0x000A0000", custom)
        self.assertNotIn("firstFreeByte =", stage_zero)

    def test_jit_pools_initialize_early_for_lobby_and_after_load_for_races(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        stage_zero = source[source.index("case 0:"):source.index("case 1:")]
        self.assertIn("GAME_CUTSCENE | ADVENTURE_ARENA", stage_zero)
        self.assertIn("MainInit_JitPoolsNew(gGT);", stage_zero)
        stage_seven = source[source.index("case 7:"):source.index("case 8:")]
        self.assertIn("MainInit_JitPoolsNew(gGT);", stage_seven)

    def test_ps1_gasmoxian_heap_never_expands_over_external_module(self):
        states = (ROOT / "decompile/General/AltMods/Gasmoxian/states.c").read_text(encoding="utf-8")
        custom = (ROOT / "decompile/General/AltMods/Gasmoxian/custom_tracks.h").read_text(encoding="utf-8")
        self.assertIn("sdata->mempack[0].lastFreeByte = GASMOXIAN_MEMPACK_END;", states)
        self.assertIn("sdata->mempack[0].endOfAllocator = GASMOXIAN_MEMPACK_END;", states)
        self.assertIn("GASMOXIAN_MEMPACK_END       0x80700000", custom)
        self.assertIn("GASMOXIAN_MODULE_BASE       0x80700000", custom)
        self.assertIn("GASMOXIAN_RAM_END - GASMOXIAN_STACK_GUARD", custom)
        self.assertIn("#if defined(REBUILD_PS1)\n_Static_assert", custom)

    def test_itemless_custom_tracks_keep_eight_distinct_online_spawns(self):
        hooks = (ROOT / "decompile/General/AltMods/Gasmoxian/hooks.c").read_text(encoding="utf-8")
        self.assertIn("USE_ITEMLESS && !GASMOXIAN_IS_CUSTOM_TRACK(gGT->levelID)", hooks)
        self.assertIn("? 1 : i;", hooks)

    def test_lgp_custom_tracks_use_ctr_modsdk_clip_buffer_capacity(self):
        source = (ROOT / "decompile/General/MAIN/MainDB_GetClipSize.c").read_text(encoding="utf-8")
        self.assertIn('#include "../AltMods/Gasmoxian/custom_tracks.h"', source)
        self.assertIn("if (GASMOXIAN_IS_CUSTOM_TRACK(levelID)) return 0x4000;", source)
        self.assertIn("return 3000;", source)
        main = (ROOT / "rebuild_PS1/main.c").read_text(encoding="utf-8")
        self.assertIn('#include "../decompile/General/MAIN/MainDB_GetClipSize.c"', main)

    def test_gasmoxian_boot_wait_exposes_statezero_module_load_progress(self):
        main = (ROOT / "decompile/General/MAIN/MainMain.c").read_text(encoding="utf-8")
        hooks = (ROOT / "decompile/General/AltMods/Gasmoxian/hooks.c").read_text(encoding="utf-8")
        client = (ROOT / "mods/Windows/Gasmoxian/Network_PC/GClient/GASMOX_CLIENT.cpp").read_text(encoding="utf-8")
        self.assertIn("0xB0070001", main)
        self.assertIn("0xB0070002", main)
        self.assertIn("0xB00700FF", main)
        self.assertIn("(u_int)ramSize <= GASMOXIAN_MODULE_MAX_SIZE", main)
        self.assertIn("moduleLoad == (void*)GASMOXIAN_MODULE_BASE", main)
        self.assertIn("for (;;) VSync(0);", main)
        self.assertNotIn("DECOMP_CTR_ErrorScreen(0xFF, 0, 0)", main)
        self.assertIn("GASMOXIAN_MAIN_DIAG(value) (*(volatile u_int*)0x8000C3F8", main)
        self.assertIn("GASMOXIAN_BOOT_SIZE(value) (*(volatile u_int*)0x8000C3F4", main)
        self.assertNotIn("GASMOXIAN_BOOT_DEST", main)
        self.assertIn("0xB0070003", hooks)
        self.assertIn("!= 0xB00700FF", hooks)
        self.assertIn("pBuf + 0xC3F0", client)
        self.assertIn("PS1 boot marker=0x%08X", client)
        self.assertIn("fflush(stdout)", client)

    def test_stage_zero_calls_decompiled_xa_pause_request(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        reference = REFERENCE_LOADER.read_text(encoding="utf-8")
        stage_zero = source[source.index("case 0:"):source.index("case 1:")]
        reference_stage_zero = reference[reference.index("case 0:"):reference.index("case 1:")]
        self.assertIn("DECOMP_CDSYS_XAPauseRequest();", stage_zero)
        self.assertIn("DECOMP_CDSYS_XAPauseRequest();", reference_stage_zero)
        self.assertNotIn("CDSYS_XAPauseRequest();", stage_zero.replace("DECOMP_CDSYS_XAPauseRequest();", ""))
        for call in ("DECOMP_MEMPACK_SwapPacks(0);", "DECOMP_MEMPACK_PopToState(sdata->bookmarkID);", "DECOMP_MEMPACK_PushState();"):
            self.assertIn(call, stage_zero)

    def test_stage_two_uses_decompiled_lod_overlay_loader(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        stage_two = source[source.index("case 2:"):source.index("case 3:")]
        self.assertIn("DECOMP_LOAD_OvrLOD(gGT->numPlyrCurrGame);", stage_two)
        self.assertNotIn("\n\t\t\t\tLOAD_OvrLOD(gGT->numPlyrCurrGame);", stage_two)

    def test_stage_three_uses_decompiled_thread_overlay_loader(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        stage_three = source[source.index("case 3:"):source.index("case 4:")]
        self.assertIn("DECOMP_LOAD_OvrThreads(ovrRegion3);", stage_three)
        self.assertNotIn("\n\t\t\t\tLOAD_OvrThreads(ovrRegion3);", stage_three)

    def test_thread_overlay_233_callback_clears_loading_gate(self):
        callback = (ROOT / "decompile/General/LOAD/LOAD_A05_Callback_Overlay_233.c").read_text(encoding="utf-8")
        self.assertIn("sdata->load_inProgress = 0;", callback)
        self.assertIn("sdata->gGT->overlayIndex_Threads = 3;", callback)

    def test_driver_models_callback_clears_loading_gate(self):
        callback = (ROOT / "decompile/General/LOAD/LOAD_A10_Callback_DriverModels.c").read_text(encoding="utf-8")
        self.assertIn("sdata->load_inProgress = 0;", callback)
        self.assertIn("sdata->ptrMPK = lqs->ptrDestination;", callback)

    def test_stage_four_uses_decompiled_music_restart(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        stage_four_start = source.index("case 4:")
        stage_four_end = source.index("\n\t\tcase 5:", stage_four_start)
        stage_four = source[stage_four_start:stage_four_end]
        self.assertIn("DECOMP_Music_Restart();", stage_four)
        self.assertNotIn("\n\t\t\t\t\tMusic_Restart();", stage_four)

    def test_stage_four_uses_decompiled_driver_mpk_loader(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        stage_four_start = source.index("case 4:")
        stage_four_end = source.index("\n\t\tcase 5:", stage_four_start)
        stage_four = source[stage_four_start:stage_four_end]
        self.assertIn("DECOMP_LOAD_DriverMPK(bigfile, sdata->levelLOD, &DECOMP_LOAD_Callback_DriverModels);", stage_four)
        self.assertNotIn("LOAD_DriverMPK(bigfile, sdata->levelLOD, &LOAD_Callback_DriverModels);", stage_four)

    def test_stage_five_uses_decompiled_model_and_music_routines(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        stage_five_start = source.index("case 5:", source.index("case 4:"))
        stage_five_end = source.index("\n\t\tcase 6:", stage_five_start)
        stage_five = source[stage_five_start:stage_five_end]
        for call in (
            "DECOMP_LibraryOfModels_Clear(gGT);",
            "DECOMP_LOAD_GlobalModelPtrs_MPK();",
            "DECOMP_DecalGlobal_Clear(gGT);",
            "DECOMP_DecalGlobal_Store(gGT, *(int*)sdata->ptrMPK);",
            "DECOMP_Music_Stop();",
            "DECOMP_CseqMusic_StopAll();",
            "DECOMP_Music_LoadBanks();",
        ):
            self.assertIn(call, stage_five)

    def test_stage_six_uses_decompiled_music_and_queue_routines(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        stage_six_start = source.index("case 6:", source.index("case 5:", source.index("case 4:")))
        stage_six_end = source.index("\n\t\tcase 7:", stage_six_start)
        stage_six = source[stage_six_start:stage_six_end]
        self.assertIn("DECOMP_Music_AsyncParseBanks();", stage_six)
        self.assertIn("GASMOX_LOAD_AppendQueue(bigfile, LT_VRAM, 609 + customTrackOffset, 0, 0);", stage_six)
        self.assertIn("GASMOX_LOAD_AppendQueue(bigfile, LT_DRAM, customLevIndex,", stage_six)
        self.assertIn("&DECOMP_LOAD_Callback_LEV", stage_six)
        self.assertNotIn("iVar9 = Music_AsyncParseBanks();", stage_six)
        self.assertNotIn("\t\t\t\t\tLOAD_AppendQueue(", stage_six)
        self.assertNotIn("while (", stage_six)
        self.assertNotIn("DECOMP_LOAD_NextQueuedFile();", stage_six)
        self.assertNotIn("VSync(0);", stage_six)

    def test_lev_callback_keeps_loading_gate_until_ptr_map_finishes(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        stage_six_start = source.index("case 6:", source.index("case 5:", source.index("case 4:")))
        stage_six_end = source.index("\n\t\tcase 7:", stage_six_start)
        stage_six = source[stage_six_start:stage_six_end]
        lev_append = stage_six.index("DECOMP_LOAD_AppendQueue((int)bigfile, LT_DRAM, uVar16, 0, &DECOMP_LOAD_Callback_LEV);")
        ptr_branch = stage_six.index("if ((gGT->gameMode2 & LEV_SWAP) != 0)", lev_append)
        flag = stage_six.index("sdata->queueSlots[sdata->queueLength - 1].flags |= 2;", ptr_branch)
        ptr_append = stage_six.index("DECOMP_LOAD_AppendQueue((int)bigfile, LT_RAW, uVar6, (void*)sdata->PatchMem_Ptr, &DECOMP_LOAD_Callback_LEV_Adv);", flag)
        self.assertLess(lev_append, flag)
        self.assertLess(flag, ptr_append)
        self.assertIn("static void GASMOX_LOAD_AppendQueue(struct BigHeader* bigfile", source)
        self.assertIn("DECOMP_LOAD_AppendQueue((int)bigfile, LT_RAW, uVar6, (void*)sdata->PatchMem_Ptr, &DECOMP_LOAD_Callback_LEV_Adv);", stage_six)

        ptr_callback = (ROOT / "decompile/General/LOAD/LOAD_A09_Callback_LEV_Adv.c").read_text(encoding="utf-8")
        self.assertIn("DECOMP_LOAD_RunPtrMap((int)sdata->ptrLEV_DuringLoading, (int*)patchStart, patchNum);", ptr_callback)

    def test_ps1_loader_does_not_write_diagnostics_into_onlinectr_memory(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        for marker in ("LOAD_STAGE0_DEBUG_MARKER", "LOAD_STAGE6_CALL_COUNTER", "LOAD_QUEUE_PUMP_COUNTER"):
            self.assertNotIn(marker, source)
        self.assertNotRegex(source, r"0x8000C0(?:12|29|2D)")

    def test_custom_track_queue_helper_bypasses_oxide_hook(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        helper_start = source.index("static void GASMOX_LOAD_AppendQueue")
        helper_end = source.index("// LOAD_TenStages", helper_start)
        helper = source[helper_start:helper_end]
        self.assertIn("sdata->queueSlots[sdata->queueLength]", helper)
        self.assertIn("lqs->callback.funcPtr = callback;", helper)
        self.assertIn("sdata->queueLength++;", helper)
        self.assertIn("if (sdata->queueLength >= 8) return;", helper)
        self.assertNotIn("Oxide_HookAppendLoadingQueue", helper)

    def test_custom_tracks_use_appended_bigfile_entries_not_retail_overlay_slots(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        self.assertIn("GASMOX_LOAD_AppendQueue(bigfile, LT_VRAM, 609 + customTrackOffset", source)
        self.assertIn("int customLevIndex = 608 + customTrackOffset;", source)
        self.assertIn("GASMOX_LOAD_AppendQueue(bigfile, LT_DRAM, customLevIndex", source)
        self.assertNotIn("LT_VRAM, 222 + customTrackOffset", source)
        self.assertNotIn("LT_DRAM, 221 + customTrackOffset", source)

        build_list = (ROOT / "rebuild_PS1" / "buildList.txt").read_text(encoding="utf-8")
        self.assertNotIn("src/tracks/hastyhedges.lev", build_list)
        self.assertNotIn("src/tracks/wumpaworld.lev", build_list)
        self.assertNotRegex(build_list, r"(?m)^926,\s*22[1-4],")

        plugin = (ROOT / "plugins" / "plugin.py").read_text(encoding="utf-8")
        self.assertIn("BASE_BIGFILE_ENTRY_COUNT = 608", plugin)
        self.assertIn("_ensure_custom_track_entries(game_path, plugin_path)", plugin)
        self.assertIn("_verify_rebuilt_bigfile(_bigtool(plugin_path), game_path)", plugin)

    def test_custom_lev_uses_heap_owned_buffer_with_full_async_cd_chunk_padding(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        helper_start = source.index("static void* GASMOXIAN_AllocCustomLevBuffer")
        helper_end = source.index("// The PS1 port keeps GASMODSC.BIN", helper_start)
        helper = source[helper_start:helper_end]
        stage_six = source.split("case 6:", 1)[1].split("case 7:", 1)[0]

        self.assertIn("entries[fileIndex].size", helper)
        self.assertIn("(fileSize + 0x7ffU) & 0xfffff800U", helper)
        self.assertIn("allocationSize += 0x20000U", helper)
        self.assertIn("DECOMP_MEMPACK_GetFreeBytes() < allocationSize", helper)
        self.assertIn("DECOMP_MEMPACK_AllocMem(allocationSize)", helper)
        self.assertIn("GASMOXIAN_AllocCustomLevBuffer(bigfile, customLevIndex)", stage_six)
        self.assertIn("customLevBuffer,", stage_six)
        self.assertIn("if (sdata->queueLength > 6)", stage_six)
        self.assertNotIn("(void*)0x80200000", source)

    def test_pydumpsxiso_receives_windows_paths_as_argv(self):
        tracks = (ROOT / "mods/Levels/PS1_TrackROM/Download-LgpTracks.ps1").read_text(encoding="utf-8")
        builder = (ROOT / "launcher/Build-GasmoxianBackup.ps1").read_text(encoding="utf-8")
        python_code = "import sys, pydumpsxiso; pydumpsxiso.run(sys.argv[1], sys.argv[2], sys.argv[3])"

        self.assertIn(python_code, tracks)
        self.assertIn("-c $pythonCode $patchedImage $discDirectory $xmlPath", tracks)
        self.assertIn(python_code, builder)
        self.assertIn("-c $pythonCode $verifyImage.Path $discDirectory $xmlPath", builder)
        self.assertNotIn("$pythonImage = ConvertTo-Json", tracks + builder)

    def test_ps1_driver_spawn_uses_hardware_scratchpad_not_a_large_stack_buffer(self):
        source = (ROOT / "decompile/General/Vehicle/VehBirth_TeleportSelf.c").read_text(encoding="utf-8")
        collision_header = (ROOT / "include/namespace_Coll.h").read_text(encoding="utf-8")
        self.assertIn("struct ScratchpadStruct* sps = (struct ScratchpadStruct*)0x1f800108;", source)
        self.assertNotIn("char scratchpad[0x1000];", source)
        self.assertIn("_Static_assert(sizeof(struct ScratchpadStruct) == 0x20C);", collision_header)

    def test_gasmoxian_loader_diagnostics_preserve_boot_result_and_encode_stage_state(self):
        hooks = (ROOT / "decompile/General/AltMods/Gasmoxian/hooks.c").read_text(encoding="utf-8")
        main = (ROOT / "decompile/General/MAIN/MainMain.c").read_text(encoding="utf-8")
        loader = (ROOT / "mods/Levels/PS1_TrackROM/src/LOAD_TenStages.c").read_text(encoding="utf-8")
        self.assertIn("0xB0070003", hooks)
        self.assertIn("*(volatile u_int*)0x8000C3FC = 0;", hooks)
        self.assertIn("GASMOXIAN_BOOT_SIZE(0);", main)
        self.assertIn("GASMOXIAN_MAIN_DIAG(0);", main)
        self.assertIn("(((u_int)loadingStage & 0xFF) << 16)", loader)
        self.assertIn("((u_int)sdata->load_inProgress & 0xFF) << 24", loader)
        self.assertIn("((u_int)sdata->XA_State & 0xFF) << 16", loader)
        self.assertIn("((u_int)(u_char)sdata->queueLength & 0xFF) << 8", loader)

    def test_gasmoxian_ps1_reads_are_chunked_and_completed_without_blocking(self):
        source = (ROOT / "decompile/General/LOAD/LOAD_A22_ReadFile.c").read_text(encoding="utf-8")
        callback = (ROOT / "decompile/General/LOAD/LOAD_A21_ReadFileASyncCallback.c").read_text(encoding="utf-8")
        queue = (ROOT / "decompile/General/LOAD/LOAD_A37_NextQueuedFile.c").read_text(encoding="utf-8")
        dma = (ROOT / "include/gasmoxian_cd_dma.h").read_text(encoding="utf-8")
        self.assertIn("#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)", source)
        self.assertIn("pcVar4 = (CdlCB)&DECOMP_LOAD_ReadFileASyncCallback;", source)
        self.assertIn("GASMOXIAN_CdDmaChunkSectors", source)
        self.assertIn("GASMOXIAN_CdDmaChunkDestination", source)
        self.assertIn("CdReadCallback(pcVar4);", source)
        self.assertIn("uVar2 = CdRead(sectorsToRead,cdDestination,0x80);", source)
        self.assertIn("GASMOXIAN_CdDmaChunkSectors", callback)
        self.assertIn("memcpy(", callback)
        self.assertIn("GASMOXIAN_CdDmaChunkSectors", queue)
        self.assertIn("CdRead(chunkSectors, (u_long *)readDestination, 0x80)", queue)
        self.assertIn("0x80200000U", dma)
        self.assertNotIn("DECOMP_LOAD_ReadFileASyncCallback(CdlComplete);", source)

    def test_gasmoxian_boot_reserves_low_ram_dma_staging_after_module_load(self):
        main = (ROOT / "decompile/General/MAIN/MainMain.c").read_text(encoding="utf-8")
        module_load = main.index("moduleLoad = DECOMP_LOAD_ReadFile_NoCallback")
        staging = main.index("GASMOXIAN_CD_DMA_STAGING_POINTER = cdStagingAddress;")
        entry_hook = main.index("octr_entryHook();", staging)
        self.assertLess(module_load, staging)
        self.assertLess(staging, entry_hook)
        self.assertIn("GASMOXIAN_CD_DMA_BYTES", main)
        self.assertIn("cdStagingAddress + GASMOXIAN_CD_DMA_BYTES) > GASMOXIAN_CD_DMA_LIMIT", main)

    def test_gasmoxian_main_loop_diagnostics_bracket_loader_and_frame_progress(self):
        main = (ROOT / "decompile/General/MAIN/MainMain.c").read_text(encoding="utf-8")
        queue_pump = main.index("DECOMP_LOAD_NextQueuedFile();")
        queue_return = main.index("GASMOXIAN_MAIN_DIAG(0x20000002);", queue_pump)
        xa_return = main.index("GASMOXIAN_MAIN_DIAG(0x20000003);", queue_return)
        loader_entry = main.index("GASMOXIAN_MAIN_DIAG(0x20000004);", xa_return)
        loader_call = main.index("DECOMP_LOAD_TenStages(gGT, iVar8, sdata->ptrBigfile1);", loader_entry)
        loader_return = main.index("GASMOXIAN_MAIN_DIAG(0x20000005);", loader_call)
        frame_gate = main.index("GASMOXIAN_MAIN_DIAG(0x20000006);", loader_return)
        frame_increment = main.index("sdata->frameCounter++;", frame_gate)
        frame_return = main.index("GASMOXIAN_MAIN_DIAG(0x20000007);", frame_increment)
        gamepad_return = main.index("GASMOXIAN_MAIN_DIAG(0x20000008);", frame_return)
        self.assertLess(queue_pump, queue_return)
        self.assertLess(queue_return, xa_return)
        self.assertLess(xa_return, loader_entry)
        self.assertLess(loader_entry, loader_call)
        self.assertLess(loader_call, loader_return)
        self.assertLess(loader_return, frame_gate)
        self.assertLess(frame_gate, frame_increment)
        self.assertLess(frame_increment, frame_return)
        self.assertLess(frame_return, gamepad_return)

        reset_db = main.index("DECOMP_MainFrame_ResetDB(gGT);")
        reset_db_return = main.index("GASMOXIAN_MAIN_DIAG(0x2000000A);", reset_db)
        camera_block = main.index("// temporary, no camera thread yet")
        camera_guard = main.index("if ((gGT->gameMode1 & LOADING) == 0)", camera_block)
        level_pointer_access = main.index("(gGT->level1 != 0)", camera_guard)
        camera_return = main.index("GASMOXIAN_MAIN_DIAG(0x2000000E);", level_pointer_access)
        update_hook = main.index("RunGamemodesUpdateHook();", camera_return)
        update_guard = main.rindex("if ((gGT->gameMode1 & LOADING) == 0)", 0, update_hook)
        render_frame = main.index("DECOMP_MainFrame_RenderFrame(gGT, gGS);", update_hook)
        render_return = main.index("GASMOXIAN_MAIN_DIAG(0x20000012);", render_frame)
        self.assertLess(reset_db, reset_db_return)
        self.assertLess(camera_guard, level_pointer_access)
        self.assertLess(level_pointer_access, camera_return)
        self.assertLess(update_guard, update_hook)
        self.assertLess(update_hook, render_frame)
        self.assertLess(render_frame, render_return)

    def test_gasmoxian_vsync_diagnostics_bracket_interrupt_work(self):
        vsync = (ROOT / "decompile/General/MAIN/MainDrawCb_Vsync.c").read_text(encoding="utf-8")
        markers = [vsync.index(f"GASMOXIAN_VSYNC_DIAG({phase},") for phase in range(1, 6)]
        self.assertIn("*(volatile u_int*)0x8000C3B0 = (u_int)gGT;", vsync)
        self.assertNotIn('move %0, $gp', vsync)
        self.assertLess(vsync.index("gGT = sdata->gGT;"), vsync.index("0x8000C3B0"))
        self.assertIn("0x8000C3B0", vsync)
        self.assertIn("0x8000C3B4", vsync)
        self.assertIn("0x8000C3B8", vsync)
        self.assertEqual(markers, sorted(markers))
        self.assertLess(vsync.index("gGT->frameTimer_VsyncCallback++;"), markers[0])
        self.assertLess(markers[0], vsync.index("GetRCnt(0xf2000001)"))
        self.assertLess(vsync.index("ResetRCnt(0xf2000001)"), markers[2])
        self.assertLess(vsync.index("DECOMP_howl_PlayAudio_Update();"), markers[3])
        self.assertLess(vsync.index("DECOMP_GAMEPAD_PollVsync(sdata->gGamepads);"), markers[4])
        self.assertIn("#if !defined(REBUILD_PS1) || !defined(USE_GASMOXIAN)", vsync)

    def test_gasmoxian_ps1_polls_pad_on_main_thread_not_inside_vblank(self):
        vsync = (ROOT / "decompile/General/MAIN/MainDrawCb_Vsync.c").read_text(encoding="utf-8")
        logic = (ROOT / "decompile/General/MAIN/MainFrame_GameLogic.c").read_text(encoding="utf-8")
        callback_poll = vsync.split("DECOMP_GAMEPAD_PollVsync(sdata->gGamepads);", 1)[0]
        self.assertIn("#if !defined(REBUILD_PS1) || !defined(USE_GASMOXIAN)", callback_poll)
        self.assertIn("#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)", logic)
        self.assertIn("DECOMP_GAMEPAD_PollVsync(gGamepads);", logic)
        self.assertIn("sdata->rcntTotalUnits += GetRCnt(0xf2000001);", logic)
        self.assertIn("ResetRCnt(0xf2000001);", logic)
        self.assertLess(logic.index("DECOMP_GAMEPAD_PollVsync(gGamepads);"), logic.index("bVar1 = true;"))
        self.assertLess(logic.index("ResetRCnt(0xf2000001);"), logic.index("bVar1 = true;"))

    def test_gasmoxian_ps1_audio_tick_runs_outside_vblank_callback(self):
        frame = (ROOT / "decompile/General/MAIN/MainFrame_RenderFrame.c").read_text(encoding="utf-8")
        self.assertIn("#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)", frame)
        audio_tick = frame.index("DECOMP_howl_PlayAudio_Update();")
        callback_rearm = frame.index("VSyncCallback(DECOMP_MainDrawCb_Vsync);")
        render_wait = frame.index("RenderVSYNC(gGT);")
        self.assertIn("audioTick < FPS_HALF(2)", frame)
        self.assertLess(audio_tick, callback_rearm)
        self.assertLess(callback_rearm, render_wait)

    def test_gasmoxian_vsync_rearm_captures_previous_and_installed_callback(self):
        frame = (ROOT / "decompile/General/MAIN/MainFrame_RenderFrame.c").read_text(encoding="utf-8")
        previous = frame.index("void* previousVsyncCallback = VSyncCallback(DECOMP_MainDrawCb_Vsync);")
        previous_capture = frame.index("0x8000C3A0", previous)
        installed_capture = frame.index("0x8000C3A4", previous_capture)
        render_wait = frame.index("RenderVSYNC(gGT);", installed_capture)
        self.assertLess(previous, previous_capture)
        self.assertLess(previous_capture, installed_capture)
        self.assertLess(installed_capture, render_wait)
        self.assertIn("(u_int)previousVsyncCallback", frame[previous:installed_capture])
        self.assertIn("(u_int)DECOMP_MainDrawCb_Vsync", frame[installed_capture:render_wait])

    def test_gasmoxian_render_vsync_diagnostics_capture_irq_and_readyflip_state(self):
        source = (ROOT / "decompile/General/MAIN/MainFrame_RenderFrame.c").read_text(encoding="utf-8")
        capture = source[source.index("#define GASMOXIAN_CAPTURE_IRQ_STATE()"):source.index("#else", source.index("#define GASMOXIAN_CAPTURE_IRQ_STATE()"))]
        self.assertIn("0x1f801070", capture)
        self.assertIn("0x1f801074", capture)
        self.assertIn('mfc0 %0, $12', capture)  # live CP0 Status inside the wait loop
        self.assertIn("0x8000C3C4", capture)
        self.assertNotIn("0x8000C3EC", capture)
        self.assertNotIn("0x8000C3C4 = (u_int)readyToFlip", source)
        self.assertNotIn("0x8008c754", capture)
        self.assertIn("drawOTagInProgress = gGT->bool_DrawOTag_InProgress", source)
        self.assertIn("vsyncTillFlip = sdata->vsyncTillFlip", source)
        self.assertIn("readyToFlip =", source)
        self.assertIn("0x8000C3C8", source)
        self.assertIn("0x8000C3CC", source)
        self.assertIn('mfc0 %0, $14', source)
        self.assertIn('move %0, $sp', source)
        self.assertIn("0x8000C3E8", source)
        self.assertIn("0x1f801814", source)  # live GPUSTAT while waiting for VBlank
        self.assertIn("gpuFieldChangeCount", source)
        self.assertIn("renderWaitIterations", source)
        self.assertIn("gpuStatus & 0x80000000", source)
        self.assertIn("0x8000C3D0", source)
        self.assertIn("0x8000C3DC", source)
        self.assertIn('mfc0 %0, $13', source)
        self.assertIn("0x1f801070", source)
        self.assertIn("vblankPendingCount", source)
        self.assertIn("0x8000C3C8", source)
        self.assertIn("0x8000C3CC", source)
        self.assertIn("GASMOXIAN_FLIP_DIAG(0x32000004);", source)
        self.assertIn("0x8000C3BC", source)
        self.assertIn("0x8000C3C0", source)
        self.assertNotIn("diagPollCounter", source)
        self.assertIn("vSyncBetweenDrawSync = *(volatile int*)&gGT->vSync_between_drawSync", source)
        self.assertIn("readyToBreak = vSyncBetweenDrawSync > 6", source)
        self.assertEqual(source.count("0x8000C3A0"), 1)
        self.assertEqual(source.count("0x8000C3A4"), 1)
        self.assertIn("GASMOXIAN_BREAK_DIAG(value) (*(volatile u_int*)0x8000C3AC", source)
        for marker in ("0x33000001", "0x33000002", "0x33000003", "0x33000004"):
            self.assertIn(f"GASMOXIAN_BREAK_DIAG({marker});", source)
        self.assertNotIn("ReadyToBreak(gGT)", source)
        self.assertIn("GASMOXIAN_CAPTURE_IRQ_STATE();", source)
        self.assertIn("GASMOXIAN_RENDER_DIAG(0x30000021);", source)
        self.assertIn("GASMOXIAN_RENDER_DIAG(0x30000023);", source)
        self.assertNotIn("0x8000C3EC", source)

    def test_gasmoxian_render_vsync_inlines_ready_to_flip_check(self):
        source = (ROOT / "decompile/General/MAIN/MainFrame_RenderFrame.c").read_text(encoding="utf-8")
        self.assertNotIn("int ReadyToFlip(", source)
        self.assertNotIn("ReadyToFlip(gGT)", source)
        render = source[source.index("void RenderVSYNC(struct GameTracker* gGT)"):]
        self.assertIn("int drawOTagInProgress = gGT->bool_DrawOTag_InProgress;", render)
        self.assertIn("int vsyncTillFlip = sdata->vsyncTillFlip;", render)
        self.assertIn("int readyToFlip =", render)
        self.assertIn("if(readyToFlip)", render)

    def test_gasmoxian_render_diagnostics_do_not_clobber_cd_dma_or_flip_state(self):
        frame = (ROOT / "decompile/General/MAIN/MainFrame_RenderFrame.c").read_text(encoding="utf-8")
        main = (ROOT / "decompile/General/MAIN/MainMain.c").read_text(encoding="utf-8")
        vsync = (ROOT / "decompile/General/MAIN/MainDrawCb_Vsync.c").read_text(encoding="utf-8")
        dma = (ROOT / "include/gasmoxian_cd_dma.h").read_text(encoding="utf-8")

        self.assertIn("GASMOXIAN_CD_DMA_STAGING_POINTER (*(volatile unsigned int*)0x8000C3ECU)", dma)
        for source, macro_name in (
            (frame, "GASMOXIAN_CAPTURE_FRAME_CPU"),
            (main, "GASMOXIAN_CAPTURE_MAIN_CPU"),
        ):
            capture = source.split(f"#define {macro_name}(stage)", 1)[1].split("#else", 1)[0]
            self.assertNotIn("0x8000C3EC", capture)
            self.assertNotIn("0x8000C3D8", capture)
            self.assertNotIn("0x8000C3DC", capture)
            self.assertIn("0x8000C3C4", capture)

        self.assertIn("*(volatile u_int*)0x8000C3B0 = (u_int)gGT;", vsync)
        self.assertNotIn('move %0, $gp', vsync)
        self.assertIn("*(volatile u_int*)0x8000C3BC = (u_int)vSyncBetweenDrawSync;", frame)
        self.assertIn("*(volatile u_int*)0x8000C3C0 = (u_int)readyToBreak;", frame)
        self.assertNotIn("diagPollCounter", frame)

    def test_gasmoxian_ps1_howl_sector_chains_complete_asynchronously(self):
        source = (ROOT / "decompile/General/LOAD/LOAD_A27_HowlSectorChainStart.c").read_text(encoding="utf-8")
        self.assertIn("CdReadCallback(DECOMP_LOAD_HowlCallback);", source)
        self.assertIn("CdRead(numSector, ptrDestination, 0x80)", source)
        self.assertNotIn("CdReadSync(0, 0)", source.split("#else", 1)[0])
        end_source = (ROOT / "decompile/General/LOAD/LOAD_A28_HowlSectorChainEnd.c").read_text(encoding="utf-8")
        self.assertIn("CdReadSync(1, (u_char *)0x0)", end_source)
        self.assertIn("DECOMP_LOAD_HowlCallback(CdlComplete);", end_source)

    def test_startup_music_parser_and_cd_queue_are_serviced_by_the_frame_loop(self):
        source = (ROOT / "mods/Levels/PS1_TrackROM/src/LOAD_TenStages.c").read_text(encoding="utf-8")
        main = (ROOT / "decompile/General/MAIN/MainMain.c").read_text(encoding="utf-8")
        stage_six = source.split("case 6:", 1)[1].split("case 7:", 1)[0]
        queue_pump = main.split("DECOMP_CDSYS_XAPauseForce();", 1)[1].split("DECOMP_CDSYS_XAPauseAtEnd();", 1)[0]
        self.assertIn("DECOMP_Music_AsyncParseBanks();", stage_six)
        self.assertIn("if (iVar9 == 0)", stage_six)
        self.assertNotIn("parseAttempts", stage_six)
        self.assertNotIn("while (", stage_six)
        self.assertIn("sdata->mainGameState == 3 && sdata->XA_State != 0", main)
        self.assertIn("DECOMP_LOAD_NextQueuedFile();", queue_pump)

    def test_driver_mpk_queue_is_frame_pumped_before_howl_bank_loading(self):
        source = (ROOT / "mods/Levels/PS1_TrackROM/src/LOAD_TenStages.c").read_text(encoding="utf-8")
        stage_five = source.split("case 5:", 1)[1].split("case 6:", 1)[0]
        main = (ROOT / "decompile/General/MAIN/MainMain.c").read_text(encoding="utf-8")
        self.assertIn("DECOMP_LOAD_DriverMPK(bigfile, sdata->levelLOD, &DECOMP_LOAD_Callback_DriverModels);", source)
        self.assertNotIn("while (", stage_five)
        self.assertNotIn("driverLoadAttempts", stage_five)
        self.assertIn("DECOMP_Music_LoadBanks();", stage_five)
        self.assertIn("DECOMP_LOAD_NextQueuedFile();", main)

    def test_lev_swap_allocates_ptr_map_before_queueing_the_lev(self):
        source = (ROOT / "mods/Levels/PS1_TrackROM/src/LOAD_TenStages.c").read_text(encoding="utf-8")
        allocation_start = source.index("// LEV_SWAP cutscenes")
        allocation = source.index("DECOMP_MEMPACK_AllocMem(sdata->PatchMem_Size)", allocation_start)
        progress = source.index("sdata->load_inProgress = 1;", allocation_start)
        queue = source.index("DECOMP_LOAD_AppendQueue((int)bigfile, LT_RAW", progress)
        allocation_guard = source.index("if (sdata->PatchMem_Ptr == 0)", allocation_start)
        self.assertIn("if ((gGT->gameMode2 & LEV_SWAP) != 0)", source[allocation_start:progress])
        self.assertIn("sdata->PatchMem_Size = 0xC000;", source[allocation_start:progress])
        self.assertLess(allocation, progress)
        self.assertLess(allocation_guard, progress)
        self.assertLess(progress, queue)

    def test_gasmoxian_intro_range_skips_nonexistent_level_song(self):
        source = (ROOT / "decompile/General/HOWL/h109_Music_AsyncParseBanks.c").read_text(encoding="utf-8")
        self.assertIn('#include "../AltMods/Gasmoxian/custom_tracks.h"', source)
        self.assertIn("if (GASMOXIAN_IS_INTRO_LEVEL(level)) break;", source)
        self.assertLess(source.index("if (GASMOXIAN_IS_INTRO_LEVEL(level)) break;"), source.index("DECOMP_howl_LoadSong()"))
        custom_tracks = (ROOT / "decompile/General/AltMods/Gasmoxian/custom_tracks.h").read_text(encoding="utf-8")
        self.assertIn("((levelID) >= INTRO_RACE_TODAY) && ((levelID) <= INTRO_OXIDE)", custom_tracks)

    def test_gasmoxian_intro_skips_only_howl_parser_and_still_queues_lev(self):
        source = (ROOT / "mods/Levels/PS1_TrackROM/src/LOAD_TenStages.c").read_text(encoding="utf-8")
        stage_five = source.split("case 5:", 1)[1].split("case 6:", 1)[0]
        self.assertIn("if (GASMOXIAN_IS_INTRO_LEVEL(levelID))", stage_five)
        self.assertIn("DECOMP_Bank_DestroyAll();", stage_five)
        self.assertLess(stage_five.index("DECOMP_Bank_DestroyAll();"), stage_five.index("DECOMP_Music_LoadBanks();"))
        stage_six = source.split("case 6:", 1)[1].split("case 7:", 1)[0]
        self.assertIn("(!GASMOXIAN_IS_INTRO_LEVEL(levelID))", stage_six)
        self.assertIn("DECOMP_Music_AsyncParseBanks();", stage_six)
        self.assertLess(stage_six.index("(!GASMOXIAN_IS_INTRO_LEVEL(levelID))"), stage_six.index("DECOMP_Music_AsyncParseBanks();"))
        self.assertIn("DECOMP_LOAD_GetBigfileIndex", stage_six)
        self.assertIn("DECOMP_LOAD_AppendQueue((int)bigfile, LT_DRAM", stage_six)
        self.assertIn("DECOMP_LOAD_AppendQueue((int)bigfile, LT_RAW", stage_six)
        allocation = stage_six.split("// HighMem is reserved for PrimMem", 1)[1].split("#endif", 1)[0]
        self.assertIn("DECOMP_MEMPACK_SwapPacks(0);", allocation)
        self.assertIn("sdata->PatchMem_Size = 0xC000;", allocation)
        self.assertIn("DECOMP_MEMPACK_AllocMem(sdata->PatchMem_Size);", allocation)
        self.assertIn("DECOMP_MEMPACK_SwapPacks(gGT->activeMempackIndex);", allocation)
        self.assertNotIn("MEMPACK_GetFreeBytes", allocation)
        self.assertNotIn("MEMPACK_AllocHighMem", allocation)
        stage_zero = source.split("case 0:", 1)[1].split("case 1:", 1)[0]
        stage_seven = source.split("case 7:", 1)[1].split("case 8:", 1)[0]
        self.assertIn("sdata->ptrLEV_DuringLoading = 0;", stage_zero)
        self.assertIn("sdata->PatchMem_Ptr = 0;", stage_zero)
        self.assertIn("Never dereference a missing, stale or out-of-RAM LEV pointer.", stage_seven)
        self.assertLess(stage_seven.index("Never dereference a missing, stale or out-of-RAM LEV pointer."), stage_seven.index("gGT->level1 = lev;"))
        self.assertNotIn("while (", stage_six)
        self.assertNotIn("DECOMP_LOAD_NextQueuedFile();", stage_six)
        self.assertIn("if (sdata->queueLength == 0)", stage_six)

    def test_gasmoxian_lobby_finishes_without_retail_raceflag_transition(self):
        source = (ROOT / "mods/Levels/PS1_TrackROM/src/LOAD_TenStages.c").read_text(encoding="utf-8")
        stage_nine = source.split("case 9:", 1)[1].split("default:", 1)[0]
        lobby_branch = stage_nine.split("#endif", 1)[0]
        self.assertIn("if (gGT->levelID == GASMOXIAN_LOBBY_LEVEL_ID)", stage_nine)
        self.assertIn("ElimBG_Deactivate(gGT);", stage_nine)
        self.assertIn("gGT->renderFlags = gGT->renderFlags | 0xffffefff;", lobby_branch)
        self.assertNotIn("gGT->renderFlags = gGT->renderFlags & 0x1000 | 0x20;", lobby_branch)
        self.assertIn("return -2;", stage_nine)
        self.assertLess(stage_nine.index("return -2;"), stage_nine.index("RaceFlag_IsFullyOffScreen()"))

    def test_ps1_gasmoxian_loader_uses_ram_safe_jit_pool_initializer(self):
        loader = (ROOT / "mods/Levels/PS1_TrackROM/src/LOAD_TenStages.c").read_text(encoding="utf-8")
        jit_pools = (ROOT / "decompile/General/MAIN/MainInit_JitPoolsNew.c").read_text(encoding="utf-8")
        self.assertEqual(loader.count("DECOMP_MainInit_JitPoolsNew(gGT);"), 2)
        loader_without_rebuilt_calls = loader.replace("DECOMP_MainInit_JitPoolsNew(gGT);", "")
        self.assertNotIn("MainInit_JitPoolsNew(gGT);", loader_without_rebuilt_calls)
        self.assertIn("GASMOXIAN_JIT_POOLS_DIAG(0x71000001);", jit_pools)
        self.assertIn("GASMOXIAN_JIT_POOLS_DIAG(0x7100000A);", jit_pools)

    def test_gasmoxian_driver_spawn_uses_scratchpad_safe_decomp_teleport(self):
        hooks = (ROOT / "decompile/General/AltMods/Gasmoxian/hooks.c").read_text(encoding="utf-8")
        teleport = (ROOT / "decompile/General/Vehicle/VehBirth_TeleportSelf.c").read_text(encoding="utf-8")
        self.assertEqual(hooks.count("DECOMP_VehBirth_TeleportSelf(dr,3,0);"), 3)
        hooks_without_decomp_calls = hooks.replace("DECOMP_VehBirth_TeleportSelf(dr,3,0);", "")
        self.assertNotIn("VehBirth_TeleportSelf(dr,3,0);", hooks_without_decomp_calls)
        self.assertIn("struct ScratchpadStruct* sps = (struct ScratchpadStruct*)0x1f800108;", teleport)
        self.assertIn("if (level1 == NULL || level1->ptr_mesh_info == NULL)", teleport)
        self.assertLess(teleport.index("if (level1 == NULL || level1->ptr_mesh_info == NULL)"), teleport.index("COLL_SearchTree_FindQuadblock_Touching"))
        for marker in ("0x8000000A", "0x8000000B", "0x8000000C", "0x8000000D", "0x8000000E"):
            self.assertIn(marker, teleport)
        self.assertLess(teleport.index("0x8000000C"), teleport.index("COLL_SearchTree_FindQuadblock_Touching"))
        self.assertLess(teleport.index("COLL_SearchTree_FindQuadblock_Touching"), teleport.index("0x8000000D"))
        self.assertIn("if (gGT->levelID == LOBBY_LEVEL_ID)", teleport)
        self.assertIn("sps->boolDidTouchQuadblock = 0;", teleport)
        self.assertIn("sps->Union.QuadBlockColl.hitPos[1] = posBottom[1] - 0x80;", teleport)

    def test_gasmoxian_init_hook_diagnostics_split_thread_and_camera(self):
        hooks = (ROOT / "decompile/General/AltMods/Gasmoxian/hooks.c").read_text(encoding="utf-8")
        header = (ROOT / "decompile/General/AltMods/Gasmoxian/global.h").read_text(encoding="utf-8")
        thread = (ROOT / "decompile/General/AltMods/Gasmoxian/thread.c").read_text(encoding="utf-8")
        init_hook = hooks.split("void octr_initHook()", 1)[1].split("bool HasRaceEnded()", 1)[0]
        markers = ("0x22000001", "0x22000002", "0x22000003", "0x22000004", "0x22000005")
        for marker in markers:
            self.assertIn(marker, init_hook)
        self.assertIn("octr->initHookDiag", init_hook)
        self.assertIn("volatile unsigned int initHookDiag;", header)
        self.assertIn("offsetof(struct OnlineCTR, initHookDiag) == 0x168", header)
        self.assertLess(init_hook.index("0x22000001"), init_hook.index("DECOMP_PROC_BirthWithObject"))
        self.assertLess(init_hook.index("DECOMP_PROC_BirthWithObject"), init_hook.index("0x22000002"))
        self.assertLess(init_hook.index("0x22000002"), init_hook.index("DECOMP_CAM_StartOfRace"))
        self.assertLess(init_hook.index("DECOMP_CAM_StartOfRace"), init_hook.index("0x22000004"))
        self.assertIn("pauseThread != 0", init_hook)
        self.assertIn("GASMOXIAN_IS_CUSTOM_TRACK(gGT->levelID) && gGT->levelID != LOBBY_LEVEL_ID", init_hook)
        self.assertIn("octr->initHookDiag |= 0x10000000;", thread)

    def test_ps1_gasmoxian_lobby_skips_pc_only_skybox_layout(self):
        source = (ROOT / "decompile/General/AltMods/Gasmoxian/Gasmods.c").read_text(encoding="utf-8")
        skybox_guard = source.split("#if !defined(REBUILD_PS1)", 1)[1].split("#endif", 1)[0]
        self.assertIn("if(gt->levelID == LOBBY_LEVEL_ID)", skybox_guard)
        self.assertIn("CaptureSkybox(lev);", skybox_guard)
        self.assertIn("GreenSkybox(lev);", skybox_guard)

    def test_startup_force_pause_clears_xa_gate_for_duckstation_cd_reads(self):
        force_pause = (ROOT / "decompile/General/CDSYS/CDSYS_c18_XAPauseForce.c").read_text(encoding="utf-8")
        pause_at_end = (ROOT / "decompile/General/CDSYS/CDSYS_c19_XAPauseAtEnd.c").read_text(encoding="utf-8")
        main = (ROOT / "decompile/General/MAIN/MainMain.c").read_text(encoding="utf-8")
        self.assertIn("sdata->XA_State = 0;", force_pause)
        self.assertIn("sdata->XA_boolFinished = 0;", force_pause)
        self.assertIn("CdControl(CdlPause, 0, 0);", force_pause)
        self.assertIn("if(sdata->XA_boolFinished == 0) return;", pause_at_end)
        self.assertIn("sdata->mainGameState == 3 && sdata->XA_State != 0", main)
        self.assertLess(main.index("DECOMP_CDSYS_XAPauseForce();"), main.index("DECOMP_LOAD_NextQueuedFile();"))

    def test_lgp_track_extractor_uses_full_lolo_1p_variants_and_pinned_hashes(self):
        source = (ROOT / "mods/Levels/PS1_TrackROM/Download-LgpTracks.ps1").read_text(encoding="utf-8")
        self.assertIn("LoloRacingGP.xdelta", source)
        self.assertIn("https://www.mediafire.com/file/hm4lpcredjqwagn/LoloRacingGP.xdelta/file", source)
        self.assertIn("levels\\tracks\\island1\\1P\\data.lev", source)
        self.assertIn("levels\\tracks\\temple1\\1P\\data.lev", source)
        self.assertIn("A26B20D8A93518A2A32112B5B8120DCBE3AE19B97F4D29E94111402D5617448D", source)
        self.assertIn("F2F87BEDBF355DD307AE3CF4A01680DD17CEC8DADC50D0EBDBFF5A54465BD9FA", source)
        self.assertIn("Not specified by the creator", source)
        self.assertNotIn("download.project-saphi.com", source)

    def test_lgp_track_extractor_validates_embedded_ptr_maps_and_eight_spawns(self):
        source = (ROOT / "mods/Levels/PS1_TrackROM/Download-LgpTracks.ps1").read_text(encoding="utf-8")
        self.assertIn("function Assert-LgpLevStructure", source)
        self.assertIn("$levelWord -band 0x80000000", source)
        self.assertIn("$pointerMapOffset = 4 + $levelDataSize", source)
        self.assertIn("$pointerMapBytes % 4", source)
        self.assertIn("$spawnOffset = 4 + 0x6C", source)
        self.assertIn("$spawnIndex -lt 8", source)
        self.assertIn("Assert-LgpLevStructure $cachedAsset $asset.Name", source)

    def test_launcher_build_requires_ci_hash_manifest_and_bigfile_parity(self):
        source = (ROOT / "launcher/Build-GasmoxianBackup.ps1").read_text(encoding="utf-8")
        self.assertIn("$moduleBaseAddress = [Convert]::ToInt64('80700000', 16)", source)
        self.assertIn("$moduleReservedEndAddress = [Convert]::ToInt64('807A0000', 16)", source)
        self.assertIn("$primEnd = $moduleReservedEndAddress + (2 * 0x1E000)", source)
        self.assertIn("$buildInfo.schema_version -ne 2", source)
        self.assertIn("$sectionManifest", source)
        self.assertIn("$hostManifest", source)
        self.assertIn("GASMODSC.bin", source)
        self.assertIn("608", source)
        self.assertIn("612", source)
        self.assertIn("rebuiltOverlayEntries = @(230, 232)", source)
        self.assertIn("originalBigfileEntriesPreserved = 606", source)
        self.assertIn("$rebuiltDiscDirectory = Join-Path $buildDirectory 'ctr-u_rebuild_PS1'", source)
        self.assertIn("@('SYSTEM.CNF', 'SCUS_944.26', 'GASMODSC.BIN', 'BIGFILE.BIG')", source)
        self.assertIn("$stagedOverlay = Join-Path", source)
        self.assertIn("Get-FileHash -LiteralPath $stagedOverlay", source)
        self.assertIn("$baseOverlayHash -eq $finalOverlayHash", source)
        self.assertIn("el parche MIPS no llegó al BIGFILE", source)
        self.assertIn("$script:CacheRoot = Split-Path -Parent $script:AppRoot", source)
        self.assertIn("file_{0:D4}.bin", source)
        self.assertIn("$finalUsesGenericNames", source)
        self.assertIn("$baseEntries[$index] -ne $stagedBigfileList[$index]", source)
        self.assertIn("El BIGFILE reconstruido usa un formato de nombres de extracción inesperado.", source)
        self.assertIn("$expectedFinalName", source)
        self.assertIn("CTR-Gasmoxian-LGP.bin.new", source)
        self.assertIn("CTR-Gasmoxian-LGP-*.bin", source)
        ensure_python = source.split("function Ensure-Python", 1)[1].split("function Ensure-Pydumpsxiso", 1)[0]
        self.assertNotIn("pymkpsxiso", ensure_python)
        self.assertIn("import cv2, PIL, pydumpsxiso, pyxdelta", ensure_python)
        self.assertIn("function Ensure-Pydumpsxiso", source)
        self.assertIn("pip download", source)
        self.assertIn("pydumpsxiso extension and its runtime DLL", source)
        self.assertIn('name.lower().endswith(".dll")', source)
        self.assertIn('name.lower().endswith(".pyd")', source)
        self.assertIn("source.Replace('import pymkpsxiso', 'import subprocess')", source)
        self.assertIn("$buildInfo.module_memory", source)
        self.assertIn("module_bss_and_padding_size", source)

    def test_ci_measures_linked_module_memory_including_bss(self):
        workflow = (ROOT / ".github/workflows/build-gasmoxian-local-host.yml").read_text(encoding="utf-8")
        self.assertIn("mipsel-linux-gnu-nm -n debug/mod.elf", workflow)
        self.assertIn('"__mod_end"', workflow)
        self.assertIn("module-memory.json", workflow)
        self.assertIn("module_memory_size", workflow)
        self.assertIn("module_linked_memory_size", workflow)
        self.assertIn("module_reserved_end", workflow)
        self.assertIn("module_bss_and_padding_size", workflow)
        self.assertIn("module_file_overhang_size", workflow)
        self.assertIn('if [ "$module_file_size" -gt "$module_linked_memory_size" ]; then', workflow)
        self.assertIn('module_file_overhang_size=$((module_file_size - module_linked_memory_size))', workflow)
        self.assertIn("$moduleBaseAddress = [Convert]::ToInt64('80700000', 16)", workflow)
        self.assertIn("$moduleReservedEndAddress = [Convert]::ToInt64('807A0000', 16)", workflow)
        self.assertIn("$expectedModuleSize = [Math]::Max($moduleLinkedSize, $moduleFileSize)", workflow)
        self.assertIn("$moduleReservedEnd -ne ($moduleBaseAddress + $moduleMemorySize)", workflow)

    def test_local_host_session_stops_orphaned_emulator_and_records_process_paths(self):
        start = (ROOT / "mods/Windows/Gasmoxian/Network_PC/Start-LocalHost.ps1").read_text(encoding="utf-8")
        stop = (ROOT / "mods/Windows/Gasmoxian/Network_PC/Stop-LocalHost.ps1").read_text(encoding="utf-8")
        self.assertIn("serverPid", start)
        self.assertIn("clientPid", start)
        self.assertIn("duckStationPid", start)
        self.assertIn("hostPid", start)
        self.assertIn("local-server.stop", start)
        self.assertIn("Save-SessionState", start)
        self.assertIn("while ($true)", start)
        self.assertIn("$closeDuckStation = $true", start)
        self.assertNotIn("Wait-Process -Id $clientProcess.Id", start)
        self.assertIn("[switch]$CloseDuckStation", stop)
        self.assertIn("local-server.stop", stop)
        self.assertIn("hostScriptPath", stop)
        self.assertIn("Get-CimInstance Win32_Process", stop)
        self.assertIn("ExecutablePath", stop)

    def test_launcher_only_accepts_verified_build_and_stop_button_closes_session(self):
        source = (ROOT / "launcher/GasmoxianLauncher.ps1").read_text(encoding="utf-8")
        self.assertIn("$moduleBaseAddress = [Convert]::ToInt64('80700000', 16)", source)
        self.assertIn("$moduleReservedEndAddress = [Convert]::ToInt64('807A0000', 16)", source)
        self.assertIn("$moduleReservedEnd -ne ($moduleBaseAddress + $result.moduleSize)", source)
        self.assertIn("function Get-VerifiedBuildResult", source)
        self.assertIn("originalBigfileEntriesPreserved", source)
        self.assertIn("$result.moduleMemory", source)
        self.assertIn("$result.moduleFileOverhangSize", source)
        self.assertIn("module_reserved_end", source)
        self.assertIn("lgpPatchSha256", source)
        self.assertIn("-CloseDuckStation", source)
