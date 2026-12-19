#include <common.h>

#ifdef USE_GASMOXIAN
#include "../AltMods/Gasmoxian/custom_tracks.h"
#endif

int DECOMP_MainDB_GetClipSize(u_int levelID, int numPlyrCurrGame)
{
#ifdef USE_GASMOXIAN
	// CTR-ModSDK's PS1_TrackROM uses a 0x4000-word clip buffer for custom
	// tracks. The LGP LEVs are larger than the retail maps; keep retail sizing
	// unchanged and apply the same capacity only to our two custom level IDs.
	if (GASMOXIAN_IS_CUSTOM_TRACK(levelID)) return 0x4000;
#endif

	if(levelID == PAPU_PYRAMID || levelID == POLAR_PASS)
		if (2 < numPlyrCurrGame)
			return 2500;
		
	if(levelID == SEWER_SPEEDWAY) return 6000;
	if(levelID == MYSTERY_CAVES) return 2500;
	if(levelID == MAIN_MENU_LEVEL) return 0x10;
	if(levelID == ADVENTURE_CHARACTER_SELECT) return 24000;

	return 3000;
}
