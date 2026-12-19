#include <common.h>

#ifdef REBUILD_PS1
#define LOAD_READFILE_DEBUG_MARKER (*(volatile unsigned char*)0x8000C012)
#endif

void DECOMP_LOAD_ReadFileASyncCallback(char result)
{
#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
	// Prevent a late CD interrupt from dispatching the same completed chunk
	// twice after the main-loop poll has already handled it.
	if (sdata->queueReady != 0) return;
	sdata->queueReady = 3;
#endif
#ifdef REBUILD_PS1
	LOAD_READFILE_DEBUG_MARKER = 0xE0;
#endif
	CdReadCallback(0);
#ifdef REBUILD_PS1
	LOAD_READFILE_DEBUG_MARKER = 0xE1;
#endif
	
	struct LoadQueueSlot* lqs = &data.currSlot;
	int flags = lqs->flags & 1;
	
	if(result == CdlComplete)
	{
#ifdef REBUILD_PS1
		LOAD_READFILE_DEBUG_MARKER = 0xE2;
#endif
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
			LOAD_READFILE_DEBUG_MARKER = 0xE4;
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
#ifdef REBUILD_PS1
		LOAD_READFILE_DEBUG_MARKER = 0xE3;
#endif
	#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
		// These bytes overlap OnlineCTR server-lock-in fields. Clear the
		// temporary CD diagnostics before GClient uses those fields.
		*(volatile unsigned char *)0x8000C012 = 0;
		*(volatile unsigned char *)0x8000C013 = 0;
		*(volatile unsigned char *)0x8000C014 = 0;
		*(volatile unsigned char *)0x8000C015 = 0;
			// The queue pump advances only after a complete file, not after an
			// intermediate 64-sector chunk. Release it now that the callback ran.
			sdata->queueReady = 1;
	#endif
	}
	
	// CdlDiskError
	else
	{
#ifdef REBUILD_PS1
		LOAD_READFILE_DEBUG_MARKER = 0xEF;
#endif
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
