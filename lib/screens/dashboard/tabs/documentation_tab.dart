import 'package:flutter/material.dart';
import '../../../services/web_alert_bridge.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/doc_iframe_view.dart';
import '../../../widgets/glass_container.dart';

class DocumentationTab extends StatelessWidget {
  final bool isActive;

  static const String _docsRelativeUrl = 'docs/index.html?v=20261222_full_v2';

  static const List<({String id, String label})> _chapters = [
    (id: 'sec-1', label: '1. Architecture'),
    (id: 'sec-2', label: '2. Données & RBAC'),
    (id: 'sec-3', label: '3. Surfaces (19 Onglets)'),
    (id: 'sec-4', label: '4. Paiement & Paliers'),
    (id: 'sec-5', label: '5. Catalogue & Stock'),
    (id: 'sec-6', label: '6. Parrainage, Brevo & CGU'),
    (id: 'sec-7', label: '7. Notifications & API'),
    (id: 'sec-8', label: '8. CI/CD, Crons & Runbook'),
  ];

  const DocumentationTab({super.key, required this.isActive});

  @override
  Widget build(BuildContext context) {
    if (!isActive) {
      return const SizedBox.shrink();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 750;
        final pad = isMobile ? 10.0 : 18.0;

        return Padding(
          padding: EdgeInsets.all(pad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GlassContainer(
                padding: EdgeInsets.symmetric(
                  horizontal: isMobile ? 12 : 16,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppTheme.emeraldGreen.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.menu_book_outlined,
                            color: AppTheme.emeraldGreen,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      'Documentation Globale',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: isMobile ? 16 : 19,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: AppTheme.emeraldGreen.withValues(alpha: 0.18),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: AppTheme.emeraldGreen.withValues(alpha: 0.45),
                                      ),
                                    ),
                                    child: const Text(
                                      'Fonctionnelle & Technique',
                                      style: TextStyle(
                                        color: AppTheme.emeraldGreen,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              const Text(
                                'Architecture, 9 schémas Mermaid zoomables, 19 onglets, Stripe J+5, Brevo, Parrainage, API OVH & Runbook',
                                style: TextStyle(color: Colors.white60, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        if (!isMobile) ...[
                          OutlinedButton.icon(
                            onPressed: printDocsFrame,
                            icon: const Icon(Icons.print_outlined, size: 16),
                            label: const Text('Imprimer / PDF'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white70,
                              side: const BorderSide(color: Colors.white24),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        ElevatedButton.icon(
                          onPressed: () => openExternalWebUrl(_docsRelativeUrl),
                          icon: const Icon(Icons.open_in_new, size: 16),
                          label: Text(isMobile ? 'Ouvrir' : 'Plein écran'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.emeraldGreen,
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: _chapters
                            .map(
                              (ch) => Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ActionChip(
                                  backgroundColor: Colors.white.withValues(alpha: 0.06),
                                  side: const BorderSide(color: Colors.white24),
                                  labelStyle: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  label: Text(ch.label),
                                  onPressed: () => scrollDocsToSection(ch.id),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF0A0F14),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppTheme.emeraldGreen.withValues(alpha: 0.25),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: const DocIframeView(url: _docsRelativeUrl),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
