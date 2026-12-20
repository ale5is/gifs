#include <common.h>
#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
#include <gasmoxian_cd_dma.h>
#endif

void * DECOMP_LOAD_ReadFile(struct BigHeader* bigfile, u_int loadType, int subfileIndex, void *destination, int *size, void * callback)
{
	// param1 is the Pointer to CD position of BIGFILE

	u_char bVar1;
	u_int uVar2;
	int iVar3;
	CdlCB pcVar4;
	int uVar5;
	void *buf;
	void *cdDestination;
	CdlLOC aCStack56[2];
	u_char auStack48[8];

	bVar1 = true;

	pcVar4 = (CdlCB)0x0;

	DECOMP_CDSYS_SetMode_StreamData();
	uVar5 = 0;

	struct BigEntry* entry = BIG_GETENTRY(bigfile);

	// get size of file from bigfile header
	*size = entry[subfileIndex].size;

	// bigfile cdpos + subfileOffset
	CdIntToPos(bigfile->cdpos + entry[subfileIndex].offset, aCStack56);

	// if a destination pointer is not given
	if (destination == (void *)0x0)
	{
		// set flag that we used MEMPACK_AllocMem
		// to store this ReadFile somewhere random
		//DAT_80083a40 = DAT_80083a40 | 1;
		data.currSlot.flags = data.currSlot.flags | 1;

		// MEMPACK_AllocMem
		u_int allocationSize = (*size + 0x7ffU) & 0xfffff800;
	#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
		// The final asynchronous CD chunk is padded to 64 sectors.
		if ((callback != 0) && ((allocationSize >> 0xb) > 0x40)) allocationSize += 0x20000;
	#endif
		buf = (void *)DECOMP_MEMPACK_AllocMem(allocationSize); // "FILE"

		// if allocation failed
		if (buf == (void *)0x0)
		{
			// function  failed
			return (void *)0;
		}
	}

	// if destination pointer is given
	else
	{
		data.currSlot.flags = data.currSlot.flags & 0xfffe;

		// use that
		buf = destination;
	}
	cdDestination = buf;
	#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
	// The high flag bits track completed CD chunks; preserve the two game flags.
	data.currSlot.flags &= 0x0003;
	#endif

	while ((uVar5 == 0 || (!bVar1)))
	{
		uVar5 = CdControl(CdlSetloc, (u_char *)aCStack56, auStack48);
#ifdef REBUILD_PC
		uVar5 = 1;
#endif

		// If no callback function pointer is given
		if (callback == 0)
		{
			// Set function pointers to nullptr
			sdata->ReadFileAsyncCallbackFuncPtr = 0;
		}

		// If you want a callback function pointer
		// to execute after LOAD_ReadFile is done
		else
		{
			// Save the function pointer address
			sdata->ReadFileAsyncCallbackFuncPtr = callback;
			pcVar4 = (CdlCB)&DECOMP_LOAD_ReadFileASyncCallback;
		}

		// Save this function as a callback,
		// which does not execute the function pointer
		CdReadCallback(pcVar4);

		u_int sectorsToRead = (*size + 0x7ffU) >> 0xb;
	#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
		if (callback != 0)
		{
			u_int stagingAddress = GASMOXIAN_CD_DMA_STAGING_POINTER;
			sectorsToRead = GASMOXIAN_CdDmaChunkSectors((u_int)buf, 0, sectorsToRead);
			cdDestination = (void*)GASMOXIAN_CdDmaChunkDestination((u_int)buf, 0, stagingAddress);
			if ((sectorsToRead == 0) || (cdDestination == 0)) return (void*)0;
		}
	#endif
		uVar2 = CdRead(sectorsToRead,cdDestination,0x80);
		uVar5 = uVar5 & uVar2;

#ifndef REBUILD_PC
		if (callback == 0)
#endif
		{
			iVar3 = CdReadSync(0,(u_char *)0x0);
			bVar1 = iVar3 == 0;
		}
	}

	if ((callback == 0) && (destination == (void *)0x0))
	{
		DECOMP_MEMPACK_ReallocMem(*size);
	}
	return buf;
}
