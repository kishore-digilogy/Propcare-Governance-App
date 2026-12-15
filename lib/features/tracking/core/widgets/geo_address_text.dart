import 'package:flutter/material.dart';
import '../../services/geo_address_service.dart';

/// Renders a human-readable street/area address for GPS coordinates.
/// Automatically resolves via reverse geocoding with caching, and falls back to
/// coordinates if offline or unresolved.
class GeoAddressText extends StatefulWidget {
  const GeoAddressText({
    super.key,
    required this.latitude,
    required this.longitude,
    this.style,
    this.fallbackText,
    this.prefixIcon,
    this.showCoordinatesFallback = true,
    /// When true, skip office/site known-place snapping and use reverse geocode / coords.
    this.liveGps = false,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
  });

  final double latitude;
  final double longitude;
  final TextStyle? style;
  final String? fallbackText;
  final Widget? prefixIcon;
  final bool showCoordinatesFallback;
  final bool liveGps;
  final int maxLines;
  final TextOverflow overflow;

  @override
  State<GeoAddressText> createState() => _GeoAddressTextState();
}

class _GeoAddressTextState extends State<GeoAddressText> {
  String? _address;

  @override
  void initState() {
    super.initState();
    _resolveAddress();
  }

  @override
  void didUpdateWidget(covariant GeoAddressText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.latitude - widget.latitude).abs() > 0.0005 ||
        (oldWidget.longitude - widget.longitude).abs() > 0.0005 ||
        oldWidget.liveGps != widget.liveGps) {
      _address = null;
      _resolveAddress();
    }
  }

  void _resolveAddress() {
    final cached = GeoAddressService.instance.getCached(
      widget.latitude,
      widget.longitude,
      skipKnownPlaces: widget.liveGps,
    );
    if (cached != null &&
        !(widget.liveGps && GeoAddressService.looksLikeCoordinates(cached))) {
      _address = cached;
      return;
    }

    GeoAddressService.instance
        .resolve(
      widget.latitude,
      widget.longitude,
      liveGps: widget.liveGps,
    )
        .then((resolved) {
      if (!mounted) return;
      if (resolved != null &&
          resolved.isNotEmpty &&
          !(widget.liveGps &&
              GeoAddressService.looksLikeCoordinates(resolved))) {
        setState(() => _address = resolved);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final defaultFallback = (!widget.showCoordinatesFallback || widget.liveGps)
        ? 'Locating address…'
        : '${widget.latitude.toStringAsFixed(4)}, ${widget.longitude.toStringAsFixed(4)}';

    final displayText = _address ?? widget.fallbackText ?? defaultFallback;

    final textWidget = Text(
      displayText,
      maxLines: widget.maxLines,
      overflow: widget.overflow,
      style: widget.style,
    );

    if (widget.prefixIcon != null) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          widget.prefixIcon!,
          const SizedBox(width: 4),
          Flexible(child: textWidget),
        ],
      );
    }

    return textWidget;
  }
}
