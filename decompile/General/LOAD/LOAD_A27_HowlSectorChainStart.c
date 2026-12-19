#include <common.h>

#ifdef REBUILD_PS1
#define LOAD_READFILE_DEBUG_MARKER (*(volatile unsigned char*)0x8000C012)
#endif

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
	
	CdIntToPos(CdPosToInt(&cdlFileHWL->pos) + firstSector, &loc);
		
	char buf[8];
	CdControl(CdlSetloc, &loc, buf);
	
	sdata->howlChainState = 1;
	
	#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
		// Gasmoxian's boot path can leave the HOWL sector-chain callback pending
		// in DuckStation. Use the same synchronous read path as the PC build and
		// dispatch the existing callback explicitly after the CD read completes.
		CdReadCallback(0);
		LOAD_READFILE_DEBUG_MARKER = 0xE4;
		if(CdRead(numSector, ptrDestination, 0x80) == 0)
		{
			DECOMP_LOAD_HowlCallback(CdlDiskError);
			LOAD_READFILE_DEBUG_MARKER = 0xE5;
			return 0;
		}
		LOAD_READFILE_DEBUG_MARKER = 0xE6;
		if(CdReadSync(0, 0) != 0)
		{
			DECOMP_LOAD_HowlCallback(CdlDiskError);
			LOAD_READFILE_DEBUG_MARKER = 0xE7;
			return 0;
		}
		DECOMP_LOAD_HowlCallback(CdlComplete);
		LOAD_READFILE_DEBUG_MARKER = 0xE8;
		return 1;
	#elif !defined(REBUILD_PC)

	CdReadCallback(DECOMP_LOAD_HowlCallback);
	return (CdRead(numSector, ptrDestination, 0x80) != 0);
	
	#else
	
	CdRead(numSector, ptrDestination, 0x80);
	CdReadSync(0, 0);
	DECOMP_LOAD_HowlCallback(CdlComplete);
	
	#endif
	return 1;
}
