#include "single_instance.h"

#include <shlobj.h>

#include <vector>

namespace single_instance {

namespace {

constexpr wchar_t kAppFolderName[] = L"JiuMi-Inventory";
constexpr wchar_t kPortableFlagFileName[] = L"portable.flag";
constexpr wchar_t kDataSubdirName[] = L"data";

std::wstring GetExecutableDirectory() {
  std::vector<wchar_t> buffer(MAX_PATH);
  while (true) {
    DWORD copied = ::GetModuleFileNameW(
        nullptr, buffer.data(), static_cast<DWORD>(buffer.size()));
    if (copied == 0) {
      return L"";
    }
    if (copied < buffer.size() - 1) {
      std::wstring full_path(buffer.data(), copied);
      const size_t sep = full_path.find_last_of(L"\\/");
      if (sep == std::wstring::npos) {
        return L"";
      }
      return full_path.substr(0, sep);
    }
    if (buffer.size() >= 32768) {
      return L"";
    }
    buffer.resize(buffer.size() * 2);
  }
}

std::wstring GetLocalAppDataDirectory() {
  DWORD required = ::GetEnvironmentVariableW(L"LOCALAPPDATA", nullptr, 0);
  if (required > 1) {
    std::vector<wchar_t> buffer(required);
    DWORD written =
        ::GetEnvironmentVariableW(L"LOCALAPPDATA", buffer.data(), required);
    if (written > 0 && written < required) {
      return std::wstring(buffer.data(), written);
    }
  }

  PWSTR known_path = nullptr;
  if (SUCCEEDED(::SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr,
                                       &known_path)) &&
      known_path != nullptr) {
    std::wstring result(known_path);
    ::CoTaskMemFree(known_path);
    return result;
  }
  return L"";
}

bool FileExists(const std::wstring& path) {
  const DWORD attrs = ::GetFileAttributesW(path.c_str());
  return attrs != INVALID_FILE_ATTRIBUTES &&
         (attrs & FILE_ATTRIBUTE_DIRECTORY) == 0;
}

std::wstring JoinPath(const std::wstring& base, const std::wstring& child) {
  if (base.empty()) {
    return child;
  }
  const wchar_t last = base.back();
  if (last == L'\\' || last == L'/') {
    return base + child;
  }
  return base + L"\\" + child;
}

struct FindWindowContext {
  const wchar_t* prop_name;
  HWND found_hwnd;
};

BOOL CALLBACK EnumWindowsProc(HWND hwnd, LPARAM lparam) {
  auto* ctx = reinterpret_cast<FindWindowContext*>(lparam);
  if (ctx == nullptr || ctx->prop_name == nullptr) {
    return FALSE;
  }
  if (::GetPropW(hwnd, ctx->prop_name) != nullptr) {
    ctx->found_hwnd = hwnd;
    return FALSE;
  }
  return TRUE;
}

}  // namespace

std::wstring NormalizePathForHash(const std::wstring& raw_path) {
  if (raw_path.empty()) {
    return L"";
  }

  std::wstring resolved = raw_path;
  DWORD full_len = ::GetFullPathNameW(raw_path.c_str(), 0, nullptr, nullptr);
  if (full_len > 0) {
    std::vector<wchar_t> buffer(full_len);
    DWORD written =
        ::GetFullPathNameW(raw_path.c_str(), full_len, buffer.data(), nullptr);
    if (written > 0 && written < full_len) {
      resolved.assign(buffer.data(), written);
    }
  }

  for (wchar_t& ch : resolved) {
    if (ch == L'/') {
      ch = L'\\';
    }
  }

  // Trim trailing backslashes except drive roots like "C:\".
  while (resolved.size() > 3 && resolved.back() == L'\\') {
    resolved.pop_back();
  }

  // Locale-invariant lowercase so casing differences map to the same mutex.
  int lower_len = ::LCMapStringEx(
      LOCALE_NAME_INVARIANT, LCMAP_LOWERCASE, resolved.c_str(),
      static_cast<int>(resolved.size()), nullptr, 0, nullptr, nullptr, 0);
  if (lower_len > 0) {
    std::vector<wchar_t> lowered(static_cast<size_t>(lower_len));
    int written = ::LCMapStringEx(
        LOCALE_NAME_INVARIANT, LCMAP_LOWERCASE, resolved.c_str(),
        static_cast<int>(resolved.size()), lowered.data(), lower_len, nullptr,
        nullptr, 0);
    if (written == lower_len) {
      resolved.assign(lowered.data(), static_cast<size_t>(lower_len));
    }
  }

  return resolved;
}

std::wstring ComputeFnv1a64Hex(const std::wstring& value) {
  constexpr uint64_t kFnvOffsetBasis = 14695981039346656037ULL;
  constexpr uint64_t kFnvPrime = 1099511628211ULL;

  uint64_t hash = kFnvOffsetBasis;
  for (wchar_t ch : value) {
    const uint16_t code_unit = static_cast<uint16_t>(ch);
    hash ^= static_cast<uint8_t>(code_unit & 0xFF);
    hash *= kFnvPrime;
    hash ^= static_cast<uint8_t>((code_unit >> 8) & 0xFF);
    hash *= kFnvPrime;
  }

  constexpr wchar_t kHexDigits[] = L"0123456789abcdef";
  std::wstring hex(16, L'0');
  for (int i = 15; i >= 0; --i) {
    hex[static_cast<size_t>(i)] = kHexDigits[hash & 0x0F];
    hash >>= 4;
  }
  return hex;
}

std::wstring ResolveDataDirectoryPath(bool* is_portable_out) {
  bool is_portable = false;
  const std::wstring exe_dir = GetExecutableDirectory();
  if (!exe_dir.empty()) {
    const std::wstring portable_flag = JoinPath(exe_dir, kPortableFlagFileName);
    if (FileExists(portable_flag)) {
      is_portable = true;
      if (is_portable_out != nullptr) {
        *is_portable_out = true;
      }
      return JoinPath(exe_dir, kDataSubdirName);
    }
  }

  if (is_portable_out != nullptr) {
    *is_portable_out = is_portable;
  }

  const std::wstring local_app_data = GetLocalAppDataDirectory();
  if (!local_app_data.empty()) {
    return JoinPath(local_app_data, kAppFolderName);
  }
  return exe_dir.empty() ? std::wstring(kAppFolderName)
                         : JoinPath(exe_dir, kDataSubdirName);
}

SingleInstanceGuard::~SingleInstanceGuard() {
  Release();
}

bool SingleInstanceGuard::Acquire() {
  bool is_portable = false;
  const std::wstring data_dir = ResolveDataDirectoryPath(&is_portable);
  const std::wstring normalized = NormalizePathForHash(data_dir);
  const std::wstring hash_hex = ComputeFnv1a64Hex(normalized);

  data_mutex_name_ = L"Local\\JiuMiInventory_Data_" + hash_hex;
  window_prop_name_ = L"JiuMiInventory_Instance_" + hash_hex;

  data_mutex_ = ::CreateMutexW(nullptr, TRUE, data_mutex_name_.c_str());
  const DWORD last_error = ::GetLastError();

  if ((data_mutex_ != nullptr && last_error == ERROR_ALREADY_EXISTS) ||
      (data_mutex_ == nullptr && last_error == ERROR_ACCESS_DENIED)) {
    if (data_mutex_ != nullptr) {
      ::CloseHandle(data_mutex_);
      data_mutex_ = nullptr;
    }
    ActivateExistingWindow();
    return false;
  }

  // Non-portable (installed) instances also hold a fixed named mutex checked by
  // Inno Setup's AppMutex directive during upgrade/uninstall.
  if (!is_portable) {
    installed_mutex_ = ::CreateMutexW(nullptr, FALSE, kInstalledAppMutexName);
  }

  return true;
}

void SingleInstanceGuard::AttachToWindow(HWND hwnd) {
  if (hwnd == nullptr || window_prop_name_.empty()) {
    return;
  }
  ::SetPropW(hwnd, window_prop_name_.c_str(), reinterpret_cast<HANDLE>(1));
  attached_hwnd_ = hwnd;
}

void SingleInstanceGuard::Release() {
  if (attached_hwnd_ != nullptr) {
    if (::IsWindow(attached_hwnd_) && !window_prop_name_.empty()) {
      ::RemovePropW(attached_hwnd_, window_prop_name_.c_str());
    }
    attached_hwnd_ = nullptr;
  }

  if (installed_mutex_ != nullptr) {
    ::CloseHandle(installed_mutex_);
    installed_mutex_ = nullptr;
  }

  if (data_mutex_ != nullptr) {
    ::ReleaseMutex(data_mutex_);
    ::CloseHandle(data_mutex_);
    data_mutex_ = nullptr;
  }
}

bool SingleInstanceGuard::ActivateExistingWindow() const {
  if (window_prop_name_.empty()) {
    return false;
  }

  constexpr int kMaxAttempts = 10;
  constexpr DWORD kRetryDelayMs = 50;

  for (int attempt = 0; attempt < kMaxAttempts; ++attempt) {
    FindWindowContext ctx{window_prop_name_.c_str(), nullptr};
    ::EnumWindows(EnumWindowsProc, reinterpret_cast<LPARAM>(&ctx));
    if (ctx.found_hwnd != nullptr) {
      DWORD target_pid = 0;
      ::GetWindowThreadProcessId(ctx.found_hwnd, &target_pid);
      if (target_pid != 0) {
        ::AllowSetForegroundWindow(target_pid);
      }
      if (::IsIconic(ctx.found_hwnd)) {
        ::ShowWindow(ctx.found_hwnd, SW_RESTORE);
      } else {
        ::ShowWindow(ctx.found_hwnd, SW_SHOW);
      }
      ::BringWindowToTop(ctx.found_hwnd);
      ::SetForegroundWindow(ctx.found_hwnd);
      return true;
    }
    ::Sleep(kRetryDelayMs);
  }

  return false;
}

}  // namespace single_instance
