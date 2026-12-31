import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';

import 'package:flutter_hbb/mobile/widgets/mobile_gesture_classifier.dart';
import 'package:flutter_hbb/mobile/widgets/precision_loupe.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/input_model.dart';

import './gestures.dart';

class RawKeyFocusScope extends StatelessWidget {
  final FocusNode? focusNode;
  final ValueChanged<bool>? onFocusChange;
  final InputModel inputModel;
  final Widget child;

  RawKeyFocusScope({
    this.focusNode,
    this.onFocusChange,
    required this.inputModel,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    // https://github.com/flutter/flutter/issues/154053
    final useRawKeyEvents = isLinux && !isWeb;
    // FIXME: On Windows, `AltGr` will generate `Alt` and `Control` key events,
    // while `Alt` and `Control` are separated key events for en-US input method.
    return FocusScope(
        autofocus: true,
        child: Focus(
            autofocus: true,
            canRequestFocus: true,
            focusNode: focusNode,
            onFocusChange: onFocusChange,
            onKey: useRawKeyEvents
                ? (FocusNode data, RawKeyEvent event) =>
                    inputModel.handleRawKeyEvent(event)
                : null,
            onKeyEvent: useRawKeyEvents
                ? null
                : (FocusNode node, KeyEvent event) =>
                    inputModel.handleKeyEvent(event),
            child: child));
  }
}

// For virtual mouse when using the mouse mode on mobile.
// Special hold-drag mode: one finger holds a button (left/right button), another finger pans.
// This flag is to override the scale gesture to a pan gesture.
bool isSpecialHoldDragActive = false;
bool isSpecialHoldDragCanvasMoving = false;
VoidCallback? onSpecialHoldSecondFingerStart;

/// Local options shared between Mouse Settings, Settings page, and gesture handling.
const String kOptionMobileEdgeAutoPan = 'deskin-edge-auto-pan';
const String kOptionMobileNaturalScroll = 'deskin-natural-scroll';
const String kOptionMobileScrollSensitivity = 'deskin-scroll-sensitivity';
const String kOptionMobileHapticFeedback = 'deskin-haptic-feedback';
const String kOptionMobileTouchLoupe = 'deskin-touch-loupe';
const String kOptionMobileControlMode = 'deskin-control-mode';

class RawTouchGestureDetectorRegion extends StatefulWidget {
  final Widget child;
  final FFI ffi;
  final bool isCamera;
  final VoidCallback? onCanvasTapDown;
  late final InputModel inputModel = ffi.inputModel;
  late final FfiModel ffiModel = ffi.ffiModel;

  RawTouchGestureDetectorRegion({
    required this.child,
    required this.ffi,
    this.isCamera = false,
    this.onCanvasTapDown,
  });

  @override
  State<RawTouchGestureDetectorRegion> createState() =>
      _RawTouchGestureDetectorRegionState();
}

/// touchMode only:
///   LongPress -> right click
///   OneFingerPan -> start/end -> left down start/end
///   onDoubleTapDown -> move to
///   onLongPressDown => move to
///
/// mouseMode only:
///   DoubleFiner -> right click
///   HoldDrag -> left drag
class _RawTouchGestureDetectorRegionState
    extends State<RawTouchGestureDetectorRegion>
    with TickerProviderStateMixin {
  Offset _cacheLongPressPosition = Offset(0, 0);
  // Timestamp of the last long press event.
  int _cacheLongPressPositionTs = 0;
  double _mouseScrollIntegral = 0; // mouse scroll speed controller
  double _scale = 1;

  // Two-finger intent & adaptive scroll state.
  final TwoFingerPointerTracker _twoFingerTracker = TwoFingerPointerTracker();
  final AdaptiveScrollAccumulator _scrollAccumulator =
      AdaptiveScrollAccumulator();
  late final AnimationController _momentumController;
  late final AnimationController _zoomAnimController;
  double _momentumBaseX = 0;
  double _momentumBaseY = 0;
  double _momentumDx = 0;
  double _momentumDy = 0;
  double _zoomStartScale = 1.0;
  double _zoomTargetScale = 1.0;
  double _zoomStartX = 0.0;
  double _zoomTargetX = 0.0;
  double _zoomStartY = 0.0;
  double _zoomTargetY = 0.0;
  int _lastScrollUpdateMs = 0;
  Offset _lastScrollFocalDelta = Offset.zero;
  bool _twoFingerScrollActive = false;
  Timer? _edgeAutoPanTimer;
  Timer? _scrollInertiaTimer;
  Offset? _loupePos;
  Timer? _loupeHideTimer;
  bool _scrollInertiaPending = false;

  // Workaround tap down event when two fingers are used to scale(mobile)
  TapDownDetails? _lastTapDownDetails;
  Offset? _lastTapDownRemotePos;
  Future<void> _tapQueue = Future<void>.value();

  bool _readBoolOption(String key, {bool defaultValue = true}) {
    final v = bind.mainGetLocalOption(key: key);
    if (v.isEmpty) return defaultValue;
    return v != 'N';
  }

  double _readScrollSensitivity() {
    final raw = bind.mainGetLocalOption(key: kOptionMobileScrollSensitivity);
    final parsed = double.tryParse(raw);
    if (parsed == null) return 1.0;
    return parsed.clamp(0.5, 2.0);
  }

  void _triggerHaptic({bool medium = false}) {
    if (!_readBoolOption(kOptionMobileHapticFeedback)) return;
    if (medium) {
      HapticFeedback.mediumImpact();
    } else {
      HapticFeedback.selectionClick();
    }
  }

  void _showLoupeAt(Offset pos) {
    if (!isMobile || !handleTouch || !_readBoolOption(kOptionMobileTouchLoupe)) {
      return;
    }
    _loupeHideTimer?.cancel();
    if (mounted && _loupePos != pos) {
      setState(() => _loupePos = pos);
    }
  }

  void _hideLoupe() {
    _loupeHideTimer?.cancel();
    _loupeHideTimer = null;
    if (_loupePos != null && mounted) {
      setState(() => _loupePos = null);
    }
  }

  void _stopEdgeAutoPan() {
    _edgeAutoPanTimer?.cancel();
    _edgeAutoPanTimer = null;
  }

  void _updateEdgeAutoPanForPosition(Offset localPos) {
    if (!isMobile || canvasLocked || !_readBoolOption(kOptionMobileEdgeAutoPan)) {
      _stopEdgeAutoPan();
      return;
    }
    final minScale = ffi.imageModel.minScale;
    if (ffi.canvasModel.scale <= minScale + 0.01) {
      _stopEdgeAutoPan();
      return;
    }
    final screenSize = MediaQuery.of(context).size;
    const edgeBed = 36.0;
    const maxSpeed = 6.0;
    double vx = 0.0;
    double vy = 0.0;
    if (localPos.dx < edgeBed) {
      vx = maxSpeed * (1.0 - localPos.dx / edgeBed);
    } else if (localPos.dx > screenSize.width - edgeBed) {
      vx = -maxSpeed * (1.0 - (screenSize.width - localPos.dx) / edgeBed);
    }
    if (localPos.dy < edgeBed) {
      vy = maxSpeed * (1.0 - localPos.dy / edgeBed);
    } else if (localPos.dy > screenSize.height - edgeBed) {
      vy = -maxSpeed * (1.0 - (screenSize.height - localPos.dy) / edgeBed);
    }
    if (vx.abs() < 0.1 && vy.abs() < 0.1) {
      _stopEdgeAutoPan();
      return;
    }
    _edgeAutoPanTimer ??= Timer.periodic(const Duration(milliseconds: 30), (_) {
      if (!mounted || canvasLocked) return;
      ffi.canvasModel.panBy(Offset(vx, vy));
    });
  }

  void _stopMomentum() {
    if (_momentumController.isAnimating) {
      _momentumController.stop();
    }
  }

  void _startMomentumPan(Offset velocity) {
    _stopMomentum();
    if (!isMobile || canvasLocked || !handleTouch) return;
    final minScale = ffi.imageModel.minScale;
    if (ffi.canvasModel.scale <= minScale + 0.01) return;
    final dx = (velocity.dx * 0.12).clamp(-120.0, 120.0);
    final dy = (velocity.dy * 0.12).clamp(-120.0, 120.0);
    if (dx.abs() < 6.0 && dy.abs() < 6.0) return;
    _momentumBaseX = ffi.canvasModel.x;
    _momentumBaseY = ffi.canvasModel.y;
    _momentumDx = dx;
    _momentumDy = dy;
    _momentumController.value = 0.0;
    _momentumController.animateTo(
      1.0,
      duration: const Duration(milliseconds: 260),
      curve: Curves.decelerate,
    );
  }

  void _onMomentumTick() {
    if (!mounted) return;
    final t = _momentumController.value;
    ffi.canvasModel.setScaleAndOffset(
      ffi.canvasModel.scale,
      _momentumBaseX + _momentumDx * t,
      _momentumBaseY + _momentumDy * t,
    );
  }

  void _smoothResetOrZoom({Offset? focalPoint}) {
    if (!isMobile || canvasLocked) return;
    _triggerHaptic();
    _bumpZoomHudTimer();
    final canvas = ffi.canvasModel;
    final minScale = ffi.imageModel.minScale;
    final maxScale = ffi.imageModel.maxScale;
    final isAtFit = canvas.scale <= minScale + 0.01;
    _zoomStartScale = canvas.scale;
    _zoomStartX = canvas.x;
    _zoomStartY = canvas.y;

    if (isAtFit) {
      _zoomTargetScale = min(maxScale, minScale * 2.0);
      final fp = focalPoint ?? Offset(canvas.size.width / 2, canvas.size.height / 2);
      _zoomTargetX =
          fp.dx - (fp.dx - _zoomStartX) / _zoomStartScale * _zoomTargetScale;
      final adjust = canvas.getAdjustY();
      _zoomTargetY = fp.dy -
          adjust -
          (fp.dy - _zoomStartY - adjust) /
              _zoomStartScale *
              _zoomTargetScale;
    } else {
      _zoomTargetScale = minScale;
      _zoomTargetX =
          (canvas.size.width - canvas.getDisplayWidth() * _zoomTargetScale) /
              2.0;
      final dh = canvas.getDisplayHeight() * _zoomTargetScale;
      _zoomTargetY = canvas.size.height <= dh
          ? 0.0
          : (canvas.size.height - dh) / 2.0;
    }
    _zoomAnimController.value = 0.0;
    _zoomAnimController.animateTo(
      1.0,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    ).whenComplete(() {
      if (mounted && canvas.scale <= minScale + 0.02) {
        canvas.reset();
      }
    });
  }

  void _onZoomAnimTick() {
    if (!mounted) return;
    final t = _zoomAnimController.value;
    ffi.canvasModel.setScaleAndOffset(
      _zoomStartScale + (_zoomTargetScale - _zoomStartScale) * t,
      _zoomStartX + (_zoomTargetX - _zoomStartX) * t,
      _zoomStartY + (_zoomTargetY - _zoomStartY) * t,
    );
  }

  Future<void> _enqueueTap(Future<void> Function() action) {
    final next = _tapQueue.then((_) async {
      if (!mounted) return;
      await action();
    }).catchError((Object e) {
      debugPrint('Mobile tap send error: $e');
    });
    _tapQueue = next;
    return next;
  }

  PointerDeviceKind? lastDeviceKind;

  // For touch mode, onDoubleTap
  // `onDoubleTap()` does not provide the position of the tap event.
  Offset _lastPosOfDoubleTapDown = Offset.zero;
  bool _touchModePanStarted = false;
  bool _touchModePanIsCanvasMove = false;
  bool _holdDragPressed = false;
  int _touchModeDownTimeMs = 0;
  Offset _touchModeDownLocalPos = Offset.zero;
  Timer? _shortPressDragHintTimer;
  bool _longPressTriggeredRightClick = false;
  bool _mouseModePanStarted = false;
  bool _mouseModeMovedBeforeLongPress = false;
  Offset _mouseModeInitialDownPos = Offset.zero;
  bool _mouseModeLongPressDragActive = false;
  Offset _lastMouseModeLongPressPos = Offset.zero;
  double _threeFingerAccumDx = 0.0;
  bool _threeFingerSwitchedScreen = false;
  Offset _doubleFinerTapPosition = Offset.zero;

  // For mouse mode, we need to block the events when the cursor is in a blocked area.
  // So we need to cache the last tap down position.
  Offset? _lastTapDownPositionForMouseMode;
  // Cache global position for onTap (which lacks position info).
  Offset? _lastTapDownGlobalPosition;

  FFI get ffi => widget.ffi;
  FfiModel get ffiModel => widget.ffiModel;
  InputModel get inputModel => widget.inputModel;
  bool get handleTouch => (isDesktop || isWebDesktop) || ffiModel.touchMode;
  SessionID get sessionId => ffi.sessionId;
  bool get canvasLocked => isMobile && ffi.canvasModel.locked;

  String? _zoomToastMessage;
  Timer? _zoomToastTimer;
  Timer? _zoomHudAutoHideTimer;
  bool _zoomHudVisible = false;
  bool _zoomLimitToastShownInGesture = false;
  int _lastTapTimeMs = 0;
  Offset _lastTapLocalPos = Offset.zero;

  void _checkDoubleTapHaptic(Offset localPos) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final dt = now - _lastTapTimeMs;
    final dist = (localPos - _lastTapLocalPos).distance;
    _lastTapTimeMs = now;
    _lastTapLocalPos = localPos;
    if (dt > 0 && dt <= 320 && dist <= 36.0) {
      _triggerHaptic(medium: false);
      _lastTapTimeMs = 0;
    }
  }

  void _bumpZoomHudTimer() {
    _zoomHudAutoHideTimer?.cancel();
    if (mounted && !_zoomHudVisible) {
      setState(() => _zoomHudVisible = true);
    } else {
      _zoomHudVisible = true;
    }
    _zoomHudAutoHideTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) {
        setState(() {
          _zoomHudVisible = false;
          _zoomToastMessage = null;
        });
      }
    });
  }

  void _showZoomToast(String message, {bool force = false}) {
    if (_zoomLimitToastShownInGesture && !force) return;
    _zoomLimitToastShownInGesture = true;
    _bumpZoomHudTimer();
    _zoomToastTimer?.cancel();
    if (mounted) {
      setState(() {
        _zoomToastMessage = message;
      });
    }
    _zoomToastTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) {
        setState(() {
          _zoomToastMessage = null;
        });
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _momentumController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..addListener(_onMomentumTick);
    _zoomAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(_onZoomAnimTick);
  }

  @override
  void dispose() {
    _stopMomentum();
    _zoomAnimController.stop();
    _momentumController.removeListener(_onMomentumTick);
    _zoomAnimController.removeListener(_onZoomAnimTick);
    _momentumController.dispose();
    _zoomAnimController.dispose();
    _zoomToastTimer?.cancel();
    _zoomHudAutoHideTimer?.cancel();
    _shortPressDragHintTimer?.cancel();
    _edgeAutoPanTimer?.cancel();
    _scrollInertiaTimer?.cancel();
    _loupeHideTimer?.cancel();
    _twoFingerTracker.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = ffi.canvasModel.scale;
    final minScale = ffi.imageModel.minScale;
    final isZoomed = scale > minScale + 0.02;
    final remoteImage = ffi.imageModel.image;
    final remoteRect = remoteImage != null
        ? Rect.fromLTWH(
            0,
            0,
            remoteImage.width.toDouble(),
            remoteImage.height.toDouble(),
          )
        : null;
    return Stack(
      children: [
        Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (evt) {
            _stopMomentum();
            _zoomAnimController.stop();
            _scrollInertiaPending = false;
            _scrollInertiaTimer?.cancel();
            _twoFingerTracker.addPointer(evt.pointer, evt.localPosition);
            _scrollAccumulator.reset();
            _twoFingerScrollActive = false;
            if (!handleTouch) {
              _mouseModeInitialDownPos = evt.localPosition;
              _mouseModeMovedBeforeLongPress = false;
              _mouseModePanStarted = false;
            }
          },
          onPointerMove: (evt) {
            _twoFingerTracker.updatePointer(evt.pointer, evt.localPosition);
            if (!handleTouch && !_mouseModeLongPressDragActive) {
              final dist =
                  (evt.localPosition - _mouseModeInitialDownPos).distance;
              if (dist > 7.0) {
                _mouseModeMovedBeforeLongPress = true;
                _shortPressDragHintTimer?.cancel();
              }
            }
          },
          onPointerUp: (evt) {
            _twoFingerTracker.removePointer(evt.pointer);
            _shortPressDragHintTimer?.cancel();
            _stopEdgeAutoPan();
            _hideLoupe();
            if (_mouseModeLongPressDragActive) {
              _mouseModeLongPressDragActive = false;
              if (!inputModel.relativeMouseMode.value) {
                inputModel.sendMouse('up', MouseButtons.left);
              }
            }
          },
          onPointerCancel: (evt) {
            _twoFingerTracker.removePointer(evt.pointer);
            _shortPressDragHintTimer?.cancel();
            _stopEdgeAutoPan();
            _hideLoupe();
            if (_mouseModeLongPressDragActive) {
              _mouseModeLongPressDragActive = false;
              if (!inputModel.relativeMouseMode.value) {
                inputModel.sendMouse('up', MouseButtons.left);
              }
            }
          },
          child: RawGestureDetector(
            child: widget.child,
            gestures: makeGestures(context),
          ),
        ),
        if (isMobile &&
            remoteImage != null &&
            remoteRect != null &&
            _zoomHudVisible &&
            (isZoomed || _zoomToastMessage != null))
          Positioned(
            top: MediaQuery.of(context).padding.top + 68.0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring: !isZoomed,
              child: Center(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _smoothResetOrZoom(),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xD9161920),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: const Color(0xFFD4952A).withOpacity(0.55),
                        width: 0.9,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x40000000),
                          blurRadius: 10,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _zoomToastMessage ??
                              (isZoomed
                                  ? '${minScale > 0 ? (scale / minScale * 100).round() : (scale * 100).round()}%'
                                  : '100%'),
                          style: const TextStyle(
                            color: Color(0xFFF3F4F6),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            fontFeatures: [FontFeature.tabularFigures()],
                            decoration: TextDecoration.none,
                          ),
                        ),
                        if (isZoomed) ...[
                          const SizedBox(width: 8),
                          Container(
                            width: 1,
                            height: 12,
                            color: Colors.white24,
                          ),
                          const SizedBox(width: 8),
                          const Text(
                            'Reset',
                            style: TextStyle(
                              color: Color(0xFFE8B94A),
                              fontSize: 12.0,
                              fontWeight: FontWeight.w600,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (_loupePos != null && remoteImage != null && remoteRect != null)
          PrecisionLoupeOverlay(
            touchLocalPosition: _loupePos!,
            remoteImage: remoteImage,
            remoteRect: remoteRect,
            canvasScale: ffi.canvasModel.scale,
            canvasOffset: Offset(ffi.canvasModel.x, ffi.canvasModel.y),
          ),
      ],
    );
  }

  bool isNotTouchBasedDevice() {
    return !kTouchBasedDeviceKinds.contains(lastDeviceKind);
  }

  // Mobile, mouse mode.
  // Check if should block the mouse tap event (`_lastTapDownPositionForMouseMode`).
  bool shouldBlockMouseModeEvent() {
    return _lastTapDownPositionForMouseMode != null &&
        ffi.cursorModel.shouldBlock(_lastTapDownPositionForMouseMode!.dx,
            _lastTapDownPositionForMouseMode!.dy);
  }

  onTapDown(TapDownDetails d) async {
    lastDeviceKind = d.kind;
    _lastTapDownGlobalPosition = d.globalPosition;
    widget.onCanvasTapDown?.call();
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (handleTouch) {
      _lastPosOfDoubleTapDown = d.localPosition;
      // Desktop or mobile "Touch mode"
      _lastTapDownDetails = d;
      _lastTapDownRemotePos =
          ffi.cursorModel.shouldBlock(d.localPosition.dx, d.localPosition.dy)
              ? null
              : ffi.cursorModel.getRemotePosInRect(d.localPosition);
      _touchModeDownTimeMs = DateTime.now().millisecondsSinceEpoch;
      _touchModeDownLocalPos = d.localPosition;
      _longPressTriggeredRightClick = false;
      _shortPressDragHintTimer?.cancel();
      if (isMobile && ffi.cursorModel.isInRemoteRect(d.localPosition)) {
        _shortPressDragHintTimer =
            Timer(const Duration(milliseconds: 155), () {
          if (mounted && !_touchModePanStarted) {
            HapticFeedback.selectionClick();
          }
        });
      }
    } else {
      _lastTapDownRemotePos = null;
      _lastTapDownPositionForMouseMode = d.localPosition;
      _shortPressDragHintTimer?.cancel();
    }
  }

  onTapUp(TapUpDetails d) async {
    _shortPressDragHintTimer?.cancel();
    final TapDownDetails? lastTapDownDetails = _lastTapDownDetails;
    _lastTapDownDetails = null;
    final Offset? lastTapDownRemotePos = _lastTapDownRemotePos;
    _lastTapDownRemotePos = null;
    final bool touchModePanStarted = _touchModePanStarted;
    if (isNotTouchBasedDevice()) {
      return;
    }
    // Filter duplicate touch tap events on iOS (Magic Mouse issue).
    if (inputModel.shouldIgnoreTouchTap(d.globalPosition)) {
      return;
    }
    if (handleTouch) {
      await _enqueueTap(() async {
        var isMoved =
            await ffi.cursorModel.move(d.localPosition.dx, d.localPosition.dy);
        if (!isMoved &&
            lastTapDownRemotePos != null &&
            !ffi.cursorModel
                .shouldBlock(d.localPosition.dx, d.localPosition.dy)) {
          isMoved =
              await ffi.cursorModel.moveToRemotePos(lastTapDownRemotePos);
        }
        if (isMoved) {
          _checkDoubleTapHaptic(d.localPosition);
          // If pan already handled 'down', don't send it again.
          if (lastTapDownDetails != null && !touchModePanStarted) {
            await inputModel.tapDown(MouseButtons.left);
            await Future.delayed(const Duration(milliseconds: 35));
          }
          await inputModel.tapUp(MouseButtons.left);
        }
      });
    }
  }

  onTap() async {
    if (isNotTouchBasedDevice()) {
      return;
    }
    // Filter duplicate touch tap events on iOS (Magic Mouse issue).
    final lastPos = _lastTapDownGlobalPosition;
    if (lastPos != null && inputModel.shouldIgnoreTouchTap(lastPos)) {
      return;
    }
    if (!handleTouch) {
      // Cannot use `_lastTapDownDetails` because Flutter calls `onTapUp` before `onTap`, clearing the cached details.
      // Using `_lastTapDownPositionForMouseMode` instead.
      if (shouldBlockMouseModeEvent()) {
        return;
      }
      // Mobile, "Mouse mode"
      _checkDoubleTapHaptic(_lastTapDownPositionForMouseMode ?? Offset.zero);
      await _enqueueTap(() async {
        await ffi.cursorModel.syncCursorPosition();
        await inputModel.tapDown(MouseButtons.left);
        await Future.delayed(const Duration(milliseconds: 35));
        await inputModel.tapUp(MouseButtons.left);
      });
    }
  }

  onDoubleTapDown(TapDownDetails d) async {
    lastDeviceKind = d.kind;
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (handleTouch) {
      _lastPosOfDoubleTapDown = d.localPosition;
      await ffi.cursorModel.move(d.localPosition.dx, d.localPosition.dy);
    } else {
      _lastTapDownPositionForMouseMode = d.localPosition;
    }
  }

  onDoubleTap() async {
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (ffiModel.touchMode && ffi.cursorModel.lastIsBlocked) {
      return;
    }
    if (handleTouch &&
        !ffi.cursorModel.isInRemoteRect(_lastPosOfDoubleTapDown)) {
      return;
    }
    // Check if the position is in a blocked area when using the mouse mode.
    if (!handleTouch) {
      if (shouldBlockMouseModeEvent()) {
        return;
      }
    }
    _triggerHaptic();
    await inputModel.tap(MouseButtons.left);
    await inputModel.tap(MouseButtons.left);
  }

  onLongPressDown(LongPressDownDetails d) async {
    lastDeviceKind = d.kind;
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (handleTouch) {
      _lastPosOfDoubleTapDown = d.localPosition;
      _cacheLongPressPosition = d.localPosition;
      _touchModeDownTimeMs = DateTime.now().millisecondsSinceEpoch;
      _touchModeDownLocalPos = d.localPosition;
      _longPressTriggeredRightClick = false;
      if (!ffi.cursorModel.isInRemoteRect(d.localPosition)) {
        return;
      }
      _cacheLongPressPositionTs = DateTime.now().millisecondsSinceEpoch;
      if (ffiModel.isPeerMobile) {
        await ffi.cursorModel
            .move(_cacheLongPressPosition.dx, _cacheLongPressPosition.dy);
        await inputModel.tapDown(MouseButtons.left);
      }
    } else {
      _lastTapDownPositionForMouseMode = d.localPosition;
      _lastMouseModeLongPressPos = d.localPosition;
      _mouseModeLongPressDragActive = false;
    }
  }

  onLongPressUp() async {
    _shortPressDragHintTimer?.cancel();
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (handleTouch) {
      if (_longPressTriggeredRightClick) {
        _longPressTriggeredRightClick = false;
        return;
      }
      if (ffiModel.isPeerMobile) {
        await inputModel.tapUp(MouseButtons.left);
      }
    } else {
      if (_mouseModeLongPressDragActive) {
        _mouseModeLongPressDragActive = false;
        if (!inputModel.relativeMouseMode.value) {
          await inputModel.sendMouse('up', MouseButtons.left);
        }
      }
    }
  }

  onLongPressCancel() async {
    _shortPressDragHintTimer?.cancel();
    if (_mouseModeLongPressDragActive) {
      _mouseModeLongPressDragActive = false;
      if (!inputModel.relativeMouseMode.value) {
        await inputModel.sendMouse('up', MouseButtons.left);
      }
    }
  }

  // for mobiles
  onLongPress() async {
    _shortPressDragHintTimer?.cancel();
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (!ffi.ffiModel.isPeerMobile) {
      if (handleTouch) {
        if (_touchModePanStarted) return;
        final isMoved = await ffi.cursorModel
            .move(_cacheLongPressPosition.dx, _cacheLongPressPosition.dy);
        if (!isMoved) {
          return;
        }
        _longPressTriggeredRightClick = true;
        HapticFeedback.mediumImpact();
        await inputModel.tap(MouseButtons.right);
      } else {
        if (_mouseModeMovedBeforeLongPress ||
            _mouseModePanStarted ||
            shouldBlockMouseModeEvent()) {
          return;
        }
        // DeskIn Cursor Mode: Chỉ khi giữ yên ngón tay tại chỗ 560ms (không di chuột) rồi mới kéo -> bôi đen văn bản / kéo cửa sổ
        _mouseModeLongPressDragActive = true;
        HapticFeedback.mediumImpact();
        if (!inputModel.relativeMouseMode.value) {
          await inputModel.sendMouse('down', MouseButtons.left);
        }
      }
    } else {
      // It's better to send a message to tell the controlled device that the long press event is triggered.
      // We're now using a `TimerTask` in `InputService.kt` to decide whether to trigger the long press event.
      // It's not accurate and it's better to use the same detection logic in the controlling side.
    }
  }

  onLongPressMoveUpdate(LongPressMoveUpdateDetails d) async {
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (handleTouch) {
      if (!ffi.cursorModel.isInRemoteRect(d.localPosition)) {
        return;
      }
      _showLoupeAt(d.localPosition);
      _updateEdgeAutoPanForPosition(d.localPosition);
      await ffi.cursorModel.move(d.localPosition.dx, d.localPosition.dy);
    } else {
      final delta = d.localPosition - _lastMouseModeLongPressPos;
      _lastMouseModeLongPressPos = d.localPosition;
      if (inputModel.relativeMouseMode.value) {
        await inputModel.sendMobileRelativeMouseMove(delta.dx, delta.dy);
      } else {
        await ffi.cursorModel.updatePan(delta, d.localPosition, handleTouch);
      }
    }
  }

  onDoubleFinerTapDown(TapDownDetails d) async {
    lastDeviceKind = d.kind;
    if (isNotTouchBasedDevice()) {
      return;
    }
    _doubleFinerTapPosition = d.localPosition;
    // ignore for desktop and mobile
  }

  onDoubleFinerTap(TapDownDetails d) async {
    _shortPressDragHintTimer?.cancel();
    lastDeviceKind = d.kind;
    if (isNotTouchBasedDevice()) {
      return;
    }

    // DeskIn style: Hold and click (1 finger holds + 2nd finger taps, or 2-finger tap) = Right click
    if (isMobile && ffiModel.touchMode) {
      if (ffi.cursorModel.isInRemoteRect(_doubleFinerTapPosition)) {
        HapticFeedback.mediumImpact();
        await ffi.cursorModel
            .move(_doubleFinerTapPosition.dx, _doubleFinerTapPosition.dy);
        await inputModel.tap(MouseButtons.right);
      }
      return;
    }

    // mobile mouse mode or desktop touch screen
    final isMobileMouseMode = isMobile && !ffiModel.touchMode;
    // We can't use `d.localPosition` here because it's always (0, 0) on desktop.
    final isDesktopInRemoteRect = (isDesktop || isWebDesktop) &&
        ffi.cursorModel.isInRemoteRect(_doubleFinerTapPosition);
    if (isMobileMouseMode || isDesktopInRemoteRect) {
      await inputModel.tap(MouseButtons.right);
    }
  }

  onHoldDragStart(DragStartDetails d) async {
    lastDeviceKind = d.kind;
    if (isNotTouchBasedDevice()) {
      return;
    }
    final mobile = isWeb ? !isWebDesktop : isMobile;
    if (mobile && !ffiModel.touchMode) {
      if (isSpecialHoldDragActive) return;
      if (!inputModel.keyboardPerm || inputModel.isViewCamera) return;
      _holdDragPressed = true;
      await inputModel.sendMouse('down', MouseButtons.left);
    }
  }

  onHoldDragUpdate(DragUpdateDetails d) async {
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (!handleTouch) {
      if (isSpecialHoldDragActive) return;
      await ffi.cursorModel.updatePan(d.delta, d.localPosition, handleTouch);
    }
  }

  Future<void> onHoldDragEnd([DragEndDetails? details]) async {
    // The recognizer also cancels rejected gestures that never started a drag.
    if (!_holdDragPressed) return;
    _holdDragPressed = false;
    await inputModel.sendMouse('up', MouseButtons.left);
  }

  bool _oneFingerPanBlocked = false;

  onOneFingerPanStart(BuildContext context, DragStartDetails d) async {
    _shortPressDragHintTimer?.cancel();
    final TapDownDetails? lastTapDownDetails = _lastTapDownDetails;
    _lastTapDownDetails = null;
    lastDeviceKind = d.kind ?? lastDeviceKind;
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (ffi.cursorModel.shouldBlock(d.localPosition.dx, d.localPosition.dy) ||
        shouldBlockMouseModeEvent()) {
      _oneFingerPanBlocked = true;
      return;
    }
    _oneFingerPanBlocked = false;
    if (isSpecialHoldDragActive) {
      isSpecialHoldDragCanvasMoving = true;
      onSpecialHoldSecondFingerStart?.call();
    }
    if (handleTouch) {
      if (ffi.cursorModel.shouldBlock(d.localPosition.dx, d.localPosition.dy)) {
        return;
      }
      if (!ffi.cursorModel.isInRemoteRect(d.localPosition)) {
        return;
      }

      _touchModePanStarted = true;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final heldMs = nowMs - _touchModeDownTimeMs;
      final isZoomedIn =
          ffi.canvasModel.scale > (ffi.imageModel.minScale + 0.01);

      // DeskIn Touch Mode:
      // - Khi đang phóng to (isZoomedIn) và vuốt 1 ngón ngay lập tức (heldMs < 140ms):
      //   Trượt khung hình (Canvas Move) để xem quanh màn hình dễ dàng mà không làm trôi cửa sổ Mac.
      // - Khi nhấn giữ nhẹ rồi kéo ("Short press and drag", heldMs >= 140ms) hoặc khi ở Fit-to-screen:
      //   Giữ chuột trái và kéo ("Drag position" - kéo cửa sổ / bôi đen văn bản).
      if (isMobile && isZoomedIn && heldMs < 140 && !isSpecialHoldDragActive) {
        _touchModePanIsCanvasMove = true;
        return;
      }

      _touchModePanIsCanvasMove = false;
      final startPos =
          lastTapDownDetails?.localPosition ?? _touchModeDownLocalPos;
      await ffi.cursorModel.move(startPos.dx, startPos.dy);

      if (isDesktop || isWebDesktop) {
        ffi.cursorModel.trySetRemoteWindowCoords();
      }

      if (nowMs - _cacheLongPressPositionTs < 500) {
        await ffi.cursorModel
            .move(_cacheLongPressPosition.dx, _cacheLongPressPosition.dy);
      }
      // A multi-finger upgrade may have ended this pan while the moves above
      // were in flight; don't send a stray left-button down afterwards.
      if (!_touchModePanStarted) return;
      // In relative mouse mode, skip mouse down - only send movement via sendMobileRelativeMouseMove
      if (!inputModel.relativeMouseMode.value) {
        await inputModel.sendMouse('down', MouseButtons.left);
      }
      await ffi.cursorModel.move(d.localPosition.dx, d.localPosition.dy);
    } else {
      _mouseModePanStarted = true;
      _mouseModeMovedBeforeLongPress = true;
      final offset = ffi.cursorModel.offset;
      final cursorX = offset.dx;
      final cursorY = offset.dy;
      final visible =
          ffi.cursorModel.getVisibleRect().inflate(1); // extend edges
      final size = MediaQueryData.fromView(View.of(context)).size;
      if (!visible.contains(Offset(cursorX, cursorY))) {
        await ffi.cursorModel.move(size.width / 2, size.height / 2);
      }
    }
  }

  onOneFingerPanUpdate(DragUpdateDetails d) async {
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (_oneFingerPanBlocked ||
        ffi.cursorModel.shouldBlock(d.localPosition.dx, d.localPosition.dy)) {
      return;
    }
    if (isSpecialHoldDragActive) {
      isSpecialHoldDragCanvasMoving = true;
      onSpecialHoldSecondFingerStart?.call();
    }
    if (handleTouch && !_touchModePanStarted) {
      return;
    }
    if (handleTouch && _touchModePanIsCanvasMove) {
      if (!canvasLocked) {
        _updateEdgeAutoPanForPosition(d.localPosition);
        _showLoupeAt(d.localPosition);
        ffi.canvasModel.panBy(Offset(d.delta.dx, d.delta.dy));
      }
      return;
    }
    // In relative mouse mode, send delta directly without position tracking.
    if (inputModel.relativeMouseMode.value) {
      await inputModel.sendMobileRelativeMouseMove(d.delta.dx, d.delta.dy);
    } else {
      await ffi.cursorModel.updatePan(d.delta, d.localPosition, handleTouch);
    }
  }

  onOneFingerPanEnd(DragEndDetails d) async {
    _shortPressDragHintTimer?.cancel();
    final wasCanvasMove = _touchModePanIsCanvasMove;
    _oneFingerPanBlocked = false;
    _touchModePanStarted = false;
    _touchModePanIsCanvasMove = false;
    _mouseModePanStarted = false;
    isSpecialHoldDragCanvasMoving = false;
    _stopEdgeAutoPan();
    _hideLoupe();
    if (wasCanvasMove && isMobile) {
      _startMomentumPan(d.velocity.pixelsPerSecond);
    }
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (isDesktop || isWebDesktop) {
      ffi.cursorModel.clearRemoteWindowCoords();
    }
    if (handleTouch && !wasCanvasMove) {
      // In relative mouse mode, skip mouse up - matches the skipped mouse down in onOneFingerPanStart
      if (!inputModel.relativeMouseMode.value) {
        await inputModel.sendMouse('up', MouseButtons.left);
      }
    }
  }

  // Reset `_touchModePanStarted` if the one-finger pan gesture is cancelled
  // or rejected by the gesture arena. Without this, the flag can remain
  // stuck in the "started" state and cause issues such as the Magic Mouse
  // double-click problem on iPad with magic mouse.
  onOneFingerPanCancel() {
    _shortPressDragHintTimer?.cancel();
    _stopEdgeAutoPan();
    _hideLoupe();
    _oneFingerPanBlocked = false;
    _touchModePanStarted = false;
    _touchModePanIsCanvasMove = false;
    _mouseModePanStarted = false;
    isSpecialHoldDragCanvasMoving = false;
  }

  String _twoFingerGestureMode = 'undecided'; // 'undecided' | 'scroll' | 'zoom'
  Offset _twoFingerStartFocalPoint = Offset.zero;

  // scale + pan event
  onTwoFingerScaleStart(ScaleStartDetails d) {
    _shortPressDragHintTimer?.cancel();
    _lastTapDownDetails = null;
    if (isNotTouchBasedDevice()) {
      return;
    }
    _stopMomentum();
    _zoomAnimController.stop();
    _stopEdgeAutoPan();
    _hideLoupe();
    _scale = 1.0;
    _zoomLimitToastShownInGesture = false;
    _twoFingerStartFocalPoint = d.focalPoint;
    _scrollAccumulator.reset();
    _twoFingerScrollActive = false;
    _lastScrollUpdateMs = DateTime.now().millisecondsSinceEpoch;
    _twoFingerGestureMode = ffi.ffiModel.isPeerAndroid ? 'zoom' : 'undecided';
    if (isSpecialHoldDragActive) {
      isSpecialHoldDragCanvasMoving = true;
      onSpecialHoldSecondFingerStart?.call();
    }
  }

  onTwoFingerScaleUpdate(ScaleUpdateDetails d) async {
    if (isNotTouchBasedDevice()) {
      return;
    }

    // If holding Left/Right floating button with 1 finger and dragging on screen with 2nd finger:
    // Note: ScaleGestureRecognizer computes focalPoint as the average of both fingers ((p1 + p2) / 2).
    // Because p1 (on the button) is stationary, focalPoint moves at half the delta of p2,
    // OR we can use d.focalPointDelta * 2.0 (which never jumps even on the first frame!).
    if (isSpecialHoldDragActive) {
      isSpecialHoldDragCanvasMoving = true;
      final delta = d.focalPointDelta * 2.0;
      if (inputModel.relativeMouseMode.value) {
        await inputModel.sendMobileRelativeMouseMove(delta.dx, delta.dy);
      } else {
        await ffi.cursorModel.updatePan(delta, d.localFocalPoint, handleTouch);
      }
      return;
    }

    if (canvasLocked) return;

    if ((isDesktop || isWebDesktop)) {
      final scale = ((d.scale - _scale) * 1000).toInt();
      _scale = d.scale;

      if (scale != 0) {
        if (widget.isCamera) return;
        await bind.sessionSendPointer(
            sessionId: sessionId,
            msg: json.encode(
                PointerEventToRust(kPointerEventKindTouch, 'scale', scale)
                    .toJson()));
      }
    } else {
      // Mobile: DeskIn-style mutually-exclusive two-finger gestures
      final minScale = ffi.imageModel.minScale;
      final maxScale = ffi.imageModel.maxScale;
      final currentScale = ffi.canvasModel.scale;
      final isAtMinScale = currentScale <= (minScale + 0.005);

      if (_twoFingerGestureMode == 'undecided') {
        final intent = _twoFingerTracker.activeCount >= 2
            ? _twoFingerTracker.classify(
                isAtMinScale: isAtMinScale,
                scale: currentScale,
              )
            : TwoFingerIntent.undecided;
        if (intent == TwoFingerIntent.minZoomBlocked ||
            (isAtMinScale &&
                d.scale <= 0.88 &&
                _twoFingerTracker.focalDelta.distance < 24.0)) {
          _twoFingerGestureMode = 'min_zoom_blocked';
          _bumpZoomHudTimer();
          _showZoomToast('Fit');
          return;
        }
        final wantsZoomFallback =
            isAtMinScale ? (d.scale >= 1.10) : ((d.scale - 1.0).abs() >= 0.12);
        if (intent == TwoFingerIntent.zoom) {
          _twoFingerGestureMode = 'zoom';
          _scale = d.scale;
        } else if (intent == TwoFingerIntent.scroll) {
          _twoFingerGestureMode = 'scroll';
          _scrollAccumulator.reset();
        } else if (wantsZoomFallback) {
          _twoFingerGestureMode = 'zoom';
          _scale = d.scale;
        } else if ((d.focalPoint - _twoFingerStartFocalPoint).distance > 8.0 &&
            !wantsZoomFallback) {
          _twoFingerGestureMode = 'scroll';
          _scrollAccumulator.reset();
        }
      } else if (_twoFingerGestureMode == 'scroll' &&
          _twoFingerTracker.activeCount >= 2) {
        final elapsedMs =
            (DateTime.now().millisecondsSinceEpoch - _lastScrollUpdateMs)
                .toDouble();
        if (_twoFingerTracker.shouldUpgradeScrollToZoom(
          isAtMinScale: isAtMinScale,
          elapsedSinceScrollStartMs: elapsedMs,
        )) {
          _twoFingerGestureMode = 'zoom';
          _scale = d.scale;
        }
      }

      if (_twoFingerGestureMode == 'scroll') {
        // Strictly scroll ONLY - never zoom or pan canvas.
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final dtMs = (nowMs - _lastScrollUpdateMs).toDouble();
        _lastScrollUpdateMs = nowMs;
        final (stepX, stepY) = _scrollAccumulator.addFrame(
          delta: d.focalPointDelta,
          dtMs: dtMs,
          naturalDirection: _readBoolOption(kOptionMobileNaturalScroll, defaultValue: false),
          sensitivity: _readScrollSensitivity(),
        );
        if (stepX != 0 || stepY != 0) {
          inputModel.scrollXY(stepX, stepY);
        }
        _lastScrollFocalDelta = d.focalPointDelta;
        _twoFingerScrollActive = true;
      } else if (_twoFingerGestureMode == 'zoom') {
        final prevScale = currentScale;
        final scaleFactor = d.scale / _scale;
        _bumpZoomHudTimer();

        if (scaleFactor < 1.0 &&
            d.scale <= 0.88 &&
            prevScale <= (minScale + 0.005)) {
          _showZoomToast('Fit');
        } else if (scaleFactor > 1.0 &&
            d.scale >= 1.12 &&
            prevScale >= (maxScale - 0.005)) {
          final pct =
              minScale > 0 ? (maxScale / minScale * 100).round() : (maxScale * 100).round();
          _showZoomToast('$pct%', force: true);
        }

        // Single-pass scale + pan: clamps and notifies once per frame.
        ffi.canvasModel.updateScaleAndPan(
            scaleFactor, d.focalPoint, d.focalPointDelta);
        _scale = d.scale;
        final curPct = minScale > 0
            ? (ffi.canvasModel.scale / minScale * 100).round()
            : (ffi.canvasModel.scale * 100).round();
        _showZoomToast('$curPct%');
      }
    }
  }

  onTwoFingerScaleEnd(ScaleEndDetails d) async {
    isSpecialHoldDragCanvasMoving = false;
    if (isNotTouchBasedDevice()) {
      return;
    }
    _twoFingerGestureMode = 'undecided';
    if ((isDesktop || isWebDesktop)) {
      if (widget.isCamera) return;
      await bind.sessionSendPointer(
          sessionId: sessionId,
          msg: json.encode(
              PointerEventToRust(kPointerEventKindTouch, 'scale', 0).toJson()));
    } else {
      // mobile
      if (_twoFingerScrollActive && !canvasLocked) {
        _scrollInertiaPending = true;
        _scrollInertiaTimer?.cancel();
        _scrollInertiaTimer = Timer(const Duration(milliseconds: 55), () {
          if (!mounted || !_scrollInertiaPending || canvasLocked) return;
          _scrollInertiaPending = false;
          if (_lastScrollFocalDelta.dy.abs() > 14.0) {
            inputModel.scroll(_lastScrollFocalDelta.dy > 0 ? 1 : -1);
          }
        });
      }
      _twoFingerScrollActive = false;
      _lastScrollFocalDelta = Offset.zero;
      _scrollAccumulator.reset();
      _scale = 1;
    }
    final wasTouchPanActive =
        handleTouch && _touchModePanStarted && !_touchModePanIsCanvasMove;
    _touchModePanStarted = false;
    _touchModePanIsCanvasMove = false;
    if (!isSpecialHoldDragActive && wasTouchPanActive) {
      await inputModel.sendMouse('up', MouseButtons.left);
    }
  }

  get onThreeFingerVerticalDragStart => ffi.ffiModel.isPeerAndroid
      ? null
      : (DragStartDetails d) {
          _threeFingerAccumDx = 0.0;
          _threeFingerSwitchedScreen = false;
        };
  get onThreeFingerVerticalDragUpdate => ffi.ffiModel.isPeerAndroid
      ? null
      : (DragUpdateDetails d) {
          // DeskIn style: Three-finger horizontal swipe = Switch screen
          if (d.delta.dx.abs() > d.delta.dy.abs() * 1.2) {
            _threeFingerAccumDx += d.delta.dx;
            if (!_threeFingerSwitchedScreen &&
                _threeFingerAccumDx.abs() >= 60.0) {
              _threeFingerSwitchedScreen = true;
              _triggerHaptic(medium: true);
              final pi = ffiModel.pi;
              if (pi.displays.length > 1) {
                final next = _threeFingerAccumDx < 0
                    ? (pi.currentDisplay + 1) % pi.displays.length
                    : (pi.currentDisplay + pi.displays.length - 1) %
                        pi.displays.length;
                openMonitorInTheSameTab(next, ffi, pi);
                _showZoomToast(
                    'Display ${next + 1}/${pi.displays.length}',
                    force: true);
              } else {
                _showZoomToast('Single display', force: true);
              }
            }
            return;
          }
          _mouseScrollIntegral += d.delta.dy / 4;
          while (_mouseScrollIntegral >= 1.0) {
            inputModel.scroll(1);
            _mouseScrollIntegral -= 1.0;
          }
          while (_mouseScrollIntegral <= -1.0) {
            inputModel.scroll(-1);
            _mouseScrollIntegral += 1.0;
          }
        };

  makeGestures(BuildContext context) {
    return <Type, GestureRecognizerFactory>{
      // Official
      TapGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
              () => TapGestureRecognizer(), (instance) {
        instance
          ..onTapDown = onTapDown
          ..onTapUp = onTapUp
          ..onTap = onTap;
      }),
      if (!isMobile)
        DoubleTapGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<DoubleTapGestureRecognizer>(
                () => DoubleTapGestureRecognizer(), (instance) {
          instance
            ..onDoubleTapDown = onDoubleTapDown
            ..onDoubleTap = onDoubleTap;
        }),
      LongPressGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () => LongPressGestureRecognizer(
                  duration: const Duration(milliseconds: 500)), (instance) {
        instance
          ..onLongPressDown = onLongPressDown
          ..onLongPressUp = onLongPressUp
          ..onLongPressCancel = onLongPressCancel
          ..onLongPress = onLongPress
          ..onLongPressMoveUpdate = onLongPressMoveUpdate;
      }),
      // Customized
      HoldTapMoveGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<HoldTapMoveGestureRecognizer>(
              () => HoldTapMoveGestureRecognizer(),
              (instance) => instance
                ..onHoldDragStart = onHoldDragStart
                ..onHoldDragUpdate = onHoldDragUpdate
                ..onHoldDragCancel = onHoldDragEnd
                ..onHoldDragEnd = onHoldDragEnd),
      DoubleFinerTapGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<DoubleFinerTapGestureRecognizer>(
              () => DoubleFinerTapGestureRecognizer(), (instance) {
        instance
          ..onDoubleFinerTap = onDoubleFinerTap
          ..onDoubleFinerTapDown = onDoubleFinerTapDown;
      }),
      CustomTouchGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<CustomTouchGestureRecognizer>(
              () => CustomTouchGestureRecognizer(), (instance) {
        instance.gestureSettings =
            const DeviceGestureSettings(touchSlop: 14.0);
        instance.onOneFingerPanStart =
            (DragStartDetails d) => onOneFingerPanStart(context, d);
        instance
          ..onOneFingerPanUpdate = onOneFingerPanUpdate
          ..onOneFingerPanEnd = onOneFingerPanEnd
          ..onOneFingerPanCancel = onOneFingerPanCancel
          ..onTwoFingerScaleStart = onTwoFingerScaleStart
          ..onTwoFingerScaleUpdate = onTwoFingerScaleUpdate
          ..onTwoFingerScaleEnd = onTwoFingerScaleEnd
          ..onThreeFingerVerticalDragStart = onThreeFingerVerticalDragStart
          ..onThreeFingerVerticalDragUpdate = onThreeFingerVerticalDragUpdate;
      }),
    };
  }
}

class RawPointerMouseRegion extends StatelessWidget {
  final InputModel inputModel;
  final Widget child;
  final MouseCursor? cursor;
  final PointerEnterEventListener? onEnter;
  final PointerExitEventListener? onExit;
  final PointerDownEventListener? onPointerDown;
  final PointerUpEventListener? onPointerUp;

  RawPointerMouseRegion({
    this.onEnter,
    this.onExit,
    this.cursor,
    this.onPointerDown,
    this.onPointerUp,
    required this.inputModel,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerHover: inputModel.onPointHoverImage,
      onPointerDown: (evt) {
        onPointerDown?.call(evt);
        inputModel.onPointDownImage(evt);
      },
      onPointerUp: (evt) {
        onPointerUp?.call(evt);
        inputModel.onPointUpImage(evt);
      },
      onPointerMove: inputModel.onPointMoveImage,
      onPointerSignal: inputModel.onPointerSignalImage,
      onPointerPanZoomStart: inputModel.onPointerPanZoomStart,
      onPointerPanZoomUpdate: inputModel.onPointerPanZoomUpdate,
      onPointerPanZoomEnd: inputModel.onPointerPanZoomEnd,
      child: MouseRegion(
        cursor: inputModel.isViewOnly
            ? MouseCursor.defer
            : (cursor ?? MouseCursor.defer),
        onEnter: onEnter,
        onExit: onExit,
        child: child,
      ),
    );
  }
}

class CameraRawPointerMouseRegion extends StatelessWidget {
  final InputModel inputModel;
  final Widget child;
  final PointerEnterEventListener? onEnter;
  final PointerExitEventListener? onExit;
  final PointerDownEventListener? onPointerDown;
  final PointerUpEventListener? onPointerUp;

  CameraRawPointerMouseRegion({
    this.onEnter,
    this.onExit,
    this.onPointerDown,
    this.onPointerUp,
    required this.inputModel,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerHover: (evt) {
        final offset = evt.position;
        double x = offset.dx;
        double y = max(0.0, offset.dy);
        inputModel.handlePointerDevicePos(
            kPointerEventKindMouse, x, y, true, kMouseEventTypeDefault);
      },
      onPointerDown: (evt) {
        onPointerDown?.call(evt);
      },
      onPointerUp: (evt) {
        onPointerUp?.call(evt);
      },
      child: MouseRegion(
        cursor: MouseCursor.defer,
        onEnter: onEnter,
        onExit: onExit,
        child: child,
      ),
    );
  }
}
