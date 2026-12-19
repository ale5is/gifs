#include <common.h>

int DECOMP_LOAD_HowlSectorChainStart(CdlFILE* cdlFileHWL, void* ptrDestination, int firstSector, int numSector)
{
	CdlLOC loc;
	
	if(numSector == 0) 
		return 1;
	
	// backup, so chain can use it later
	sdata->howlChainParams[0] = (int)cdlFileHWL;
	sdata->howlChainParams[1] = (int)ptrDestination;
	sdata->howlChainParams[2] = (int)firstSector;
	sdata->howlChainParams[3] = (int)numSector;
	
	DECOMP_CDSYS_SetMode_StreamData();
	
	int sizeOver = ((firstSector + numSector) * 0x800 - cdlFileHWL->size);

	// If reading out of file bounds, quit
	if (sizeOver >= 0x800 )
		return 0;

	#if defined(USE_GASMOXIAN)
	// The callback pointer is retained between reads. queueReady==0 plus a
	// non-null callback means a file read is active; 2/3 mean queue work remains.
	if (((sdata->queueReady == 0) && (sdata->ReadFileAsyncCallbackFuncPtr != 0)) ||
		(sdata->queueReady == 2) || (sdata->queueReady == 3))
	{
		sdata->howlChainState = -1;
		return 0;
	}
	#endif
	
	CdIntToPos(CdPosToInt(&cdlFileHWL->pos) + firstSector, &loc);
		
	char buf[8];
	CdControl(CdlSetloc, &loc, buf);
	
	sdata->howlChainState = 1;
	
	#if !defined(REBUILD_PC)

	CdReadCallback(DECOMP_LOAD_HowlCallback);
	if(CdRead(numSector, ptrDestination, 0x80) == 0)
	{
		CdReadCallback(0);
		DECOMP_LOAD_HowlCallback(CdlDiskError);
		return 0;
	}
	return 1;
	
	#else
	
	CdRead(numSector, ptrDestination, 0x80);
	CdReadSync(0, 0);
	DECOMP_LOAD_HowlCallback(CdlComplete);
	
	#endif
	return 1;
}
