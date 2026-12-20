#ifndef GASMOXIAN_CUSTOM_TRACKS_H
#define GASMOXIAN_CUSTOM_TRACKS_H

// The Gasmoxian lobby reuses NTSC-U level 38 (INTRO_CORTEX). Skip retail
// intro IDs 33-41 during launcher boot so the client reaches its lobby fast.
#define GASMOXIAN_IS_INTRO_LEVEL(levelID) (((levelID) >= INTRO_RACE_TODAY) && ((levelID) <= INTRO_OXIDE))
// The Gasmoxian menu repurposes retail level IDs PARKING_LOT (20) and
// SKULL_ROCK (21). Their original BIGFILE entries remain intact, but these
// IDs select the appended LGP assets while Gasmoxian is active.
#define GASMOXIAN_LOBBY_LEVEL_ID 38

enum GasmoxianCustomTrackMode
{
	GASMOXIAN_TRACK_MODE_RACE = 0,
	GASMOXIAN_TRACK_MODE_BATTLE = 1
};

#include "custom_tracks_registry.h"

// The generated registry combines LRGP2 retail-slot replacements with
// Gasmoxian's appended LGP tracks. Each record carries its race/battle mode.
struct GasmoxianCustomTrack
{
	int levelID;
	int levBigfileIndex;
	int vrmBigfileIndex;
	const char* displayName;
	enum GasmoxianCustomTrackMode mode;
};

#define GASMOXIAN_TRACK_ENTRY(id, lev, vrm, name, mode) { id, lev, vrm, name, mode },
static const struct GasmoxianCustomTrack GASMOXIAN_CUSTOM_TRACKS[] =
{
	GASMOXIAN_CUSTOM_TRACK_LIST(GASMOXIAN_TRACK_ENTRY)
};
#undef GASMOXIAN_TRACK_ENTRY

#define GASMOXIAN_CUSTOM_TRACK_COUNT \
	(sizeof(GASMOXIAN_CUSTOM_TRACKS) / sizeof(GASMOXIAN_CUSTOM_TRACKS[0]))

static const struct GasmoxianCustomTrack* GASMOXIAN_FindCustomTrack(int levelID)
{
	int i;
	for (i = 0; i < GASMOXIAN_CUSTOM_TRACK_COUNT; i++)
	{
		if (GASMOXIAN_CUSTOM_TRACKS[i].levelID == levelID)
			return &GASMOXIAN_CUSTOM_TRACKS[i];
	}
	return 0;
}

#define GASMOXIAN_IS_CUSTOM_TRACK(id) (GASMOXIAN_FindCustomTrack(id) != 0)

static int GASMOXIAN_IsCustomTrackMode(int levelID, enum GasmoxianCustomTrackMode mode)
{
	const struct GasmoxianCustomTrack* track = GASMOXIAN_FindCustomTrack(levelID);
	return (track != 0) && (track->mode == mode);
}

#define GASMOXIAN_IS_CUSTOM_RACE_TRACK(id) \
	(GASMOXIAN_IsCustomTrackMode((id), GASMOXIAN_TRACK_MODE_RACE))
#define GASMOXIAN_IS_CUSTOM_BATTLE_TRACK(id) \
	(GASMOXIAN_IsCustomTrackMode((id), GASMOXIAN_TRACK_MODE_BATTLE))

// This port keeps GASMODSC.BIN separate at 0x80700000. Do not let the
// expanded MEMPACK range grow across it. Two 120 KiB temporary PrimMem
// buffers live after the module, outside MEMPACK, until level stage 8 replaces
// them with the normal dynamic buffers.
#define GASMOXIAN_MEMPACK_END       0x80700000
#define GASMOXIAN_MODULE_BASE       0x80700000
#define GASMOXIAN_MODULE_MAX_SIZE   0x000A0000
#define GASMOXIAN_PRIMMEM_BASE      0x807A0000
#define GASMOXIAN_PRIMMEM_SIZE      0x0001E000
#define GASMOXIAN_RAM_END           0x80800000
#define GASMOXIAN_STACK_GUARD       0x00024000

#if defined(REBUILD_PS1)
_Static_assert(GASMOXIAN_PRIMMEM_BASE >= GASMOXIAN_MODULE_BASE + GASMOXIAN_MODULE_MAX_SIZE,
	"Gasmoxian PrimMem must start after the reserved module range");
_Static_assert(GASMOXIAN_PRIMMEM_BASE + (2 * GASMOXIAN_PRIMMEM_SIZE) <=
	GASMOXIAN_RAM_END - GASMOXIAN_STACK_GUARD,
	"Gasmoxian PrimMem must not overlap the PS1 stack guard");
#endif

#endif
