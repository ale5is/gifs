#ifndef REBUILD_PS1
#define REBUILD_PS1
#endif
#include <common.h>
#include "../../../../decompile/General/AltMods/Gasmoxian/custom_tracks.h"

// Temporary boot diagnostic in the reserved tail of the 0x400-byte OnlineCTR
// shared-memory block. global.h asserts the structure ends before this word.
#define GASMOXIAN_LOAD_DIAG(value) (*(volatile u_int*)0x8000C3F0 = (u_int)(value))
#define GASMOXIAN_STAGE7_DIAG(value) (*(volatile u_int*)0x8000C3FC = (u_int)(value))

#ifdef REBUILD_PS1
void DECOMP_LOAD_NextQueuedFile();
#endif

void LOAD_Callback_LEV_Adv(struct LoadQueueSlot * lqs);
void MM_JumpTo_Title_FirstTime();
void MM_JumpTo_Characters();
void MM_JumpTo_TrackSelect();
void MM_JumpTo_BattleSetup();
void CS_Garage_Init();
void MM_JumpTo_Scrapbook();

void CseqMusic_StopAll();
void MEMPACK_NewPack_StartEnd(void* start, int size);
u_int RaceFlag_IsFullyOffScreen();
void RaceFlag_BeginTransition(int param_1);

// Custom-track loads must not enter Oxide's podium queue hook. That hook is
// unrelated to LGP tracks and its overlay dependency can stall stage six.
static void GASMOX_LOAD_AppendQueue(struct BigHeader* bigfile, int type, int fileIndex, void* destinationPtr, void* callback)
{
	struct LoadQueueSlot* lqs;

#ifdef USE_BIGQUEUE
	if (sdata->queueLength >= 8) return;
#endif

	lqs = &sdata->queueSlots[sdata->queueLength];
	lqs->ptrBigfileCdPos = bigfile;
	lqs->flags = 0;
	lqs->type = type;
	lqs->subfileIndex = fileIndex;
	lqs->ptrDestination = destinationPtr;
	lqs->size = 0;
	lqs->callback.funcPtr = callback;
	sdata->queueLength++;
}

// LOAD_TenStages
// loadingStage is loading stage
// bigfile is the Pointer to "cd position of bigfile"
int DECOMP_LOAD_TenStages(struct GameTracker* gGT, int loadingStage, struct BigHeader* bigfile)
{
	u_char numPlyrNextGame;
	short sVar4;
	int iVar5;
	u_int uVar6;
	CdlCB pcVar7;
	u_int* puVar8;
	int iVar9;
	struct Level* lev;
	u_int gameMode1; //-- redundant
	u_char modelFirst;
	int iVar12;
	char *levelNamePtr;
	u_char* moremoredata; //-- redundant
	int *piVar15;
	u_int uVar16;
	u_int uVar17;
	int vramSize;
	int boolDefault1P;
	int levelID;
	int ovrRegion1;
	int ovrRegion3;
	struct Model* m;

	// pointer to LEV
	iVar9 = sdata->ptrLEV_DuringLoading;

// only for battle maps in Time Trial mode
#if 0
	if((sdata->gGT->gameMode1 & TIME_TRIAL) != 0)
	{
		sdata->gGT->gameMode1 &= ~(TIME_TRIAL);
		//sdata->gGT->gameMode1 |= ARCADE_MODE;
	}
#endif

	// if game is loading
	if (sdata->load_inProgress != 0)
	{
		return loadingStage;
	}
	
	levelID = gGT->levelID;
	GASMOXIAN_LOAD_DIAG(0x10000000 | (levelID & 0xFFFF));

	switch(loadingStage)
	{
		case 0:
		{

#ifndef REBUILD_PS1
				// if level is not AdvGarage or Naughty Dog Box Scene
				if ((levelID != ADVENTURE_CHARACTER_SELECT) && (levelID != NAUGHTY_DOG_CRATE))
				{
					Cutscene_VolumeBackup();
				}
#endif

				DECOMP_CDSYS_XAPauseRequest();

			// if first boot (SCEA + Copyright + ND Box)
			if (sdata->boolFirstBoot != 0)
			{
				sdata->boolFirstBoot = 0;

#if !defined(REBUILD_PC) && !defined(USE_GASMOXIAN)
					// Load Intro TIM for Copyright Page from VRAM file
					LOAD_VramFile(bigfile, 0x1fe, 0, &vramSize, 0xffffffff);
					MainInit_VRAMDisplay();
#endif

				gGT->db[0].drawEnv.isbg = 0;
				gGT->db[1].drawEnv.isbg = 0;
			}
			
			// if not first boot (dont do this for ND Box)
			else
			{
				// change active allocation system to #1
				// used for whole game (except adventure arena)
					DECOMP_MEMPACK_SwapPacks(0);

				// erase all memory loaded after first boot
					DECOMP_MEMPACK_PopToState(sdata->bookmarkID);
			}

			// pop back here for every load, after first load,
			// this permanently reserves LNG, bigfile header, etc
				sdata->bookmarkID = DECOMP_MEMPACK_PushState();

			// Turn off HUD
			gGT->hudFlags &= 0xfe;
			gGT->hudFlags &= 0xf7;

			// disable all rendering except loading screen
			gGT->renderFlags &= 0x1000;

			gGT->level1 = 0;
			gGT->level2 = 0;

			DrawSync(0);

			// no overlay transition
			gGT->overlayTransition = 0;

			// disable certain game mode flags
			gGT->gameMode1 &= ~(GAME_CUTSCENE | END_OF_RACE | ADVENTURE_ARENA | MAIN_MENU);
			gGT->gameMode2 &= ~(LEV_SWAP | CREDITS | DISABLE_LEV_INSTANCE);

			gGT->visMem1 = 0;
			gGT->visMem2 = 0;
			
			boolDefault1P = 1;
			
			if(levelID >= SCRAPBOOK)
			{
				// both in main menu, and after credits,
				// checked and confirmed in retail version
				gGT->gameMode1 |= MAIN_MENU;
			}
			
			// credits
			else if(levelID >= CREDITS_CRASH)
			{
				// enable cutscene flag
				gGT->gameMode1 |= GAME_CUTSCENE;
			
				// lev swap (&20) and credits (&80)
				gGT->gameMode2 |= (LEV_SWAP | CREDITS);
			}
				
			// If you're in Naughty Dog Box Scene,
			// Oxide Any% ending
			// Oxide 101% ending
			else if(levelID >= NAUGHTY_DOG_CRATE)
			{
				// Enable cutscene flag
				gGT->gameMode1 |= GAME_CUTSCENE;
			}

			// main menu or garage
			else if(levelID >= MAIN_MENU_LEVEL)
			{
				// enable flag that shows you are in main menu
				gGT->gameMode1 |= MAIN_MENU;

				if(levelID == ADVENTURE_CHARACTER_SELECT)
				{
					// Enter Adventure Character Selection
					sdata->mainMenuState = 4;
				}
				
				else
				{
					// get NextGame from the game you exited
					gGT->numPlyrNextGame = gGT->numPlyrCurrGame;
					gGT->numPlyrCurrGame = 4;
					boolDefault1P = 0;
				}
			}

			// intro cutscenes
			else if(levelID >= INTRO_RACE_TODAY)
			{
				// Enable cutscene flag
				gGT->gameMode1 |= GAME_CUTSCENE;

				// lev swap will be needed
				gGT->gameMode2 |= LEV_SWAP;
			}

#ifndef USE_GASMOXIAN
				// if you are loading into adventure map:
				// any of the hubs: "hub1", "hub2", etc
				else if(levelID >= GEM_STONE_VALLEY)
				{
					// Change mode to Adventure Arena
					gGT->gameMode1 |= ADVENTURE_ARENA;

					// lev swap will be needed
					gGT->gameMode2 |= LEV_SWAP;
				}
#endif
			
			// driving track
			else
			{
				// get CurrGame from main menu's NextGame
				gGT->numPlyrCurrGame = gGT->numPlyrNextGame;
				boolDefault1P = 0;
			}
			
			if(boolDefault1P != 0)
			{
				gGT->numPlyrCurrGame = 1;
				gGT->numPlyrNextGame = 1;
			}

			// Enable HUD Instances
			gGT->hudFlags |= 2;

			gGT->Debug_ToggleNormalSpawn = 1;

			// default
			sdata->levelLOD = gGT->numPlyrCurrGame;
			
			// main menu or adv garage
			if((gGT->gameMode1 & MAIN_MENU) != 0)
			{
				sdata->levelLOD = 1;
			}
			
#ifndef USE_GASMOXIAN
				// if relic, or time trial
				if((gGT->gameMode1 & (TIME_TRIAL | RELIC_RACE)) != 0)
				{
					sdata->levelLOD = 8;
				}
#else
				// Gasmoxian custom Time Trial tracks use the standard LOD.
				if((gGT->gameMode1 & RELIC_RACE) != 0)
				{
					sdata->levelLOD = 8;
				}
#endif
			
					// Reserve the two 20 KiB primitive buffers below the module
					// boundary, leaving the same 0x4400 HighMem gap as the reference.
				DECOMP_MainInit_OTMem(gGT);
#ifndef REBUILD_PC
				int backup = sdata->mempack[0].firstFreeByte;
				sdata->mempack[0].firstFreeByte =
						(int)sdata->mempack[0].lastFreeByte - 0xA000 - (0x2200 * 2);
					DECOMP_MainInit_PrimMem(gGT, 0xA000);
				sdata->mempack[0].firstFreeByte = backup;
#else
					DECOMP_MainInit_PrimMem(gGT, 0xA000);
#endif

				// JIT pools are initialized after the LEV is loaded (stage 7).
				// The reference loader deliberately does not initialize them here.
			break;
		}
		case 1:
		{
			// if XA has not paused since CDSYS_XAPauseRequest in stage #0,
			// then quit the function and try again next frame
			if (sdata->XA_State == 4) return loadingStage;

			// dont load end-of-race in these modes:
			//	credits, lev swap, cutscene, main menu
			if ((gGT->gameMode2 & (LEV_SWAP | CREDITS)) != 0) break;
			if ((gGT->gameMode1 & (GAME_CUTSCENE | MAIN_MENU)) != 0) break;

			// === pick overlay to load ===
			
			// 221 - Crystal Challenge
			if ((gGT->gameMode1 & CRYSTAL_CHALLENGE) != 0) 	
				ovrRegion1 = 0;

			// 223 - Relic Race
			else if ((gGT->gameMode1 & RELIC_RACE) != 0) 
				ovrRegion1 = 2;
			
			// 224 - Time Trial
			else if ((gGT->gameMode1 & TIME_TRIAL) != 0)
				ovrRegion1 = 3;
			
			// 222 - Arcade/Trophy/Boss/C-T-R token
			// if arcade, or adv that isn't listed above
			else if ((gGT->gameMode1 & (ARCADE_MODE | ADVENTURE_MODE)) != 0)
				ovrRegion1 = 1;
			
			// default VS/Battle overlay if no mode found
			else 
				ovrRegion1 = 4;
		
			LOAD_OvrEndRace(ovrRegion1);
			break;
		}
		case 2:
		{
				DECOMP_LOAD_OvrLOD(gGT->numPlyrCurrGame);
			break;
		}	
		case 3:
		{
				#ifdef USE_GASMOXIAN
				// The Gasmoxian lobby uses the planet/thread overlay, not the
				// Adventure Hub overlay selected by its numeric level ID.
				if(gGT->levelID == GASMOXIAN_LOBBY_LEVEL_ID)
					ovrRegion3 = 3;
				else
				#endif
			// main menu + scrapbook, 230
			if (
					(levelID != ADVENTURE_CHARACTER_SELECT) &&
					((gGT->gameMode1 & MAIN_MENU) != 0)
				)
			{
				ovrRegion3 = 0;
			}
			
			// race threads, 231
			else if (levelID <= LAB_BASEMENT)
			{
				ovrRegion3 = 1;
			}
			
			// advHub, 232
			else if (
						(levelID <= CITADEL_CITY) &&
						(gGT->podiumRewardID == 0)
				)
			{
				ovrRegion3 = 2;
			}
			
			// Cutscene, Credits, ND, Garage, Podium
			else
			{
				ovrRegion3 = 3;
			}
			
				DECOMP_LOAD_OvrThreads(ovrRegion3);
			break;
		}
		case 4:
		{
			// if level is not AdvGarage or Naughty Dog Box Scene
			if ((levelID != ADVENTURE_CHARACTER_SELECT) && (levelID != NAUGHTY_DOG_CRATE))
			{
					DECOMP_Music_Restart();
			}

			// If in main menu (character selection, track selection, any part of it)
			if ((gGT->gameMode1 & MAIN_MENU) != 0)
			{
				// all these are 230, except for adv garage in 233
				switch(sdata->mainMenuState)
				{
					case 0:	MM_JumpTo_Title_FirstTime();	break;
					case 1:	MM_JumpTo_Characters();			break;
					case 2:	MM_JumpTo_TrackSelect();		break;
					case 3:	MM_JumpTo_BattleSetup();		break; 
					case 4:	CS_Garage_Init();				break;
					case 5:	MM_JumpTo_Scrapbook();			break;
				}
			}
			
			sdata->ptrMPK = 0;
			sdata->load_inProgress = 1;
			
			data.driverModel_lowLOD[0] = 0;
			data.driverModel_lowLOD[1] = 0;
			data.driverModel_lowLOD[2] = 0;
			
				DECOMP_LOAD_DriverMPK(bigfile, sdata->levelLOD, &DECOMP_LOAD_Callback_DriverModels);
			break;
		}
		case 5:
		{
				#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
				// StateZero can enter this loader before the normal frame loop
				// services NextQueuedFile. DriverMPK is larger than one 64-sector
				// CD chunk, so finish its pending callback before stage 5 starts
				// HOWL bank reads on the same CD drive.
				int driverLoadAttempts = 0;
				while ((sdata->load_inProgress != 0) && (driverLoadAttempts < 600))
				{
					// DuckStation may not deliver the SPU XA-finished IRQ. Waiting
					// for XAPauseAtEnd can leave XA_State nonzero and block CdRead.
					DECOMP_CDSYS_XAPauseForce();
					DECOMP_LOAD_NextQueuedFile();
					VSync(0);
					driverLoadAttempts++;
				}
				if (sdata->load_inProgress != 0)
				{
					return loadingStage;
				}
				#endif

			sdata->PLYROBJECTLIST = (unsigned int)sdata->ptrMPK + 4;
			if (sdata->ptrMPK == 0) sdata->PLYROBJECTLIST = 0;
			
			// clear and reset
				DECOMP_LibraryOfModels_Clear(gGT);
				DECOMP_LOAD_GlobalModelPtrs_MPK();

			// clear and reset
				DECOMP_DecalGlobal_Clear(gGT);

			if ((sdata->ptrMPK == 0) || (*(int*)sdata->ptrMPK == 0))
			{
				gGT->mpkIcons = 0;
			}
			else 
			{
					DECOMP_DecalGlobal_Store(gGT, *(int*)sdata->ptrMPK);
				gGT->mpkIcons = *(int*)sdata->ptrMPK;
			}

			// if level is not AdvGarage or Naughty Dog Box Scene
			if ((levelID != ADVENTURE_CHARACTER_SELECT) && (levelID != NAUGHTY_DOG_CRATE))
			{
					DECOMP_Music_Stop();
					DECOMP_CseqMusic_StopAll();
						if (GASMOXIAN_IS_INTRO_LEVEL(levelID))
					{
						// Gasmoxian boot skips retail intro music banks. Leave these
						// scenes silent instead of starting a HOWL load that can stall.
					DECOMP_Bank_DestroyAll();
					}
					else
					{
						DECOMP_Music_LoadBanks();
					}
			}
			
			break;
		}
		case 6:
		{
			int parseAttempts;
			int queueAttempts;
			parseAttempts = 0;
			queueAttempts = 0;
			GASMOXIAN_LOAD_DIAG(0x20000000 | (levelID & 0xFFFF));
					// Gasmoxian boot skips the retail HOWL parser for intro IDs. It
					// still passes through model setup and the LEV/VRM/PTR queue below.
				if (
						(!GASMOXIAN_IS_INTRO_LEVEL(levelID)) &&
					(levelID != ADVENTURE_CHARACTER_SELECT) &&
					(levelID != NAUGHTY_DOG_CRATE)
				)
			{
					GASMOXIAN_LOAD_DIAG(0x21000000 | (levelID & 0xFFFF));
						#ifdef REBUILD_PS1
						// Startup can enter this loader from a one-shot init path.
						// Pump the asynchronous HOWL state machine here, yielding to
						// VBlank so CD callbacks and SPU DMA can finish even when the
						// outer frame loop has not started yet.
						do
						{
							iVar9 = DECOMP_Music_AsyncParseBanks();
							if (iVar9 != 0) break;
							// This loop temporarily owns the main thread, so service the
							// shared CD queue here as MainMain normally would each frame.
							// Without this, a read larger than 64 sectors stalls at
							// queueReady==2 while HOWL waits for the same CD drive.
							// Stop startup XA immediately so the shared CD data queue can
							// finish even when the emulator never signals XA completion.
							DECOMP_CDSYS_XAPauseForce();
							DECOMP_LOAD_NextQueuedFile();
							VSync(0);
							parseAttempts++;
						} while (parseAttempts < 600);
						#else
						iVar9 = DECOMP_Music_AsyncParseBanks();
						#endif

				if (iVar9 == 0)
				{
					// quit and restart stage 6 next frame
					return loadingStage;
				}

#ifndef REBUILD_PS1
					Cutscene_VolumeRestore();
#endif
			}
				GASMOXIAN_LOAD_DIAG(0x22000000 | (levelID & 0xFFFF));

			// == banks are done parsing ===
			
			// loop through models
			piVar15 = &data.driverModel_lowLOD[0];
			for (iVar9 = 0; iVar9 < 3; iVar9++, piVar15++)
			{
				// increment pointer by 4,
				// change pointer to file (starting at pointer map)
				// into a pointer to the model itself
				if (*piVar15 != 0) *piVar15 += 4;
			};

			// for a test rom, dont do this,
			// just load it somewhere in 8mb
			#if 0

			// If the world you're in is made of multiple LEV files
			if ((gGT->gameMode2 & LEV_SWAP) != 0)
			{
				// Cutscene Packs
				iVar9 = 0x6b000;
				iVar12 = 0x40000;

				// If you're in Adventure Arena
				if ((gGT->gameMode1 & ADVENTURE_ARENA) != 0)
				{
					// Adv Arena Packs
					iVar9 = 0x68800;
					iVar12 = 0x68800;
				}

				// Allocate room for LEV swapping
				iVar5 = MEMPACK_AllocMem(iVar9 + iVar12); // "HUB ALLOC"
				sdata->ptrHubAlloc = iVar5;

				// Change active allocation system to #2
				// pack = [hubAlloc, hubAlloc+size1]
				MEMPACK_SwapPacks(1);
				MEMPACK_NewPack_StartEnd(iVar5, iVar9);

				// Change active allocation system to #3
				// pack = [hubAlloc+size1, hubAlloc+size1+size2]
				MEMPACK_SwapPacks(2);
				MEMPACK_NewPack_StartEnd(iVar5 + iVar9, iVar12);

				// Intro cutscene with oxide spaceship and all racers
				if ((gGT->gameMode1 & ADVENTURE_ARENA) == 0)
				{
					// Always start with pool 1
					sVar4 = 1;
				}

				// If you're in Adventure Arena
				else
				{
					// Get 1 or 2, depending on map
					sVar4 = LOAD_GetAdvPackIndex();

					// Then swap:
					// Turn 1 into 2
					// Turn 2 into 1
					sVar4 = 3 - sVar4;
				}

				// keep track of subpack levels
				gGT->activeMempackIndex = sVar4;
				gGT->levID_in_each_mempack[sVar4] = gGT->levelID;
				gGT->levID_in_each_mempack[3 - sVar4] = 0xffff;

				// the rest of memory will load pointer maps,
				// loaded at HighMem in main pack, end of RAM,
				// so the pointer maps dont bloat subpacks
				MEMPACK_SwapPacks(0);
				sdata->PatchMem_Size = MEMPACK_GetFreeBytes();
				sdata->PatchMem_Ptr = MEMPACK_AllocHighMem(sdata->PatchMem_Size); //, "Patch Table Memory");

				// make all futuere allocations in subpacks
				MEMPACK_SwapPacks(gGT->activeMempackIndex);
			}
			
			#endif

			#ifdef REBUILD_PS1
				GASMOXIAN_LOAD_DIAG(0x30000000 | (gGT->gameMode2 & 0x00FFFFFF));
				// LEV_SWAP cutscenes (including the Gasmoxian lobby at level 38)
				// still need the retail PTR relocation table. Match the rebuilt
				// LOAD_A45_TenStages allocator: reserve 0xC000 from low memory;
				// HighMem is reserved for PrimMem and must not be consumed here.
			if ((gGT->gameMode2 & LEV_SWAP) != 0)
			{
					DECOMP_MEMPACK_SwapPacks(0);
					GASMOXIAN_LOAD_DIAG(0x31000000);
					sdata->PatchMem_Size = 0xC000;
				GASMOXIAN_LOAD_DIAG(0x40000000 | (sdata->PatchMem_Size & 0x00FFFFFF));
					sdata->PatchMem_Ptr = DECOMP_MEMPACK_AllocMem(sdata->PatchMem_Size);
				GASMOXIAN_LOAD_DIAG(0x50000000 | ((u_int)sdata->PatchMem_Ptr & 0x00FFFFFF));
					DECOMP_MEMPACK_SwapPacks(gGT->activeMempackIndex);
					GASMOXIAN_LOAD_DIAG(0x51000000 | (gGT->activeMempackIndex & 0xFF));
				if (sdata->PatchMem_Ptr == 0)
				{
					return loadingStage;
				}
			}
			#endif

			// game is now loading
			sdata->load_inProgress = 1;
			
			if(GASMOXIAN_IS_CUSTOM_TRACK(gGT->levelID))
			{
				int customTrackOffset = (gGT->levelID == GASMOXIAN_TRACK_WUMPA_WORLD) ? 2 : 0;
				// NTSC-U has 608 retail BIGFILE entries (0-607). The launcher
				// appends the custom LEV/VRM pairs at 608-611. 221-224 are
				// retail overlay files, not free custom-track slots.

				// adds VRAM to loading queue
				GASMOX_LOAD_AppendQueue(bigfile, LT_VRAM, 609 + customTrackOffset, 0, 0);
			
				// adds LEV to loading queue
				GASMOX_LOAD_AppendQueue(bigfile, LT_DRAM, 608 + customTrackOffset,
					(void*)0x80200000,
					&DECOMP_LOAD_Callback_LEV);
			}
			
			else
			{
				// bigfile index, 0 = vram
					uVar16 = DECOMP_LOAD_GetBigfileIndex
							(gGT->levelID, sdata->levelLOD, LVI_VRAM);
	
				// adds VRAM to loading queue
					DECOMP_LOAD_AppendQueue((int)bigfile, LT_VRAM, uVar16, 0, 0);
	
				// bigfile index, 1 = lev
					uVar16 = DECOMP_LOAD_GetBigfileIndex
						(gGT->levelID, sdata->levelLOD, LVI_LEV);
	
				// adds LEV to loading queue
					DECOMP_LOAD_AppendQueue((int)bigfile, LT_DRAM, uVar16, 0, &DECOMP_LOAD_Callback_LEV);
	
				// if level ID is AdvHub or Cutscene
				if ((gGT->gameMode2 & LEV_SWAP) != 0)
				{
					// Keep load_inProgress set until the PTR callback relocates
					// the pointers in the LEV that was just queued.
					sdata->queueSlots[sdata->queueLength - 1].flags |= 2;

					// bigfile index, 2 = PTR
						uVar6 = DECOMP_LOAD_GetBigfileIndex
							(gGT->levelID, sdata->levelLOD, LVI_PTR);
	
					// adds PTR map to loading queue
					DECOMP_LOAD_AppendQueue((int)bigfile, LT_RAW, uVar6, (void*)sdata->PatchMem_Ptr, &DECOMP_LOAD_Callback_LEV_Adv);
				}
			}

#ifdef REBUILD_PS1
				// The startup path can reach this loader before the regular frame
				// loop begins. Drain the just-enqueued level files here,
				// using the same queue pump as Hub_SwapNow, so the LEV callback
				// publishes ptrLEV_DuringLoading before stage 7 dereferences it.
				if (sdata->queueLength != 0 || sdata->load_inProgress != 0)
				{
					while ((sdata->queueLength != 0 || sdata->load_inProgress != 0) && queueAttempts < 600)
					{
						DECOMP_LOAD_NextQueuedFile();
						VSync(0);
						queueAttempts++;
					}
				}
				// Never advance to stage 7 with a null LEV, even if queue setup
				// failed before it could append a CD request.
				if (sdata->queueLength != 0 || sdata->load_inProgress != 0 || sdata->ptrLEV_DuringLoading == 0)
				{
					return loadingStage;
				}
				GASMOXIAN_LOAD_DIAG(0x60000000 | ((u_int)sdata->ptrLEV_DuringLoading & 0x00FFFFFF));
#endif
			
			break;
		}
		case 7:
				GASMOXIAN_STAGE7_DIAG(0x70000001);

			// get level pointer
			lev = sdata->ptrLEV_DuringLoading;

			// Set LEV pointer
			gGT->level1 = lev;
				
				#ifdef USE_GASMOXIAN
				void Load_Gasmox(struct GameTracker* gGT, struct Level* lev);
				Load_Gasmox(gGT, lev);
					GASMOXIAN_STAGE7_DIAG(0x70000002);
				#endif
			
			// iVar9 is set to sdata->ptrLEV_DuringLoading at the top of the function
			gGT->visMem1 = lev->visMem;

			// if LEV is valid
			if (gGT->level1 != 0)
			{
				// Load Icons and IconGroups from LEV
				DecalGlobal_Store(gGT, gGT->level1->levTexLookup);
			}
				GASMOXIAN_STAGE7_DIAG(0x70000003);

			DebugFont_Init(gGT);
				GASMOXIAN_STAGE7_DIAG(0x70000004);

			// if level is not nullptr
			if (lev != 0)
			{
				// store array of model pointers in GameTracker
				LibraryOfModels_Store(gGT, lev->numModels, lev->ptrModelsPtrArray);
					GASMOXIAN_STAGE7_DIAG(0x70000005);

	#ifndef REBUILD_PS1
				// == must use RDATA strings ==
				// they have bigger sizes that the 
				// search algorithm depends on

				// search for icon by string
				uVar16 = DecalGlobal_FindInLEV(lev, rdata.s_circle);
				gGT->ptrCircle = uVar16;

				// search for icon by string
				uVar16 = DecalGlobal_FindInLEV(lev, rdata.s_clod);
				gGT->ptrClod = uVar16;

				// search for icon by string
				uVar16 = DecalGlobal_FindInLEV(lev, rdata.s_dustpuff);
				gGT->ptrDustpuff = uVar16;

				// search for icon by string "Smoke Ring"
				uVar16 = DecalGlobal_FindInLEV(lev, rdata.s_smokering);
				gGT->ptrSmoking = uVar16;

				// search for icon by string
				uVar16 = DecalGlobal_FindInLEV(lev, rdata.s_sparkle);
				gGT->ptrSparkle = uVar16;
	#endif
			}

			// if linked list of icons exists
			if (gGT->mpkIcons != 0)
			{
					GASMOXIAN_STAGE7_DIAG(0x70000006);
				piVar15 = *(u_int *)((u_int)gGT->mpkIcons + 4);
	#ifndef REBUILD_PS1
				// search for icon by string
				//what even are these first arguments? --Super
				uVar16 = DecalGlobal_FindInMPK(piVar15, rdata.s_lightredoff);
				gGT->trafficLightIcon[0] = uVar16;

				// search for icon by string
				uVar16 = DecalGlobal_FindInMPK(piVar15, rdata.s_lightredon);
				gGT->trafficLightIcon[1] = uVar16;

				// search for icon by string
				uVar16 = DecalGlobal_FindInMPK(piVar15, rdata.s_lightgreenoff);
				gGT->trafficLightIcon[2] = uVar16;

				// search for icon by string
				uVar16 = DecalGlobal_FindInMPK(piVar15, rdata.s_lightgreenon);
				gGT->trafficLightIcon[3] = uVar16;
	#else
					for(
						struct Icon* firstIcon = piVar15;
						*(int*)&firstIcon->name[0];
						firstIcon++
					)
					{
						if(
							(*(int*)&firstIcon->name[0] == 0x6867696c) &&
							(*(int*)&firstIcon->name[4] == 0x64657274)
						)
						{
							gGT->trafficLightIcon[0] = &firstIcon[1];
							gGT->trafficLightIcon[1] = &firstIcon[0];
							gGT->trafficLightIcon[2] = &firstIcon[3];
							gGT->trafficLightIcon[3] = &firstIcon[2];
							break;
						}
					}
	#endif
			}
			gGT->gameMode1_prevFrame = 1;
				GASMOXIAN_STAGE7_DIAG(0x70000007);

			if
			(
				// 2 is for cutscene
				// 1 is for If you're in Adventure Arena
				((gGT->gameMode1 & (GAME_CUTSCENE | ADVENTURE_ARENA)) == 0) &&

				// if not going to credits
				((gGT->gameMode2 & CREDITS) == 0)
			)
			{
				// (now, at end of mempack)
					GASMOXIAN_STAGE7_DIAG(0x70000008);
				MainInit_JitPoolsNew(gGT);
					GASMOXIAN_STAGE7_DIAG(0x70000009);

				return loadingStage + 1;
			}
			iVar9 = 7;

			#if 0
			// podium reward
			if (gGT->podiumRewardID != 0)
			{
				// clear all podium model pointers
				puVar8 = &data.podiumModel_podiumStands;
				do
				{
					*puVar8 = 0;
					iVar9--;
					puVar8--;
				} while (iVar9 > -1);
			
				// Get Memory Allocation System Index
				iVar9 = LOAD_GetAdvPackIndex();

				// change active allocation system
				// Swap 1 and 2 while on adventure map
				MEMPACK_SwapPacks(3 - gGT->activeMempackIndex);

					// game is now loading
				sdata->load_inProgress = 1;

				// add vram to queue
				LOAD_AppendQueue(bigfile, LT_VRAM, iVar9 + 0x16b, 0, 0);

				// podium first place
				modelFirst = gGT->podium_modelIndex_First;

				if
				(
					// if this exists
					(modelFirst != 0) && 
				
					// if not 0x7e + 0xF
					// if not oxide
					(modelFirst != 0x8d)
			 	)
				{
					LOAD_AppendQueue(bigfile, LT_DRAM, iVar9 + ((u_int)modelFirst - 0x7e) * 2 + 0x16d, &data.podiumModel_firstPlace, 0xfffffffe);
				}

				// podium second place exists
				if (gGT->podium_modelIndex_Second != 0)
				{
					LOAD_AppendQueue(bigfile, LT_DRAM, iVar9 + ((u_int)(u_char)gGT->podium_modelIndex_Second - 0x7e) * 2 + 0x18d, &data.podiumModel_secondPlace, 0xfffffffe);
				}
			
				// podium third place exists
				if (gGT->podium_modelIndex_Third != 0)
				{
					LOAD_AppendQueue(bigfile, LT_DRAM, iVar9 + ((u_int)(u_char)gGT->podium_modelIndex_Third - 0x7e) * 2 + 0x18d, &data.podiumModel_thirdPlace, 0xfffffffe);
				}

				// add TAWNA to loading queue
				LOAD_AppendQueue(bigfile, LT_DRAM, iVar9 + ((u_int)(u_char)gGT->podium_modelIndex_tawna - 0x8f) * 2 + 0x1ad, &data.podiumModel_tawna, 0xfffffffe);

				// if 0x7e+5 (dingo)
				if (gGT->podium_modelIndex_First == 0x83)
				{
					// add "DingoFire" to loading queue
					LOAD_AppendQueue(bigfile, LT_DRAM, iVar9 + 0x1bd, &data.podiumModel_dingoFire, 0xfffffffe);
				}

				// add Podium
				LOAD_AppendQueue(bigfile, LT_DRAM, iVar9 + 0x1bf, 0, &LOAD_Callback_Podiums);

				// Disable LEV instances on Adv Hub, for podium scene
				gGT->gameMode2 = gGT->gameMode2 | 0x100;
			}
			#endif
			
			break;
		case 8:

			// If you're in Adventure Arena
			if
			(
				((gGT->gameMode1 & ADVENTURE_ARENA) != 0) &&
				(
					// loop counter
					iVar9 = 0,

					// podium reward
					gGT->podiumRewardID != 0
				)
			)
			{
				piVar15 = &data.podiumModel_firstPlace;

				// for iVar9 = 0; iVar9 < 8; iVar9++
				do
				{
					iVar12 = *piVar15;
					if (iVar12 != 0)
					{
						if (iVar9 < 7)
						{
							*piVar15 = iVar12 + 4;
							iVar12 = *piVar15;
						}

						m = iVar12;
						if (m->id != -1)
						{
							gGT->modelPtr[m->id] = m;
						}
					}

					// increment loop counter
					iVar9 = iVar9 + 1;

					piVar15 = piVar15 + 1;
				} while (iVar9 < 8);

				// change active allocation system
				// Swap 1 and 2 while on adventure map
				MEMPACK_SwapPacks((int)gGT->activeMempackIndex);
			}

			// Level ID
			iVar9 = gGT->levelID;

			// Main Menu
			if (iVar9 == 0x27)
			{
				uVar16 = 7;
LAB_800346b0:

			Audio_SetState_Safe(uVar16);

				return loadingStage + 1;
			}

			// One of the maps on Adventure Arena
			if (iVar9 - 0x19U < 5)
			{
				uVar16 = 6;

				// podium reward
				if (gGT->podiumRewardID == 0)
				{
					uVar16 = 5;
				}
				goto LAB_800346b0;
			}

			// oxide intro
			if (iVar9 == 0x1e)
			{
				uVar16 = 3;
				goto LAB_800346b0;
			}

			// credits
			if (iVar9 == 0x2c)
			{
				uVar16 = 2;
				goto LAB_800346b0;
			}

			// Naughty Dog Box
			if (iVar9 == 0x29)
			{
				uVar16 = 4;
				goto LAB_800346b0;
			}

			// stop/pause cseq music
			uVar16 = 1;

			if (iVar9 - 0x2aU < 2) goto LAB_800346b0;
			break;
		case 9:
			#ifdef REBUILD_PS1
				if (gGT->levelID == GASMOXIAN_LOBBY_LEVEL_ID)
			{
				GASMOXIAN_LOAD_DIAG(0x90000000 | (gGT->levelID & 0xFFFF));
				// The Gasmoxian lobby has no retail checkered-flag transition.
				// Finish loading directly instead of polling RaceFlag state that
				// is never initialized for this network-only scene.
				// It is not the retail 2D main-menu path: enable scene/render
				// buckets and clear the loading-screen bit before the lobby draws.
				gGT->renderFlags = gGT->renderFlags | 0xffffefff;
				gGT->hudFlags |= 8;
				gGT->framesInThisLEV = 0;
				gGT->msInThisLEV = 0;
				ElimBG_Deactivate(gGT);
				return -2;
			}
			#endif
			if (sdata->XA_State != 2)
			{

				if
				(

					// If not in main menu (not in 2D character selection, track selection, or any part of it)
					((gGT->gameMode1 & MAIN_MENU) == 0) ||

					// If level ID == 40
					// If you are in Adventure Character Selection
					(gGT->levelID == ADVENTURE_CHARACTER_SELECT)
				)
				{
					// if not going to credits
					if ((gGT->gameMode2 & CREDITS) == 0)
					{
						// enable all flags except loading screen
						gameMode1 = gGT->renderFlags | 0xffffefff;
					}

					// if going to credits
					else
					{
						// disable everything (except loading screen if still there)
						// enable drawing render bucket
						gameMode1 = gGT->renderFlags & 0x1000 | 0x20;
					}

					// apply desired value
					gGT->renderFlags = gameMode1;
				}
				else
				{
					// disable everything (except loading screen if still there)
					// enable pause menu? Or enable 3D cars on track?
					gGT->renderFlags = gGT->renderFlags & 0x1000 | 0x20;

					iVar9 = RaceFlag_IsFullyOffScreen();
					if (iVar9 == 1)
					{
						// checkered flag, begin transition on-screen
						RaceFlag_BeginTransition(1);
					}
				}
				gGT->hudFlags = gGT->hudFlags | 8;
				gGT->framesInThisLEV = 0;
				gGT->msInThisLEV = 0;

				// deactivate pause
				ElimBG_Deactivate(gGT);

				// signify end of load
				return -2;
			}
		default:
			return loadingStage;
	}
	loadingStage++;
	switchD_80033660_caseD_a:
	return loadingStage;
}
