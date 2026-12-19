#include <common.h>

#ifdef REBUILD_PS1
// Keep the nested HOWL marker separate from LOAD_TenStages' C012 marker.
#define HOWL_CHAIN_END_DEBUG_MARKER (*(volatile unsigned char*)0x8000C02F)
#endif

int DECOMP_LOAD_HowlSectorChainEnd()
{
	int* howlChainParams;
	int howlChainState = sdata->howlChainState;
	howlChainParams = sdata->howlChainParams;
	#ifdef REBUILD_PS1
	HOWL_CHAIN_END_DEBUG_MARKER = 0xB3;
	#endif
	
	if(howlChainState == -1)
	{
		#ifdef REBUILD_PS1
		HOWL_CHAIN_END_DEBUG_MARKER = 0xB4;
		#endif
		DECOMP_LOAD_HowlSectorChainStart(
			howlChainParams[0], howlChainParams[1],
			howlChainParams[2], howlChainParams[3]
		);
		#ifdef REBUILD_PS1
		HOWL_CHAIN_END_DEBUG_MARKER = 0xB5;
		#endif
	
		return 0;
	}
	#ifdef REBUILD_PS1
	HOWL_CHAIN_END_DEBUG_MARKER = (howlChainState == 0) ? 0xB6 : 0xB7;
	#endif
	
	return (howlChainState == 0);
}
