#include <common.h>

#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
#define GASMOXIAN_VSYNC_DIAG(phase, frame) \
	(*(volatile u_int*)0x8000C3FC = (0x31000000 | ((phase) << 20) | ((frame) & 0xFFFF)))
#else
#define GASMOXIAN_VSYNC_DIAG(phase, frame) ((void)0)
#endif

void DECOMP_MainDrawCb_Vsync()
{
	struct GameTracker* gGT;
	#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
	{ u_int gpValue; __asm__ volatile("move %0, $gp" : "=r"(gpValue));
	  *(volatile u_int*)0x8000C3B0 = gpValue;
	  *(volatile u_int*)0x8000C3B4 = (u_int)&sdata->vsyncTillFlip;
	  *(volatile u_int*)0x8000C3B8 = (u_int)sdata->vsyncTillFlip; }
	#endif
	
	sdata->vsyncTillFlip--;
	
	gGT = sdata->gGT;
	gGT->frameTimer_VsyncCallback++;
	gGT->vSync_between_drawSync++;
		GASMOXIAN_VSYNC_DIAG(1, gGT->frameTimer_VsyncCallback);
	if ((gGT->gameMode1 & PAUSE_ALL) == 0) gGT->frameTimer_Confetti++;

	#if !defined(REBUILD_PS1) || !defined(USE_GASMOXIAN)
	// 1 unit = 1/16th millisecond
	// 1 second = ~16,000 units
	// increment timer, and reset system clock
	sdata->rcntTotalUnits += GetRCnt(0xf2000001);
	#endif
		GASMOXIAN_VSYNC_DIAG(2, gGT->frameTimer_VsyncCallback);
	#if !defined(REBUILD_PS1) || !defined(USE_GASMOXIAN)
	ResetRCnt(0xf2000001);
	#endif
		GASMOXIAN_VSYNC_DIAG(3, gGT->frameTimer_VsyncCallback);

	#if !defined(REBUILD_PS1) || !defined(USE_GASMOXIAN)
	DECOMP_howl_PlayAudio_Update();
	#endif
		GASMOXIAN_VSYNC_DIAG(4, gGT->frameTimer_VsyncCallback);

	#ifdef REBUILD_PC
	PsyX_UpdateInput();
	#endif
	
	#if !defined(REBUILD_PS1) || !defined(USE_GASMOXIAN)
		DECOMP_GAMEPAD_PollVsync(sdata->gGamepads);
	#endif
		GASMOXIAN_VSYNC_DIAG(5, gGT->frameTimer_VsyncCallback);
	return;
}
