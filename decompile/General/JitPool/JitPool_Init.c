#include <common.h>

#ifdef USE_GASMOXIAN
#define GASMOXIAN_JIT_DIAG(value) (*(volatile u_int*)0x8000C3FC = (u_int)(value))
#endif

void DECOMP_JitPool_Init(struct JitPool* AP, 
	int maxItems, int itemSize, char* name)
{
#ifdef USE_GASMOXIAN
	GASMOXIAN_JIT_DIAG(0xA0000000 | (((u_int)maxItems & 0xFFF) << 12) | ((u_int)itemSize & 0xFFF));
#endif
  // dont call memset, overwrite the whole thing anyway
  // dont write AP->poolSize, waste of time
  // dont pass "name" to MEMPACK

  AP->maxItems = maxItems;
  AP->itemSize = itemSize;
  AP->ptrPoolData = DECOMP_MEMPACK_AllocMem(maxItems * itemSize);
#ifdef USE_GASMOXIAN
	GASMOXIAN_JIT_DIAG(0xB0000000 | (((u_int)maxItems & 0xFFF) << 12) | ((u_int)itemSize & 0xFFF));
#endif
  DECOMP_JitPool_Clear(AP);
  return;
}
