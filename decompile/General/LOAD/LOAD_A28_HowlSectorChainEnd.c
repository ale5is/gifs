#include <common.h>

int DECOMP_LOAD_HowlSectorChainEnd()
{
	int* howlChainParams;
	int howlChainState = sdata->howlChainState;
	howlChainParams = sdata->howlChainParams;

	#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
	// Some DuckStation runs leave the PSYQ HOWL completion callback pending.
	// Poll non-blockingly from the frame loop, and synthesize completion only
	// when the registered callback did not already update howlChainState.
	if ((howlChainState == 1) &&
		!(((sdata->queueReady == 0) && (sdata->ReadFileAsyncCallbackFuncPtr != 0)) ||
			(sdata->queueReady == 2) || (sdata->queueReady == 3)))
	{
		int remaining = CdReadSync(1, (u_char *)0x0);
		if (sdata->howlChainState == 1)
		{
			if (remaining == 0)
			{
				DECOMP_LOAD_HowlCallback(CdlComplete);
			}
			else if (remaining < 0)
			{
				DECOMP_LOAD_HowlCallback(CdlDiskError);
			}
		}
		howlChainState = sdata->howlChainState;
	}
	#endif
	
	if(howlChainState == -1)
	{
		#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
		if (((sdata->queueReady == 0) && (sdata->ReadFileAsyncCallbackFuncPtr != 0)) ||
			(sdata->queueReady == 2) || (sdata->queueReady == 3))
		{
			return 0;
		}
		#endif
		DECOMP_LOAD_HowlSectorChainStart(
			howlChainParams[0], howlChainParams[1],
			howlChainParams[2], howlChainParams[3]
		);
	
		return 0;
	}
	
	return (howlChainState == 0);
}
