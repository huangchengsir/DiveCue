#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  const bool studio = wcscmp(command_line, L"--studio") == 0;
  const bool replay = wcsncmp(command_line, L"--replay ", 9) == 0;
  const bool update = wcscmp(command_line, L"--check-update") == 0;
  const auto title = update ? L"DiveCue Update" : replay ? L"DiveCue Replay" : studio ? L"DiveCue Studio" : L"DiveCue";
  HANDLE singleton = replay ? nullptr : CreateMutexW(nullptr, FALSE, update ? L"Local\\DiveCue.Update" : studio ? L"Local\\DiveCue.Studio" : L"Local\\DiveCue.Console");
  if (singleton && GetLastError() == ERROR_ALREADY_EXISTS) {
    if (auto existing = FindWindowW(L"SKYDIVE_RELAY_FLUTTER_WINDOW", title)) {
      if (IsIconic(existing)) ShowWindow(existing, SW_RESTORE);
      SetForegroundWindow(existing);
    }
    CloseHandle(singleton);
    return EXIT_SUCCESS;
  }
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  RECT area{};
  SystemParametersInfoW(SPI_GETWORKAREA, 0, &area, 0);
  const auto scale = GetDpiForSystem() / 96.0;
  const auto w = static_cast<unsigned int>((area.right-area.left) / scale);
  const auto h = static_cast<unsigned int>((area.bottom-area.top) / scale);
  const auto width = w > 1232 ? 1192 : w - 32;
  const auto height = h > 808 ? 764 : h - 32;
  Win32Window::Point origin((w-width)/2, (h-height)/2);
  Win32Window::Size size(width, height);
  if (!window.Create(title, origin, size)) {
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
