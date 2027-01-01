import 'dart:ui';

import 'package:flutter/foundation.dart';

enum CapturedErrorKind {
  flutterError,
  renderFlexOverflow,
  platformAsyncError,
}

@immutable
class CapturedTestError {
  const CapturedTestError({
    required this.timestampUtc,
    required this.kind,
    required this.message,
    this.library,
    this.context,
    this.stackTrace,
  });

  final DateTime timestampUtc;
  final CapturedErrorKind kind;
  final String message;
  final String? library;
  final String? context;
  final String? stackTrace;

  bool get isOverflow => kind == CapturedErrorKind.renderFlexOverflow;

  Map<String, Object?> toJson() => {
        'timestampUtc': timestampUtc.toIso8601String(),
        'kind': kind.name,
        'message': message,
        'library': ?library,
        'context': ?context,
        'stackTrace': ?stackTrace,
      };
}

/// Captures uncaught [FlutterError]s (including `RenderFlex overflowed` layout
/// errors) and [PlatformDispatcher.onError] async errors during Test Mode and
/// E2E runs, providing structured summaries and a P0 zero-error assertion gate.
class TestErrorCollector {
  final List<CapturedTestError> _errors = <CapturedTestError>[];
  FlutterExceptionHandler? _previousFlutterOnError;
  ErrorCallback? _previousPlatformOnError;
  bool _attached = false;

  bool get isAttached => _attached;
  List<CapturedTestError> get errors => List.unmodifiable(_errors);
  List<CapturedTestError> get overflowErrors =>
      List.unmodifiable(_errors.where((e) => e.isOverflow));
  bool get hasErrors => _errors.isNotEmpty;
  bool get hasOverflowErrors => _errors.any((e) => e.isOverflow);

  static bool isRenderFlexOverflowMessage(String message) {
    return message.toLowerCase().contains('renderflex overflowed');
  }

  void attach({bool forwardToPreviousHandlers = true}) {
    if (_attached) return;
    _attached = true;
    _previousFlutterOnError = FlutterError.onError;
    _previousPlatformOnError = PlatformDispatcher.instance.onError;

    FlutterError.onError = (FlutterErrorDetails details) {
      recordFlutterError(details);
      if (forwardToPreviousHandlers) {
        _previousFlutterOnError?.call(details);
      }
    };

    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      recordPlatformError(error, stack);
      if (forwardToPreviousHandlers && _previousPlatformOnError != null) {
        return _previousPlatformOnError!(error, stack);
      }
      return true;
    };
  }

  void detach() {
    if (!_attached) return;
    FlutterError.onError = _previousFlutterOnError;
    PlatformDispatcher.instance.onError = _previousPlatformOnError;
    _previousFlutterOnError = null;
    _previousPlatformOnError = null;
    _attached = false;
  }

  void reset() {
    _errors.clear();
  }

  void recordFlutterError(FlutterErrorDetails details) {
    final exceptionText = details.exceptionAsString();
    final fullText = details.toString();
    final isOverflow = isRenderFlexOverflowMessage(exceptionText) ||
        isRenderFlexOverflowMessage(fullText);
    _errors.add(
      CapturedTestError(
        timestampUtc: DateTime.now().toUtc(),
        kind: isOverflow
            ? CapturedErrorKind.renderFlexOverflow
            : CapturedErrorKind.flutterError,
        message: exceptionText,
        library: details.library,
        context: details.context?.toDescription(),
        stackTrace: details.stack?.toString(),
      ),
    );
  }

  bool recordPlatformError(Object error, StackTrace stackTrace) {
    final message = error.toString();
    final isOverflow = isRenderFlexOverflowMessage(message);
    _errors.add(
      CapturedTestError(
        timestampUtc: DateTime.now().toUtc(),
        kind: isOverflow
            ? CapturedErrorKind.renderFlexOverflow
            : CapturedErrorKind.platformAsyncError,
        message: message,
        stackTrace: stackTrace.toString(),
      ),
    );
    return true;
  }

  Map<String, Object?> toSummaryJson({
    String? runName,
    Map<String, Object?>? metadata,
  }) {
    final overflowCount = overflowErrors.length;
    return {
      'runName': ?runName,
      'generatedAtUtc': DateTime.now().toUtc().toIso8601String(),
      'p0Passed': !hasErrors,
      'totalErrors': _errors.length,
      'overflowCount': overflowCount,
      'metadata': ?metadata,
      'errors': _errors.map((e) => e.toJson()).toList(),
    };
  }

  String formatSummaryText({String? runName}) {
    final buffer = StringBuffer();
    final title = runName == null ? 'AI E2E Error Summary' : 'AI E2E Error Summary ($runName)';
    buffer.writeln(title);
    buffer.writeln('P0 Gate: ${hasErrors ? 'FAIL' : 'PASS'}');
    buffer.writeln('Total Errors: ${_errors.length}');
    buffer.writeln('RenderFlex Overflows: ${overflowErrors.length}');
    for (var i = 0; i < _errors.length; i++) {
      final err = _errors[i];
      buffer.writeln(
        '${i + 1}. [${err.kind.name}] ${err.timestampUtc.toIso8601String()} — ${err.message}',
      );
      if (err.context != null && err.context!.isNotEmpty) {
        buffer.writeln('   context: ${err.context}');
      }
    }
    return buffer.toString();
  }

  void assertNoP0Errors({String? context}) {
    if (!hasErrors) return;
    final prefix = context == null
        ? 'P0 E2E error gate failed'
        : 'P0 E2E error gate failed ($context)';
    throw StateError('$prefix:\n${formatSummaryText(runName: context)}');
  }
}
