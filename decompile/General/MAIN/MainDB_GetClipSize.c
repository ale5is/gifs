#include <common.h>

#ifdef USE_GASMOXIAN
#include "../AltMods/Gasmoxian/custom_tracks.h"
#endif

int DECOMP_MainDB_GetClipSize(u_int levelID, int numPlyrCurrGame)
{
#ifdef USE_GASMOXIAN
		// CTR-ModSDK's PS1_TrackROM uses a 0x4000-word clip buffer for LGP
		// tracks. The replacement LEVs are larger than retail; appended IDs keep
		// the same capacity. Unrelated retail maps retain their original sizing.
		if (GASMOXIAN_IS_LGP_TRACK(levelID)) return 0x4000;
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
