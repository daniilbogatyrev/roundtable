{{flutter_js}}
{{flutter_build_config}}

// Keine Anfragen an Google-Server (DSGVO): CanvasKit liegt mit im Build
// (flutter build web --no-web-resources-cdn), Ersatzschriften für seltene Zeichen werden
// nur von hier geladen statt von fonts.gstatic.com. Fehlen sie, erscheinen solche Zeichen
// (z. B. Emoji) im Web als Kästchen; die App-Schriften selbst sind gebündelt.
_flutter.loader.load({
  config: {
    fontFallbackBaseUrl: "/fallback-fonts/",
  },
});
