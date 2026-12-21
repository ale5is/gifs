#include <common.h>

#ifdef USE_GASMOXIAN
#define GASMOXIAN_MEMCARD_DIAG(value) (*(volatile u_int*)0x8000C3F8 = (u_int)(value))
#endif

//- creates 8 events (4 per card?)
//- calls InitCARD and StartCARD
void DECOMP_MEMCARD_InitCard(void)
{
    // This section was copy/pasted by Naughty Dog,
    // psx\sample\memcard\CARD\CARD.C lines 84 to 101

    // -------------------------------------------
    #ifdef USE_GASMOXIAN
    GASMOXIAN_MEMCARD_DIAG(0xB0070030);
    #endif
    EnterCriticalSection();
    #ifdef USE_GASMOXIAN
    GASMOXIAN_MEMCARD_DIAG(0xB0070031);
    #endif
    sdata->SwCARD_EvSpIOE = OpenEvent(SwCARD, EvSpIOE, EvMdNOINTR, NULL);
    sdata->SwCARD_EvSpERROR = OpenEvent(SwCARD, EvSpERROR, EvMdNOINTR, NULL);
    sdata->SwCARD_EvSpTIMOUT = OpenEvent(SwCARD, EvSpTIMOUT, EvMdNOINTR, NULL);
    sdata->SwCARD_EvSpNEW = OpenEvent(SwCARD, EvSpNEW, EvMdNOINTR, NULL);
    sdata->HwCARD_EvSpIOE = OpenEvent(HwCARD, EvSpIOE, EvMdNOINTR, NULL);
    sdata->HwCARD_EvSpERROR = OpenEvent(HwCARD, EvSpERROR, EvMdNOINTR, NULL);
    sdata->HwCARD_EvSpTIMOUT = OpenEvent(HwCARD, EvSpTIMOUT, EvMdNOINTR, NULL);
    sdata->HwCARD_EvSpNEW = OpenEvent(HwCARD, EvSpNEW, EvMdNOINTR, NULL);
    #ifdef USE_GASMOXIAN
    GASMOXIAN_MEMCARD_DIAG(0xB0070032);
    #endif
    EnableEvent(sdata->SwCARD_EvSpIOE);
    #ifdef USE_GASMOXIAN
    GASMOXIAN_MEMCARD_DIAG(0xB0070039);
    #endif
    EnableEvent(sdata->SwCARD_EvSpERROR);
    #ifdef USE_GASMOXIAN
    GASMOXIAN_MEMCARD_DIAG(0xB007003A);
    #endif
    EnableEvent(sdata->SwCARD_EvSpTIMOUT);
    #ifdef USE_GASMOXIAN
    GASMOXIAN_MEMCARD_DIAG(0xB007003B);
    #endif
    EnableEvent(sdata->SwCARD_EvSpNEW);
    #ifdef USE_GASMOXIAN
    GASMOXIAN_MEMCARD_DIAG(0xB007003C);
    #endif
    EnableEvent(sdata->HwCARD_EvSpIOE);
    #ifdef USE_GASMOXIAN
    GASMOXIAN_MEMCARD_DIAG(0xB007003D);
    #endif
    EnableEvent(sdata->HwCARD_EvSpERROR);
    #ifdef USE_GASMOXIAN
    GASMOXIAN_MEMCARD_DIAG(0xB007003E);
    #endif
    EnableEvent(sdata->HwCARD_EvSpTIMOUT);
    #ifdef USE_GASMOXIAN
    GASMOXIAN_MEMCARD_DIAG(0xB007003F);
    #endif
    EnableEvent(sdata->HwCARD_EvSpNEW);
    #ifdef USE_GASMOXIAN
    GASMOXIAN_MEMCARD_DIAG(0xB0070040);
    #endif
    #ifdef USE_GASMOXIAN
    GASMOXIAN_MEMCARD_DIAG(0xB0070033);
    #endif
    ExitCriticalSection();
    #ifdef USE_GASMOXIAN
    GASMOXIAN_MEMCARD_DIAG(0xB0070034);
    #endif
    // -------------------------------------------

    InitCARD(0);
    #ifdef USE_GASMOXIAN
    GASMOXIAN_MEMCARD_DIAG(0xB0070035);
    #endif
    StartCARD();
    #ifdef USE_GASMOXIAN
    GASMOXIAN_MEMCARD_DIAG(0xB0070036);
    #endif
    _bu_init();
    #ifdef USE_GASMOXIAN
    GASMOXIAN_MEMCARD_DIAG(0xB0070037);
    #endif
	
    // This tells us a memory card exists,
    // If it is set to 0 with Cheat Engine,
    // the game will think the card is unformatted
    sdata->memcardStatusFlags = 1;
    #ifdef USE_GASMOXIAN
    GASMOXIAN_MEMCARD_DIAG(0xB0070038);
    #endif
    return;
}

#ifdef USE_GASMOXIAN
#undef GASMOXIAN_MEMCARD_DIAG
#endif
