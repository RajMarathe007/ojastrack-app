import 'package:material_ui/material_ui.dart';

/// Living Sky: background colors driven by the real sun elevation.
/// Mornings run cool (pink, lilac); evenings run warm (amber, magenta).
abstract final class SkyPalette {
  static const _morning = <(double, List<Color>)>[
    (-18, [Color(0xFF0D1230), Color(0xFF151B42), Color(0xFF06081A)]),
    (-10, [Color(0xFF141A45), Color(0xFF2A2C66), Color(0xFF0E1030)]),
    (-4, [Color(0xFF3D3F8A), Color(0xFF8E5A9E), Color(0xFFD98A8A)]),
    (-1, [Color(0xFFFFCDB5), Color(0xFFF5C3DD), Color(0xFFC9C3FF)]),
    (8, [Color(0xFFFFE1D0), Color(0xFFF7D2EA), Color(0xFFD8D3FF)]),
    (22, [Color(0xFFD6F0FF), Color(0xFFE4F7EF), Color(0xFFF3F1FF)]),
  ];

  static const _evening = <(double, List<Color>)>[
    (-18, [Color(0xFF0D1230), Color(0xFF151B42), Color(0xFF06081A)]),
    (-10, [Color(0xFF1A1E4A), Color(0xFF1D1F4F), Color(0xFF0A0C22)]),
    (-5, [Color(0xFF5A2D6E), Color(0xFF2E2660), Color(0xFF141638)]),
    (0, [Color(0xFFE2724E), Color(0xFF953C82), Color(0xFF281A52)]),
    (12.5, [Color(0xFFF2A066), Color(0xFFD66A8C), Color(0xFF6A4296)]),
    (18, [Color(0xFFFFE9C7), Color(0xFFFFD3B8), Color(0xFFF3D6F0)]),
    (28, [Color(0xFFD6F0FF), Color(0xFFE4F7EF), Color(0xFFF3F1FF)]),
  ];

  static List<Color> gradient(double elevation, {required bool morning}) {
    final keys = morning ? _morning : _evening;
    if (elevation <= keys.first.$1) return keys.first.$2;
    if (elevation >= keys.last.$1) return keys.last.$2;
    for (var i = 0; i < keys.length - 1; i++) {
      final (e0, c0) = keys[i];
      final (e1, c1) = keys[i + 1];
      if (elevation <= e1) {
        final t = (elevation - e0) / (e1 - e0);
        return [for (var j = 0; j < c0.length; j++) Color.lerp(c0[j], c1[j], t)!];
      }
    }
    return keys.last.$2;
  }
}
