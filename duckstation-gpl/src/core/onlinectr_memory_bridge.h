// SPDX-FileCopyrightText: 2026 Gasmoxian Android port contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "common/types.h"

namespace OnlineCTR {

struct EmulatorMemoryView
{
  u8* ram;
  u32 ram_size;
  u32 ram_mask;
};

EmulatorMemoryView GetEmulatorMemoryView();
u8* ResolvePS1Address(u32 address);

} // namespace OnlineCTR
