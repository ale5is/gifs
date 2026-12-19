#include <common.h>

#ifdef REBUILD_PS1
#define LOAD_READFILE_DEBUG_MARKER (*(volatile unsigned char*)0x8000C012)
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
	CdlLOC aCStack56[2];
	u_char auStack48[8];

	bVar1 = true;

	pcVar4 = (CdlCB)0x0;

	DECOMP_CDSYS_SetMode_StreamData();
#ifdef REBUILD_PS1
	LOAD_READFILE_DEBUG_MARKER = 0xD0;
#endif

	uVar5 = 0;

	struct BigEntry* entry = BIG_GETENTRY(bigfile);

	// get size of file from bigfile header
	*size = entry[subfileIndex].size;
#ifdef REBUILD_PS1
	LOAD_READFILE_DEBUG_MARKER = 0xD1;
#endif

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
	#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
	// The high flag bits track completed CD chunks; preserve the two game flags.
	data.currSlot.flags &= 0x0003;
	#endif

	while ((uVar5 == 0 || (!bVar1)))
	{
		uVar5 = CdControl(CdlSetloc, (u_char *)aCStack56, auStack48);
#ifdef REBUILD_PS1
			LOAD_READFILE_DEBUG_MARKER = (uVar5 != 0) ? 0xD2 : 0xD3;
#endif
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
#ifdef REBUILD_PS1
			LOAD_READFILE_DEBUG_MARKER = 0xD4;
#endif

		u_int sectorsToRead = (*size + 0x7ffU) >> 0xb;
	#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
		if ((callback != 0) && (sectorsToRead > 0x40)) sectorsToRead = 0x40;
	#endif
		uVar2 = CdRead(sectorsToRead,buf,0x80);
		uVar5 = uVar5 & uVar2;
#ifdef REBUILD_PS1
			LOAD_READFILE_DEBUG_MARKER = (uVar2 != 0) ? 0xD5 : 0xD6;
#endif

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
