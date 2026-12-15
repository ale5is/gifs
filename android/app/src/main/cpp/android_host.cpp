#include <android/log.h>
#include <android/native_window.h>
#include <android/native_window_jni.h>
#include <jni.h>

#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
#include <aaudio/AAudio.h>
#include <SLES/OpenSLES.h>
#include <SLES/OpenSLES_Android.h>
#endif

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <csignal>
#include <deque>
#include <cstdio>
#include <cstdlib>
#include <ctime>
#include <cstring>
#include <exception>
#include <future>
#include <functional>
#include <memory>
#include <mutex>
#include <optional>
#include <stdexcept>
#include <string>
#include <string_view>
#include <thread>
#include <vector>

#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
#include "common/error.h"
#include "common/file_system.h"
#include "common/heap_array.h"
#include "common/crash_handler.h"
#include "common/memmap.h"
#include "common/memory_settings_interface.h"
#include "common/path.h"
#include "common/settings_interface.h"
#include "common/small_string.h"
#include "core/achievements.h"
#include "core/bus.h"
#include "core/controller.h"
#include "core/analog_controller.h"
#include "core/pad.h"
#ifndef ONLINECTR_DUCKSTATION_GPL
#include "core/core_private.h"
#endif
#include "core/cpu_core.h"
#include "core/game_list.h"
#include "core/gpu_backend.h"
#include "core/host.h"
#include "core/input_types.h"
#ifndef ONLINECTR_DUCKSTATION_GPL
#include "core/performance_counters.h"
#endif
#include "core/settings.h"
#include "core/system.h"
#ifndef ONLINECTR_DUCKSTATION_GPL
#include "core/system_private.h"
#include "core/video_thread_private.h"
#endif
#include "util/audio_stream.h"
#include "util/http_downloader.h"
#include "util/imgui_fullscreen.h"
#include "util/input_manager.h"
#include "util/input_source.h"
#include "util/page_fault_handler.h"
#include "util/platform_misc.h"
#ifndef ONLINECTR_DUCKSTATION_GPL
#include "util/translation.h"
#endif
#include "util/window_info.h"
#endif

#ifndef ONLINECTR_DUCKSTATION_GPL
namespace Host
{
void RunOnCoreThread(std::function<void()> function, bool block);
void PumpMessagesOnCoreThread();
}
#endif

#ifdef ONLINECTR_DUCKSTATION_GPL
BEGIN_HOTKEY_LIST(g_host_hotkeys)
END_HOTKEY_LIST()

namespace FullscreenUI {
bool Initialize()
{
  return false;
}

bool IsInitialized()
{
  return false;
}

bool HasActiveWindow()
{
  return false;
}

void CheckForConfigChanges(const Settings& old_settings) {}
void OnSystemStarted() {}
void OnSystemPaused() {}
void OnSystemResumed() {}
void OnSystemDestroyed() {}
void Shutdown() {}
void Render() {}
} // namespace FullscreenUI

namespace ImGuiFullscreen {
void GetChoiceDialogHelpText(SmallStringBase& dest) {}
void GetFileSelectorHelpText(SmallStringBase& dest) {}
void GetInputDialogHelpText(SmallStringBase& dest) {}
} // namespace ImGuiFullscreen

namespace PlatformMisc {
void SuspendScreensaver() {}
void ResumeScreensaver() {}
size_t GetRuntimePageSize()
{
  return static_cast<size_t>(sysconf(_SC_PAGESIZE));
}
bool PlaySoundAsync(const char* path)
{
  return false;
}
} // namespace PlatformMisc

class NullAndroidInputSource final : public InputSource
{
public:
  bool Initialize(SettingsInterface& si, std::unique_lock<std::mutex>& settings_lock) override { return true; }
  void UpdateSettings(SettingsInterface& si, std::unique_lock<std::mutex>& settings_lock) override {}
  bool ReloadDevices() override { return true; }
  void Shutdown() override {}
  void PollEvents() override {}
  std::optional<InputBindingKey> ParseKeyString(std::string_view device, std::string_view binding) override
  {
    return std::nullopt;
  }
  TinyString ConvertKeyToString(InputBindingKey key) override { return TinyString(); }
  TinyString ConvertKeyToIcon(InputBindingKey key) override { return TinyString(); }
  std::vector<std::pair<std::string, std::string>> EnumerateDevices() override { return {}; }
  std::vector<InputBindingKey> EnumerateMotors() override { return {}; }
  bool GetGenericBindingMapping(std::string_view device, GenericInputBindingMapping* mapping) override { return false; }
  void UpdateMotorState(InputBindingKey key, float intensity) override {}
};

std::unique_ptr<InputSource> InputSource::CreateAndroidSource()
{
  return std::make_unique<NullAndroidInputSource>();
}

namespace InputManager {
std::optional<u32> ConvertHostKeyboardStringToCode(std::string_view str)
{
  return std::nullopt;
}

std::optional<std::string> ConvertHostKeyboardCodeToString(u32 code)
{
  return std::nullopt;
}

const char* ConvertHostKeyboardCodeToIcon(u32 code)
{
  return nullptr;
}
} // namespace InputManager
#endif

namespace {

constexpr const char* LOG_TAG = "OnlineCTRDuckStation";

std::mutex s_state_mutex;
ANativeWindow* s_window = nullptr;
std::string s_files_dir;
std::string s_cache_dir;
std::string s_game_path;
std::string s_bios_path;
std::string s_player_name;
std::string s_renderer = "Vulkan";
std::string s_audio_backend = "AAudio";
std::atomic<int> s_game_language{0};
int s_game_region = -1;
int s_graphics_preset = 1;
int s_game_audio_volume = 100;
std::atomic<bool> s_show_fps{false};
std::string s_control_bindings;
std::string s_private_server_host;
int s_surface_width = 0;
int s_surface_height = 0;
float s_surface_density = 1.0f;
bool s_initialized = false;
bool s_paused = false;
bool s_fast_boot = true;
bool s_fullscreen = true;
bool s_stretch_display = false;
bool s_show_touch_controls = true;
int s_state_slot = 1;
int s_private_server_port = 64001;
int s_network_mode = 1;
#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
std::thread s_core_thread;
bool s_core_initialized = false;
std::atomic<bool> s_core_thread_stop_requested{false};
std::string s_last_core_status = "not started";
bool s_signal_handlers_installed = false;
std::array<float, static_cast<size_t>(AnalogController::Button::Analog)> s_pad_button_state{};
float s_pad_left_x = 0.0f;
float s_pad_left_y = 0.0f;
std::mutex s_pad_state_mutex;
void AppendPersistentLog(const std::string& text);
struct CPUThreadTask
{
  std::function<void()> function;
  std::shared_ptr<std::promise<void>> completion;
};
std::mutex s_cpu_task_mutex;
std::deque<CPUThreadTask> s_cpu_tasks;
std::thread::id s_cpu_thread_id;
bool s_cpu_thread_active = false;

class CPUThreadRegistration
{
public:
  CPUThreadRegistration()
  {
    std::lock_guard lock(s_cpu_task_mutex);
    s_cpu_thread_id = std::this_thread::get_id();
    s_cpu_thread_active = true;
  }

  ~CPUThreadRegistration()
  {
    std::deque<CPUThreadTask> abandoned;
    {
      std::lock_guard lock(s_cpu_task_mutex);
      s_cpu_thread_active = false;
      s_cpu_thread_id = {};
      abandoned.swap(s_cpu_tasks);
    }
    const std::exception_ptr stopped = std::make_exception_ptr(
        std::runtime_error("DuckStation CPU thread stopped before queued work was executed"));
    for (CPUThreadTask& task : abandoned)
    {
      if (task.completion)
      {
        try { task.completion->set_exception(stopped); } catch (...) {}
      }
    }
  }
};

#ifdef ONLINECTR_DUCKSTATION_GPL
class CPUThreadShutdownGuard
{
public:
  ~CPUThreadShutdownGuard() { System::Internal::CPUThreadShutdown(); }
};
#else
class CoreThreadShutdownGuard
{
public:
  ~CoreThreadShutdownGuard() { Core::CoreThreadShutdown(); }
};
#endif

void QueueCPUThreadTask(std::function<void()> function, bool block)
{
  if (!function)
    return;

  bool run_inline = false;
  std::shared_ptr<std::promise<void>> completion;
  std::future<void> result;
  {
    std::lock_guard lock(s_cpu_task_mutex);
    if (!s_cpu_thread_active || s_cpu_thread_id == std::this_thread::get_id())
    {
      run_inline = true;
    }
    else
    {
      if (block)
      {
        completion = std::make_shared<std::promise<void>>();
        result = completion->get_future();
      }
      s_cpu_tasks.push_back({std::move(function), completion});
    }
  }

  if (run_inline)
  {
    function();
    return;
  }

  if (block)
  {
    try
    {
      result.get();
    }
    catch (const std::exception& e)
    {
      AppendPersistentLog(std::string("[!] DuckStation CPU-thread task failed: ") + e.what() + "\n");
    }
    catch (...)
    {
      AppendPersistentLog("[!] DuckStation CPU-thread task failed with an unknown exception\n");
    }
  }
}

void PumpCPUThreadTasks()
{
  for (;;)
  {
    CPUThreadTask task;
    {
      std::lock_guard lock(s_cpu_task_mutex);
      if (s_cpu_tasks.empty())
        return;
      task = std::move(s_cpu_tasks.front());
      s_cpu_tasks.pop_front();
    }

    try
    {
      task.function();
      if (task.completion)
        task.completion->set_value();
    }
    catch (...)
    {
      if (task.completion)
      {
        try { task.completion->set_exception(std::current_exception()); } catch (...) {}
      }
      else
      {
        AppendPersistentLog("[!] Queued DuckStation CPU-thread task threw an exception\n");
      }
    }
  }
}

void RunOnEmulationThread(std::function<void()> function, bool block)
{
#ifdef ONLINECTR_DUCKSTATION_GPL
  Host::RunOnCPUThread(std::move(function), block);
#else
  Host::RunOnCoreThread(std::move(function), block);
#endif
}
#ifdef ONLINECTR_DUCKSTATION_GPL
std::unique_ptr<MemorySettingsInterface> s_base_settings_interface;
#endif
#endif

std::string JStringToString(JNIEnv* env, jstring value)
{
  if (!value)
    return {};

  const char* chars = env->GetStringUTFChars(value, nullptr);
  if (!chars)
    return {};

  std::string result(chars);
  env->ReleaseStringUTFChars(value, chars);
  return result;
}

void ReleaseSurfaceLocked()
{
  if (s_window)
  {
    ANativeWindow_release(s_window);
    s_window = nullptr;
  }
}

void LogStateLocked(const char* event)
{
#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
  const int duckstation_state = static_cast<int>(System::GetState());
#else
  const int duckstation_state = -1;
#endif
  __android_log_print(ANDROID_LOG_INFO, LOG_TAG,
                      "%s initialized=%d paused=%d core_state=%d surface=%dx%d density=%.2f renderer=%s audio=%s fast_boot=%d fullscreen=%d "
                      "stretch=%d touch_controls=%d game=%s bios=%s player=%s controls=%s",
                      event, s_initialized ? 1 : 0, s_paused ? 1 : 0, duckstation_state, s_surface_width, s_surface_height,
                      s_surface_density, s_renderer.c_str(), s_audio_backend.c_str(), s_fast_boot ? 1 : 0, s_fullscreen ? 1 : 0,
                      s_stretch_display ? 1 : 0, s_show_touch_controls ? 1 : 0, s_game_path.c_str(),
                      s_bios_path.c_str(), s_player_name.c_str(), s_control_bindings.c_str());
}

void AppendPersistentLog(const std::string& text)
{
  if (s_files_dir.empty())
    return;

  const std::string path = s_files_dir + "/Gasmoxian-last-log.txt";
  std::string existing;
  if (FILE* read_fp = std::fopen(path.c_str(), "rb"))
  {
    char buffer[4096];
    size_t count = 0;
    while ((count = std::fread(buffer, 1, sizeof(buffer), read_fp)) > 0)
      existing.append(buffer, count);
    std::fclose(read_fp);
  }

  for (size_t position = existing.find(text); position != std::string::npos; position = existing.find(text, position))
    existing.erase(position, text.size());
  existing += text;

  if (FILE* fp = std::fopen(path.c_str(), "wb"))
  {
    std::fwrite(existing.data(), 1, existing.size(), fp);
    std::fclose(fp);
  }
}

void ApplyCachedPadState()
{
#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
  std::array<float, static_cast<size_t>(AnalogController::Button::Analog)> button_state{};
  float left_x = 0.0f;
  float left_y = 0.0f;
  {
    std::lock_guard lock(s_pad_state_mutex);
    button_state = s_pad_button_state;
    left_x = s_pad_left_x;
    left_y = s_pad_left_y;
  }

  Controller* controller = Pad::GetController(0);
  if (!controller)
    return;

  for (u32 i = 0; i < static_cast<u32>(button_state.size()); i++)
    controller->SetBindState(i, button_state[i]);

  const float x = std::clamp(left_x, -1.0f, 1.0f);
  const float y = std::clamp(left_y, -1.0f, 1.0f);
  constexpr u32 half_axis_base = static_cast<u32>(AnalogController::Button::Count);
  controller->SetBindState(half_axis_base + static_cast<u32>(AnalogController::HalfAxis::LLeft),
                           x < -0.01f ? -x : 0.0f);
  controller->SetBindState(half_axis_base + static_cast<u32>(AnalogController::HalfAxis::LRight),
                           x > 0.01f ? x : 0.0f);
  controller->SetBindState(half_axis_base + static_cast<u32>(AnalogController::HalfAxis::LUp),
                           y < -0.01f ? -y : 0.0f);
  controller->SetBindState(half_axis_base + static_cast<u32>(AnalogController::HalfAxis::LDown),
                           y > 0.01f ? y : 0.0f);
#endif
}

void ClearCachedPadState()
{
#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
  {
    std::lock_guard lock(s_pad_state_mutex);
    s_pad_button_state.fill(0.0f);
    s_pad_left_x = 0.0f;
    s_pad_left_y = 0.0f;
  }
  if (System::IsValid())
    RunOnEmulationThread([]() { ApplyCachedPadState(); }, true);
#endif
}

void SetPadButtonState(int button, bool pressed)
{
#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
  if (button < 0 || button >= static_cast<int>(AnalogController::Button::Analog))
    return;

  std::lock_guard lock(s_pad_state_mutex);
  s_pad_button_state[static_cast<size_t>(button)] = pressed ? 1.0f : 0.0f;
#endif
}

void SetPadAnalogState(float left_x, float left_y)
{
#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
  const float x = std::clamp(left_x, -1.0f, 1.0f);
  const float y = std::clamp(left_y, -1.0f, 1.0f);
  std::lock_guard lock(s_pad_state_mutex);
  s_pad_left_x = x;
  s_pad_left_y = y;
#endif
}

void NativeSignalHandler(int signal_number)
{
  const std::string message = std::string("[!] Native fatal signal in DuckStation core: signal=") +
                              std::to_string(signal_number) + " lastStatus=" + s_last_core_status + "\n";
  __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "%s", message.c_str());
  AppendPersistentLog(message);
  std::_Exit(128 + signal_number);
}

void InstallSignalHandlersLocked()
{
  if (s_signal_handlers_installed)
    return;
  s_signal_handlers_installed = true;
  std::signal(SIGABRT, NativeSignalHandler);
  // Do not intercept SIGSEGV/SIGBUS here. DuckStation's CPU/JIT code can rely on
  // platform page-fault handling, and replacing those handlers made the embedded
  // port exit with signal 11 instead of letting DuckStation handle or report it.
}

#ifdef ONLINECTR_DUCKSTATION_CORE_LINK

extern "C" void OnlineCtrClientStart(char* ram, const char* player_name);
extern "C" void OnlineCtrClientConfigure(const char* private_server_host, int private_server_port, int network_mode,
                                          int game_region);
extern "C" void OnlineCtrClientStop();
extern "C" void OnlineCtrClientEnableStart();
extern "C" const char* OnlineCtrClientGetStatus();

void LogDuckError(const char* event, const Error& error)
{
  s_last_core_status = std::string(event) + " failed: " + error.GetDescription();
  __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "%s failed: %s", event, error.GetDescription().c_str());
  AppendPersistentLog(std::string("[!] DuckStation native error: ") + s_last_core_status + "\n");
}

GPURenderer GetConfiguredRendererLocked()
{
  return Settings::ParseRendererName(s_renderer.c_str()).value_or(GPURenderer::Software);
}

AudioBackend GetConfiguredAudioBackendLocked()
{
  if (s_audio_backend == "Muted")
    return AudioBackend::Null;

  return AudioStream::ParseBackendName(s_audio_backend.c_str()).value_or(AudioBackend::AAudio);
}

const char* GetControllerName(ControllerType type)
{
#ifdef ONLINECTR_DUCKSTATION_GPL
  const Controller::ControllerInfo* info = Controller::GetControllerInfo(type);
  return info ? info->name : "None";
#else
  return Controller::GetControllerInfo(type).name;
#endif
}

void ConfigureBaseSettingsLocked(SettingsInterface& si)
{
  si.SetStringValue("GPU", "Renderer", Settings::GetRendererName(GetConfiguredRendererLocked()));
  si.SetBoolValue("GPU", "DisableShaderCache", true);
  si.SetBoolValue("GPU", "UseThread", false);
  const int graphics_preset = std::clamp(s_graphics_preset, 0, 4);
  si.SetIntValue("GPU", "ResolutionScale", graphics_preset + 1);
  si.SetStringValue("GPU", "TextureFilter", graphics_preset == 0 ? "Nearest" : "Bilinear");
  si.SetStringValue("GPU", "SpriteTextureFilter", graphics_preset == 0 ? "Nearest" : "Bilinear");
  si.SetBoolValue("GPU", "PGXPEnable", graphics_preset >= 2);
  si.SetBoolValue("GPU", "PGXPTextureCorrection", graphics_preset >= 2);
  si.SetStringValue("Audio", "Backend", AudioStream::GetBackendName(GetConfiguredAudioBackendLocked()));
  si.SetBoolValue("Audio", "OutputMuted", GetConfiguredAudioBackendLocked() == AudioBackend::Null);
  si.SetUIntValue("Audio", "OutputVolume", static_cast<u32>(s_game_audio_volume));
  si.SetUIntValue("Audio", "FastForwardVolume", static_cast<u32>(s_game_audio_volume));
  si.SetStringValue("Pad1", "Type", GetControllerName(ControllerType::AnalogController));
  si.SetStringValue("Pad2", "Type", GetControllerName(ControllerType::None));
  si.SetStringValue("Pad3", "Type", GetControllerName(ControllerType::None));
  si.SetStringValue("Pad4", "Type", GetControllerName(ControllerType::None));
  si.SetStringValue("Pad5", "Type", GetControllerName(ControllerType::None));
  si.SetStringValue("Pad6", "Type", GetControllerName(ControllerType::None));
  si.SetStringValue("Pad7", "Type", GetControllerName(ControllerType::None));
  si.SetStringValue("Pad8", "Type", GetControllerName(ControllerType::None));
  si.SetStringValue("MemoryCards", "Card1Type", Settings::GetMemoryCardTypeName(MemoryCardType::PerGameTitle));
  si.SetStringValue("MemoryCards", "Card2Type", Settings::GetMemoryCardTypeName(MemoryCardType::None));
  si.SetStringValue("ControllerPorts", "MultitapMode", Settings::GetMultitapModeName(MultitapMode::Disabled));
  si.SetBoolValue("Main", "ApplyGameSettings", false);
  si.SetBoolValue("Main", "EnableDiscordPresence", false);
  si.SetBoolValue("Main", "PauseOnFocusLoss", false);
  si.SetBoolValue("Main", "SaveStateOnExit", false);
  si.SetFloatValue("Main", "EmulationSpeed", 1.0f);
  si.SetBoolValue("Console", "Enable8MBRAM", true);
  si.SetBoolValue("Cheats", "EnableCheats", false);
  si.SetBoolValue("Cheats", "LoadCheatsFromDatabase", false);
  si.SetStringValue("CPU", "ExecutionMode", "Recompiler");
  si.SetStringValue("CPU", "FastmemMode", "LUT");
  si.SetBoolValue("CPU", "OverclockEnable", true);
  si.SetIntValue("CPU", "OverclockNumerator", 4);
  si.SetIntValue("CPU", "OverclockDenominator", 1);
  si.SetBoolValue("CPU", "RecompilerMemoryExceptions", false);
  si.SetBoolValue("CPU", "RecompilerBlockLinking", true);
  si.SetBoolValue("CPU", "RecompilerICache", false);
  si.SetUIntValue("CDROM", "ReadSpeedup", 10);
  si.SetUIntValue("CDROM", "SeekSpeedup", 0);
  si.SetBoolValue("CDROM", "DisableSpeedupOnMDEC", false);
  si.SetBoolValue("BIOS", "PatchFastBoot", s_fast_boot);
  si.SetBoolValue("Display", "VSync", false);
  si.SetBoolValue("Display", "ShowFPS", s_show_fps.load(std::memory_order_relaxed));
  si.SetStringValue("Display", "AspectRatio", "16:9");
  si.SetStringValue("Display", "Scaling", Settings::GetDisplayScalingName(DisplayScalingMode::BilinearSmooth));
  si.SetStringValue("Folders", "UserResources", "resources");

  if (!s_bios_path.empty())
  {
    const std::string bios_dir(Path::GetDirectory(s_bios_path));
    const std::string bios_name(Path::GetFileName(s_bios_path));
    if (!bios_dir.empty())
    {
      EmuFolders::Bios = bios_dir;
      FileSystem::EnsureDirectoryExists(EmuFolders::Bios.c_str(), false, nullptr);
    }
    si.SetStringValue("BIOS", "SearchDirectory", bios_dir.c_str());
    si.SetStringValue("BIOS", "PathNTSCU", bios_name.c_str());
    si.SetStringValue("BIOS", "PathNTSCJ", bios_name.c_str());
    si.SetStringValue("BIOS", "PathPAL", bios_name.c_str());
  }

  for (u32 i = 0; i < static_cast<u32>(InputSourceType::Count); i++)
    si.SetBoolValue("InputSources", InputManager::InputSourceToString(static_cast<InputSourceType>(i)), false);
}

bool EnsureDuckStationCoreInitializedLocked()
{
  if (s_core_initialized)
    return true;

  if (s_files_dir.empty())
  {
    s_last_core_status = "DuckStation files dir is not set.";
    __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "DuckStation files dir is not set.");
    return false;
  }

  Error error;
  EmuFolders::AppRoot = s_files_dir;
  EmuFolders::DataRoot = Path::Combine(s_files_dir, "duckstation");
  EmuFolders::Resources = Path::Combine(EmuFolders::DataRoot, "resources");
  EmuFolders::SetDefaults();
  EmuFolders::Resources = Path::Combine(EmuFolders::DataRoot, "resources");
  EmuFolders::UserResources = EmuFolders::Resources;
  EmuFolders::EnsureFoldersExist();
  FileSystem::EnsureDirectoryExists(EmuFolders::Resources.c_str(), false, nullptr);

#ifdef ONLINECTR_DUCKSTATION_GPL
  s_last_core_status = "core init: early hardware checks";
  AppendPersistentLog("DuckStation startup stage: early hardware checks\n");
  if (!System::Internal::PerformEarlyHardwareChecks(&error))
  {
    LogDuckError("System::Internal::PerformEarlyHardwareChecks", error);
    return false;
  }

  s_last_core_status = "core init: process startup / JIT / page fault handler / memory";
  AppendPersistentLog("DuckStation startup stage: process startup, JIT and memory allocation\n");
  if (!System::Internal::ProcessStartup(&error))
  {
    LogDuckError("System::Internal::ProcessStartup", error);
    return false;
  }

  s_last_core_status = "core init: configure base settings";
  AppendPersistentLog("DuckStation startup stage: configure base settings\n");
  s_base_settings_interface = std::make_unique<MemorySettingsInterface>();
  Host::Internal::SetBaseSettingsLayer(s_base_settings_interface.get());
  g_settings.Save(*s_base_settings_interface, false);
  ConfigureBaseSettingsLocked(*s_base_settings_interface);
  EmuFolders::LoadConfig(*s_base_settings_interface);
  EmuFolders::EnsureFoldersExist();

#else
  if (!Core::ProcessStartup(&error))
  {
    LogDuckError("Core::ProcessStartup", error);
    return false;
  }

  if (!Core::InitializeBaseSettingsLayer({}, &error))
  {
    LogDuckError("Core::InitializeBaseSettingsLayer", error);
    Core::ProcessShutdown();
    return false;
  }

  {
    const auto lock = Core::GetSettingsLock();
    ConfigureBaseSettingsLocked(*Core::GetBaseSettingsLayer());
  }

#endif

  s_core_initialized = true;
  s_last_core_status = "core initialized";
  __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "DuckStation core initialized data=%s resources=%s",
                      EmuFolders::DataRoot.c_str(), EmuFolders::Resources.c_str());
  return true;
}

void ShutdownDuckStationCoreLocked()
{
  if (!s_core_initialized)
    return;

  if (System::IsValidOrInitializing())
    RunOnEmulationThread([]() {
      if (System::IsValidOrInitializing())
        System::ShutdownSystem(false);
    }, true);

#ifdef ONLINECTR_DUCKSTATION_GPL
  System::Internal::ProcessShutdown();
  s_base_settings_interface.reset();
#else
  Core::ProcessShutdown();
#endif
  s_core_initialized = false;
}

struct GasmoxianLanguageAddresses
{
  u32 main_game_state;
  u32 language_field;
};

bool GetGasmoxianLanguageAddresses(int region, GasmoxianLanguageAddresses* addresses)
{
  if (!addresses)
    return false;

  // PC SET_ROM_LANG uses this mod-specific selector for the verified NTSC-U
  // Gasmoxian patch. It is not GameTracker::langIndex and is not portable to
  // PAL/NTSC-J. Never write it for an unknown or unsupported disc region.
  if (region != 1)
    return false;

  *addresses = {UINT32_C(0x8008D0F4), UINT32_C(0x8008D700)};
  return true;
}

// Match the PC launcher's DuckStation shared-memory access. The unprotected
// RAM mapping is the same guest RAM buffer exposed to the Android online client;
// KSEG0 addresses are converted to their physical RAM offsets before access.
bool ReadGasmoxianRamWord(u32 address, u32* value)
{
  if (!value || !Bus::g_unprotected_ram)
    return false;

  const u32 offset = address & UINT32_C(0x00FFFFFF);
  if (offset > Bus::g_ram_size || sizeof(u32) > Bus::g_ram_size - offset)
    return false;

  std::memcpy(value, Bus::g_unprotected_ram + offset, sizeof(*value));
  return true;
}

bool WriteGasmoxianRamWord(u32 address, u32 value)
{
  if (!Bus::g_unprotected_ram)
    return false;

  const u32 offset = address & UINT32_C(0x00FFFFFF);
  if (offset > Bus::g_ram_size || sizeof(u32) > Bus::g_ram_size - offset)
    return false;

  std::memcpy(Bus::g_unprotected_ram + offset, &value, sizeof(value));
  return true;
}

struct GasmoxianLanguageRuntime
{
  GasmoxianLanguageAddresses addresses{};
  u32 language = 0;
  u32 poll_frames = 0;
  u32 verify_frames = 0;
  u32 wait_polls = 0;
  bool enabled = false;
  bool write_pending = false;
  bool wait_logged = false;
};

GasmoxianLanguageRuntime s_gasmoxian_language_runtime;

void InitializeGasmoxianLanguageRuntime(int region, u32 language)
{
  s_gasmoxian_language_runtime = {};
  GasmoxianLanguageRuntime& runtime = s_gasmoxian_language_runtime;
  runtime.language = language;
  runtime.enabled = GetGasmoxianLanguageAddresses(region, &runtime.addresses);
  if (runtime.enabled)
  {
    AppendPersistentLog("Gasmoxian language frame hook enabled: index=" + std::to_string(language) +
                        " region=" + std::to_string(region) + " selector=0x8008D700\n");
  }
  else
  {
    AppendPersistentLog("Gasmoxian language request not applied: unsupported or unknown region=" +
                        std::to_string(region) + " (NTSC-U required)\n");
  }
}

// System::Execute() runs continuously while the emulator is in the Running
// state, so code after Execute() only runs after a pause/stop. Use FrameDone
// only as a temporary startup scheduler: wait for the game's selector state,
// write the selected language, verify it, then disable this hook for the rest
// of the session. DuckStation invokes FrameDone once per emulated frame.
void ApplyGasmoxianLanguageFrame()
{
  GasmoxianLanguageRuntime& runtime = s_gasmoxian_language_runtime;
  if (!runtime.enabled)
    return;

  if (runtime.write_pending)
  {
    if (runtime.verify_frames > 0)
    {
      --runtime.verify_frames;
      return;
    }

    u32 applied_language = UINT32_MAX;
    const bool read_ok = ReadGasmoxianRamWord(runtime.addresses.language_field, &applied_language);
    if (read_ok && applied_language == runtime.language)
    {
      runtime.enabled = false;
      runtime.write_pending = false;
      AppendPersistentLog("Gasmoxian startup language selector verified: value=" +
                          std::to_string(applied_language) + " at 0x8008D700; startup sync disabled\n");
      return;
    }

    AppendPersistentLog("Gasmoxian startup language selector did not persist after ~550 ms: requested=" +
                        std::to_string(runtime.language) +
                        " readback=" + (read_ok ? std::to_string(applied_language) : std::string("unreadable")) +
                        "; retrying during startup\n");
    if (WriteGasmoxianRamWord(runtime.addresses.language_field, runtime.language))
    {
      runtime.verify_frames = 33;
    }
    else
    {
      runtime.write_pending = false;
      runtime.poll_frames = 45;
      AppendPersistentLog("Gasmoxian startup language selector retry write failed\n");
    }
    return;
  }

  if (runtime.poll_frames > 0)
  {
    --runtime.poll_frames;
    return;
  }

  u32 game_state = 0;
  if (!ReadGasmoxianRamWord(runtime.addresses.main_game_state, &game_state))
  {
    if (!runtime.wait_logged)
    {
      AppendPersistentLog("Gasmoxian startup language selector could not read mainGameState from guest RAM\n");
      runtime.wait_logged = true;
    }
    runtime.poll_frames = 45;
    return;
  }

  if (game_state == 0)
  {
    ++runtime.wait_polls;
    if (runtime.wait_polls == 1 || (runtime.wait_polls % 4) == 0)
      AppendPersistentLog("Waiting for Gasmoxian mainGameState before startup language write; 750 ms polls=" +
                          std::to_string(runtime.wait_polls) + "\n");
    runtime.poll_frames = 45;
    return;
  }

  if (WriteGasmoxianRamWord(runtime.addresses.language_field, runtime.language))
  {
    runtime.write_pending = true;
    runtime.verify_frames = 33;
    AppendPersistentLog("Gasmoxian startup language selector write issued after mainGameState=" +
                        std::to_string(game_state) + " requested=" + std::to_string(runtime.language) +
                        "; verifying after ~550 ms\n");
  }
  else
  {
    AppendPersistentLog("Gasmoxian startup language selector initial write failed\n");
    runtime.poll_frames = 45;
  }
}

void CoreThreadMain(std::string game_path, std::string bios_path, std::string player_name)
{
  CPUThreadRegistration cpu_thread_registration;
  GPURenderer boot_renderer = GPURenderer::Software;
  bool fast_boot = true;
  bool fullscreen = true;
  u32 game_language = 0;
  int game_region = -1;
  {
    std::lock_guard lock(s_state_mutex);
  s_last_core_status = "core thread starting";
  AppendPersistentLog("DuckStation native core thread starting with Recompiler + Fastmem LUT\n");
    s_bios_path = std::move(bios_path);
    s_player_name = std::move(player_name);
    if (!EnsureDuckStationCoreInitializedLocked())
      return;
    boot_renderer = GetConfiguredRendererLocked();
    fast_boot = s_fast_boot;
    fullscreen = s_fullscreen;
    game_language = static_cast<u32>(std::clamp(s_game_language.load(std::memory_order_relaxed), 0, 4));
    game_region = s_game_region;
  }

#ifdef ONLINECTR_DUCKSTATION_GPL
  Error cpu_thread_error;
  s_last_core_status = "core init: CPUThreadInitialize";
  AppendPersistentLog("DuckStation startup stage: CPUThreadInitialize\n");
  if (!System::Internal::CPUThreadInitialize(&cpu_thread_error))
  {
    LogDuckError("System::Internal::CPUThreadInitialize", cpu_thread_error);
    return;
  }
  s_last_core_status = "core init: CPUThreadInitialize completed";
  AppendPersistentLog("DuckStation startup stage: CPUThreadInitialize completed\n");
  CPUThreadShutdownGuard cpu_thread_shutdown_guard;
#else
  Error core_thread_error;
  if (!Core::CoreThreadInitialize(true, &core_thread_error))
  {
    LogDuckError("Core::CoreThreadInitialize", core_thread_error);
    return;
  }
  CoreThreadShutdownGuard core_thread_shutdown_guard;
#endif

  Error error;
  s_gasmoxian_language_runtime = {};
  SystemBootParameters boot_params(std::move(game_path));
  s_last_core_status = "calling System::BootSystem";
  boot_params.override_fast_boot = fast_boot;
  boot_params.override_fullscreen = fullscreen;
  boot_params.force_software_renderer = boot_renderer == GPURenderer::Software;
  boot_params.load_image_to_ram = false;

  if (!System::BootSystem(std::move(boot_params), &error))
  {
    LogDuckError("System::BootSystem", error);
    if (System::IsValidOrInitializing())
      System::ShutdownSystem(false);
    return;
  }

  s_last_core_status = "System::BootSystem succeeded";
  AppendPersistentLog("DuckStation native BootSystem succeeded\n");
  OnlineCtrClientConfigure(s_private_server_host.c_str(), s_private_server_port, s_network_mode, game_region);
  const bool supported_online_region = (game_region >= 1 && game_region <= 3);
  if (supported_online_region)
  {
    OnlineCtrClientStart(reinterpret_cast<char*>(Bus::g_unprotected_ram), s_player_name.c_str());
    AppendPersistentLog("Gasmoxian Android client start requested for detected CTR region\n");
  }
  else
  {
    AppendPersistentLog("Gasmoxian online mode disabled: CTR region is unknown or unsupported\n");
  }
  game_language = static_cast<u32>(std::clamp(s_game_language.load(std::memory_order_relaxed), 0, 4));
  InitializeGasmoxianLanguageRuntime(game_region, game_language);
  __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "DuckStation booted. Entering execute loop.");
  while (!s_core_thread_stop_requested && System::IsValid())
  {
    // The CPU thread also services queued host work while the emulation is
    // paused. UI-thread pause/resume/shutdown requests must never touch GPU/SPU
    // state directly from Android's main thread.
#ifdef ONLINECTR_DUCKSTATION_GPL
    Host::PumpMessagesOnCPUThread();
#else
    Host::PumpMessagesOnCoreThread();
#endif
    if (!System::IsValid())
      break;
#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
    g_settings.display_show_fps = s_show_fps.load(std::memory_order_relaxed);
#endif
    s_last_core_status = "executing system";
    try
    {
      ApplyCachedPadState();
      System::Execute();
    }
    catch (const std::exception& e)
    {
      s_last_core_status = std::string("System::Execute threw exception: ") + e.what();
      __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "%s", s_last_core_status.c_str());
      AppendPersistentLog(std::string("[!] DuckStation native exception: ") + s_last_core_status + "\n");
      break;
    }
    catch (...)
    {
      s_last_core_status = "System::Execute threw unknown exception";
      __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "%s", s_last_core_status.c_str());
      AppendPersistentLog(std::string("[!] DuckStation native exception: ") + s_last_core_status + "\n");
      break;
    }
    if (System::IsPaused())
      std::this_thread::sleep_for(std::chrono::milliseconds(16));
  }
  if (s_last_core_status.rfind("System::Execute threw", 0) != 0)
    s_last_core_status = s_core_thread_stop_requested ? "core thread stopped by request" : "core execution ended";
  // Stop the network worker before guest RAM is released, then match
  // DuckStation's normal EmuThread teardown by shutting the active system
  // down on its CPU thread before CPUThreadShutdown.
  OnlineCtrClientStop();
  if (System::IsValidOrInitializing())
    System::ShutdownSystem(false);
  __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "DuckStation core thread ended: %s", s_last_core_status.c_str());
  AppendPersistentLog(std::string("[!] DuckStation native core thread ended: ") + s_last_core_status + "\n");
}

#endif

} // namespace

#ifdef ONLINECTR_DUCKSTATION_CORE_LINK

void Y_OnAssertFailed(const char* message, const char* function, const char* file, unsigned line)
{
  const std::string diagnostic = std::string("[!] DuckStation assert: ") + (message ? message : "(no message)") +
                                 " in " + (function ? function : "(unknown function)") + " (" +
                                 (file ? file : "(unknown file)") + ":" + std::to_string(line) + ")\n";
  __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "%s", diagnostic.c_str());
  AppendPersistentLog(diagnostic);
}

[[noreturn]] void Y_OnPanicReached(const char* message, const char* function, const char* file, unsigned line)
{
  const std::string diagnostic = std::string("[!] DuckStation panic: ") + (message ? message : "(no message)") +
                                 " in " + (function ? function : "(unknown function)") + " (" +
                                 (file ? file : "(unknown file)") + ":" + std::to_string(line) + ")\n";
  __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "%s", diagnostic.c_str());
  AppendPersistentLog(diagnostic);
  std::abort();
}

#ifndef ONLINECTR_DUCKSTATION_GPL
class AndroidAAudioStream final : public AudioStream
{
public:
  AndroidAAudioStream(u32 sample_rate, u32 channels, AudioStreamSource* source)
    : m_sample_rate(sample_rate), m_channels(channels), m_source(source)
  {
  }

  ~AndroidAAudioStream() override
  {
    Stop(nullptr);
  }

  bool Start(Error* error) override
  {
    if (m_stream)
      return true;

    AAudioStreamBuilder* builder = nullptr;
    aaudio_result_t result = AAudio_createStreamBuilder(&builder);
    if (result != AAUDIO_OK)
    {
      Error::SetStringFmt(error, "AAudio_createStreamBuilder() failed: {}", AAudio_convertResultToText(result));
      return false;
    }

    AAudioStreamBuilder_setDirection(builder, AAUDIO_DIRECTION_OUTPUT);
    AAudioStreamBuilder_setSharingMode(builder, AAUDIO_SHARING_MODE_SHARED);
    AAudioStreamBuilder_setPerformanceMode(builder, AAUDIO_PERFORMANCE_MODE_LOW_LATENCY);
    AAudioStreamBuilder_setFormat(builder, AAUDIO_FORMAT_PCM_I16);
    AAudioStreamBuilder_setSampleRate(builder, static_cast<int32_t>(m_sample_rate));
    AAudioStreamBuilder_setChannelCount(builder, static_cast<int32_t>(m_channels));
    AAudioStreamBuilder_setDataCallback(builder, DataCallback, this);
    AAudioStreamBuilder_setErrorCallback(builder, ErrorCallback, this);

    result = AAudioStreamBuilder_openStream(builder, &m_stream);
    AAudioStreamBuilder_delete(builder);
    if (result != AAUDIO_OK)
    {
      m_stream = nullptr;
      Error::SetStringFmt(error, "AAudioStreamBuilder_openStream() failed: {}", AAudio_convertResultToText(result));
      return false;
    }

    result = AAudioStream_requestStart(m_stream);
    if (result != AAUDIO_OK)
    {
      Stop(nullptr);
      Error::SetStringFmt(error, "AAudioStream_requestStart() failed: {}", AAudio_convertResultToText(result));
      return false;
    }

    return true;
  }

  bool Stop(Error* error) override
  {
    if (!m_stream)
      return true;

    AAudioStream_requestStop(m_stream);
    AAudioStream_close(m_stream);
    m_stream = nullptr;
    return true;
  }

private:
  static aaudio_data_callback_result_t DataCallback(AAudioStream* stream, void* user_data, void* audio_data,
                                                    int32_t num_frames)
  {
    AndroidAAudioStream* self = static_cast<AndroidAAudioStream*>(user_data);
    if (!self || !self->m_source || !audio_data || num_frames <= 0)
    {
      if (audio_data && num_frames > 0 && self)
        std::memset(audio_data, 0, static_cast<size_t>(num_frames) * self->m_channels * sizeof(SampleType));
      return AAUDIO_CALLBACK_RESULT_CONTINUE;
    }

    self->m_source->ReadFrames(static_cast<SampleType*>(audio_data), static_cast<u32>(num_frames));
    return AAUDIO_CALLBACK_RESULT_CONTINUE;
  }

  static void ErrorCallback(AAudioStream* stream, void* user_data, aaudio_result_t error)
  {
    __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "AAudio stream error: %s", AAudio_convertResultToText(error));
  }

  u32 m_sample_rate = 0;
  u32 m_channels = 0;
  AudioStreamSource* m_source = nullptr;
  AAudioStream* m_stream = nullptr;
};

class AndroidOpenSLESStream final : public AudioStream
{
public:
  AndroidOpenSLESStream(u32 sample_rate, u32 channels, u32 output_latency_frames, AudioStreamSource* source)
    : m_sample_rate(sample_rate), m_channels(channels), m_source(source)
  {
    const u32 frames_per_buffer = std::max<u32>(128, output_latency_frames > 0 ? output_latency_frames / 2 : 512);
    for (std::vector<SampleType>& buffer : m_buffers)
      buffer.resize(static_cast<size_t>(frames_per_buffer) * m_channels);
  }

  ~AndroidOpenSLESStream() override
  {
    Stop(nullptr);
  }

  bool Start(Error* error) override
  {
    if (m_player_object)
      return true;

    SLresult result = slCreateEngine(&m_engine_object, 0, nullptr, 0, nullptr, nullptr);
    if (!CheckResult("slCreateEngine", result, error))
      return false;

    result = (*m_engine_object)->Realize(m_engine_object, SL_BOOLEAN_FALSE);
    if (!CheckResult("Engine::Realize", result, error))
      return false;

    result = (*m_engine_object)->GetInterface(m_engine_object, SL_IID_ENGINE, &m_engine);
    if (!CheckResult("Engine::GetInterface", result, error))
      return false;

    result = (*m_engine)->CreateOutputMix(m_engine, &m_output_mix_object, 0, nullptr, nullptr);
    if (!CheckResult("CreateOutputMix", result, error))
      return false;

    result = (*m_output_mix_object)->Realize(m_output_mix_object, SL_BOOLEAN_FALSE);
    if (!CheckResult("OutputMix::Realize", result, error))
      return false;

    SLDataLocator_AndroidSimpleBufferQueue buffer_queue_locator = {
      SL_DATALOCATOR_ANDROIDSIMPLEBUFFERQUEUE,
      static_cast<SLuint32>(m_buffers.size()),
    };
    SLDataFormat_PCM pcm_format = {
      SL_DATAFORMAT_PCM,
      static_cast<SLuint32>(m_channels),
      static_cast<SLuint32>(m_sample_rate * 1000),
      SL_PCMSAMPLEFORMAT_FIXED_16,
      SL_PCMSAMPLEFORMAT_FIXED_16,
      GetSpeakerMask(),
      SL_BYTEORDER_LITTLEENDIAN,
    };
    SLDataSource audio_source = {&buffer_queue_locator, &pcm_format};
    SLDataLocator_OutputMix output_mix_locator = {SL_DATALOCATOR_OUTPUTMIX, m_output_mix_object};
    SLDataSink audio_sink = {&output_mix_locator, nullptr};

    const SLInterfaceID interface_ids[] = {SL_IID_BUFFERQUEUE};
    const SLboolean interface_required[] = {SL_BOOLEAN_TRUE};
    result = (*m_engine)->CreateAudioPlayer(m_engine, &m_player_object, &audio_source, &audio_sink, 1, interface_ids,
                                            interface_required);
    if (!CheckResult("CreateAudioPlayer", result, error))
      return false;

    result = (*m_player_object)->Realize(m_player_object, SL_BOOLEAN_FALSE);
    if (!CheckResult("AudioPlayer::Realize", result, error))
      return false;

    result = (*m_player_object)->GetInterface(m_player_object, SL_IID_PLAY, &m_play);
    if (!CheckResult("AudioPlayer::GetPlayInterface", result, error))
      return false;

    result = (*m_player_object)->GetInterface(m_player_object, SL_IID_BUFFERQUEUE, &m_buffer_queue);
    if (!CheckResult("AudioPlayer::GetBufferQueueInterface", result, error))
      return false;

    result = (*m_buffer_queue)->RegisterCallback(m_buffer_queue, BufferQueueCallback, this);
    if (!CheckResult("BufferQueue::RegisterCallback", result, error))
      return false;

    m_started = true;
    for (size_t i = 0; i < m_buffers.size(); i++)
    {
      if (!EnqueueNextBuffer(error))
        return false;
    }

    result = (*m_play)->SetPlayState(m_play, SL_PLAYSTATE_PLAYING);
    if (!CheckResult("Play::SetPlayState", result, error))
      return false;

    return true;
  }

  bool Stop(Error* error) override
  {
    m_started = false;

    if (m_play)
      (*m_play)->SetPlayState(m_play, SL_PLAYSTATE_STOPPED);
    if (m_buffer_queue)
      (*m_buffer_queue)->Clear(m_buffer_queue);
    if (m_player_object)
    {
      (*m_player_object)->Destroy(m_player_object);
      m_player_object = nullptr;
    }
    if (m_output_mix_object)
    {
      (*m_output_mix_object)->Destroy(m_output_mix_object);
      m_output_mix_object = nullptr;
    }
    if (m_engine_object)
    {
      (*m_engine_object)->Destroy(m_engine_object);
      m_engine_object = nullptr;
    }

    m_engine = nullptr;
    m_play = nullptr;
    m_buffer_queue = nullptr;
    m_next_buffer = 0;
    return true;
  }

private:
  static bool CheckResult(const char* operation, SLresult result, Error* error)
  {
    if (result == SL_RESULT_SUCCESS)
      return true;

    Error::SetStringFmt(error, "{} failed: OpenSL ES result {}", operation, static_cast<unsigned>(result));
    return false;
  }

  SLuint32 GetSpeakerMask() const
  {
    if (m_channels == 1)
      return SL_SPEAKER_FRONT_CENTER;

    return SL_SPEAKER_FRONT_LEFT | SL_SPEAKER_FRONT_RIGHT;
  }

  bool EnqueueNextBuffer(Error* error)
  {
    std::vector<SampleType>& buffer = m_buffers[m_next_buffer];
    const u32 frames = static_cast<u32>(buffer.size() / m_channels);
    if (m_source)
      m_source->ReadFrames(buffer.data(), frames);
    else
      std::fill(buffer.begin(), buffer.end(), 0);

    const SLresult result = (*m_buffer_queue)->Enqueue(m_buffer_queue, buffer.data(),
                                                       static_cast<SLuint32>(buffer.size() * sizeof(SampleType)));
    if (!CheckResult("BufferQueue::Enqueue", result, error))
      return false;

    m_next_buffer = (m_next_buffer + 1) % m_buffers.size();
    return true;
  }

  static void BufferQueueCallback(SLAndroidSimpleBufferQueueItf queue, void* context)
  {
    AndroidOpenSLESStream* self = static_cast<AndroidOpenSLESStream*>(context);
    if (!self || !self->m_started)
      return;

    Error error;
    if (!self->EnqueueNextBuffer(&error))
      __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "OpenSL ES enqueue failed: %s", error.GetDescription().c_str());
  }

  u32 m_sample_rate = 0;
  u32 m_channels = 0;
  AudioStreamSource* m_source = nullptr;
  std::array<std::vector<SampleType>, 2> m_buffers;
  size_t m_next_buffer = 0;
  bool m_started = false;
  SLObjectItf m_engine_object = nullptr;
  SLEngineItf m_engine = nullptr;
  SLObjectItf m_output_mix_object = nullptr;
  SLObjectItf m_player_object = nullptr;
  SLPlayItf m_play = nullptr;
  SLAndroidSimpleBufferQueueItf m_buffer_queue = nullptr;
};

std::unique_ptr<AudioStream> AudioStream::CreateAAudioAudioStream(u32 sample_rate, u32 channels,
                                                                  u32 output_latency_frames,
                                                                  bool output_latency_minimal,
                                                                  AudioStreamSource* source, bool auto_start,
                                                                  Error* error)
{
  std::unique_ptr<AndroidAAudioStream> stream = std::make_unique<AndroidAAudioStream>(sample_rate, channels, source);
  if (auto_start && !stream->Start(error))
    return nullptr;

  return stream;
}

std::unique_ptr<AudioStream> AudioStream::CreateOpenSLESAudioStream(u32 sample_rate, u32 channels,
                                                                    u32 output_latency_frames,
                                                                    bool output_latency_minimal,
                                                                    AudioStreamSource* source, bool auto_start,
                                                                    Error* error)
{
  std::unique_ptr<AndroidOpenSLESStream> stream =
    std::make_unique<AndroidOpenSLESStream>(sample_rate, channels, output_latency_frames, source);
  if (auto_start && !stream->Start(error))
    return nullptr;

  return stream;
}
#else
class AndroidGPLAAudioStream final : public AudioStream
{
public:
  AndroidGPLAAudioStream(u32 sample_rate, const AudioStreamParameters& parameters)
    : AudioStream(sample_rate, parameters)
  {
    BaseInitialize();
  }

  ~AndroidGPLAAudioStream() override
  {
    Stop();
  }

  bool Start(Error* error)
  {
    if (m_stream)
      return true;

    AAudioStreamBuilder* builder = nullptr;
    aaudio_result_t result = AAudio_createStreamBuilder(&builder);
    if (result != AAUDIO_OK)
    {
      Error::SetStringFmt(error, "AAudio_createStreamBuilder() failed: {}", AAudio_convertResultToText(result));
      return false;
    }

    AAudioStreamBuilder_setDirection(builder, AAUDIO_DIRECTION_OUTPUT);
    AAudioStreamBuilder_setSharingMode(builder, AAUDIO_SHARING_MODE_SHARED);
    AAudioStreamBuilder_setPerformanceMode(builder, AAUDIO_PERFORMANCE_MODE_LOW_LATENCY);
    AAudioStreamBuilder_setFormat(builder, AAUDIO_FORMAT_PCM_I16);
    AAudioStreamBuilder_setSampleRate(builder, static_cast<int32_t>(m_sample_rate));
    AAudioStreamBuilder_setChannelCount(builder, static_cast<int32_t>(NUM_CHANNELS));
    AAudioStreamBuilder_setDataCallback(builder, DataCallback, this);
    AAudioStreamBuilder_setErrorCallback(builder, ErrorCallback, this);

    result = AAudioStreamBuilder_openStream(builder, &m_stream);
    AAudioStreamBuilder_delete(builder);
    if (result != AAUDIO_OK)
    {
      m_stream = nullptr;
      Error::SetStringFmt(error, "AAudioStreamBuilder_openStream() failed: {}", AAudio_convertResultToText(result));
      return false;
    }

    result = AAudioStream_requestStart(m_stream);
    if (result != AAUDIO_OK)
    {
      Stop();
      Error::SetStringFmt(error, "AAudioStream_requestStart() failed: {}", AAudio_convertResultToText(result));
      return false;
    }

    return true;
  }

private:
  void Stop()
  {
    if (!m_stream)
      return;

    AAudioStream_requestStop(m_stream);
    AAudioStream_close(m_stream);
    m_stream = nullptr;
  }

  static aaudio_data_callback_result_t DataCallback(AAudioStream* stream, void* user_data, void* audio_data,
                                                    int32_t num_frames)
  {
    AndroidGPLAAudioStream* self = static_cast<AndroidGPLAAudioStream*>(user_data);
    if (!self || !audio_data || num_frames <= 0)
      return AAUDIO_CALLBACK_RESULT_CONTINUE;

    self->ReadFrames(static_cast<SampleType*>(audio_data), static_cast<u32>(num_frames));
    return AAUDIO_CALLBACK_RESULT_CONTINUE;
  }

  static void ErrorCallback(AAudioStream* stream, void* user_data, aaudio_result_t error)
  {
    __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "AAudio stream error: %s", AAudio_convertResultToText(error));
  }

  AAudioStream* m_stream = nullptr;
};

class AndroidGPLOpenSLESStream final : public AudioStream
{
public:
  AndroidGPLOpenSLESStream(u32 sample_rate, const AudioStreamParameters& parameters)
    : AudioStream(sample_rate, parameters)
  {
    BaseInitialize();
    const u32 frames_per_buffer =
      std::max<u32>(128, GetBufferSizeForMS(sample_rate, std::max<u32>(10, parameters.output_latency_ms / 2)));
    for (std::vector<SampleType>& buffer : m_buffers)
      buffer.resize(static_cast<size_t>(frames_per_buffer) * NUM_CHANNELS);
  }

  ~AndroidGPLOpenSLESStream() override
  {
    Stop();
  }

  bool Start(Error* error)
  {
    if (m_player_object)
      return true;

    SLresult result = slCreateEngine(&m_engine_object, 0, nullptr, 0, nullptr, nullptr);
    if (!CheckResult("slCreateEngine", result, error))
      return false;

    result = (*m_engine_object)->Realize(m_engine_object, SL_BOOLEAN_FALSE);
    if (!CheckResult("Engine::Realize", result, error))
      return false;

    result = (*m_engine_object)->GetInterface(m_engine_object, SL_IID_ENGINE, &m_engine);
    if (!CheckResult("Engine::GetInterface", result, error))
      return false;

    result = (*m_engine)->CreateOutputMix(m_engine, &m_output_mix_object, 0, nullptr, nullptr);
    if (!CheckResult("CreateOutputMix", result, error))
      return false;

    result = (*m_output_mix_object)->Realize(m_output_mix_object, SL_BOOLEAN_FALSE);
    if (!CheckResult("OutputMix::Realize", result, error))
      return false;

    SLDataLocator_AndroidSimpleBufferQueue buffer_queue_locator = {
      SL_DATALOCATOR_ANDROIDSIMPLEBUFFERQUEUE,
      static_cast<SLuint32>(m_buffers.size()),
    };
    SLDataFormat_PCM pcm_format = {
      SL_DATAFORMAT_PCM,
      NUM_CHANNELS,
      static_cast<SLuint32>(m_sample_rate * 1000),
      SL_PCMSAMPLEFORMAT_FIXED_16,
      SL_PCMSAMPLEFORMAT_FIXED_16,
      SL_SPEAKER_FRONT_LEFT | SL_SPEAKER_FRONT_RIGHT,
      SL_BYTEORDER_LITTLEENDIAN,
    };
    SLDataSource audio_source = {&buffer_queue_locator, &pcm_format};
    SLDataLocator_OutputMix output_mix_locator = {SL_DATALOCATOR_OUTPUTMIX, m_output_mix_object};
    SLDataSink audio_sink = {&output_mix_locator, nullptr};

    const SLInterfaceID interface_ids[] = {SL_IID_BUFFERQUEUE};
    const SLboolean interface_required[] = {SL_BOOLEAN_TRUE};
    result = (*m_engine)->CreateAudioPlayer(m_engine, &m_player_object, &audio_source, &audio_sink, 1, interface_ids,
                                            interface_required);
    if (!CheckResult("CreateAudioPlayer", result, error))
      return false;

    result = (*m_player_object)->Realize(m_player_object, SL_BOOLEAN_FALSE);
    if (!CheckResult("AudioPlayer::Realize", result, error))
      return false;

    result = (*m_player_object)->GetInterface(m_player_object, SL_IID_PLAY, &m_play);
    if (!CheckResult("AudioPlayer::GetPlayInterface", result, error))
      return false;

    result = (*m_player_object)->GetInterface(m_player_object, SL_IID_BUFFERQUEUE, &m_buffer_queue);
    if (!CheckResult("AudioPlayer::GetBufferQueueInterface", result, error))
      return false;

    result = (*m_buffer_queue)->RegisterCallback(m_buffer_queue, BufferQueueCallback, this);
    if (!CheckResult("BufferQueue::RegisterCallback", result, error))
      return false;

    m_started = true;
    for (size_t i = 0; i < m_buffers.size(); i++)
    {
      if (!EnqueueNextBuffer(error))
        return false;
    }

    result = (*m_play)->SetPlayState(m_play, SL_PLAYSTATE_PLAYING);
    return CheckResult("Play::SetPlayState", result, error);
  }

private:
  void Stop()
  {
    m_started = false;

    if (m_play)
      (*m_play)->SetPlayState(m_play, SL_PLAYSTATE_STOPPED);
    if (m_buffer_queue)
      (*m_buffer_queue)->Clear(m_buffer_queue);
    if (m_player_object)
    {
      (*m_player_object)->Destroy(m_player_object);
      m_player_object = nullptr;
    }
    if (m_output_mix_object)
    {
      (*m_output_mix_object)->Destroy(m_output_mix_object);
      m_output_mix_object = nullptr;
    }
    if (m_engine_object)
    {
      (*m_engine_object)->Destroy(m_engine_object);
      m_engine_object = nullptr;
    }

    m_engine = nullptr;
    m_play = nullptr;
    m_buffer_queue = nullptr;
    m_next_buffer = 0;
  }

  static bool CheckResult(const char* operation, SLresult result, Error* error)
  {
    if (result == SL_RESULT_SUCCESS)
      return true;

    Error::SetStringFmt(error, "{} failed: OpenSL ES result {}", operation, static_cast<unsigned>(result));
    return false;
  }

  bool EnqueueNextBuffer(Error* error)
  {
    std::vector<SampleType>& buffer = m_buffers[m_next_buffer];
    const u32 frames = static_cast<u32>(buffer.size() / NUM_CHANNELS);
    ReadFrames(buffer.data(), frames);

    const SLresult result = (*m_buffer_queue)->Enqueue(m_buffer_queue, buffer.data(),
                                                       static_cast<SLuint32>(buffer.size() * sizeof(SampleType)));
    if (!CheckResult("BufferQueue::Enqueue", result, error))
      return false;

    m_next_buffer = (m_next_buffer + 1) % m_buffers.size();
    return true;
  }

  static void BufferQueueCallback(SLAndroidSimpleBufferQueueItf queue, void* context)
  {
    AndroidGPLOpenSLESStream* self = static_cast<AndroidGPLOpenSLESStream*>(context);
    if (!self || !self->m_started)
      return;

    Error error;
    if (!self->EnqueueNextBuffer(&error))
      __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "OpenSL ES enqueue failed: %s", error.GetDescription().c_str());
  }

  std::array<std::vector<SampleType>, 2> m_buffers;
  size_t m_next_buffer = 0;
  bool m_started = false;
  SLObjectItf m_engine_object = nullptr;
  SLEngineItf m_engine = nullptr;
  SLObjectItf m_output_mix_object = nullptr;
  SLObjectItf m_player_object = nullptr;
  SLPlayItf m_play = nullptr;
  SLAndroidSimpleBufferQueueItf m_buffer_queue = nullptr;
};

std::unique_ptr<AudioStream> AudioStream::CreateAAudioAudioStream(u32 sample_rate,
                                                                  const AudioStreamParameters& parameters,
                                                                  Error* error)
{
  std::unique_ptr<AndroidGPLAAudioStream> stream = std::make_unique<AndroidGPLAAudioStream>(sample_rate, parameters);
  if (!stream->Start(error))
    return nullptr;

  return stream;
}

std::unique_ptr<AudioStream> AudioStream::CreateOpenSLESAudioStream(u32 sample_rate,
                                                                    const AudioStreamParameters& parameters,
                                                                    Error* error)
{
  std::unique_ptr<AndroidGPLOpenSLESStream> stream =
    std::make_unique<AndroidGPLOpenSLESStream>(sample_rate, parameters);
  if (!stream->Start(error))
    return nullptr;

  return stream;
}
#endif

#ifdef ONLINECTR_DUCKSTATION_GPL
std::unique_ptr<HTTPDownloader> HTTPDownloader::Create(std::string user_agent)
#else
std::unique_ptr<HTTPDownloader> HTTPDownloader::Create(std::string user_agent, Error* error)
#endif
{
  return nullptr;
}

#ifndef ONLINECTR_DUCKSTATION_GPL
void CrashHandler::SetWriteDirectory(std::string_view dump_directory) {}
#endif

namespace Host {

bool ResourceFileExists(std::string_view filename, bool allow_override)
{
  const std::string path = Path::Combine(allow_override ? EmuFolders::UserResources : EmuFolders::Resources, filename);
  return FileSystem::FileExists(path.c_str());
}

#ifdef ONLINECTR_DUCKSTATION_GPL
std::optional<DynamicHeapArray<u8>> ReadResourceFile(std::string_view filename, bool allow_override)
#else
std::optional<DynamicHeapArray<u8>> ReadResourceFile(std::string_view filename, bool allow_override, Error* error)
#endif
{
  std::string path = allow_override ? EmuFolders::GetOverridableResourcePath(filename) :
                                      Path::Combine(EmuFolders::Resources, filename);
#ifdef ONLINECTR_DUCKSTATION_GPL
  Error local_error;
  Error* error = &local_error;
#endif
  std::optional<DynamicHeapArray<u8>> data = FileSystem::ReadBinaryFile(path.c_str(), error);
  if (data.has_value())
    return data;

  const std::string fallback = Path::Combine(Path::Combine(s_files_dir, "duckstation/resources"), filename);
  if (fallback != path)
  {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "Resource read failed at %s, trying %s", path.c_str(),
                        fallback.c_str());
    Error::SetStringFmt(error, "Failed to read resource '{}' at '{}' or fallback '{}'", filename, path, fallback);
    data = FileSystem::ReadBinaryFile(fallback.c_str(), error);
    if (data.has_value())
      return data;
  }

  s_last_core_status = std::string("missing resource: ") + std::string(filename) + " at " + path;
  Error::SetStringFmt(error, "Missing resource '{}' at '{}'", filename, path);
  return std::nullopt;
}

#ifdef ONLINECTR_DUCKSTATION_GPL
std::optional<std::string> ReadResourceFileToString(std::string_view filename, bool allow_override)
#else
std::optional<std::string> ReadResourceFileToString(std::string_view filename, bool allow_override, Error* error)
#endif
{
  const std::string path = allow_override ? EmuFolders::GetOverridableResourcePath(filename) :
                                            Path::Combine(EmuFolders::Resources, filename);
  return FileSystem::ReadFileToString(path.c_str());
}

std::optional<std::time_t> GetResourceFileTimestamp(std::string_view filename, bool allow_override)
{
  const std::string path = allow_override ? EmuFolders::GetOverridableResourcePath(filename) :
                                            Path::Combine(EmuFolders::Resources, filename);
  FILESYSTEM_STAT_DATA sd;
  return FileSystem::StatFile(path.c_str(), &sd) ? std::optional<std::time_t>(sd.ModificationTime) : std::nullopt;
}

void BeginTextInput() {}
void EndTextInput() {}
#ifndef ONLINECTR_DUCKSTATION_GPL
void SetDefaultSettings(SettingsInterface& si) {}
void OnSettingsResetToDefault(bool host, bool system, bool controller) {}
void RequestSystemShutdown(bool allow_confirm, bool save_state, bool check_memcard_busy) {}
#else
void RequestSystemShutdown(bool allow_confirm, bool save_state) {}
#endif
void ReportErrorAsync(std::string_view title, std::string_view message)
{
  __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "DuckStation error: %.*s - %.*s", static_cast<int>(title.size()),
                      title.data(), static_cast<int>(message.size()), message.data());
}
void ReportFatalError(std::string_view title, std::string_view message)
{
  const std::string diagnostic = "[!] DuckStation fatal: " + std::string(title) + " - " + std::string(message) + "\n";
  __android_log_print(ANDROID_LOG_FATAL, LOG_TAG, "%s", diagnostic.c_str());
  AppendPersistentLog(diagnostic);
  std::abort();
}
#ifdef ONLINECTR_DUCKSTATION_GPL
void RunOnCPUThread(std::function<void()> function, bool block)
#else
void RunOnCoreThread(std::function<void()> function, bool block)
#endif
{
#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
  if (function)
    QueueCPUThreadTask(std::move(function), block);
#else
  if (function)
    function();
#endif
}
#ifndef ONLINECTR_DUCKSTATION_GPL
void ConfirmMessageAsync(std::string_view title, std::string_view message, ConfirmMessageAsyncCallback callback,
                         std::string_view yes_text, std::string_view no_text)
{
  if (callback)
    callback(true);
}
#else
bool ConfirmMessage(std::string_view title, std::string_view message)
{
  return true;
}
#endif
void SetMouseMode(bool relative, bool hide_cursor) {}
#ifndef ONLINECTR_DUCKSTATION_GPL
void AddFixedInputBindings(const SettingsInterface& si) {}
void OnInputDeviceConnected(InputBindingKey key, std::string_view identifier, std::string_view device_name) {}
void OnInputDeviceDisconnected(InputBindingKey key, std::string_view identifier) {}
#endif
std::string GetClipboardText()
{
  return {};
}
bool CopyTextToClipboard(std::string_view text)
{
  return false;
}
void ReportStatusMessage(std::string_view message)
{
  __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "DuckStation status: %.*s", static_cast<int>(message.size()),
                      message.data());
}
#ifndef ONLINECTR_DUCKSTATION_GPL
WindowInfoType GetRenderWindowInfoType()
{
  return WindowInfoType::Android;
}
#endif
bool SetScreensaverInhibit(bool inhibit, Error* error)
{
  return true;
}
void OnSettingsReloaded() {}
#ifdef ONLINECTR_DUCKSTATION_GPL
void LoadSettings(SettingsInterface& si, std::unique_lock<std::mutex>& lock) {}
void CheckForSettingsChanges(const Settings& old_settings) {}
#endif
void OnSystemStarting() {}
void OnSystemStarted() {}
#ifndef ONLINECTR_DUCKSTATION_GPL
void OnSystemStopping() {}
#endif
void OnSystemDestroyed() {}
void OnSystemPaused() {}
void OnSystemResumed() {}
#ifdef ONLINECTR_DUCKSTATION_GPL
void OnIdleStateChanged() {}
#else
void OnSystemAbnormalShutdown(const std::string_view reason) {}
void OnSystemGameChanged(const std::string& disc_path, const std::string& game_serial, const std::string& game_name,
                         GameHash game_hash)
{
}
void OnSystemUndoStateAvailabilityChanged(bool available, u64 timestamp) {}
#endif
void OnMediaCaptureStarted() {}
void OnMediaCaptureStopped() {}
#ifdef ONLINECTR_DUCKSTATION_GPL
void PumpMessagesOnCPUThread()
{
#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
  PumpCPUThreadTasks();
  ApplyCachedPadState();
#endif
}
#else
void PumpMessagesOnCoreThread()
{
#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
  PumpCPUThreadTasks();
  ApplyCachedPadState();
#endif
}
#endif
void RequestResizeHostDisplay(s32 width, s32 height) {}
#ifndef ONLINECTR_DUCKSTATION_GPL
void CommitBaseSettingChanges() {}
std::string FormatNumber(NumberFormatType type, s64 value)
{
  return std::to_string(value);
}
std::string FormatNumber(NumberFormatType type, double value)
{
  return std::to_string(value);
}
void ReportDebuggerEvent(CPU::DebuggerEvent event, std::string_view message) {}
void FrameDoneOnVideoThread(GPUBackend* gpu_backend, u32 frame_number) {}
void OnPerformanceCountersUpdated(const GPUBackend* gpu_backend) {}
#else
void ReportDebuggerMessage(std::string_view message) {}
void OnPerformanceCountersUpdated() {}
void OnGameChanged(const std::string& disc_path, const std::string& game_serial, const std::string& game_name) {}
void AddFixedInputBindings(SettingsInterface& si) {}
void CommitBaseSettingChanges() {}
void FrameDone()
{
  ApplyGasmoxianLanguageFrame();
}
void OnInputDeviceConnected(std::string_view identifier, std::string_view device_name) {}
void OnInputDeviceDisconnected(InputBindingKey key, std::string_view identifier) {}
bool ShouldPreferHostFileSelector()
{
  return false;
}
void OpenHostFileSelectorAsync(std::string_view title, bool select_directory, FileSelectorCallback callback,
                               std::vector<std::string> filters, std::string_view initial_directory)
{
  if (callback)
    callback(std::string());
}
#endif
void OnGameListEntriesChanged(std::span<const u32> changed_indices) {}
#ifndef ONLINECTR_DUCKSTATION_GPL
void OnAchievementsActiveChanged(bool active) {}
#endif
void OnAchievementsLoginRequested(Achievements::LoginRequestReason reason) {}
#ifdef ONLINECTR_DUCKSTATION_GPL
void OnAchievementsRefreshed() {}
#endif
void OnAchievementsHardcoreModeChanged(bool enabled) {}
void OnAchievementsLoginSuccess(const char* display_name, u32 points, u32 sc_points, u32 unread_messages) {}
#ifdef ONLINECTR_DUCKSTATION_GPL
std::optional<WindowInfo> AcquireRenderWindow(bool recreate_window)
#else
std::optional<WindowInfo> AcquireRenderWindow(RenderAPI render_api, bool fullscreen, bool exclusive_fullscreen,
                                              Error* error)
#endif
{
  WindowInfo wi;
  wi.type =
#ifdef ONLINECTR_DUCKSTATION_GPL
    WindowInfo::Type::Android;
#else
    WindowInfoType::Android;
#endif
  wi.surface_width = static_cast<u32>(s_surface_width);
  wi.surface_height = static_cast<u32>(s_surface_height);
  wi.surface_scale = s_surface_density;
  wi.window_handle = s_window;
  return wi;
}
void ReleaseRenderWindow() {}
bool IsFullscreen()
{
  return s_fullscreen;
}
void SetFullscreen(bool enabled)
{
  s_fullscreen = enabled;
}
#ifndef ONLINECTR_DUCKSTATION_GPL
bool CanChangeFullscreenMode(bool new_fullscreen_state)
{
  return false;
}
void OnVideoThreadRunIdleChanged(bool is_active) {}
#endif
std::string TranslatePluralToString(const char* context, const char* msg, const char* disambiguation, int count)
{
  return std::string(msg ? msg : "");
}
SmallString TranslatePluralToSmallString(const char* context, const char* msg, const char* disambiguation, int count)
{
  return SmallString(msg ? std::string_view(msg) : std::string_view());
}

namespace Internal {

#ifdef ONLINECTR_DUCKSTATION_GPL
s32 GetTranslatedStringImpl(std::string_view context, std::string_view msg, char* tbuf, size_t tbuf_space)
#else
s32 GetTranslatedStringImpl(std::string_view context, std::string_view msg, std::string_view disambiguation, char* tbuf,
                            size_t tbuf_space)
#endif
{
  if (!tbuf || tbuf_space == 0)
    return static_cast<s32>(msg.size());

  const size_t copy_size = std::min(msg.size(), tbuf_space - 1);
  std::memcpy(tbuf, msg.data(), copy_size);
  tbuf[copy_size] = '\0';
  return static_cast<s32>(copy_size);
}

} // namespace Internal

} // namespace Host

#endif

extern "C" JNIEXPORT void JNICALL
Java_com_onlinectr_launcher_duckstation_DuckStationBridge_initialize(JNIEnv* env, jclass, jobject context, jstring files_dir,
                                                           jstring cache_dir)
{
  std::lock_guard lock(s_state_mutex);
  s_files_dir = JStringToString(env, files_dir);
  s_cache_dir = JStringToString(env, cache_dir);
  InstallSignalHandlersLocked();
  AppendPersistentLog("DuckStation native bridge initialized\n");
  s_initialized = true;
  s_paused = false;
  LogStateLocked("initialize");
}

extern "C" JNIEXPORT void JNICALL
Java_com_onlinectr_launcher_duckstation_DuckStationBridge_setSurface(JNIEnv* env, jclass, jobject surface, jint width, jint height,
                                                           jfloat density)
{
  std::lock_guard lock(s_state_mutex);
  ReleaseSurfaceLocked();
  s_window = surface ? ANativeWindow_fromSurface(env, surface) : nullptr;
  s_surface_width = width;
  s_surface_height = height;
  s_surface_density = density;
  LogStateLocked("setSurface");
}

extern "C" JNIEXPORT void JNICALL
Java_com_onlinectr_launcher_duckstation_DuckStationBridge_clearSurface(JNIEnv*, jclass)
{
  std::lock_guard lock(s_state_mutex);
  ReleaseSurfaceLocked();
  s_surface_width = 0;
  s_surface_height = 0;
  LogStateLocked("clearSurface");
}

extern "C" JNIEXPORT void JNICALL
Java_com_onlinectr_launcher_duckstation_DuckStationBridge_bootGame(JNIEnv* env, jclass, jstring game_path, jstring bios_path,
                                                         jstring player_name)
{
  std::unique_lock lock(s_state_mutex);
  s_game_path = JStringToString(env, game_path);
  s_bios_path = JStringToString(env, bios_path);
  s_player_name = JStringToString(env, player_name);

#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
  if (s_core_thread.joinable())
  {
    OnlineCtrClientStop();
    if (System::IsValidOrInitializing())
      RunOnEmulationThread([]() {
        if (System::IsValidOrInitializing())
          System::ShutdownSystem(false);
      }, true);
    s_core_thread_stop_requested = true;
    lock.unlock();
    s_core_thread.join();
    lock.lock();
  }
  OnlineCtrClientEnableStart();
  s_core_thread_stop_requested = false;
  s_core_thread = std::thread(CoreThreadMain, s_game_path, s_bios_path, s_player_name);
#endif
  LogStateLocked("bootGame");
}

extern "C" JNIEXPORT jstring JNICALL
Java_com_onlinectr_launcher_duckstation_DuckStationBridge_getStatus(JNIEnv* env, jclass)
{
  std::lock_guard lock(s_state_mutex);
#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
  const char* client_status = OnlineCtrClientGetStatus();
  const std::string status = s_last_core_status + " | " + (client_status ? client_status : "client: unknown");
  return env->NewStringUTF(status.c_str());
#else
  return env->NewStringUTF("core link disabled");
#endif
}

extern "C" JNIEXPORT void JNICALL
Java_com_onlinectr_launcher_duckstation_DuckStationBridge_configure(JNIEnv* env, jclass, jstring renderer,
                                                          jstring audio_backend, jboolean fast_boot,
                                                          jboolean fullscreen, jboolean stretch_display,
                                                          jboolean show_touch_controls, jint game_language, jint game_region,
                                                          jint graphics_preset, jboolean show_fps, jstring control_bindings)
{
  std::lock_guard lock(s_state_mutex);
  s_renderer = JStringToString(env, renderer);
  s_audio_backend = JStringToString(env, audio_backend);
  if (s_renderer.empty())
    s_renderer = "Software";
  if (s_audio_backend.empty())
    s_audio_backend = "AAudio";
  s_fast_boot = fast_boot == JNI_TRUE;
  s_fullscreen = fullscreen == JNI_TRUE;
  s_stretch_display = stretch_display == JNI_TRUE;
  s_show_touch_controls = show_touch_controls == JNI_TRUE;
  s_game_language.store(std::clamp(static_cast<int>(game_language), 0, 4), std::memory_order_relaxed);
  s_game_region = static_cast<int>(game_region);
  s_graphics_preset = std::clamp(static_cast<int>(graphics_preset), 0, 4);
  s_show_fps.store(show_fps == JNI_TRUE, std::memory_order_relaxed);
  s_control_bindings = JStringToString(env, control_bindings);

  // These values mirror the DuckStation Android UI settings and are kept ready for the full host integration.
  LogStateLocked("configure");
}

extern "C" JNIEXPORT void JNICALL
Java_com_onlinectr_launcher_duckstation_DuckStationBridge_applyGraphicsPreset(JNIEnv*, jclass, jint graphics_preset)
{
#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
  const int preset = std::clamp(static_cast<int>(graphics_preset), 0, 4);
  {
    std::lock_guard lock(s_state_mutex);
    s_graphics_preset = preset;
  }

#ifdef ONLINECTR_DUCKSTATION_GPL
  if (System::IsValid())
  {
    RunOnEmulationThread([preset]() {
      {
        std::unique_lock<std::mutex> settings_lock = Host::GetSettingsLock();
        SettingsInterface* base_settings = Host::Internal::GetBaseSettingsLayer();
        if (!base_settings)
          return;

        base_settings->SetIntValue("GPU", "ResolutionScale", preset + 1);
        base_settings->SetStringValue("GPU", "TextureFilter", preset == 0 ? "Nearest" : "Bilinear");
        base_settings->SetStringValue("GPU", "SpriteTextureFilter", preset == 0 ? "Nearest" : "Bilinear");
        base_settings->SetBoolValue("GPU", "PGXPEnable", preset >= 2);
        base_settings->SetBoolValue("GPU", "PGXPTextureCorrection", preset >= 2);
      }

      System::ApplySettings(false);
      AppendPersistentLog("Live graphics preset applied: " + std::to_string(preset + 1) + "x\n");
    }, true);
  }
#endif
#endif
}

extern "C" JNIEXPORT void JNICALL
Java_com_onlinectr_launcher_duckstation_DuckStationBridge_configureClient(JNIEnv* env, jclass,
                                                                          jstring private_server_host,
                                                                          jint private_server_port,
                                                                          jint network_mode)
{
  std::lock_guard lock(s_state_mutex);
  s_private_server_host = JStringToString(env, private_server_host);
  s_private_server_port = (private_server_port > 0 && private_server_port <= 65535) ? private_server_port : 64001;
  s_network_mode = network_mode;
#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
  OnlineCtrClientConfigure(s_private_server_host.c_str(), s_private_server_port, s_network_mode, s_game_region);
#endif
  AppendPersistentLog(std::string("Gasmoxian client config: private=") +
                      (s_private_server_host.empty() ? "<none>" : s_private_server_host) + ":" +
                      std::to_string(s_private_server_port) + " networkMode=" + std::to_string(s_network_mode) + "\n");
}

extern "C" JNIEXPORT void JNICALL
Java_com_onlinectr_launcher_duckstation_DuckStationBridge_setAudioOutputVolume(JNIEnv*, jclass, jint volume_percent)
{
#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
  const u32 volume = static_cast<u32>(std::clamp(static_cast<int>(volume_percent), 0, 200));
  std::lock_guard lock(s_state_mutex);
  s_game_audio_volume = static_cast<int>(volume);
  if (System::IsValid())
  {
    RunOnEmulationThread([volume]() {
      g_settings.audio_output_volume = volume;
      g_settings.audio_fast_forward_volume = volume;
      System::UpdateVolume();
    }, true);
  }
  else
  {
    g_settings.audio_output_volume = volume;
    g_settings.audio_fast_forward_volume = volume;
  }
  AppendPersistentLog("DuckStation game audio output volume set to " + std::to_string(volume) + "%\n");
#endif
}

extern "C" JNIEXPORT void JNICALL
Java_com_onlinectr_launcher_duckstation_DuckStationBridge_reset(JNIEnv*, jclass)
{
  std::lock_guard lock(s_state_mutex);
  LogStateLocked("reset");
}

extern "C" JNIEXPORT void JNICALL
Java_com_onlinectr_launcher_duckstation_DuckStationBridge_stop(JNIEnv*, jclass)
{
  std::unique_lock lock(s_state_mutex);
#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
  ClearCachedPadState();
  OnlineCtrClientStop();
  if (System::IsValidOrInitializing())
    RunOnEmulationThread([]() {
      if (System::IsValidOrInitializing())
        System::ShutdownSystem(false);
    }, true);
  s_core_thread_stop_requested = true;
  if (s_core_thread.joinable())
  {
    lock.unlock();
    s_core_thread.join();
    lock.lock();
  }
#endif
  s_game_path.clear();
  LogStateLocked("stop");
}

extern "C" JNIEXPORT void JNICALL
Java_com_onlinectr_launcher_duckstation_DuckStationBridge_saveState(JNIEnv*, jclass, jint slot)
{
  std::lock_guard lock(s_state_mutex);
  s_state_slot = slot;
  __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "saveState slot=%d", s_state_slot);
}

extern "C" JNIEXPORT void JNICALL
Java_com_onlinectr_launcher_duckstation_DuckStationBridge_loadState(JNIEnv*, jclass, jint slot)
{
  std::lock_guard lock(s_state_mutex);
  s_state_slot = slot;
  __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "loadState slot=%d", s_state_slot);
}

extern "C" JNIEXPORT void JNICALL
Java_com_onlinectr_launcher_duckstation_DuckStationBridge_pause(JNIEnv*, jclass)
{
  std::lock_guard lock(s_state_mutex);
#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
  if (System::IsValid() && !System::IsPaused())
    RunOnEmulationThread([]() { System::PauseSystem(true); }, true);
#endif
  s_paused = true;
  LogStateLocked("pause");
}

extern "C" JNIEXPORT void JNICALL
Java_com_onlinectr_launcher_duckstation_DuckStationBridge_resume(JNIEnv*, jclass)
{
  std::lock_guard lock(s_state_mutex);
#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
  if (System::IsValid() && System::IsPaused())
    RunOnEmulationThread([]() { System::PauseSystem(false); }, true);
#endif
  s_paused = false;
  LogStateLocked("resume");
}

extern "C" JNIEXPORT void JNICALL
Java_com_onlinectr_launcher_duckstation_DuckStationBridge_shutdown(JNIEnv*, jclass)
{
  std::unique_lock lock(s_state_mutex);
#ifdef ONLINECTR_DUCKSTATION_CORE_LINK
  ClearCachedPadState();
  OnlineCtrClientStop();
  if (System::IsValidOrInitializing())
    RunOnEmulationThread([]() {
      if (System::IsValidOrInitializing())
        System::ShutdownSystem(false);
    }, true);
  s_core_thread_stop_requested = true;
  if (s_core_thread.joinable())
  {
    lock.unlock();
    s_core_thread.join();
    lock.lock();
  }
  ShutdownDuckStationCoreLocked();
#endif
  ReleaseSurfaceLocked();
  s_initialized = false;
  s_game_path.clear();
  s_bios_path.clear();
  s_player_name.clear();
  LogStateLocked("shutdown");
}

extern "C" JNIEXPORT void JNICALL
Java_com_onlinectr_launcher_duckstation_DuckStationBridge_onTouch(JNIEnv*, jclass, jint action, jint pointer_id, jfloat x, jfloat y)
{
}

extern "C" JNIEXPORT void JNICALL
Java_com_onlinectr_launcher_duckstation_DuckStationBridge_onKey(JNIEnv*, jclass, jint key_code, jboolean pressed)
{
  int button = -1;
  switch (key_code)
  {
    case 19: button = static_cast<int>(AnalogController::Button::Up); break;
    case 20: button = static_cast<int>(AnalogController::Button::Down); break;
    case 21: button = static_cast<int>(AnalogController::Button::Left); break;
    case 22: button = static_cast<int>(AnalogController::Button::Right); break;
    case 96: button = static_cast<int>(AnalogController::Button::Cross); break;
    case 97: button = static_cast<int>(AnalogController::Button::Circle); break;
    case 99: button = static_cast<int>(AnalogController::Button::Triangle); break;
    case 100: button = static_cast<int>(AnalogController::Button::Square); break;
    case 102: button = static_cast<int>(AnalogController::Button::L1); break;
    case 103: button = static_cast<int>(AnalogController::Button::R1); break;
    case 104: button = static_cast<int>(AnalogController::Button::L2); break;
    case 105: button = static_cast<int>(AnalogController::Button::R2); break;
    case 108: button = static_cast<int>(AnalogController::Button::Start); break;
    case 109: button = static_cast<int>(AnalogController::Button::Select); break;
    default: break;
  }
  if (button >= 0)
    SetPadButtonState(button, pressed == JNI_TRUE);
}

extern "C" JNIEXPORT void JNICALL
Java_com_onlinectr_launcher_duckstation_DuckStationBridge_onButton(JNIEnv*, jclass, jint button, jboolean pressed)
{
  SetPadButtonState(button, pressed == JNI_TRUE);
}

extern "C" JNIEXPORT void JNICALL
Java_com_onlinectr_launcher_duckstation_DuckStationBridge_onAnalog(JNIEnv*, jclass, jfloat left_x, jfloat left_y)
{
  SetPadAnalogState(left_x, left_y);
}
