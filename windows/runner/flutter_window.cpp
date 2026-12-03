#include "flutter_window.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() = default;

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  const RECT client_area = GetClientArea();
  const int width = client_area.right - client_area.left;
  const int height = client_area.bottom - client_area.top;
  if (width <= 0 || height <= 0) {
    return false;
  }

  flutter_controller_ =
      std::make_unique<flutter::FlutterViewController>(width, height, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }

  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  flutter_controller_->engine()->SetNextFrameCallback(
      [this]() { Show(); });
  flutter_controller_->ForceRedraw();
  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }
  Win32Window::OnDestroy();
}
