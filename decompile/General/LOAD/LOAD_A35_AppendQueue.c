#include <common.h>

void DECOMP_LOAD_AppendQueue(int bigfile, int type, int fileIndex, void* destinationPtr, void* callback)
{
	struct LoadQueueSlot* lqs;
#ifdef REBUILD_PS1
	(*(volatile unsigned char*)0x8000C012) = 0xC0;
#endif
	
	#ifdef USE_BIGQUEUE
	if(sdata->queueLength >= 8)
		return;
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
#ifdef REBUILD_PS1
	(*(volatile unsigned char*)0x8000C012) = 0xC1;
#endif
	#ifdef USE_OXIDE
	void Oxide_HookAppendLoadingQueue();
	#ifdef REBUILD_PS1
	(*(volatile unsigned char*)0x8000C012) = 0xC2;
	#endif
	Oxide_HookAppendLoadingQueue();
	#ifdef REBUILD_PS1
	(*(volatile unsigned char*)0x8000C012) = 0xC3;
	#endif
	#endif
}
