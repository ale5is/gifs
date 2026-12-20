#include <common.h>
#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
#include <gasmoxian_cd_dma.h>
#endif

void DECOMP_LOAD_CDRequestCallback();
void DECOMP_LOAD_ReadFileASyncCallback(char result);

void DECOMP_LOAD_NextQueuedFile()
{
	#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
	// DuckStation may leave the PSYQ completion callback pending until the
	// main loop polls CdReadSync. Poll once per frame instead of blocking the
	// loader inside LOAD_ReadFile.
	if ((sdata->ReadFileAsyncCallbackFuncPtr != 0) && (sdata->queueReady == 0))
	{
		int remaining = CdReadSync(1, (u_char *)0x0);
			// The callback can run during CdReadSync(1). queueReady is the
			// synchronization signal; never borrow OnlineCTR's shared bytes.
			if ((remaining == 0) && (sdata->queueReady == 0))
		{
			DECOMP_LOAD_ReadFileASyncCallback(CdlComplete);
		}
			else if ((remaining < 0) && (sdata->queueReady == 0))
		{
			DECOMP_LOAD_ReadFileASyncCallback(CdlDiskError);
		}
	}
	#endif

	#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
	// A completed chunk schedules its successor. Start the next CdRead from
	// the main loop, after the previous interrupt callback has returned.
	if ((sdata->queueReady == 2) && (sdata->XA_State == 0) && (sdata->howlChainState != 1))
	{
		struct LoadQueueSlot* curr = &data.currSlot;
		u_int sectorsDone = (curr->flags >> 2) & 0x3fff;
		u_int totalSectors = (curr->size + 0x7ffU) >> 0xb;
		u_int chunkSectors = GASMOXIAN_CdDmaChunkSectors(
			(u_int)curr->ptrDestination, sectorsDone, totalSectors);
		u_int readDestination = GASMOXIAN_CdDmaChunkDestination(
			(u_int)curr->ptrDestination, sectorsDone, GASMOXIAN_CD_DMA_STAGING_POINTER);
		CdlLOC location[2];
		u_char commandResult[8];
		if ((chunkSectors == 0) || (readDestination == 0))
		{
				sdata->queueReady = 0;
			DECOMP_LOAD_ReadFileASyncCallback(CdlDiskError);
			return;
		}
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
		if (CdRead(chunkSectors, (u_long *)readDestination, 0x80) == 0)
		{
			CdReadCallback(0);
			DECOMP_LOAD_ReadFileASyncCallback(CdlDiskError);
			return;
		}
		return;
	}
	#endif

	if(
		(sdata->queueReady == 1) &&
		(sdata->XA_State == 0) &&
		(sdata->howlChainState != 1) &&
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
