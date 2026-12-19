#include <common.h>

void DECOMP_LOAD_Callback_DriverModels(struct LoadQueueSlot* lqs)
{
#ifdef REBUILD_PS1
  (*(volatile unsigned char*)0x8000C012) = 0x95;
#endif
  sdata->load_inProgress = 0;
  sdata->ptrMPK = lqs->ptrDestination;
#ifdef REBUILD_PS1
  (*(volatile unsigned char*)0x8000C012) = 0x96;
#endif
  return;
}
