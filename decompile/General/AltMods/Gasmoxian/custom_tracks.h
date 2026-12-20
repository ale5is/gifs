#ifndef GASMOXIAN_CUSTOM_TRACKS_H
#define GASMOXIAN_CUSTOM_TRACKS_H

// The Gasmoxian lobby reuses NTSC-U level 38 (INTRO_CORTEX). Skip retail
// intro IDs 33-41 during launcher boot so the client reaches its lobby fast.
#define GASMOXIAN_IS_INTRO_LEVEL(levelID) (((levelID) >= INTRO_RACE_TODAY) && ((levelID) <= INTRO_OXIDE))
// First-pass LGP replacement experiment: use the existing retail race IDs
// Island 1 (3) and Temple 1 (4), replacing only their 1P LEV/VRM BIGFILE pairs.
#define GASMOXIAN_TRACK_HASTY_HEDGES 0x03
#define GASMOXIAN_TRACK_WUMPA_WORLD  0x04

// Keep the existing append-only IDs separate. They remain reserved for the
// later additive-track implementation and must not select retail replacements.
#define GASMOXIAN_APPENDED_TRACK_HASTY_HEDGES 0x14
#define GASMOXIAN_APPENDED_TRACK_WUMPA_WORLD  0x15
#define GASMOXIAN_LOBBY_LEVEL_ID 38
#define GASMOXIAN_IS_CUSTOM_TRACK(id) \
	(((id) == GASMOXIAN_APPENDED_TRACK_HASTY_HEDGES) || ((id) == GASMOXIAN_APPENDED_TRACK_WUMPA_WORLD))
#define GASMOXIAN_IS_LGP_REPLACEMENT_TRACK(id) \
	(((id) == GASMOXIAN_TRACK_HASTY_HEDGES) || ((id) == GASMOXIAN_TRACK_WUMPA_WORLD))
#define GASMOXIAN_IS_LGP_TRACK(id) \
	(GASMOXIAN_IS_CUSTOM_TRACK(id) || GASMOXIAN_IS_LGP_REPLACEMENT_TRACK(id))

// This port keeps GASMODSC.BIN separate at 0x80700000. Do not let the
// expanded MEMPACK range grow across it. Two 120 KiB temporary PrimMem
// buffers live after the module, outside MEMPACK, until race stage 8 replaces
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
