#ifndef RUNNER_SINGLE_INSTANCE_H_
#define RUNNER_SINGLE_INSTANCE_H_

#include <windows.h>

#include <cstdint>
#include <string>

namespace single_instance {

// Fixed named mutex held ONLY by non-portable (installed) instances so Inno
// Setup's AppMutex directive prompts the user to close a running installed
// instance before upgrading or uninstalling, while ignoring portable copies.
inline constexpr wchar_t kInstalledAppMutexName[] =
    L"Local\\JiuMiInventory_Installed";

// Normalizes a Windows path (full path resolution, slash normalization,
// trailing separator trimming, invariant lowercasing) for deterministic
// single-instance mutex hashing.
std::wstring NormalizePathForHash(const std::wstring& raw_path);

// Computes a 64-bit FNV-1a hash formatted as 16 lowercase hexadecimal digits.
std::wstring ComputeFnv1a64Hex(const std::wstring& value);

// Resolves the effective data directory matching Dart's StorageBootstrap:
// - If `portable.flag` exists next to the running `.exe`: `<exe_dir>\data`
// - Otherwise: `%LOCALAPPDATA%\JiuMi-Inventory`
std::wstring ResolveDataDirectoryPath(bool* is_portable_out);

class SingleInstanceGuard {
 public:
  SingleInstanceGuard() = default;
  ~SingleInstanceGuard();

  SingleInstanceGuard(const SingleInstanceGuard&) = delete;
  SingleInstanceGuard& operator=(const SingleInstanceGuard&) = delete;

  // Attempts to acquire the data-directory-scoped mutex (and the installed-mode
  // Inno Setup mutex when not portable).
  // Returns true if this process is the primary instance for its data
  // directory. Returns false if another instance already owns the same data
  // directory (after attempting to activate its existing main window).
  bool Acquire();

  // Tags the main application HWND so subsequent duplicate launches targeting
  // the same data directory can locate and wake this exact window.
  void AttachToWindow(HWND hwnd);

  // Explicitly releases window property and OS mutex handles.
  void Release();

 private:
  bool ActivateExistingWindow() const;

  HANDLE data_mutex_ = nullptr;
  HANDLE installed_mutex_ = nullptr;
  HWND attached_hwnd_ = nullptr;
  std::wstring data_mutex_name_;
  std::wstring window_prop_name_;
};

}  // namespace single_instance

#endif  // RUNNER_SINGLE_INSTANCE_H_
