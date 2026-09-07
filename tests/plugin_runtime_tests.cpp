#include <windows.h>

#include <cstdlib>
#include <iostream>
#include <string>

namespace {
struct AutorunInterface {
  DWORD size;
  HWND main_window;
  void* adapter;
};
int registered_commands = 0;
int adapter_result = 0;
int enter_count = 0;
WNDPROC original_edit_proc = nullptr;
int __stdcall Adapter(UINT message, void*) {
  if (message == 1) ++registered_commands;
  return adapter_result;
}
LRESULT CALLBACK EditProc(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == WM_KEYDOWN && wparam == VK_RETURN) {
    ++enter_count;
    return 0;
  }
  return CallWindowProcW(original_edit_proc, window, message, wparam, lparam);
}
void Pump(DWORD duration) {
  const ULONGLONG until = GetTickCount64() + duration;
  do {
    MSG msg{};
    while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
      TranslateMessage(&msg);
      DispatchMessageW(&msg);
    }
    Sleep(5);
  } while (GetTickCount64() < until);
}
bool WaitActive(HWND window, bool expected) {
  for (int i = 0; i < 100; ++i) {
    if ((GetPropW(window, L"TCUNCGuard.Active") != nullptr) == expected) return true;
    Pump(10);
  }
  return false;
}
void Require(bool ok, const char* message) {
  if (!ok) {
    std::cerr << "FAIL: " << message << '\n';
    std::exit(EXIT_FAILURE);
  }
}
void PressEnter(HWND window, HWND edit) {
  SetForegroundWindow(window);
  SetFocus(edit);
  Pump(30);
  Require(GetForegroundWindow() == window && GetFocus() == edit,
          "Test window did not receive focus; keyboard input was not sent");
  INPUT input[2]{};
  input[0].type = INPUT_KEYBOARD;
  input[0].ki.wVk = VK_RETURN;
  input[1] = input[0];
  input[1].ki.dwFlags = KEYEVENTF_KEYUP;
  Require(SendInput(2, input, sizeof(INPUT)) == 2, "SendInput failed");
  const int before = enter_count;
  for (int i = 0; i < 100 && enter_count == before; ++i) Pump(10);
  Pump(30);
  Require(enter_count == before + 1, "Enter was dropped or delivered twice");
}
void CheckPath(HWND window, HWND edit, const wchar_t* input, const wchar_t* expected) {
  SetWindowTextW(edit, input);
  PressEnter(window, edit);
  wchar_t text[256]{};
  GetWindowTextW(edit, text, 256);
  Require(std::wstring(text) == expected, "Incorrect path after Enter");
}
}  // namespace

int wmain(int argc, wchar_t** argv) {
  Require(argc >= 2, "Expected DLL path");
  const bool keyboard = argc > 2 && std::wstring(argv[2]) == L"--keyboard";
  HINSTANCE instance = GetModuleHandleW(nullptr);
  WNDCLASSW wc{};
  wc.lpfnWndProc = DefWindowProcW;
  wc.hInstance = instance;
  wc.lpszClassName = L"TTOTAL_CMD";
  Require(RegisterClassW(&wc) != 0, "Main class registration failed");
  wc.lpszClassName = L"Window";
  Require(RegisterClassW(&wc) != 0, "Path container registration failed");
  HWND window = CreateWindowW(L"TTOTAL_CMD", L"TCUNCGuard runtime test",
      WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT, 600, 180,
      nullptr, nullptr, instance, nullptr);
  Require(window != nullptr, "Test window creation failed");
  HWND panel = CreateWindowW(L"Window", L"", WS_CHILD | WS_VISIBLE,
      10, 10, 550, 50, window, nullptr, instance, nullptr);
  HWND edit = CreateWindowW(L"Edit", L"", WS_CHILD | WS_VISIBLE | WS_BORDER,
      0, 0, 540, 30, panel, nullptr, instance, nullptr);
  Require(panel != nullptr && edit != nullptr, "Path control creation failed");
  original_edit_proc = reinterpret_cast<WNDPROC>(SetWindowLongPtrW(
      edit, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(&EditProc)));
  HMODULE dll = LoadLibraryW(argv[1]);
  Require(dll != nullptr, "Release DLL failed to load");
  using Init = void(__stdcall*)(const AutorunInterface*);
  using Stop = int(__stdcall*)(void*);
  auto init = reinterpret_cast<Init>(GetProcAddress(dll, "Autorun_PluginInit"));
  auto stop = reinterpret_cast<Stop>(GetProcAddress(dll, "TCUNCGuardStop"));
  Require(init != nullptr && stop != nullptr, "Required exports missing");
  init(nullptr);
  AutorunInterface info{0, window, reinterpret_cast<void*>(&Adapter)};
  init(&info);
  Require(GetPropW(window, L"TCUNCGuard.Active") == nullptr, "Invalid interface was accepted");
  info.size = sizeof(info);
  adapter_result = 1;
  init(&info);
  Pump(50);
  Require(GetPropW(window, L"TCUNCGuard.Active") == nullptr,
          "Worker started even though Autorun rejected the stop command");
  adapter_result = 0;
  for (int cycle = 0; cycle < 3; ++cycle) {
    init(&info);
    Require(WaitActive(window, true), "Worker did not start");
    if (keyboard && cycle == 0) {
      ShowWindow(window, SW_SHOW);
      CheckPath(window, edit, L"\u0441:\\Windows", L"c:\\Windows");
      CheckPath(window, edit, L"\\\\server\\\u0421$\\Windows", L"\\\\server\\C$\\Windows");
      CheckPath(window, edit, L"\\\\server\\\u0441ache$", L"\\\\server\\\u0441ache$");
      CheckPath(window, edit, L"C:\\Windows", L"C:\\Windows");
      Require(reinterpret_cast<ULONG_PTR>(GetPropW(window, L"TCUNCGuard.Corrections")) == 2,
              "Correction counter does not match actual corrections");
    }
    Require(stop(nullptr) == 0, "Stop command failed");
    Require(WaitActive(window, false), "Hook remained active after stop");
    Require(GetPropW(window, L"TCUNCGuard.Corrections") == nullptr, "Counter property survived stop");
    Require(stop(nullptr) == 0, "Repeated stop failed");
  }
  Require(registered_commands == 4, "Stop command registration failed");
  if (keyboard) CheckPath(window, edit, L"\u0441:\\Windows", L"\u0441:\\Windows");
  FreeLibrary(dll);
  DestroyWindow(window);
  std::cout << "DLL load, validation, three start/stop cycles and unload passed";
  if (keyboard) std::cout << "; real Enter input and correction checks passed";
  std::cout << '\n';
  return EXIT_SUCCESS;
}
