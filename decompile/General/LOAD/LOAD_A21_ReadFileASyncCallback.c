#include <common.h>

void DECOMP_LOAD_ReadFileASyncCallback(char result)
{
#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
	// Prevent a late CD interrupt from dispatching the same completed chunk
	// twice after the main-loop poll has already handled it.
	if (sdata->queueReady != 0) return;
	sdata->queueReady = 3;
#endif
	CdReadCallback(0);
	
	struct LoadQueueSlot* lqs = &data.currSlot;
	int flags = lqs->flags & 1;
	
	if(result == CdlComplete)
	{
	#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
		u_int totalSectors = (lqs->size + 0x7ffU) >> 0xb;
		u_int sectorsDone = (lqs->flags >> 2) & 0x3fff;
		u_int completedChunk = totalSectors - sectorsDone;
		if (completedChunk > 0x40) completedChunk = 0x40;
		sectorsDone += completedChunk;
		if (sectorsDone < totalSectors)
		{
			lqs->flags = (lqs->flags & 0x0003) | (sectorsDone << 2);
			// Start the next CD command from the main queue pump, not from
			// inside the CD interrupt callback (re-entrant CdRead can stall).
			sdata->queueReady = 2;
			return;
		}
		lqs->flags &= 0x0003;
	#endif
		if(flags)
		{
			// undo sector-align alloc,
			// allocate just "needed" bytes
			DECOMP_MEMPACK_ReallocMem(lqs->size);
		}
		
		// callback
		if(sdata->ReadFileAsyncCallbackFuncPtr != 0)
		{
			(*sdata->ReadFileAsyncCallbackFuncPtr)(lqs);
		}
	#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
			// VRAM callbacks start a two-frame GPU-use window. Keep queueReady=3
			// until LOAD_NextQueuedFile releases that window; otherwise the next
			// slot overwrites currSlot before its frame gate and MEMPACK cleanup.
			if (sdata->frameWhenLoadingFinished == 0)
				sdata->queueReady = 1;
	#endif
	}
	
	// CdlDiskError
	else
	{
	#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
		lqs->flags &= 0x0003;
	#endif
		if(flags)
		{
			DECOMP_MEMPACK_PopState();
				lqs->ptrDestination = 0;
		}
		
		sdata->queueRetry = 1;
	#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
		sdata->queueReady = 1;
	#endif
	}
}
