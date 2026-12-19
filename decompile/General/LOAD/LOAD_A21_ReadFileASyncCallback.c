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
	}
	
	// CdlDiskError
	else
	{
#ifdef REBUILD_PS1
		LOAD_READFILE_DEBUG_MARKER = 0xEF;
#endif
		if(flags)
		{
			DECOMP_MEMPACK_PopState();
		}
		
		sdata->queueRetry = 1;
	}
}
