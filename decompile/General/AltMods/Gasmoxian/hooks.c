#include <common.h>
#include "global.h"
#include "utils.h"
#include "custom_tracks.h"

#ifdef USE_GASMOXIAN
#define GASMOXIAN_DRIVER_INIT_DIAG(value) (*(volatile u_int*)0x8000C3FC = (u_int)(value))
#endif

extern int shouldExecuteSpecText;
extern void spec_text();
extern void finishracetimer();
int OnlineGetNumDrivers()
{
	return octr->NumDrivers;
}

void octr_entryHook()
{
	// Until VehBirth_TeleportSelf is rewritten
	// AdvHub, replace default spawn with unused
	// start-line spawn, turn BEQ to JMP
	*(char*)0x80058072 = 0;

	// BOTS_Adv_AdjustDifficulty(); must be called before
	// initializing any AI, either BOTS_Driver_Init or
	// from BOTS_Driver_Convert. If AIs are wanted, then
	// put that call in OnlineInit_Drivers, but for now
	// just disable BOTS_Driver_Convert
	*(int*)0x80017318 = 0x3E00008;
	*(int*)0x8001731c = 0;

	// remove cutscene threads
	for(int i = 0x96; i < 0xa6; i++)
	{
		data.MetaDataModels[i].LInB = 0;
	}

	// ======== Globals ============

	#if USE_K1 == 1
	octr = 0x8000C000;
	#endif

	// default for first LEV, before gameplay
	memset(octr, 0, sizeof(struct OnlineCTR));
	// StateZero records the external module read result in the reserved tail.
	// Preserve its size/destination fields until GClient observes the boot.
	*(volatile u_int*)0x8000C3FC = 0;
	octr->IsBootedPS1 = 1;
	octr->ver_psx = GASMOXIAN_VER;
	if (*(volatile u_int*)0x8000C3F0 != 0xB00700FF)
		*(volatile u_int*)0x8000C3F0 = 0xB0070003;
}

// this runs after the end of MainInit_FinalizeInit,
// which is also after the end of camera initialization
void octr_initHook()
{
	// Keep hook diagnostics in the append-only OnlineCTR field. The legacy
	// C3F8/C3FC words are reused by later game/thread initialization.
	octr->initHookDiag = 0x22000001;
	void ThreadFunc();

	// small stack pool, pause thread (those threads can't pause)
	struct Thread* pauseThread = DECOMP_PROC_BirthWithObject(0x30f, ThreadFunc, 0, 0);
	octr->initHookDiag = (pauseThread != 0) ? 0x22000002 : 0x22FF0002;

	struct GameTracker* gGT = sdata->gGT;
	if(gGT->levelID <= TURBO_TRACK ||
		GASMOXIAN_IS_CUSTOM_RACE_TRACK(gGT->levelID))
	{
		octr->initHookDiag = 0x22000003;
		DECOMP_CAM_StartOfRace(&gGT->cameraDC[0]);
		octr->initHookDiag = 0x22000004;
		gGT->gameMode1 |= START_OF_RACE;
		gGT->hudFlags &= ~(1);
	}
	octr->initHookDiag = 0x22000005;
}

// replace MainInit_Drivers
void OnlineInit_Drivers(struct GameTracker* gGT)
{
	#ifdef USE_GASMOXIAN
	GASMOXIAN_DRIVER_INIT_DIAG(0x80000001);
	#endif
	int i;
	int bitFlag;
	struct Driver* dr;

	for(i = 0; i < 8; i++)
	{
		gGT->drivers[i] = 0;
		// Itemless disables pickups, not grid placement. LGP 1P LEVs contain
		// eight online start positions, so custom tracks must keep 0..7 even
		// when the host selects the itemless game mode.
		sdata->kartSpawnOrderArray[i] =
			(USE_ITEMLESS && !GASMOXIAN_IS_CUSTOM_TRACK(gGT->levelID)) ? 1 : i;
	}
	#ifdef USE_GASMOXIAN
	GASMOXIAN_DRIVER_INIT_DIAG(0x80000002);
	#endif

	// if first boot
	if(gGT->levelID == CREDITS_POLAR)
	{
		#ifdef USE_GASMOXIAN
		GASMOXIAN_DRIVER_INIT_DIAG(0x80000003);
		#endif
		gGT->drivers[0] = VehBirth_Player(0);
		#ifdef USE_GASMOXIAN
		GASMOXIAN_DRIVER_INIT_DIAG(0x80000004);
		#endif
		return;
	}

	if(DECOMP_LOAD_IsOpen_RacingOrBattle())
		DECOMP_RB_MinePool_Init();
	#ifdef USE_GASMOXIAN
	GASMOXIAN_DRIVER_INIT_DIAG(0x80000005);
	#endif

	// 8 spawn positions
	bitFlag = 7;

	// override for battle maps
	if(
		((gGT->levelID > TURBO_TRACK) &&
		 (gGT->levelID < GEM_STONE_VALLEY) &&
		 !GASMOXIAN_IS_CUSTOM_RACE_TRACK(gGT->levelID)) ||
		GASMOXIAN_IS_CUSTOM_BATTLE_TRACK(gGT->levelID)
	  )
	{
		// 4 spawn positions
		bitFlag = 3;
	}

	// All clients must spawn drivers in the same order,
	// so that pointers can be sent over network

	int numDead = 0;

	for(i = 0; i < octr->DriverID; i++)
	{
		if(octr->nameBuffer[i+1][0] == 0)
		{
			numDead++;
			continue;
		}

		// init, save
		dr = DECOMP_VehBirth_Player(i+1);
		gGT->drivers[i+1] = dr;

		// fakeID, teleport
		dr->driverID = (i-numDead)&bitFlag;
			DECOMP_VehBirth_TeleportSelf(dr,3,0);

		// realID
		dr->driverID = i+1;

		#ifdef USE_60FPS
		// needed cause VehBirth_TeleportSelf
		// has not been rewritten yet for decomp
		dr->instSelf->animFrame = FPS_DOUBLE(10);
		#endif
	}

	// init, save
	#ifdef USE_GASMOXIAN
	GASMOXIAN_DRIVER_INIT_DIAG(0x80000006);
	#endif
	dr = DECOMP_VehBirth_Player(0);
	#ifdef USE_GASMOXIAN
	GASMOXIAN_DRIVER_INIT_DIAG(0x80000007);
	#endif
	gGT->drivers[0] = dr;

	// fakeID, teleport
	#ifdef USE_GASMOXIAN
	GASMOXIAN_DRIVER_INIT_DIAG(0x80000008);
	#endif
	dr->driverID = (i-numDead)&bitFlag;
	DECOMP_VehBirth_TeleportSelf(dr,3,0);
	#ifdef USE_GASMOXIAN
	GASMOXIAN_DRIVER_INIT_DIAG(0x80000009);
	#endif

	// realID
	dr->driverID = 0;

	#ifdef USE_60FPS
	// needed cause VehBirth_TeleportSelf
	// has not been rewritten yet for decomp
	dr->instSelf->animFrame = FPS_DOUBLE(10);
	#endif

	for(i = i+1; i < octr->NumDrivers; i++)
	{
		if(octr->nameBuffer[i][0] == 0)
		{
			numDead++;
			continue;
		}

		// init, save
		dr = DECOMP_VehBirth_Player(i);
		gGT->drivers[i] = dr;

		// fakeID, teleport
		dr->driverID = (i-numDead)&bitFlag;
		DECOMP_VehBirth_TeleportSelf(dr,3,0);

		// realID
		dr->driverID = i;

		#ifdef USE_60FPS
		// needed cause VehBirth_TeleportSelf
		// has not been rewritten yet for decomp
		dr->instSelf->animFrame = FPS_DOUBLE(10);
		#endif
	}

	if (gGT->levelID != LOBBY_LEVEL_ID) //lobby level2
	{
		octr->CurrState = GAME_WAIT_FOR_RACE;
	}
	#ifdef USE_GASMOXIAN
	GASMOXIAN_DRIVER_INIT_DIAG(0x8000000A);
	#endif
	
}

bool HasRaceEnded()
{
 

    return octr->finishracetimer > 0 && octr->finishracetimer <= 6;
}


RECT windowText = {0x118, 0x40, 0xD8, 0};

extern int currCam; //from endOfRaceUI.c

void OnlineEndOfRace()
{
	struct Driver * driver = sdata->gGT->drivers[0];

	if (((driver->actionsFlagSet & 0x2000000) == 0) ||
		(octr->CurrState < GAME_START_RACE)) { return; }

	if (octr->CurrState != GAME_END_RACE) //this must be out first frame here.
	{
		currCam = 0;
		sdata->gGT->cameraDC[0].driverToFollow = sdata->gGT->drivers[currCam];
	}
		
	octr->CurrState = GAME_END_RACE;
	
	finishracetimer();
	EndOfRace_Camera();
	if(USE_SURVIVAL || USE_SURVIVAL_TIMER){
		EndOfRace_Icons_Survival();
	}else{
		EndOfRace_Icons();
	}


	if (HasRaceEnded())
	{

		shouldExecuteSpecText = 0;

	}

}

void Online_OtherFX_RecycleNew(
		u_int* soundID_Count, u_int newSoundID, u_int modifyFlags)
{
	struct Driver* d = sdata->gGT->drivers[0];

	if(
		((int)soundID_Count != (int)&d->driverAudioPtrs[0]) &&
		((int)soundID_Count != (int)&d->driverAudioPtrs[1]) &&
		((int)soundID_Count != (int)&d->driverAudioPtrs[2]) &&
		((int)soundID_Count != (int)&d->driverAudioPtrs[3])
	  )
	{
		// For now, mute everyone who is not Player1.
		// In the future, modify Vol/LR
		return;
	}

	int local = *soundID_Count;

    if (
		// if this sound is already playing
		(local != 0) &&

        // if soundID doesn't match new ID
        ((local & 0xffff) != newSoundID)
	   )
    {
        OtherFX_Stop1(local);

		*soundID_Count = 0;
		local = 0;
    }

    if (newSoundID != -1)
    {
        // if this is a new sound
        if (local == 0)
        {
            *soundID_Count =
				OtherFX_Play_LowLevel(newSoundID & 0xffff, 0, modifyFlags);
        }
        // if not a new sound,
        // modification of old sound
        else
        {
            OtherFX_Modify(local, modifyFlags);
        }
    }
}
