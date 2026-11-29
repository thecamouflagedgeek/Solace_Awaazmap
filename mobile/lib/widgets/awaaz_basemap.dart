import 'package:flutter/material.dart';
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_theme.dart';

class AwaazBasemap extends StatefulWidget {
  const AwaazBasemap({super.key});

  @override
  State<AwaazBasemap> createState() => _AwaazBasemapState();
}

class _AwaazBasemapState extends State<AwaazBasemap> {
  late Future<Style> _loading = _load();
  Style? _style;

  Future<Style> _load() async {
    final style = await const StyleReader(
      uri: 'asset://assets/maps/awaaz-light.json',
    ).read();
    if (mounted) {
      _style = style;
    } else {
      style.dispose();
    }
    return style;
  }

  @override
  void dispose() {
    _style?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Style>(
    future: _loading,
    builder: (context, snapshot) {
      final style = snapshot.data;
      if (style != null) {
        return VectorTileLayer(
          theme: style.theme,
          tileProviders: style.providers,
          glyphs: style.glyphs,
        );
      }
      if (snapshot.hasError) {
        return Center(
          child: Material(
            color: paper,
            shape: const CircleBorder(),
            child: IconButton(
              tooltip: 'Reload map',
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(() => _loading = _load()),
            ),
          ),
        );
      }
      return const SizedBox.shrink();
    },
  );
}

class AwaazMapAttribution extends StatelessWidget {
  const AwaazMapAttribution({super.key});

  @override
  Widget build(BuildContext context) => Material(
    color: paper,
    borderRadius: BorderRadius.circular(6),
    child: Wrap(
      children: [
        _credit('OpenFreeMap', Uri.https('openfreemap.org')),
        _credit('© OpenMapTiles', Uri.https('www.openmaptiles.org')),
        _credit(
          '© OpenStreetMap',
          Uri.https('www.openstreetmap.org', '/copyright'),
        ),
      ],
    ),
  );

  Widget _credit(String label, Uri uri) => InkWell(
    onTap: () => launchUrl(uri),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      child: Text(label, style: const TextStyle(fontSize: 10)),
    ),
  );
}
