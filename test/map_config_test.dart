import 'package:flutter_test/flutter_test.dart';
import 'package:openfood_models/openfood_models.dart';

void main() {
  group('MapConfigModel Tests', () {
    test('defaults use OpenStreetMap without API key and darken on dark mode', () {
      final cfg = MapConfigModel.defaults();
      expect(cfg.provider, MapTileProviderType.osm);
      expect(cfg.hasApiKey, isFalse);
      expect(cfg.requiresApiKey, isFalse);

      final light = cfg.resolveTileSpec(dark: false);
      expect(light.urlTemplate, MapConfigModel.osmUrlTemplate);
      expect(light.subdomains, isEmpty);
      expect(light.supportsRetina, isFalse);
      expect(light.needsDarkColorFilter, isFalse);
      expect(light.isFallbackToOsm, isFalse);

      final dark = cfg.resolveTileSpec(dark: true);
      expect(dark.urlTemplate, MapConfigModel.osmUrlTemplate);
      expect(dark.needsDarkColorFilter, isTrue);
      expect(dark.isFallbackToOsm, isFalse);
    });

    test('CARTO with API key returns voyager/dark_all URLs with key and retina', () {
      const cfg = MapConfigModel(
        provider: MapTileProviderType.carto,
        apiKey: 'abc123',
      );
      expect(cfg.requiresApiKey, isTrue);
      expect(cfg.hasApiKey, isTrue);

      final light = cfg.resolveTileSpec(dark: false);
      expect(
        light.urlTemplate,
        'https://{s}.basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}{r}.png?key=abc123',
      );
      expect(light.subdomains, const ['a', 'b', 'c', 'd']);
      expect(light.supportsRetina, isTrue);
      expect(light.needsDarkColorFilter, isFalse);
      expect(light.isFallbackToOsm, isFalse);

      final dark = cfg.resolveTileSpec(dark: true);
      expect(
        dark.urlTemplate,
        'https://{s}.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}{r}.png?key=abc123',
      );
      expect(dark.needsDarkColorFilter, isFalse);
      expect(dark.isFallbackToOsm, isFalse);

      expect(
        cfg.previewTileUrl(dark: false),
        'https://a.basemaps.cartocdn.com/rastertiles/voyager/13/2706/3763.png?key=abc123',
      );
    });

    test('CARTO, MapTiler, Stadia and Mapbox without key fall back safely to OSM', () {
      for (final p in [
        MapTileProviderType.carto,
        MapTileProviderType.maptiler,
        MapTileProviderType.stadia,
        MapTileProviderType.mapbox,
      ]) {
        final cfg = MapConfigModel(provider: p, apiKey: '   ');
        final spec = cfg.resolveTileSpec(dark: true);
        expect(spec.urlTemplate, MapConfigModel.osmUrlTemplate, reason: p.name);
        expect(spec.isFallbackToOsm, isTrue, reason: p.name);
        expect(spec.needsDarkColorFilter, isTrue, reason: p.name);
      }
    });

    test('MapTiler, Stadia, Mapbox and Custom templates inject keys accurately', () {
      const maptiler = MapConfigModel(
        provider: MapTileProviderType.maptiler,
        apiKey: 'mt_key',
      );
      expect(
        maptiler.resolveTileSpec(dark: false).urlTemplate,
        contains('api.maptiler.com/maps/streets-v2/256/{z}/{x}/{y}{r}.png?key=mt_key'),
      );
      expect(
        maptiler.resolveTileSpec(dark: true).urlTemplate,
        contains('streets-v2-dark/256/{z}/{x}/{y}{r}.png?key=mt_key'),
      );

      const stadia = MapConfigModel(
        provider: MapTileProviderType.stadia,
        apiKey: 'st_key',
      );
      expect(
        stadia.resolveTileSpec(dark: false).urlTemplate,
        contains('tiles.stadiamaps.com/tiles/osm_bright/{z}/{x}/{y}{r}.png?api_key=st_key'),
      );

      const mapbox = MapConfigModel(
        provider: MapTileProviderType.mapbox,
        apiKey: 'pk.test',
      );
      expect(
        mapbox.resolveTileSpec(dark: true).urlTemplate,
        contains('mapbox/dark-v11/tiles/256/{z}/{x}/{y}{r}?access_token=pk.test'),
      );

      const custom = MapConfigModel(
        provider: MapTileProviderType.custom,
        apiKey: 'k+1',
        customLightUrlTemplate: 'https://{s}.tiles.example.com/{z}/{x}/{y}{r}.png?k={apiKey}',
      );
      final light = custom.resolveTileSpec(dark: false);
      expect(light.urlTemplate, 'https://{s}.tiles.example.com/{z}/{x}/{y}{r}.png?k=k%2B1');
      expect(light.subdomains, const ['a', 'b', 'c']);
      expect(light.supportsRetina, isTrue);
      expect(light.needsDarkColorFilter, isFalse);

      final darkFallbackFilter = custom.resolveTileSpec(dark: true);
      expect(darkFallbackFilter.needsDarkColorFilter, isTrue);

      const emptyCustom = MapConfigModel(provider: MapTileProviderType.custom);
      expect(emptyCustom.resolveTileSpec(dark: false).isFallbackToOsm, isTrue);
    });

    test('toJson/fromJson round-trip and legacy null fallback', () {
      const cfg = MapConfigModel(
        provider: MapTileProviderType.carto,
        apiKey: 'secret_carto_key',
        customLightUrlTemplate: 'https://a.example/{z}/{x}/{y}.png',
        customDarkUrlTemplate: 'https://b.example/{z}/{x}/{y}.png',
        updatedBy: 'admin@openfood.fr',
      );
      final restored = MapConfigModel.fromJson(cfg.toJson());
      expect(restored.provider, MapTileProviderType.carto);
      expect(restored.apiKey, 'secret_carto_key');
      expect(restored.customLightUrlTemplate, 'https://a.example/{z}/{x}/{y}.png');
      expect(restored.customDarkUrlTemplate, 'https://b.example/{z}/{x}/{y}.png');
      expect(restored.updatedBy, 'admin@openfood.fr');

      final legacy = MapConfigModel.fromJson(null);
      expect(legacy.provider, MapTileProviderType.osm);
      expect(legacy.apiKey, isEmpty);
    });
  });
}
