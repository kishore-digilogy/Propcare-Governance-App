import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Cost / performance helpers for Google Maps usage.
///
/// Routes are drawn from GPS breadcrumbs (no Directions / Roads API).
/// Map surfaces are deferred until after first frame so unused pages don't
/// spin up a native map load immediately.
class MapEfficiency {
  MapEfficiency._();

  /// Caps polyline vertices while keeping start/end and overall shape.
  /// Long trails otherwise push heavy overlay updates to the native SDK.
  static List<LatLng> downsampleLatLng(
    List<LatLng> points, {
    int maxPoints = 280,
  }) {
    final n = points.length;
    if (n <= maxPoints || maxPoints < 3) return points;

    final out = <LatLng>[points.first];
    final step = (n - 1) / (maxPoints - 1);
    for (var i = 1; i < maxPoints - 1; i++) {
      out.add(points[(i * step).round().clamp(1, n - 2)]);
    }
    out.add(points.last);
    return out;
  }
}
