#include <common.h>

#ifdef REBUILD_PS1
#define LOAD_READFILE_DEBUG_MARKER (*(volatile unsigned char*)0x8000C012)
#endif

void DECOMP_LOAD_ReadFileASyncCallback(char result)
{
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
			u_int nextChunk = 0x40;
			CdlLOC location[2];
			u_char commandResult[8];
			lqs->flags = (lqs->flags & 0x0003) | (sectorsDone << 2);
			CdIntToPos(
				lqs->ptrBigfileCdPos->cdpos +
				((struct BigEntry *)BIG_GETENTRY(lqs->ptrBigfileCdPos))[lqs->subfileIndex].offset +
				sectorsDone,
				location);
			if (CdControl(CdlSetloc, (u_char *)location, commandResult) == 0)
			{
				lqs->flags &= 0x0003;
				sdata->queueRetry = 1;
				sdata->queueReady = 1;
				LOAD_READFILE_DEBUG_MARKER = 0xEF;
				return;
			}
			CdReadCallback((CdlCB)&DECOMP_LOAD_ReadFileASyncCallback);
			if (CdRead(
				nextChunk,
				(u_long *)((char *)lqs->ptrDestination + (sectorsDone << 0xb)),
				0x80) == 0)
			{
				CdReadCallback(0);
				lqs->flags &= 0x0003;
				sdata->queueRetry = 1;
				sdata->queueReady = 1;
				LOAD_READFILE_DEBUG_MARKER = 0xEF;
				return;
			}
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
