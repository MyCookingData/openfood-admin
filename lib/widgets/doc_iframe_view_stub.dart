import 'package:flutter/material.dart';
import '../services/web_alert_bridge.dart';
import '../theme/app_theme.dart';

bool scrollDocsToSection(String sectionId) => false;

bool printDocsFrame() => false;

class DocIframeView extends StatelessWidget {
  final String url;

  const DocIframeView({super.key, required this.url});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ElevatedButton.icon(
        onPressed: () => openExternalWebUrl(url),
        icon: const Icon(Icons.open_in_new),
        label: const Text('Ouvrir la documentation dans le navigateur'),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppTheme.emeraldGreen,
          foregroundColor: Colors.white,
        ),
      ),
    );
  }
}
