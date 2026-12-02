#include "win32_window.h"
#include <windowsx.h>
namespace { constexpr wchar_t kWindowClass[] = L"FLUTTER_RUNNER_WIN32_WINDOW"; }
Win32Window::Win32Window() = default;
Win32Window::~Win32Window() = default;
bool Win32Window::Create(const std::wstring& title, const Point& origin, const Size& size) {
  WNDCLASS wc = {}; wc.lpfnWndProc = Win32Window::WndProc; wc.hInstance = GetModuleHandle(nullptr); wc.lpszClassName = kWindowClass; wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
  RegisterClass(&wc);
  window_handle_ = CreateWindow(kWindowClass, title.c_str(), WS_OVERLAPPEDWINDOW, origin.x, origin.y, size.width, size.height, nullptr, nullptr, wc.hInstance, this);
  return window_handle_ != nullptr;
}
void Win32Window::Show() { ShowWindow(window_handle_, SW_SHOWNORMAL); UpdateWindow(window_handle_); }
void Win32Window::SetQuitOnClose(bool value) { quit_on_close_ = value; }
HWND Win32Window::GetHandle() { return window_handle_; }
RECT Win32Window::GetClientArea() { RECT r = {}; GetClientRect(window_handle_, &r); return r; }
void Win32Window::SetChildContent(HWND content) { SetParent(content, window_handle_); SetWindowLong(content, GWL_STYLE, WS_VISIBLE); MoveWindow(content, 0, 0, GetClientArea().right, GetClientArea().bottom, TRUE); }
bool Win32Window::OnCreate() { return true; }
void Win32Window::OnDestroy() {}
LRESULT CALLBACK Win32Window::WndProc(HWND hwnd, UINT msg, WPARAM wparam, LPARAM lparam) {
  Win32Window* that = reinterpret_cast<Win32Window*>(GetWindowLongPtr(hwnd, GWLP_USERDATA));
  if (msg == WM_NCCREATE) { auto* create = reinterpret_cast<CREATESTRUCT*>(lparam); that = static_cast<Win32Window*>(create->lpCreateParams); SetWindowLongPtr(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(that)); that->window_handle_ = hwnd; }
  return that ? that->MessageHandler(hwnd, msg, wparam, lparam) : DefWindowProc(hwnd, msg, wparam, lparam);
}
LRESULT Win32Window::MessageHandler(HWND hwnd, UINT msg, WPARAM wparam, LPARAM lparam) {
  switch (msg) { case WM_CREATE: return OnCreate() ? 0 : -1; case WM_SIZE: return 0; case WM_DESTROY: OnDestroy(); if (quit_on_close_) PostQuitMessage(0); return 0; }
  return DefWindowProc(hwnd, msg, wparam, lparam);
}
