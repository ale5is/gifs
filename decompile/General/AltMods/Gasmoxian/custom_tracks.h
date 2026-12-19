#ifndef GASMOXIAN_CUSTOM_TRACKS_H
#define GASMOXIAN_CUSTOM_TRACKS_H

// The Gasmoxian lobby reuses NTSC-U level 38 (INTRO_CORTEX).
// Custom LGP tracks occupy two otherwise-unused battle-map IDs.
#define GASMOXIAN_LOBBY_LEVEL_ID 38
#define GASMOXIAN_TRACK_HASTY_HEDGES 0x14
#define GASMOXIAN_TRACK_WUMPA_WORLD  0x15
#define GASMOXIAN_IS_CUSTOM_TRACK(id) \
	(((id) == GASMOXIAN_TRACK_HASTY_HEDGES) || ((id) == GASMOXIAN_TRACK_WUMPA_WORLD))

#endif
