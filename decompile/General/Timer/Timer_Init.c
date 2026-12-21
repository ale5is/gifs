#include <common.h>

#ifdef USE_GASMOXIAN
#define GASMOXIAN_TIMER_DIAG(value) (*(volatile u_int*)0x8000C3F8 = (u_int)(value))
#endif

void DECOMP_Timer_Init()
{
  EnterCriticalSection();
  #ifdef USE_GASMOXIAN
  GASMOXIAN_TIMER_DIAG(0xB0070041);
  #endif
  StopRCnt(DescRC+1);
  #ifdef USE_GASMOXIAN
  GASMOXIAN_TIMER_DIAG(0xB0070042);
  #endif
  SetRCnt(DescRC+1,0xffff,0x2000);
  #ifdef USE_GASMOXIAN
  GASMOXIAN_TIMER_DIAG(0xB0070043);
  #endif
  StartRCnt(DescRC+1);
  #ifdef USE_GASMOXIAN
  GASMOXIAN_TIMER_DIAG(0xB0070044);
  #endif
  ExitCriticalSection();
  #ifdef USE_GASMOXIAN
  GASMOXIAN_TIMER_DIAG(0xB0070045);
  #undef GASMOXIAN_TIMER_DIAG
  #endif
}
