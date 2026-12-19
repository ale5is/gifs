#include <common.h>

void DECOMP_LOAD_CDRequestCallback();
void DECOMP_LOAD_ReadFileASyncCallback(char result);

#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
#define LOAD_READFILE_DEBUG_MARKER (*(volatile unsigned char*)0x8000C012)
#define LOAD_READFILE_DEBUG_REMAINING (*(volatile unsigned char*)0x8000C013)
#define LOAD_READFILE_DEBUG_POLL_ENTER (*(volatile unsigned char*)0x8000C014)
#define LOAD_READFILE_DEBUG_POLL_EXIT (*(volatile unsigned char*)0x8000C015)
#endif

void DECOMP_LOAD_NextQueuedFile()
{
	#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
	// DuckStation may leave the PSYQ completion callback pending until the
	// main loop polls CdReadSync. Poll once per frame instead of blocking the
	// loader inside LOAD_ReadFile.
	if ((sdata->ReadFileAsyncCallbackFuncPtr != 0) && (sdata->queueReady == 0))
	{
		LOAD_READFILE_DEBUG_MARKER = 0xF0;
		LOAD_READFILE_DEBUG_POLL_ENTER++;
		int remaining = CdReadSync(1, (u_char *)0x0);
		LOAD_READFILE_DEBUG_POLL_EXIT++;
		LOAD_READFILE_DEBUG_REMAINING = (u_char)remaining;
		if ((remaining == 0) && (LOAD_READFILE_DEBUG_MARKER == 0xF0) && (sdata->queueReady == 0))
		{
			DECOMP_LOAD_ReadFileASyncCallback(CdlComplete);
		}
		else if ((remaining < 0) && (LOAD_READFILE_DEBUG_MARKER == 0xF0) && (sdata->queueReady == 0))
		{
			DECOMP_LOAD_ReadFileASyncCallback(CdlDiskError);
		}
		else if ((remaining > 0) && (LOAD_READFILE_DEBUG_MARKER == 0xF0))
		{
			LOAD_READFILE_DEBUG_MARKER = 0xE4;
		}
	}
	#endif

	#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
	// A completed chunk schedules its successor. Start the next CdRead from
	// the main loop, after the previous interrupt callback has returned.
	if ((sdata->queueReady == 2) && (sdata->XA_State == 0))
	{
		struct LoadQueueSlot* curr = &data.currSlot;
		u_int sectorsDone = (curr->flags >> 2) & 0x3fff;
		CdlLOC location[2];
		u_char commandResult[8];
		CdIntToPos(
			curr->ptrBigfileCdPos->cdpos +
			((struct BigEntry *)BIG_GETENTRY(curr->ptrBigfileCdPos))[curr->subfileIndex].offset +
			sectorsDone,
			location);
		sdata->queueReady = 0;
		if (CdControl(CdlSetloc, (u_char *)location, commandResult) == 0)
		{
			DECOMP_LOAD_ReadFileASyncCallback(CdlDiskError);
			return;
		}
		CdReadCallback((CdlCB)&DECOMP_LOAD_ReadFileASyncCallback);
		if (CdRead(0x40, (u_long *)((char *)curr->ptrDestination + (sectorsDone << 0xb)), 0x80) == 0)
		{
			CdReadCallback(0);
			DECOMP_LOAD_ReadFileASyncCallback(CdlDiskError);
			return;
		}
		LOAD_READFILE_DEBUG_MARKER = 0xE4;
		return;
	}
	#endif

	if(
		(sdata->queueReady == 1) &&
		(sdata->XA_State == 0) &&
		((sdata->queueLength != 0) || (sdata->queueRetry != 0))
	)
	{
		sdata->queueReady = 0;
		
		struct LoadQueueSlot* curr = &data.currSlot;
		int retry = sdata->queueRetry != 0;
		
		// retry previously-failed load
		if(retry)
		{
			sdata->queueRetry = 0;
		}
		
		// brand new load
		else
		{
			// Naughty Dog had inline copying,
			// is that faster on real PS1 hardware?
			
			memcpy(curr, &sdata->queueSlots[0], sizeof(struct LoadQueueSlot));
			
			for(int i = 1; i < sdata->queueLength; i++)
				memcpy(&sdata->queueSlots[i-1], &sdata->queueSlots[i], sizeof(struct LoadQueueSlot));
		}
		
		if(curr->type == LT_RAW)
		{
			curr->ptrDestination =
				DECOMP_LOAD_ReadFile(
					curr->ptrBigfileCdPos,
					LT_RAW,
					curr->subfileIndex,
					curr->ptrDestination,
					&curr->size,
					DECOMP_LOAD_CDRequestCallback);
		}
		
		else if(curr->type == LT_DRAM)
		{
			curr->ptrDestination =
				DECOMP_LOAD_DramFile(
					curr->ptrBigfileCdPos,
					curr->subfileIndex,
					curr->ptrDestination,
					&curr->size,
					curr->callback.funcPtr);
		}
		
		else if(curr->type == LT_VRAM)
		{
			curr->ptrDestination =
				DECOMP_LOAD_VramFile(
					curr->ptrBigfileCdPos,
					curr->subfileIndex,
					curr->ptrDestination,
					&curr->size,
					curr->callback.funcPtr);
		}
		
		if (!retry) sdata->queueLength--;

#ifndef REBUILD_PC
	}
	if(
		// two frames after end of loading
		(sdata->frameWhenLoadingFinished != 0) &&
		(2 < (unsigned int)(sdata->gGT->frameTimer_VsyncCallback - sdata->frameWhenLoadingFinished))
	)
	{
		struct LoadQueueSlot* curr = &data.currSlot;
#endif

#ifdef REBUILD_PC
		DECOMP_LOAD_ReadFileASyncCallback(CdlComplete);
#else
		// Use callback if present
		if(curr->callback.funcPtr != 0)
		{
			(*curr->callback.funcPtr)(curr);
		}
#endif
		
		// reset timer
		sdata->frameWhenLoadingFinished = 0;
		
		// If we used MEMPACK_AllocMem, rather than 
		// some other place to store Readfile
		if(curr->flags & 1)
		{
#ifndef REBUILD_PC
			DECOMP_MEMPACK_PopState();
#endif
		}
		
		sdata->queueReady = 1;
	}
}
