import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/order_alert_service.dart';
import '../theme/app_theme.dart';

/// Dialogue de configuration des alertes commandes (volume, durée du bip, notifications navigateur).
class NotificationSettingsDialog extends StatelessWidget {
  final VoidCallback? onOpenLiveOrders;

  const NotificationSettingsDialog({super.key, this.onOpenLiveOrders});

  static Future<void> show(BuildContext context, {VoidCallback? onOpenLiveOrders}) {
    return showDialog<void>(
      context: context,
      builder: (_) => NotificationSettingsDialog(onOpenLiveOrders: onOpenLiveOrders),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: OrderAlertService.instance,
      builder: (context, _) {
        final service = OrderAlertService.instance;
        final perm = service.browserPermission;
        final isGranted = perm == 'granted';
        final isDenied = perm == 'denied';

        return Dialog(
          backgroundColor: AppTheme.lighterDarkBackground,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 680),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppTheme.emeraldGreen.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.notifications_active_outlined, color: AppTheme.emeraldGreen, size: 22),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Notifications & Bip Sonore',
                              style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                            ),
                            Text(
                              'Alertes en temps réel (commandes et statuts)',
                              style: TextStyle(color: Colors.white60, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close, color: Colors.white60),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (service.audioBlocked)
                            Container(
                              margin: const EdgeInsets.only(bottom: 12),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.orangeAccent.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.5)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.volume_off, color: Colors.orangeAccent, size: 20),
                                  const SizedBox(width: 10),
                                  const Expanded(
                                    child: Text(
                                      'Le navigateur a bloqué le bip automatique. Cliquez sur « Tester le bip » pour activer l’audio.',
                                      style: TextStyle(color: Colors.white, fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          _sectionCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Bip sonore activé', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                                  subtitle: const Text('Joue une alerte audio à chaque événement sélectionné', style: TextStyle(color: Colors.white54, fontSize: 12)),
                                  value: service.soundEnabled,
                                  activeThumbColor: AppTheme.emeraldGreen,
                                  onChanged: service.setSoundEnabled,
                                ),
                                const Divider(color: Colors.white12),
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text('Volume du bip', style: TextStyle(color: Colors.white70, fontSize: 13)),
                                    Text(
                                      '${(service.volume * 100).round()} %',
                                      style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold, fontSize: 13),
                                    ),
                                  ],
                                ),
                                Slider(
                                  value: service.volume,
                                  min: 0.0,
                                  max: 1.0,
                                  divisions: 20,
                                  activeColor: AppTheme.emeraldGreen,
                                  inactiveColor: Colors.white12,
                                  onChanged: service.soundEnabled ? service.setVolume : null,
                                ),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text('Durée du bip', style: TextStyle(color: Colors.white70, fontSize: 13)),
                                    Text(
                                      '${service.beepDurationSec.toStringAsFixed(1)} s',
                                      style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold, fontSize: 13),
                                    ),
                                  ],
                                ),
                                Slider(
                                  value: service.beepDurationSec,
                                  min: 0.2,
                                  max: 5.0,
                                  divisions: 48,
                                  activeColor: AppTheme.emeraldGreen,
                                  inactiveColor: Colors.white12,
                                  onChanged: service.soundEnabled ? service.setBeepDurationSec : null,
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  children: [
                                    ElevatedButton.icon(
                                      onPressed: () {
                                        final played = service.testBeep(isNewOrder: true);
                                        if (!played && context.mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            const SnackBar(
                                              content: Text('Impossible de jouer le son (vérifiez les réglages navigateur).'),
                                              backgroundColor: Colors.orangeAccent,
                                            ),
                                          );
                                        }
                                      },
                                      icon: const Icon(Icons.volume_up, size: 18),
                                      label: const Text('Tester bip (Nouvelle commande)'),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppTheme.emeraldGreen,
                                        foregroundColor: Colors.white,
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: () => service.testBeep(isNewOrder: false),
                                      icon: const Icon(Icons.notifications_none, size: 18),
                                      label: const Text('Tester bip (Statut)'),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Colors.white,
                                        side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          _sectionCard(
                            child: Column(
                              children: [
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Nouvelles commandes', style: TextStyle(color: Colors.white, fontSize: 14)),
                                  subtitle: const Text('Alerte dès qu’un client passe commande', style: TextStyle(color: Colors.white54, fontSize: 12)),
                                  value: service.notifyNewOrders,
                                  activeThumbColor: AppTheme.emeraldGreen,
                                  onChanged: service.setNotifyNewOrders,
                                ),
                                const Divider(color: Colors.white12),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Changements de statut', style: TextStyle(color: Colors.white, fontSize: 14)),
                                  subtitle: const Text('En préparation, prête, livreur assigné, livrée, annulée', style: TextStyle(color: Colors.white54, fontSize: 12)),
                                  value: service.notifyStatusChanges,
                                  activeThumbColor: AppTheme.emeraldGreen,
                                  onChanged: service.setNotifyStatusChanges,
                                ),
                                const Divider(color: Colors.white12),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Notifications navigateur (desktop)', style: TextStyle(color: Colors.white, fontSize: 14)),
                                  subtitle: Text(
                                    isGranted
                                        ? 'Autorisées par le navigateur'
                                        : isDenied
                                            ? 'Bloquées dans les paramètres du navigateur'
                                            : 'Permission requise pour afficher les popups',
                                    style: TextStyle(
                                      color: isGranted ? AppTheme.emeraldGreen : (isDenied ? Colors.redAccent : Colors.orangeAccent),
                                      fontSize: 12,
                                    ),
                                  ),
                                  value: service.browserNotificationsEnabled,
                                  activeThumbColor: AppTheme.emeraldGreen,
                                  onChanged: (val) async {
                                    service.setBrowserNotificationsEnabled(val);
                                    if (val && !isGranted && !isDenied) {
                                      await service.requestBrowserPermission();
                                    }
                                  },
                                ),
                                if (!isGranted && !isDenied && perm != 'unsupported')
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: TextButton.icon(
                                      onPressed: () => service.requestBrowserPermission(),
                                      icon: const Icon(Icons.security, size: 16, color: AppTheme.emeraldGreen),
                                      label: const Text('Autoriser les notifications navigateur', style: TextStyle(color: AppTheme.emeraldGreen)),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'Historique récent',
                                style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                              ),
                              if (service.unreadCount > 0)
                                TextButton(
                                  onPressed: service.markAllRead,
                                  child: const Text('Tout marquer comme lu', style: TextStyle(color: AppTheme.emeraldGreen, fontSize: 12)),
                                ),
                            ],
                          ),
                          if (service.recentAlerts.isEmpty)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 12),
                              child: Text('Aucune alerte reçue durant cette session.', style: TextStyle(color: Colors.white54, fontSize: 12)),
                            )
                          else
                            ...service.recentAlerts.take(10).map((alert) {
                              final timeStr = DateFormat('HH:mm:ss').format(alert.timestamp);
                              return ListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                                leading: Icon(
                                  alert.isNewOrder ? Icons.receipt_long : Icons.sync_alt,
                                  color: alert.isNewOrder ? AppTheme.emeraldGreen : Colors.lightBlueAccent,
                                  size: 18,
                                ),
                                title: Text(alert.title, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                                subtitle: Text('$timeStr • ${alert.body}', style: const TextStyle(color: Colors.white60, fontSize: 11)),
                                onTap: onOpenLiveOrders == null
                                    ? null
                                    : () {
                                        service.markAllRead();
                                        Navigator.of(context).pop();
                                        onOpenLiveOrders?.call();
                                      },
                              );
                            }),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static Widget _sectionCard({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: child,
    );
  }
}
