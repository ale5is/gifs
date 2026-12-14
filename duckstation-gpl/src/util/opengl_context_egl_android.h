// SPDX-FileCopyrightText: 2026 Gasmoxian Android port contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "opengl_context_egl.h"

class ContextEGLAndroid final : public OpenGLContextEGL
{
public:
  explicit ContextEGLAndroid(const WindowInfo& wi) : OpenGLContextEGL(wi) {}

  static std::unique_ptr<OpenGLContext> Create(const WindowInfo& wi, std::span<const Version> versions_to_try,
                                               Error* error)
  {
    std::unique_ptr<ContextEGLAndroid> context = std::make_unique<ContextEGLAndroid>(wi);
    if (!context->Initialize(versions_to_try, error))
      return nullptr;

    return context;
  }

protected:
  EGLDisplay GetPlatformDisplay(Error* error) override
  {
    return GetFallbackDisplay(error);
  }

  EGLSurface CreatePlatformSurface(EGLConfig config, void* win, Error* error) override
  {
    return CreateFallbackSurface(config, win, error);
  }
};
