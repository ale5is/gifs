#ifndef GASMOXIAN_CD_DMA_H
#define GASMOXIAN_CD_DMA_H

/* PS1 CD DMA can write only into the original 2 MiB RAM window. */
#define GASMOXIAN_CD_DMA_LIMIT       0x80200000U
#define GASMOXIAN_CD_DMA_CHUNK       0x40U
#define GASMOXIAN_CD_DMA_SHIFT       11U
#define GASMOXIAN_CD_DMA_BYTES       (GASMOXIAN_CD_DMA_CHUNK << GASMOXIAN_CD_DMA_SHIFT)

/* Reserved word in the unused tail of OnlineCTR's 0x400-byte shared block. */
#define GASMOXIAN_CD_DMA_STAGING_POINTER (*(volatile unsigned int*)0x8000C3ECU)

static inline unsigned int GASMOXIAN_CdDmaChunkSectors(
	unsigned int destination,
	unsigned int sectorsDone,
	unsigned int totalSectors)
{
	unsigned int remaining;
	unsigned int chunkSectors;
	unsigned int chunkAddress;
	unsigned int sectorsBeforeBoundary;

	if (sectorsDone >= totalSectors) return 0;

	remaining = totalSectors - sectorsDone;
	chunkSectors = (remaining > GASMOXIAN_CD_DMA_CHUNK) ? GASMOXIAN_CD_DMA_CHUNK : remaining;
	chunkAddress = destination + (sectorsDone << GASMOXIAN_CD_DMA_SHIFT);

	if (chunkAddress < GASMOXIAN_CD_DMA_LIMIT)
	{
		sectorsBeforeBoundary = (GASMOXIAN_CD_DMA_LIMIT - chunkAddress) >> GASMOXIAN_CD_DMA_SHIFT;
		if ((sectorsBeforeBoundary != 0) && (chunkSectors > sectorsBeforeBoundary))
			chunkSectors = sectorsBeforeBoundary;
	}

	return chunkSectors;
}

static inline unsigned int GASMOXIAN_CdDmaChunkDestination(
	unsigned int destination,
	unsigned int sectorsDone,
	unsigned int stagingDestination)
{
	unsigned int chunkAddress = destination + (sectorsDone << GASMOXIAN_CD_DMA_SHIFT);

	if (chunkAddress >= GASMOXIAN_CD_DMA_LIMIT) return stagingDestination;
	if (((GASMOXIAN_CD_DMA_LIMIT - chunkAddress) >> GASMOXIAN_CD_DMA_SHIFT) == 0)
		return stagingDestination;

	return chunkAddress;
}

#endif
