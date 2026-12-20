#include <assert.h>
#include <stdio.h>

#include "../../include/gasmoxian_cd_dma.h"

int main(void)
{
	const unsigned int staging = 0x800C1000U;
	const unsigned int boundaryBuffer = 0x801E8F48U;

	/* The observed lobby VRM fits 46 sectors before the 2 MiB DMA boundary. */
	assert(GASMOXIAN_CdDmaChunkSectors(boundaryBuffer, 0U, 113U) == 46U);
	assert(GASMOXIAN_CdDmaChunkDestination(boundaryBuffer, 0U, staging) == boundaryBuffer);

	/* Remaining sectors are staged; 64-sector chunks remain within the low buffer. */
	assert(GASMOXIAN_CdDmaChunkSectors(boundaryBuffer, 46U, 113U) == 64U);
	assert(GASMOXIAN_CdDmaChunkDestination(boundaryBuffer, 46U, staging) == staging);
	assert(GASMOXIAN_CdDmaChunkSectors(boundaryBuffer, 110U, 113U) == 3U);
	assert(GASMOXIAN_CdDmaChunkDestination(boundaryBuffer, 110U, staging) == staging);

	/* Ordinary reads below the boundary keep using the destination directly. */
	assert(GASMOXIAN_CdDmaChunkSectors(0x80100000U, 0U, 200U) == 64U);
	assert(GASMOXIAN_CdDmaChunkDestination(0x80100000U, 0U, staging) == 0x80100000U);
	assert(GASMOXIAN_CdDmaChunkSectors(0x801FF800U, 0U, 4U) == 1U);
	assert(GASMOXIAN_CdDmaChunkDestination(0x801FF800U, 0U, staging) == 0x801FF800U);

	/* An address with less than one full sector before the boundary uses staging. */
	assert(GASMOXIAN_CdDmaChunkSectors(0x801FFFFCU, 0U, 17U) == 17U);
	assert(GASMOXIAN_CdDmaChunkDestination(0x801FFFFCU, 0U, staging) == staging);
	assert(GASMOXIAN_CdDmaChunkSectors(0x80200000U, 0U, 17U) == 17U);
	assert(GASMOXIAN_CdDmaChunkDestination(0x80200000U, 0U, staging) == staging);

	assert(GASMOXIAN_CdDmaChunkSectors(0x80210000U, 96U, 113U) == 17U);
	assert(GASMOXIAN_CdDmaChunkSectors(0x80210000U, 113U, 113U) == 0U);

	puts("PS1 CD DMA boundary chunk tests passed.");
	return 0;
}
