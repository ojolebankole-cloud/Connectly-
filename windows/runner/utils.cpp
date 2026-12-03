#include "utils.h"

#include <windows.h>
#include <shellapi.h>

#include <cstddef>
#include <string>
#include <utility>

std::vector<std::string> GetCommandLineArguments() {
  int argc = 0;
  wchar_t** argv = CommandLineToArgvW(GetCommandLineW(), &argc);
  if (argv == nullptr) {
    return {};
  }

  std::vector<std::string> result;
  result.reserve(argc > 1 ? static_cast<std::size_t>(argc - 1) : 0);

  // Skip argv[0], which is the executable path.
  for (int i = 1; i < argc; ++i) {
    const int required = WideCharToMultiByte(
        CP_UTF8, 0, argv[i], -1, nullptr, 0, nullptr, nullptr);
    if (required <= 1) {
      continue;
    }

    std::string argument(static_cast<std::size_t>(required), '\0');
    const int converted = WideCharToMultiByte(
        CP_UTF8, 0, argv[i], -1, argument.data(), required, nullptr, nullptr);
    if (converted > 0) {
      argument.resize(static_cast<std::size_t>(converted - 1));
      result.push_back(std::move(argument));
    }
  }

  LocalFree(argv);
  return result;
}
