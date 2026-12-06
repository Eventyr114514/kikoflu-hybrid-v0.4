#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <string>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");
  // Flutter 3.47+ uses Impeller (Vulkan) by default on Windows. Some real
  // desktops/GPU drivers render a blank white client area, so keep the
  // portable build on the Skia renderer.
  project.set_impeller_switch(flutter::ImpellerSwitch::Disabled);
  // Prefer the discrete GPU; virtual display adapters (Todesk/Parsec/etc.)
  // are often selected by default and can produce a white client area.
  project.set_gpu_preference(flutter::GpuPreference::HighPerformancePreference);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  std::wstring title = L"FluH V" +
                       std::to_wstring(FLUTTER_VERSION_MAJOR) + L"." +
                       std::to_wstring(FLUTTER_VERSION_MINOR);
  int patch = FLUTTER_VERSION_PATCH;
  if (patch != 0) {
    title += L"." + std::to_wstring(patch);
  }
  title += L" - \u672C\u5730\u97F3\u58F0\u5E93";
  if (!window.Create(title.c_str(), origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
