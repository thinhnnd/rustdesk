import 'dart:math' as math;
import 'dart:ui';

/// Classified intent for a two-finger gesture on the mobile remote canvas.
enum TwoFingerIntent {
  undecided,
  scroll,
  zoom,
  minZoomBlocked,
}

/// Primary axis lock for adaptive two-finger scrolling.
enum ScrollAxisLock {
  free,
  vertical,
  horizontal,
}

/// Tracks two-finger geometry to reliably distinguish pinch-to-zoom from
/// parallel two-finger scrolling (including asymmetric one-thumb-anchored pinches).
class TwoFingerPointerTracker {
  final Map<int, Offset> _initial = <int, Offset>{};
  final Map<int, Offset> _current = <int, Offset>{};

  int get activeCount => _current.length;

  void clear() {
    _initial.clear();
    _current.clear();
  }

  void addPointer(int pointer, Offset localPosition) {
    _initial[pointer] = localPosition;
    _current[pointer] = localPosition;
  }

  void updatePointer(int pointer, Offset localPosition) {
    if (!_current.containsKey(pointer)) {
      _initial[pointer] = localPosition;
    }
    _current[pointer] = localPosition;
  }

  void removePointer(int pointer) {
    _current.remove(pointer);
    _initial.remove(pointer);
  }

  Offset get currentFocal {
    if (_current.isEmpty) return Offset.zero;
    var sum = Offset.zero;
    for (final p in _current.values) {
      sum += p;
    }
    return sum / _current.length.toDouble();
  }

  Offset get focalDelta {
    if (_initial.isEmpty) return Offset.zero;
    var initSum = Offset.zero;
    var curSum = Offset.zero;
    var count = 0;
    for (final entry in _initial.entries) {
      final cur = _current[entry.key];
      if (cur == null) continue;
      initSum += entry.value;
      curSum += cur;
      count++;
    }
    if (count == 0) return Offset.zero;
    return Offset(
      (curSum.dx - initSum.dx) / count,
      (curSum.dy - initSum.dy) / count,
    );
  }

  /// Span change (`currentSpan - initialSpan`) in pixels for two active pointers.
  double get spanDelta {
    final pair = _twoPointerPair();
    if (pair == null) return 0.0;
    final initPos = _initial[pair.$1], initPos2 = _initial[pair.$2];
    final curPos = _current[pair.$1], curPos2 = _current[pair.$2];
    if (initPos == null || initPos2 == null || curPos == null || curPos2 == null) {
      return 0.0;
    }
    return (curPos - curPos2).distance - (initPos - initPos2).distance;
  }

  /// Cosine similarity between the two finger displacement vectors.
  /// Parallel scrolling gives ~1.0; opposing pinch gives ~-1.0.
  /// Returns 0.0 when either finger has not moved enough to compute a direction.
  double get directionCosine {
    final pair = _twoPointerPair();
    if (pair == null) return 0.0;
    final initPos = _initial[pair.$1], initPos2 = _initial[pair.$2];
    final curPos = _current[pair.$1], curPos2 = _current[pair.$2];
    if (initPos == null || initPos2 == null || curPos == null || curPos2 == null) {
      return 0.0;
    }
    final d1 = curPos - initPos;
    final d2 = curPos2 - initPos2;
    final len1 = d1.distance;
    final len2 = d2.distance;
    if (len1 < 3.0 || len2 < 3.0) return 0.0;
    final dot = d1.dx * d2.dx + d1.dy * d2.dy;
    return (dot / (len1 * len2)).clamp(-1.0, 1.0);
  }

  (int, int)? _twoPointerPair() {
    if (_current.length < 2) return null;
    final it = _current.keys.iterator;
    it.moveNext();
    final a = it.current;
    it.moveNext();
    final b = it.current;
    return (a, b);
  }

  /// Classifies the active two-finger gesture.
  TwoFingerIntent classify({
    required bool isAtMinScale,
    required double scale,
  }) {
    if (_current.length < 2) return TwoFingerIntent.undecided;
    final dSpan = spanDelta;
    final dFocal = focalDelta;
    final focalDist = dFocal.distance;
    final cosSim = directionCosine;

    // Dead-zone to ignore early touch jitter on 6.3"+ phone screens.
    if (math.max(dSpan.abs(), focalDist) < 12.0) {
      return TwoFingerIntent.undecided;
    }

    // Pinching inward while already at Fit-to-Screen: block zoom-out explicitly.
    if (isAtMinScale && dSpan <= -18.0 && focalDist < 24.0) {
      return TwoFingerIntent.minZoomBlocked;
    }

    // Pinch detection: span changes clearly dominate focal translation OR
    // fingers move in opposing directions (cosSim < 0.45), including one-thumb
    // anchored asymmetric pinches where span changes >= 14px.
    final absSpan = dSpan.abs();
    if (absSpan >= 14.0) {
      final outwardAtMin = !isAtMinScale || dSpan >= 14.0;
      final asymmetricOrOpposed =
          absSpan >= focalDist * 0.65 || cosSim < 0.45;
      if (outwardAtMin && asymmetricOrOpposed) {
        return TwoFingerIntent.zoom;
      }
    }

    // Parallel two-finger scroll: clear focal shift with minimal spread change.
    if (focalDist >= 12.0 && absSpan < 12.0 && cosSim >= 0.50) {
      return TwoFingerIntent.scroll;
    }

    // One finger stayed still (cosSim == 0) while the other moved strongly:
    // treat as zoom if span grew/shrank >= 14px.
    if (absSpan >= 14.0 && (isAtMinScale ? dSpan >= 14.0 : true)) {
      return TwoFingerIntent.zoom;
    }

    if (focalDist >= 12.0) {
      return TwoFingerIntent.scroll;
    }
    return TwoFingerIntent.undecided;
  }

  /// Allows upgrading an initial scroll lock to zoom if the user clearly spreads
  /// or pinches fingers within the early decision window.
  bool shouldUpgradeScrollToZoom({
    required bool isAtMinScale,
    required double elapsedSinceScrollStartMs,
  }) {
    if (elapsedSinceScrollStartMs > 180.0 || _current.length < 2) {
      return false;
    }
    final dSpan = spanDelta;
    if (isAtMinScale) {
      return dSpan >= 28.0 && directionCosine < 0.45;
    }
    return dSpan.abs() >= 28.0 && directionCosine < 0.30;
  }
}

/// Converts two-finger scroll focal deltas into wheel notches with axis locking
/// and velocity-adaptive gain while preserving fractional remainders.
class AdaptiveScrollAccumulator {
  ScrollAxisLock _axisLock = ScrollAxisLock.free;
  double _accumDx = 0.0;
  double _accumDy = 0.0;
  double _lockTravelX = 0.0;
  double _lockTravelY = 0.0;

  ScrollAxisLock get axisLock => _axisLock;

  void reset() {
    _axisLock = ScrollAxisLock.free;
    _accumDx = 0.0;
    _accumDy = 0.0;
    _lockTravelX = 0.0;
    _lockTravelY = 0.0;
  }

  /// Processes one frame of focal delta and returns integer wheel steps `(x, y)`.
  /// Positive `y` scrolls down; positive `x` scrolls left (matching existing
  /// `inputModel.scroll` / `mouse_scroll_x` conventions).
  (int, int) addFrame({
    required Offset delta,
    required double dtMs,
    bool naturalDirection = false,
    double sensitivity = 1.0,
  }) {
    final dx = naturalDirection ? -delta.dx : delta.dx;
    final dy = naturalDirection ? -delta.dy : delta.dy;

    if (_axisLock == ScrollAxisLock.free) {
      _lockTravelX += dx.abs();
      _lockTravelY += dy.abs();
      final total = _lockTravelX + _lockTravelY;
      if (total >= 10.0) {
        if (_lockTravelY > _lockTravelX * 1.75) {
          _axisLock = ScrollAxisLock.vertical;
          _accumDx = 0.0;
        } else if (_lockTravelX > _lockTravelY * 1.75) {
          _axisLock = ScrollAxisLock.horizontal;
          _accumDy = 0.0;
        }
      }
    }

    // Velocity-adaptive gain: smooth slow scrolling (~16px/notch) accelerates
    // on fast swipes up to 2.4x without losing sub-pixel remainders.
    final safeDt = dtMs.clamp(4.0, 80.0);
    final speedPxPerMs = delta.distance / safeDt;
    final gain = (0.85 + (speedPxPerMs * 1.2)).clamp(0.85, 2.4) *
        sensitivity.clamp(0.4, 2.5);
    const basePxPerStep = 16.0;
    final effDelta = Offset(dx, dy) * gain;

    int stepY = 0;
    int stepX = 0;

    if (_axisLock != ScrollAxisLock.horizontal) {
      _accumDy += (effDelta.dy / basePxPerStep);
      final wholeY = _accumDy.truncate();
      if (wholeY != 0) {
        stepY = wholeY;
        _accumDy -= wholeY;
      }
    }

    if (_axisLock != ScrollAxisLock.vertical) {
      _accumDx += (effDelta.dx / basePxPerStep);
      final wholeX = _accumDx.truncate();
      if (wholeX != 0) {
        stepX = wholeX;
        _accumDx -= wholeX;
      }
    }

    return (stepX, stepY);
  }
}
