// SPDX-FileCopyrightText: 2026 Gasmoxian Android port contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "onlinectr_memory_bridge.h"

#include "bus.h"

namespace OnlineCTR {

EmulatorMemoryView GetEmulatorMemoryView()
{
  return {
    Bus::g_unprotected_ram,
    Bus::g_ram_size,
    Bus::g_ram_mask,
  };
}

u8* ResolvePS1Address(u32 address)
{
  const EmulatorMemoryView memory = GetEmulatorMemoryView();
  if (!memory.ram || memory.ram_size == 0)
    return nullptr;

  const u32 offset = address & memory.ram_mask;
  if (offset >= memory.ram_size)
    return nullptr;

  return memory.ram + offset;
}

} // namespace OnlineCTR
