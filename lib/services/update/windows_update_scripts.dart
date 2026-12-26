import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

@immutable
class PortableReplacementReport {
  const PortableReplacementReport({
    required this.updatedRelativePaths,
    required this.skippedRelativePaths,
  });

  final List<String> updatedRelativePaths;
  final List<String> skippedRelativePaths;
}

/// Generates detached Windows PowerShell updater scripts for installed-mode
/// (`setup.exe /SILENT`) and portable-mode (`portable.zip` safe in-place
/// replacement), and encapsulates the portable file-preservation policy.
class WindowsUpdateScripts {
  const WindowsUpdateScripts._();

  static const String powershellExecutable = 'powershell.exe';

  static const List<int> _utf8Bom = <int>[0xEF, 0xBB, 0xBF];

  static List<String> buildPowershellArgs(String scriptPath) {
    return <String>[
      '-NoProfile',
      '-NonInteractive',
      '-ExecutionPolicy',
      'Bypass',
      '-WindowStyle',
      'Hidden',
      '-File',
      scriptPath,
    ];
  }

  /// Encodes [content] as UTF-8 with BOM so Windows PowerShell 5.1 reads
  /// Chinese diagnostic logs and dialog text accurately on any system locale.
  static List<int> encodeUtf8WithBom(String content) {
    return <int>[..._utf8Bom, ...utf8.encode(content)];
  }

  /// Escapes a string literal for inclusion inside PowerShell single quotes.
  static String escapePowerShellSingleQuoted(String value) {
    return value.replaceAll("'", "''");
  }

  /// Normalizes a zip/relative path to forward-slash lowercase form without
  /// leading `./` or `/`.
  static String normalizeRelativePath(String relativePath) {
    var normalized = relativePath.replaceAll('\\', '/').trim();
    while (normalized.startsWith('./')) {
      normalized = normalized.substring(2);
    }
    while (normalized.startsWith('/')) {
      normalized = normalized.substring(1);
    }
    return normalized;
  }

  /// Returns `true` when [relativePath] belongs to protected portable user
  /// data/configuration and MUST NOT be overwritten or deleted during portable
  /// in-place replacement.
  ///
  /// Protected paths:
  /// - `portable.flag`
  /// - `backups/` (and all contents)
  /// - All user files under `data/` (e.g., `data/inventory.sqlite`,
  ///   `data/backups/`, `data/*.json`, `data/updates/`), **except** Flutter's
  ///   three engine runtime artifacts (`data/app.so`, `data/icudtl.dat`, and
  ///   `data/flutter_assets/**`) which must stay in sync with the updated
  ///   `jiumi_inventory.exe` and `flutter_windows.dll`.
  /// - All `*.json` configuration files outside `data/flutter_assets/`.
  static bool isPreservedPortableRelativePath(String relativePath) {
    final normalized = normalizeRelativePath(relativePath).toLowerCase();
    if (normalized.isEmpty) return true;

    if (normalized == 'portable.flag') {
      return true;
    }
    if (normalized == 'backups' || normalized.startsWith('backups/')) {
      return true;
    }
    if (normalized == 'data' || normalized.startsWith('data/')) {
      if (normalized == 'data/app.so' ||
          normalized == 'data/icudtl.dat' ||
          normalized == 'data/flutter_assets' ||
          normalized.startsWith('data/flutter_assets/')) {
        return false;
      }
      return true;
    }
    if (normalized.endsWith('.json')) {
      return true;
    }
    return false;
  }

  /// Applies the portable-mode file-preservation replacement policy from
  /// [zipPath] into [targetDir] using [stagingDir], then cleans up [stagingDir].
  ///
  /// Used both as the canonical Dart reference implementation and for automated
  /// verification of the preservation invariants against real temp directories.
  static Future<PortableReplacementReport> applyPortableZipReplacement({
    required String zipPath,
    required String targetDir,
    required String stagingDir,
  }) async {
    final stagingDirectory = Directory(stagingDir);
    if (await stagingDirectory.exists()) {
      await stagingDirectory.delete(recursive: true);
    }
    await stagingDirectory.create(recursive: true);

    final updated = <String>[];
    final skipped = <String>[];

    try {
      final zipBytes = await File(zipPath).readAsBytes();
      final archive = ZipDecoder().decodeBytes(zipBytes);
      final canonicalStaging = p.canonicalize(stagingDir);
      final canonicalTarget = p.canonicalize(targetDir);
      await Directory(canonicalTarget).create(recursive: true);

      for (final entry in archive) {
        if (!entry.isFile) continue;
        final rel = normalizeRelativePath(entry.name);
        if (rel.isEmpty) continue;

        final stagedPath = p.canonicalize(p.join(canonicalStaging, rel));
        if (!p.isWithin(canonicalStaging, stagedPath)) {
          throw FileSystemException(
            'Refusing zip entry outside staging directory',
            entry.name,
          );
        }
        final stagedFile = File(stagedPath);
        await stagedFile.parent.create(recursive: true);
        final content = entry.content as List<int>;
        await stagedFile.writeAsBytes(content, flush: true);

        if (isPreservedPortableRelativePath(rel)) {
          skipped.add(rel);
          continue;
        }

        final targetPath = p.canonicalize(p.join(canonicalTarget, rel));
        if (!p.isWithin(canonicalTarget, targetPath)) {
          throw FileSystemException(
            'Refusing target path outside portable directory',
            entry.name,
          );
        }
        final targetFile = File(targetPath);
        await targetFile.parent.create(recursive: true);
        await stagedFile.copy(targetPath);
        updated.add(rel);
      }

      return PortableReplacementReport(
        updatedRelativePaths: List<String>.unmodifiable(updated),
        skippedRelativePaths: List<String>.unmodifiable(skipped),
      );
    } finally {
      if (await stagingDirectory.exists()) {
        try {
          await stagingDirectory.delete(recursive: true);
        } catch (_) {
          // Best-effort staging cleanup.
        }
      }
    }
  }

  static String _buildShowErrorDialogFunction(String title) {
    final escapedTitle = escapePowerShellSingleQuoted(title);
    return '''
function Show-UpdateErrorDialog {
  param([string]\$Message)
  try {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
    [System.Windows.Forms.MessageBox]::Show(
      \$Message,
      '$escapedTitle',
      [System.Windows.Forms.MessageBoxButtons]::OK,
      [System.Windows.Forms.MessageBoxIcon]::Error
    ) | Out-Null
  } catch {
    # Ignore UI dialog failures in headless sessions.
  }
}''';
  }

  static String _buildWaitForParentExitBlock(String comment) {
    return '''
  # $comment
  \$deadline = (Get-Date).AddSeconds(30)
  while ((Get-Date) -lt \$deadline) {
    \$running = Get-Process -Id \$parentPid -ErrorAction SilentlyContinue
    if (\$null -eq \$running) { break }
    Start-Sleep -Milliseconds 200
  }
  Start-Sleep -Milliseconds 300''';
  }

  static String _buildScriptSelfCleanupBlock() {
    return '''
  try {
    if (Test-Path -LiteralPath \$scriptFile -PathType Leaf) {
      Remove-Item -LiteralPath \$scriptFile -Force -ErrorAction SilentlyContinue
    }
  } catch {
    # Ignore script cleanup failure.
  }''';
  }

  /// Builds a detached Windows PowerShell script for **Installed Mode**.
  ///
  /// The script waits for [parentPid] to exit (releasing the per-user
  /// installed AppMutex, data-directory single-instance mutex, and file
  /// handles), runs [setupExePath] with `/SILENT`, automatically relaunches
  /// [appExePath], and cleans up itself. On error, it writes a diagnostic log
  /// to [logFilePath] and displays a Chinese recovery MessageBox.
  static String buildInstalledUpdaterScript({
    required int parentPid,
    required String setupExePath,
    required String appExePath,
    required String logFilePath,
    required String scriptFilePath,
  }) {
    final escapedSetup = escapePowerShellSingleQuoted(setupExePath);
    final escapedApp = escapePowerShellSingleQuoted(appExePath);
    final escapedLog = escapePowerShellSingleQuoted(logFilePath);
    final escapedScript = escapePowerShellSingleQuoted(scriptFilePath);
    final showErrorDialogFn =
        _buildShowErrorDialogFunction('JiuMi库存本 - 自动更新失败');
    final waitForParentExit = _buildWaitForParentExitBlock(
      'Wait for main process to exit and release per-user installed AppMutex and data-directory mutex.',
    );
    final selfCleanup = _buildScriptSelfCleanupBlock();

    return '''
\$ErrorActionPreference = 'Stop'
\$parentPid = $parentPid
\$setupExe = '$escapedSetup'
\$appExe = '$escapedApp'
\$logFile = '$escapedLog'
\$scriptFile = '$escapedScript'

$showErrorDialogFn

function Write-DiagnosticLog {
  param([string]\$Detail)
  try {
    \$timestamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    \$content = @(
      "[\$timestamp] JiuMi-Inventory Windows Installed Update Error",
      "ParentPid: \$parentPid",
      "SetupExe: \$setupExe",
      "AppExe: \$appExe",
      "Detail: \$Detail"
    ) -join "`r`n"
    Set-Content -LiteralPath \$logFile -Value \$content -Encoding UTF8
  } catch {
    # Best-effort logging.
  }
}

try {
$waitForParentExit

  if (-not (Test-Path -LiteralPath \$setupExe -PathType Leaf)) {
    throw "Installer file not found: \$setupExe"
  }

  \$proc = Start-Process -FilePath \$setupExe -ArgumentList @('/SILENT') -Wait -PassThru
  if (\$proc.ExitCode -ne 0) {
    throw "Installer exited with non-zero code: \$(\$proc.ExitCode)"
  }

  if (Test-Path -LiteralPath \$appExe -PathType Leaf) {
    \$appDir = Split-Path -Parent \$appExe
    Start-Process -FilePath \$appExe -WorkingDirectory \$appDir
  }
} catch {
  \$errText = \$_.Exception.Message
  Write-DiagnosticLog -Detail \$errText
  \$notice = "自动更新安装失败，您的本地库存数据未受影响。`r`n`r`n请手动双击运行已下载的安装包完成覆盖安装：`r`n\$setupExe`r`n`r`n错误日志：\$logFile`r`n详情：\$errText"
  Show-UpdateErrorDialog -Message \$notice
} finally {
$selfCleanup
}
''';
  }

  /// Builds a detached Windows PowerShell script for **Portable Mode**.
  ///
  /// The script lives outside [targetDir] (in system temp), waits for
  /// [parentPid] to exit, extracts [zipPath] to [stagingDir], copies program
  /// and Flutter runtime files into [targetDir] while strictly preserving
  /// `data/` user data, `backups/`, `portable.flag`, and all `*.json` user
  /// config files, then relaunches [appExePath] and cleans up temporary files.
  /// On failure, it preserves a diagnostic log at [logFilePath] and surfaces a
  /// clear Chinese recovery MessageBox instructing manual extraction.
  static String buildPortableUpdaterScript({
    required int parentPid,
    required String zipPath,
    required String targetDir,
    required String appExePath,
    required String stagingDir,
    required String logFilePath,
    required String scriptFilePath,
  }) {
    final escapedZip = escapePowerShellSingleQuoted(zipPath);
    final escapedTarget = escapePowerShellSingleQuoted(targetDir);
    final escapedApp = escapePowerShellSingleQuoted(appExePath);
    final escapedStage = escapePowerShellSingleQuoted(stagingDir);
    final escapedLog = escapePowerShellSingleQuoted(logFilePath);
    final escapedScript = escapePowerShellSingleQuoted(scriptFilePath);
    final showErrorDialogFn =
        _buildShowErrorDialogFunction('JiuMi库存本 - 便携版自动更新失败');
    final waitForParentExit = _buildWaitForParentExitBlock(
      'Wait for main process to exit so executable/DLL locks and data-directory mutex are released.',
    );
    final selfCleanup = _buildScriptSelfCleanupBlock();

    return '''
\$ErrorActionPreference = 'Stop'
\$parentPid = $parentPid
\$zipPath = '$escapedZip'
\$targetDir = '$escapedTarget'
\$appExe = '$escapedApp'
\$stagingDir = '$escapedStage'
\$logFile = '$escapedLog'
\$scriptFile = '$escapedScript'

$showErrorDialogFn

function Write-DiagnosticLog {
  param([string]\$Detail)
  try {
    \$timestamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    \$content = @(
      "[\$timestamp] JiuMi-Inventory Windows Portable Update Error",
      "ParentPid: \$parentPid",
      "ZipPath: \$zipPath",
      "TargetDir: \$targetDir",
      "StagingDir: \$stagingDir",
      "Detail: \$Detail"
    ) -join "`r`n"
    Set-Content -LiteralPath \$logFile -Value \$content -Encoding UTF8
  } catch {
    # Best-effort logging.
  }
}

function Test-IsPreservedPortablePath {
  param([string]\$RelativePath)
  \$norm = (\$RelativePath -replace '\\\\', '/').Trim().TrimStart('/').ToLowerInvariant()
  while (\$norm.StartsWith('./')) {
    \$norm = \$norm.Substring(2)
  }
  if ([string]::IsNullOrEmpty(\$norm)) { return \$true }
  if (\$norm -eq 'portable.flag') { return \$true }
  if (\$norm -eq 'backups' -or \$norm.StartsWith('backups/')) { return \$true }
  if (\$norm -eq 'data' -or \$norm.StartsWith('data/')) {
    if (\$norm -eq 'data/app.so' -or
        \$norm -eq 'data/icudtl.dat' -or
        \$norm -eq 'data/flutter_assets' -or
        \$norm.StartsWith('data/flutter_assets/')) {
      return \$false
    }
    return \$true
  }
  if (\$norm.EndsWith('.json')) { return \$true }
  return \$false
}

function Copy-FileWithRetry {
  param(
    [string]\$SourcePath,
    [string]\$DestinationPath
  )
  \$destParent = Split-Path -Parent \$DestinationPath
  if (-not (Test-Path -LiteralPath \$destParent -PathType Container)) {
    New-Item -Path \$destParent -ItemType Directory -Force | Out-Null
  }
  \$maxAttempts = 8
  for (\$attempt = 1; \$attempt -le \$maxAttempts; \$attempt++) {
    try {
      Copy-Item -LiteralPath \$SourcePath -Destination \$DestinationPath -Force
      return
    } catch {
      if (\$attempt -eq \$maxAttempts) {
        throw
      }
      Start-Sleep -Milliseconds (250 * \$attempt)
    }
  }
}

try {
$waitForParentExit

  if (-not (Test-Path -LiteralPath \$zipPath -PathType Leaf)) {
    throw "Portable zip package not found: \$zipPath"
  }

  if (Test-Path -LiteralPath \$stagingDir) {
    Remove-Item -LiteralPath \$stagingDir -Recurse -Force
  }
  New-Item -Path \$stagingDir -ItemType Directory -Force | Out-Null

  Add-Type -AssemblyName System.IO.Compression.FileSystem
  [System.IO.Compression.ZipFile]::ExtractToDirectory(\$zipPath, \$stagingDir)

  \$stageRoot = (Resolve-Path -LiteralPath \$stagingDir).Path
  if (-not \$stageRoot.EndsWith('\\')) { \$stageRoot = \$stageRoot + '\\' }

  \$files = Get-ChildItem -LiteralPath \$stagingDir -File -Recurse
  foreach (\$file in \$files) {
    \$relPath = \$file.FullName.Substring(\$stageRoot.Length)
    if (Test-IsPreservedPortablePath -RelativePath \$relPath) {
      continue
    }
    \$destPath = Join-Path \$targetDir \$relPath
    Copy-FileWithRetry -SourcePath \$file.FullName -DestinationPath \$destPath
  }

  if (Test-Path -LiteralPath \$appExe -PathType Leaf) {
    Start-Process -FilePath \$appExe -WorkingDirectory \$targetDir
  }
} catch {
  \$errText = \$_.Exception.Message
  Write-DiagnosticLog -Detail \$errText
  \$notice = "便携版自动更新失败（可能是杀毒软件拦截或文件被占用），您的本地数据（data/、backups/、portable.flag 与配置文件）未被修改。`r`n`r`n请关闭杀毒拦截后，手动解压以下压缩包并覆盖程序文件（保留 data 目录与 portable.flag）：`r`n\$zipPath`r`n`r`n诊断日志：\$logFile`r`n错误详情：\$errText"
  Show-UpdateErrorDialog -Message \$notice
} finally {
  try {
    if (Test-Path -LiteralPath \$stagingDir) {
      Remove-Item -LiteralPath \$stagingDir -Recurse -Force -ErrorAction SilentlyContinue
    }
  } catch {
    # Ignore staging cleanup failure.
  }
$selfCleanup
}
''';
  }
}
