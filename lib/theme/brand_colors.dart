import 'package:flutter/painting.dart';

/// Browser families' brand colours, keyed by `BrowserBrand.name`
/// (lib/widgets/device_icon.dart). A style that tints device icons by brand
/// ([AppPalette.brandTints]) uses these.
const Map<String, Color> kBrowserBrandColors = {
  'chrome': Color(0xFF1A73E8),
  'edge': Color(0xFF0C8CE9),
  'safari': Color(0xFF1E90FF),
  'firefox': Color(0xFFFF7139),
  'opera': Color(0xFFFF1B2D),
  'brave': Color(0xFFFB542B),
  'vivaldi': Color(0xFFEF3939),
  'internetExplorer': Color(0xFF1EBBEE),
  'duckDuckGo': Color(0xFFDE5833),
};
