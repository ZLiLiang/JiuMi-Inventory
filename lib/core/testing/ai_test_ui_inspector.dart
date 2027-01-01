import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Exception thrown when an incoming bridge action payload is invalid or its
/// target widget cannot be resolved.
class AiTestActionException implements Exception {
  const AiTestActionException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => 'AiTestActionException($statusCode): $message';
}

/// Inspects the active Flutter widget & semantics tree and dispatches
/// deterministic UI actions for the Loopback AI Test Bridge.
class AiTestUiInspector {
  int _nextPointerId = 1000;

  /// Returns a structured summary of keyed, labeled, and interactive nodes in
  /// the live widget tree, along with active semantics nodes when available.
  Map<String, Object?> inspectTree() {
    final rootElement = WidgetsBinding.instance.rootElement;
    final nodes = <Map<String, Object?>>[];
    if (rootElement != null) {
      _collectWidgetNodes(rootElement, nodes);
    }

    final semanticsNodes = <Map<String, Object?>>[];
    final visitedRoots = <SemanticsNode>{};
    void collectFromOwner(SemanticsOwner? owner) {
      final root = owner?.rootSemanticsNode;
      if (root != null && visitedRoots.add(root)) {
        _collectSemanticsNodes(root, semanticsNodes);
      }
    }

    collectFromOwner(RendererBinding.instance.rootPipelineOwner.semanticsOwner);
    for (final renderView in RendererBinding.instance.renderViews) {
      collectFromOwner(renderView.owner?.semanticsOwner);
    }

    return {
      'nodeCount': nodes.length,
      'nodes': nodes,
      'semanticsNodeCount': semanticsNodes.length,
      'semantics': semanticsNodes,
    };
  }

  /// Captures a PNG screenshot of the [RepaintBoundary] identified by
  /// [boundaryKey]. Returns `null` if the boundary is not mounted yet.
  static Future<Uint8List?> captureRepaintBoundaryPng(
    GlobalKey boundaryKey, {
    double pixelRatio = 1.0,
  }) async {
    final context = boundaryKey.currentContext;
    if (context == null) return null;
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderRepaintBoundary) return null;

    final image = await renderObject.toImage(pixelRatio: pixelRatio);
    try {
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return null;
      return byteData.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  /// Captures a PNG screenshot of the root [RepaintBoundary] identified by
  /// [boundaryKey]. Returns `null` if the boundary is not mounted yet.
  Future<Uint8List?> captureScreenshotPng(
    GlobalKey boundaryKey, {
    double pixelRatio = 1.0,
  }) {
    return captureRepaintBoundaryPng(boundaryKey, pixelRatio: pixelRatio);
  }

  /// Dispatches a deterministic UI action (`tap`, `enter_text`, `scroll`, or
  /// `back`) against the live Flutter widget tree.
  Future<Map<String, Object?>> dispatchAction(
    Map<String, Object?> payload, {
    GlobalKey<NavigatorState>? navigatorKey,
  }) async {
    final rawType = payload['type'];
    if (rawType is! String || rawType.trim().isEmpty) {
      throw const AiTestActionException(
        400,
        'Missing or invalid "type". Expected one of: tap, enter_text, scroll, back.',
      );
    }
    final type = rawType.trim().toLowerCase();
    switch (type) {
      case 'tap':
        return _handleTap(payload);
      case 'enter_text':
        return _handleEnterText(payload);
      case 'scroll':
        return _handleScroll(payload);
      case 'back':
        return _handleBack(navigatorKey: navigatorKey);
      default:
        throw AiTestActionException(
          400,
          'Unsupported action type "$type". Expected one of: tap, enter_text, scroll, back.',
        );
    }
  }

  Future<Map<String, Object?>> _handleTap(Map<String, Object?> payload) async {
    final offset = _resolveTargetOffset(payload);
    final pointer = _nextPointerId++;
    GestureBinding.instance.handlePointerEvent(
      PointerDownEvent(pointer: pointer, position: offset),
    );
    GestureBinding.instance.handlePointerEvent(
      PointerUpEvent(pointer: pointer, position: offset),
    );
    WidgetsBinding.instance.scheduleFrame();
    return {
      'ok': true,
      'type': 'tap',
      'x': offset.dx,
      'y': offset.dy,
    };
  }

  Future<Map<String, Object?>> _handleEnterText(
    Map<String, Object?> payload,
  ) async {
    final rawValue = payload['value'] ?? payload['textValue'] ?? payload['input'];
    if (rawValue is! String) {
      throw const AiTestActionException(
        400,
        'Action "enter_text" requires a string "value".',
      );
    }
    final replace = payload['replace'] is bool ? payload['replace']! as bool : true;
    final submit = payload['submit'] is bool ? payload['submit']! as bool : false;

    final editableState = _resolveEditableTextState(payload);
    if (editableState == null) {
      throw const AiTestActionException(
        404,
        'No matching EditableText target found for "enter_text".',
      );
    }

    editableState.widget.focusNode.requestFocus();
    final currentText = editableState.textEditingValue.text;
    final nextText = replace ? rawValue : '$currentText$rawValue';
    editableState.userUpdateTextEditingValue(
      TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(offset: nextText.length),
      ),
      SelectionChangedCause.keyboard,
    );
    if (submit) {
      editableState.performAction(TextInputAction.done);
    }
    WidgetsBinding.instance.scheduleFrame();
    return {
      'ok': true,
      'type': 'enter_text',
      'value': nextText,
    };
  }

  Future<Map<String, Object?>> _handleScroll(
    Map<String, Object?> payload,
  ) async {
    final dx = _readDouble(payload['dx']) ?? 0.0;
    final dy = _readDouble(payload['dy'] ?? payload['deltaY']) ?? -300.0;

    Offset? startOffset;
    if (payload.containsKey('x') ||
        payload.containsKey('y') ||
        payload.containsKey('key') ||
        payload.containsKey('text')) {
      startOffset = _resolveTargetOffset(payload);
    } else {
      final scrollable = _findFirstScrollableElement();
      if (scrollable != null) {
        startOffset = _elementCenter(scrollable);
      }
    }

    if (startOffset == null) {
      throw const AiTestActionException(
        404,
        'No scrollable target found for "scroll".',
      );
    }

    const steps = 10;
    final stepDelta = Offset(dx / steps, dy / steps);
    final pointer = _nextPointerId++;
    var current = startOffset;

    GestureBinding.instance.handlePointerEvent(
      PointerDownEvent(pointer: pointer, position: current),
    );
    for (var i = 0; i < steps; i++) {
      current = current + stepDelta;
      GestureBinding.instance.handlePointerEvent(
        PointerMoveEvent(
          pointer: pointer,
          position: current,
          delta: stepDelta,
        ),
      );
    }
    GestureBinding.instance.handlePointerEvent(
      PointerUpEvent(pointer: pointer, position: current),
    );
    WidgetsBinding.instance.scheduleFrame();

    return {
      'ok': true,
      'type': 'scroll',
      'dx': dx,
      'dy': dy,
      'startX': startOffset.dx,
      'startY': startOffset.dy,
    };
  }

  Future<Map<String, Object?>> _handleBack({
    GlobalKey<NavigatorState>? navigatorKey,
  }) async {
    final navState = navigatorKey?.currentState ?? _findNavigatorState();
    final popped = navState != null ? await navState.maybePop() : false;
    WidgetsBinding.instance.scheduleFrame();
    return {
      'ok': true,
      'type': 'back',
      'popped': popped,
    };
  }

  NavigatorState? _findNavigatorState() {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return null;
    NavigatorState? found;
    void visit(Element element) {
      if (element is StatefulElement && element.state is NavigatorState) {
        found = element.state as NavigatorState;
      }
      element.visitChildren(visit);
    }

    visit(root);
    return found;
  }

  Offset _resolveTargetOffset(Map<String, Object?> payload) {
    final x = _readDouble(payload['x']);
    final y = _readDouble(payload['y']);
    if (x != null && y != null) {
      return Offset(x, y);
    }

    final index = payload['index'] is int ? payload['index']! as int : 0;
    final key = payload['key'];
    if (key is String && key.isNotEmpty) {
      return _resolveMatchedCenter(
        _findElementsByKey(key),
        index: index,
        description: 'ValueKey("$key")',
      );
    }

    final text = payload['text'];
    if (text is String && text.isNotEmpty) {
      return _resolveMatchedCenter(
        _findElementsByText(text),
        index: index,
        description: 'text "$text"',
      );
    }

    throw const AiTestActionException(
      400,
      'Target must specify "key", "text", or numeric "x" and "y" coordinates.',
    );
  }

  Offset _resolveMatchedCenter(
    List<Element> matches, {
    required int index,
    required String description,
  }) {
    if (index < 0 || index >= matches.length) {
      throw AiTestActionException(
        404,
        'No widget found with $description at index $index.',
      );
    }
    final center = _elementCenter(matches[index]);
    if (center == null) {
      throw AiTestActionException(
        404,
        'Widget with $description has no laid-out RenderBox.',
      );
    }
    return center;
  }

  EditableTextState? _resolveEditableTextState(Map<String, Object?> payload) {
    final index = payload['index'] is int ? payload['index']! as int : 0;
    final key = payload['key'];
    if (key is String && key.isNotEmpty) {
      final matches = _findElementsByKey(key);
      if (index >= 0 && index < matches.length) {
        return _findDescendantEditableTextState(matches[index]);
      }
      return null;
    }

    final text = payload['text'];
    if (text is String && text.isNotEmpty) {
      final matches = _findElementsByText(text);
      for (final match in matches) {
        final editable = _findDescendantEditableTextState(match);
        if (editable != null) return editable;
      }
      return null;
    }

    // Fallback: currently focused EditableTextState, or the first one in tree.
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return null;
    EditableTextState? firstEditable;
    EditableTextState? focusedEditable;
    void visit(Element element) {
      if (element is StatefulElement && element.state is EditableTextState) {
        final state = element.state as EditableTextState;
        firstEditable ??= state;
        if (state.widget.focusNode.hasFocus) {
          focusedEditable = state;
        }
      }
      element.visitChildren(visit);
    }

    visit(root);
    return focusedEditable ?? firstEditable;
  }

  EditableTextState? _findDescendantEditableTextState(Element root) {
    EditableTextState? found;
    void visit(Element element) {
      if (found != null) return;
      if (element is StatefulElement && element.state is EditableTextState) {
        found = element.state as EditableTextState;
        return;
      }
      element.visitChildren(visit);
    }

    visit(root);
    return found;
  }

  List<Element> _findElementsByKey(String key) {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return const [];
    final results = <Element>[];
    void visit(Element element) {
      final widgetKey = element.widget.key;
      if (widgetKey is ValueKey<String> && widgetKey.value == key) {
        results.add(element);
      }
      element.visitChildren(visit);
    }

    visit(root);
    return results;
  }

  List<Element> _findElementsByText(String text) {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return const [];
    final results = <Element>[];
    void visit(Element element) {
      final widget = element.widget;
      if (widget is Text) {
        final value = widget.data ?? widget.textSpan?.toPlainText();
        if (value == text) {
          results.add(element);
        }
      } else if (widget is TextField) {
        final label = widget.decoration?.labelText;
        final hint = widget.decoration?.hintText;
        if (label == text || hint == text) {
          results.add(element);
        }
      } else if (widget is Semantics && widget.properties.label == text) {
        results.add(element);
      }
      element.visitChildren(visit);
    }

    visit(root);
    return results;
  }

  Element? _findFirstScrollableElement() {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return null;
    Element? found;
    void visit(Element element) {
      if (found != null) return;
      if (element.widget is Scrollable) {
        found = element;
        return;
      }
      element.visitChildren(visit);
    }

    visit(root);
    return found;
  }

  void _collectWidgetNodes(Element element, List<Map<String, Object?>> out) {
    final widget = element.widget;
    final stringKey =
        widget.key is ValueKey<String> ? (widget.key! as ValueKey<String>).value : null;

    String? role;
    String? label;
    String? value;
    bool? enabled;
    bool? focused;
    var interactive = false;

    if (widget is EditableText) {
      role = 'text_field';
      value = widget.controller.text;
      enabled = !widget.readOnly;
      focused = widget.focusNode.hasFocus;
      interactive = true;
    } else if (widget is TextField) {
      role = 'text_field';
      label = widget.decoration?.labelText ?? widget.decoration?.hintText;
      value = widget.controller?.text;
      enabled = widget.enabled ?? true;
      focused = widget.focusNode?.hasFocus;
      interactive = true;
    } else if (widget is ButtonStyleButton) {
      role = 'button';
      enabled = widget.enabled;
      interactive = true;
      label = _extractDescendantText(element);
    } else if (widget is IconButton) {
      role = 'button';
      enabled = widget.onPressed != null;
      interactive = true;
      label = widget.tooltip;
    } else if (widget is FloatingActionButton) {
      role = 'button';
      enabled = widget.onPressed != null;
      interactive = true;
      label = widget.tooltip ?? _extractDescendantText(element);
    } else if (widget is ListTile) {
      role = 'button';
      enabled = widget.enabled;
      interactive = widget.onTap != null || widget.onLongPress != null;
      label = _extractDescendantText(element);
    } else if (widget is Checkbox) {
      role = 'checkbox';
      enabled = widget.onChanged != null;
      value = widget.value?.toString();
      interactive = true;
    } else if (widget is Switch) {
      role = 'switch';
      enabled = widget.onChanged != null;
      value = widget.value.toString();
      interactive = true;
    } else if (widget is InkWell) {
      role = 'button';
      enabled = widget.onTap != null || widget.onLongPress != null;
      interactive = enabled;
      label = _extractDescendantText(element);
    } else if (widget is Scrollable) {
      role = 'scrollable';
      interactive = true;
    } else if (widget is Text) {
      role = 'text';
      label = widget.data ?? widget.textSpan?.toPlainText();
    } else if (widget is Semantics) {
      final props = widget.properties;
      label = props.label;
      value = props.value;
      enabled = props.enabled;
      focused = props.focused;
      if (props.button == true) {
        role = 'button';
        interactive = true;
      } else if (props.textField == true) {
        role = 'text_field';
        interactive = true;
      } else if (label != null && label.isNotEmpty) {
        role = 'semantics';
      }
    }

    final shouldInclude = stringKey != null ||
        interactive ||
        (role == 'text' && label != null && label.isNotEmpty) ||
        (role == 'semantics' && label != null && label.isNotEmpty);

    if (shouldInclude) {
      final bounds = _elementBoundsJson(element);
      if (bounds != null) {
        out.add({
          'key': ?stringKey,
          'widgetType': widget.runtimeType.toString(),
          'role': role ?? 'widget',
          'label': ?label,
          'value': ?value,
          'enabled': ?enabled,
          'focused': ?focused,
          'interactive': interactive,
          'bounds': bounds,
        });
      }
    }

    element.visitChildren((child) => _collectWidgetNodes(child, out));
  }

  void _collectSemanticsNodes(
    SemanticsNode node,
    List<Map<String, Object?>> out,
  ) {
    final data = node.getSemanticsData();
    final hasInfo = data.label.isNotEmpty ||
        data.value.isNotEmpty ||
        data.tooltip.isNotEmpty ||
        data.flagsCollection.isButton ||
        data.flagsCollection.isTextField;
    if (hasInfo) {
      final rect = node.rect;
      out.add({
        'id': node.id,
        'label': data.label,
        if (data.value.isNotEmpty) 'value': data.value,
        if (data.tooltip.isNotEmpty) 'tooltip': data.tooltip,
        'isButton': data.flagsCollection.isButton,
        'isTextField': data.flagsCollection.isTextField,
        'isFocused': data.flagsCollection.isFocused == ui.Tristate.isTrue,
        'isEnabled': data.flagsCollection.isEnabled != ui.Tristate.isFalse,
        'bounds': {
          'left': rect.left,
          'top': rect.top,
          'width': rect.width,
          'height': rect.height,
        },
      });
    }
    node.visitChildren((child) {
      _collectSemanticsNodes(child, out);
      return true;
    });
  }

  String? _extractDescendantText(Element root) {
    final parts = <String>[];
    void visit(Element element) {
      final widget = element.widget;
      if (widget is Text) {
        final text = widget.data ?? widget.textSpan?.toPlainText();
        if (text != null && text.trim().isNotEmpty) {
          parts.add(text.trim());
        }
      }
      element.visitChildren(visit);
    }

    visit(root);
    return parts.isEmpty ? null : parts.join(' ');
  }

  Rect? _elementRect(Element element) {
    final renderObject = element.renderObject;
    if (renderObject is! RenderBox ||
        !renderObject.attached ||
        !renderObject.hasSize) {
      return null;
    }
    final size = renderObject.size;
    if (!size.width.isFinite || !size.height.isFinite) return null;
    final topLeft = renderObject.localToGlobal(Offset.zero);
    if (!topLeft.dx.isFinite || !topLeft.dy.isFinite) return null;
    return topLeft & size;
  }

  Map<String, Object?>? _elementBoundsJson(Element element) {
    final rect = _elementRect(element);
    if (rect == null) return null;
    return {
      'left': rect.left,
      'top': rect.top,
      'width': rect.width,
      'height': rect.height,
      'centerX': rect.center.dx,
      'centerY': rect.center.dy,
    };
  }

  Offset? _elementCenter(Element element) => _elementRect(element)?.center;

  double? _readDouble(Object? raw) {
    if (raw is double) return raw;
    if (raw is int) return raw.toDouble();
    return null;
  }
}
