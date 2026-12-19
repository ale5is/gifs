#include <common.h>

void DECOMP_LOAD_Callback_Overlay_233(void)
{
#ifdef REBUILD_PS1
  (*(volatile unsigned char*)0x8000C012) = 0x82;
#endif
  sdata->load_inProgress = 0;
  sdata->gGT->overlayIndex_Threads = 3;
#ifdef REBUILD_PS1
  (*(volatile unsigned char*)0x8000C012) = 0x83;
#endif
  return;
}
