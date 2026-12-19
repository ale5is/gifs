import json
import unittest
import re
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
        set_level = source.index("gGT->level1 = lev;", stage)
        guard = source.index("#ifdef USE_GASMOXIAN", set_level)
        init = source.index("Load_Gasmox(gGT, lev);", guard)
        self.assertLess(set_level, guard)
        self.assertLess(guard, init)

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

    def test_prim_memory_matches_reference_stage_zero_reservation(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        memory_setup = source.index("// Reserve the two 20 KiB primitive buffers below the module")
        self.assertIn("sdata->mempack[0].lastFreeByte - 0xA000 - (0x2200 * 2)", source[memory_setup:])
        self.assertIn("DECOMP_MainInit_PrimMem(gGT, 0xA000);", source[memory_setup:])
        memory_block = source[memory_setup:source.index("case 1:", memory_setup)]
        self.assertNotIn("void* pvVar1 = 0x80600000", memory_block)
        self.assertNotIn("i*0x100000", memory_block)

    def test_jit_pools_are_not_initialized_before_level_load(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        stage_zero = source[source.index("case 0:"):source.index("case 1:")]
        self.assertNotIn("MainInit_JitPoolsNew(gGT);", stage_zero)
        stage_seven = source[source.index("case 7:"):source.index("case 8:")]
        self.assertIn("MainInit_JitPoolsNew(gGT);", stage_seven)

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
        self.assertIn("GASMOX_LOAD_AppendQueue(bigfile, LT_DRAM, 608 + customTrackOffset,", stage_six)
        self.assertIn("&DECOMP_LOAD_Callback_LEV", stage_six)
        self.assertNotIn("iVar9 = Music_AsyncParseBanks();", stage_six)
        self.assertNotIn("\t\t\t\t\tLOAD_AppendQueue(", stage_six)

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
        self.assertNotIn("Oxide_HookAppendLoadingQueue", helper)

    def test_custom_tracks_use_appended_bigfile_entries_not_retail_overlay_slots(self):
        source = CUSTOM_LOADER.read_text(encoding="utf-8")
        self.assertIn("GASMOX_LOAD_AppendQueue(bigfile, LT_VRAM, 609 + customTrackOffset", source)
        self.assertIn("GASMOX_LOAD_AppendQueue(bigfile, LT_DRAM, 608 + customTrackOffset", source)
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

    def test_gasmoxian_ps1_reads_are_chunked_and_completed_without_blocking(self):
        source = (ROOT / "decompile/General/LOAD/LOAD_A22_ReadFile.c").read_text(encoding="utf-8")
        self.assertIn("#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)", source)
        self.assertIn("pcVar4 = (CdlCB)&DECOMP_LOAD_ReadFileASyncCallback;", source)
        self.assertIn("if ((callback != 0) && (sectorsToRead > 0x40)) sectorsToRead = 0x40;", source)
        self.assertIn("CdReadCallback(pcVar4);", source)
        self.assertIn("uVar2 = CdRead(sectorsToRead,buf,0x80);", source)
        self.assertNotIn("DECOMP_LOAD_ReadFileASyncCallback(CdlComplete);", source)

    def test_gasmoxian_ps1_howl_sector_chains_complete_asynchronously(self):
        source = (ROOT / "decompile/General/LOAD/LOAD_A27_HowlSectorChainStart.c").read_text(encoding="utf-8")
        self.assertIn("CdReadCallback(DECOMP_LOAD_HowlCallback);", source)
        self.assertIn("CdRead(numSector, ptrDestination, 0x80)", source)
        self.assertNotIn("CdReadSync(0, 0)", source.split("#else", 1)[0])
        end_source = (ROOT / "decompile/General/LOAD/LOAD_A28_HowlSectorChainEnd.c").read_text(encoding="utf-8")
        self.assertIn("CdReadSync(1, (u_char *)0x0)", end_source)
        self.assertIn("DECOMP_LOAD_HowlCallback(CdlComplete);", end_source)

    def test_startup_music_wait_services_the_shared_cd_queue(self):
        source = (ROOT / "mods/Levels/PS1_TrackROM/src/LOAD_TenStages.c").read_text(encoding="utf-8")
        parse_loop = source.split("parseAttempts = 0;", 1)[1].split("while (parseAttempts < 600)", 1)[0]
        self.assertIn("DECOMP_Music_AsyncParseBanks()", parse_loop)
        self.assertIn("DECOMP_LOAD_NextQueuedFile();", parse_loop)
        self.assertIn("DECOMP_CDSYS_XAPauseForce();", parse_loop)
        self.assertNotIn("DECOMP_CDSYS_XAPauseAtEnd();", parse_loop)
        self.assertLess(parse_loop.index("DECOMP_LOAD_NextQueuedFile();"), parse_loop.index("VSync(0);"))

    def test_driver_mpk_queue_is_drained_before_howl_bank_loading(self):
        source = (ROOT / "mods/Levels/PS1_TrackROM/src/LOAD_TenStages.c").read_text(encoding="utf-8")
        stage_five = source.split("case 5:", 1)[1].split("case 6:", 1)[0]
        self.assertIn("while ((sdata->load_inProgress != 0) && (driverLoadAttempts < 600))", stage_five)
        self.assertIn("DECOMP_LOAD_NextQueuedFile();", stage_five)
        self.assertIn("DECOMP_CDSYS_XAPauseForce();", stage_five)
        self.assertNotIn("DECOMP_CDSYS_XAPauseAtEnd();", stage_five)
        self.assertIn("if (sdata->load_inProgress != 0)", stage_five)
        self.assertLess(stage_five.index("DECOMP_LOAD_NextQueuedFile();"), stage_five.index("DECOMP_Music_LoadBanks();"))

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
        self.assertIn("sdata->ptrLEV_DuringLoading == 0", stage_six)
        queue_if = stage_six.index("if (sdata->queueLength != 0 || sdata->load_inProgress != 0)")
        queue_open = stage_six.index("{", queue_if)
        depth = 1
        queue_end = queue_open
        for queue_end in range(queue_open + 1, len(stage_six)):
            if stage_six[queue_end] == "{":
                depth += 1
            elif stage_six[queue_end] == "}":
                depth -= 1
                if depth == 0:
                    break
        ptr_guard = stage_six.index("if (sdata->queueLength != 0 || sdata->load_inProgress != 0 || sdata->ptrLEV_DuringLoading == 0)")
        self.assertGreater(ptr_guard, queue_end, "The null-LEV guard must run even when queue setup did not append anything.")
        self.assertNotIn("return loadingStage + 1;", stage_six)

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

    def test_ps1_gasmoxian_lobby_skips_pc_only_skybox_layout(self):
        source = (ROOT / "decompile/General/AltMods/Gasmoxian/Gasmods.c").read_text(encoding="utf-8")
        skybox_guard = source.split("#if !defined(REBUILD_PS1)", 1)[1].split("#endif", 1)[0]
        self.assertIn("if(gt->levelID == LOBBY_LEVEL_ID)", skybox_guard)
        self.assertIn("CaptureSkybox(lev);", skybox_guard)
        self.assertIn("GreenSkybox(lev);", skybox_guard)

    def test_startup_force_pause_clears_xa_gate_for_duckstation_cd_reads(self):
        force_pause = (ROOT / "decompile/General/CDSYS/CDSYS_c18_XAPauseForce.c").read_text(encoding="utf-8")
        pause_at_end = (ROOT / "decompile/General/CDSYS/CDSYS_c19_XAPauseAtEnd.c").read_text(encoding="utf-8")
        self.assertIn("sdata->XA_State = 0;", force_pause)
        self.assertIn("sdata->XA_boolFinished = 0;", force_pause)
        self.assertIn("CdControl(CdlPause, 0, 0);", force_pause)
        self.assertIn("if(sdata->XA_boolFinished == 0) return;", pause_at_end)


if __name__ == "__main__":
    unittest.main()
