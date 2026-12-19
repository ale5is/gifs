#include <common.h>

#ifdef REBUILD_PS1
#define LOAD_READFILE_DEBUG_MARKER (*(volatile unsigned char*)0x8000C012)
#endif

#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
#define LOAD_READFILE_DEBUG_REMAINING (*(volatile unsigned char*)0x8000C013)
#define LOAD_READFILE_DEBUG_CHUNK (*(volatile unsigned char*)0x8000C014)

static int GASMOX_READ_CdFileChunk(int sector, u_long *buffer, int sectors)
{
	CdlLOC location;
	u_char result[8];
	int attempts = 0;

	while (attempts < 3)
	{
		CdIntToPos(sector, &location);
		if (CdControl(CdlSetloc, (u_char *)&location, result) == 0)
		{
			attempts++;
			VSync(0);
			continue;
		}

		CdReadCallback((CdlCB)0x0);
		LOAD_READFILE_DEBUG_MARKER = 0xD7;
		LOAD_READFILE_DEBUG_CHUNK = (u_char)sectors;
		if (CdRead(sectors, buffer, 0x80) == 0)
		{
			LOAD_READFILE_DEBUG_MARKER = 0xD6;
			attempts++;
			VSync(0);
			continue;
		}

		int remaining;
		int waitFrames = 0;
		do
		{
			remaining = CdReadSync(1, (u_char *)0x0);
			LOAD_READFILE_DEBUG_REMAINING = (u_char)remaining;
			if (remaining > 0) VSync(0);
			waitFrames++;
			if (waitFrames >= 900)
			{
				LOAD_READFILE_DEBUG_MARKER = 0xDF;
				return 0;
			}
		} while (remaining > 0);

		if (remaining == 0)
		{
			LOAD_READFILE_DEBUG_MARKER = 0xD8;
			LOAD_READFILE_DEBUG_REMAINING = 0;
			return 1;
		}

		attempts++;
		VSync(0);
	}

	LOAD_READFILE_DEBUG_MARKER = 0xDE;
	return 0;
}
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
		buf = (void *)DECOMP_MEMPACK_AllocMem(*size + 0x7ffU & 0xfffff800); // "FILE"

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
	{
		sdata->ReadFileAsyncCallbackFuncPtr = callback;
		u_int totalSectors = (*size + 0x7ffU) >> 0xb;
		u_int sectorsDone = 0;
		while (sectorsDone < totalSectors)
		{
			u_int chunkSectors = totalSectors - sectorsDone;
			if (chunkSectors > 0x40) chunkSectors = 0x40;
			u_int sector = bigfile->cdpos + entry[subfileIndex].offset + sectorsDone;
			u_long *chunkBuffer = (u_long *)((char *)buf + (sectorsDone << 0xb));
			if (GASMOX_READ_CdFileChunk(sector, chunkBuffer, chunkSectors) == 0)
			{
				return (void *)0;
			}
			sectorsDone += chunkSectors;
			LOAD_READFILE_DEBUG_CHUNK = (u_char)sectorsDone;
		}
		LOAD_READFILE_DEBUG_MARKER = 0xD9;
		LOAD_READFILE_DEBUG_REMAINING = 0;
		LOAD_READFILE_DEBUG_CHUNK = 0;
		bVar1 = true;
	}
	#else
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
				#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
				// DuckStation accepts this boot-time read but does not deliver its
				// asynchronous CD callback. Complete Gasmoxian PS1 reads synchronously
				// and dispatch the normal callback once CdReadSync succeeds.
				pcVar4 = (CdlCB)0x0;
				#else
			pcVar4 = (CdlCB)&DECOMP_LOAD_ReadFileASyncCallback;
				#endif
		}

		// Save this function as a callback,
		// which does not execute the function pointer
		CdReadCallback(pcVar4);
#ifdef REBUILD_PS1
			LOAD_READFILE_DEBUG_MARKER = 0xD4;
#endif

		uVar2 = CdRead(*size + 0x7ffU >> 0xb,buf,0x80);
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
	#endif

	#if defined(REBUILD_PS1) && defined(USE_GASMOXIAN)
	if (callback != 0)
	{
		LOAD_READFILE_DEBUG_MARKER = 0xDC;
		DECOMP_LOAD_ReadFileASyncCallback(CdlComplete);
	}
	#endif

	if ((callback == 0) && (destination == (void *)0x0))
	{
		DECOMP_MEMPACK_ReallocMem(*size);
	}
	return buf;
}
