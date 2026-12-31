import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:jiumi_inventory/core/testing/test_error_collector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

const String _kRawOutputDirDefine = String.fromEnvironment(
  'AI_E2E_OUTPUT_DIR',
  defaultValue: '',
);

@immutable
class CapturedScreenshot {
  const CapturedScreenshot({
    required this.index,
    required this.stepName,
    required this.fileName,
    required this.filePath,
    required this.byteLength,
    required this.capturedAtUtc,
  });

  final int index;
  final String stepName;
  final String fileName;
  final String filePath;
  final int byteLength;
  final DateTime capturedAtUtc;

  Map<String, Object?> toJson() => {
        'index': index,
        'stepName': stepName,
        'fileName': fileName,
        'filePath': filePath,
        'byteLength': byteLength,
        'capturedAtUtc': capturedAtUtc.toIso8601String(),
      };
}

@immutable
class E2eArtifactReport {
  const E2eArtifactReport({
    required this.outputDir,
    required this.errorSummaryJsonPath,
    required this.errorSummaryTextPath,
    required this.screenshots,
  });

  final String outputDir;
  final String errorSummaryJsonPath;
  final String errorSummaryTextPath;
  final List<CapturedScreenshot> screenshots;
}

/// Captures PNG screenshots via [RenderRepaintBoundary.toImage] (works across
/// Windows, Android, iOS, and headless `flutter test`) and writes structured
/// error summary logs for visual & P0 gate inspection.
class E2eArtifactWriter {
  E2eArtifactWriter._({
    required this.runName,
    required this.platformTag,
    required this.outputDir,
  });

  final String runName;
  final String platformTag;
  final Directory outputDir;
  final List<CapturedScreenshot> _screenshots = <CapturedScreenshot>[];

  List<CapturedScreenshot> get screenshots => List.unmodifiable(_screenshots);

  static String sanitizeSlug(String raw) {
    final lower = raw.trim().toLowerCase();
    final replaced = lower.replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    final trimmed = replaced.replaceAll(RegExp(r'^_+|_+$'), '');
    return trimmed.isEmpty ? 'step' : trimmed;
  }

  /// Builds ordered candidate base directories for E2E artifacts.
  ///
  /// On iOS (Simulator & device), `Directory.current` points to read-only `/`,
  /// so the app sandbox container's `Documents/ai_e2e_artifacts` directory is
  /// preferred (extractable on macOS CI via
  /// `xcrun simctl get_app_container <UDID> com.jiumi.inventory data`), with
  /// `systemTemp/jiumi_ai_e2e_artifacts` as fallback.
  static List<String> buildOutputBaseDirCandidates({
    String? explicitBaseDir,
    String? dartDefineBaseDir,
    String? envBaseDir,
    String? currentDirPath,
    String? homeDirPath,
    String? systemTempPath,
    bool isIosHost = false,
  }) {
    final candidates = <String>[];
    void addNonEmpty(String? raw) {
      if (raw == null) return;
      final trimmed = raw.trim();
      if (trimmed.isNotEmpty && !candidates.contains(trimmed)) {
        candidates.add(trimmed);
      }
    }

    addNonEmpty(explicitBaseDir);
    addNonEmpty(dartDefineBaseDir);
    addNonEmpty(envBaseDir);

    if (isIosHost) {
      final trimmedHome = homeDirPath?.trim() ?? '';
      if (trimmedHome.isNotEmpty) {
        addNonEmpty(p.join(trimmedHome, 'Documents', 'ai_e2e_artifacts'));
      }
    } else {
      final trimmedCwd = currentDirPath?.trim() ?? '';
      if (trimmedCwd.isNotEmpty) {
        addNonEmpty(p.join(trimmedCwd, 'build', 'ai_e2e_artifacts'));
      }
    }

    final trimmedTemp = systemTempPath?.trim() ?? '';
    if (trimmedTemp.isNotEmpty) {
      addNonEmpty(p.join(trimmedTemp, 'jiumi_ai_e2e_artifacts'));
    }

    return candidates;
  }

  static Future<Directory> resolveOutputDir({
    required String runName,
    required String platformTag,
    String? explicitBaseDir,
  }) async {
    final candidates = buildOutputBaseDirCandidates(
      explicitBaseDir: explicitBaseDir,
      dartDefineBaseDir: _kRawOutputDirDefine,
      envBaseDir: Platform.environment['AI_E2E_OUTPUT_DIR'],
      currentDirPath: Directory.current.path,
      homeDirPath: Platform.environment['HOME'],
      systemTempPath: Directory.systemTemp.path,
      isIosHost: Platform.isIOS,
    );

    final runSlug = sanitizeSlug(runName);
    final platformSlug = sanitizeSlug(platformTag);

    for (final base in candidates) {
      final dir = Directory(p.join(base, runSlug, platformSlug));
      try {
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        return dir;
      } catch (_) {
        // On read-only host roots (e.g., Android `/`), fall through to next candidate.
        continue;
      }
    }

    final fallback = await Directory.systemTemp.createTemp(
      'jiumi_e2e_${runSlug}_${platformSlug}_',
    );
    return fallback;
  }

  static Future<E2eArtifactWriter> create({
    required String runName,
    required String platformTag,
    String? explicitBaseDir,
  }) async {
    final dir = await resolveOutputDir(
      runName: runName,
      platformTag: platformTag,
      explicitBaseDir: explicitBaseDir,
    );
    return E2eArtifactWriter._(
      runName: runName,
      platformTag: sanitizeSlug(platformTag),
      outputDir: dir,
    );
  }

  Future<CapturedScreenshot> captureRepaintBoundaryPng({
    required GlobalKey boundaryKey,
    required String stepName,
    double pixelRatio = 1.0,
  }) async {
    final renderObject = boundaryKey.currentContext?.findRenderObject();
    if (renderObject is! RenderRepaintBoundary) {
      throw StateError(
        'Expected RenderRepaintBoundary for screenshot "$stepName", '
        'found ${renderObject.runtimeType}.',
      );
    }

    final ui.Image image = await renderObject.toImage(pixelRatio: pixelRatio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null) {
      throw StateError(
        'Failed to encode PNG bytes for screenshot "$stepName".',
      );
    }

    final pngBytes = bytes.buffer.asUint8List();
    final nextIndex = _screenshots.length + 1;
    final prefix = nextIndex.toString().padLeft(2, '0');
    final fileName = '${prefix}_${platformTag}_${sanitizeSlug(stepName)}.png';
    final filePath = p.join(outputDir.path, fileName);
    await File(filePath).writeAsBytes(pngBytes, flush: true);

    final shot = CapturedScreenshot(
      index: nextIndex,
      stepName: stepName,
      fileName: fileName,
      filePath: filePath,
      byteLength: pngBytes.length,
      capturedAtUtc: DateTime.now().toUtc(),
    );
    _screenshots.add(shot);
    return shot;
  }

  Future<E2eArtifactReport> writeErrorSummary(
    TestErrorCollector collector, {
    Map<String, Object?>? metadata,
  }) async {
    final summaryPayload = <String, Object?>{
      ...collector.toSummaryJson(
        runName: '$runName/$platformTag',
        metadata: metadata,
      ),
      'outputDir': outputDir.path,
      'screenshotCount': _screenshots.length,
      'screenshots': _screenshots.map((s) => s.toJson()).toList(),
    };

    final jsonPath = p.join(outputDir.path, 'error_summary.json');
    const encoder = JsonEncoder.withIndent('  ');
    await File(jsonPath).writeAsString(
      '${encoder.convert(summaryPayload)}\n',
      flush: true,
    );

    final textBuffer = StringBuffer()
      ..write(collector.formatSummaryText(runName: '$runName/$platformTag'))
      ..writeln('Output Dir: ${outputDir.path}')
      ..writeln('Screenshots (${_screenshots.length}):');
    for (final shot in _screenshots) {
      textBuffer.writeln(
        '  - ${shot.fileName} (${shot.byteLength} bytes) [${shot.stepName}]',
      );
    }
    final txtPath = p.join(outputDir.path, 'error_summary.txt');
    await File(txtPath).writeAsString(textBuffer.toString(), flush: true);

    debugPrint(
      '[AI_E2E_ARTIFACTS] run=$runName/$platformTag '
      'dir=${outputDir.path} '
      'screenshots=${_screenshots.length} '
      'p0Passed=${!collector.hasErrors}',
    );

    return E2eArtifactReport(
      outputDir: outputDir.path,
      errorSummaryJsonPath: jsonPath,
      errorSummaryTextPath: txtPath,
      screenshots: screenshots,
    );
  }
}
