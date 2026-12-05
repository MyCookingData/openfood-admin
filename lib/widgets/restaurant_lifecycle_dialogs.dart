import 'package:flutter/material.dart';
import 'package:openfood_models/openfood_models.dart';
import '../services/restaurant_admin_service.dart';
import '../theme/app_theme.dart';

/// Dialogues réutilisables pour désactiver/réactiver et supprimer un restaurant sous contrôle des ventes.
class RestaurantLifecycleDialogs {
  static Future<bool> confirmAndToggleDisabled(
    BuildContext context,
    RestaurantModel restaurant,
  ) async {
    final bool currentlyDisabled = !restaurant.isVisibleToCustomers;
    final bool targetDisabled = !currentlyDisabled;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.lighterDarkBackground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          targetDisabled ? 'Désactiver ce restaurant ?' : 'Réactiver ce restaurant ?',
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: Text(
          targetDisabled
              ? '« ${restaurant.name} » sera immédiatement caché aux clients dans l’application mobile (liste, recherche, explorer et bannières). Aucune donnée historique ni commande ne sera perdue.'
              : '« ${restaurant.name} » redeviendra visible aux clients et pourra de nouveau recevoir des commandes selon ses horaires.',
          style: const TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annuler', style: TextStyle(color: Colors.white60)),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: Icon(
              targetDisabled ? Icons.visibility_off : Icons.visibility,
              size: 18,
            ),
            label: Text(targetDisabled ? 'Désactiver et cacher' : 'Réactiver'),
            style: ElevatedButton.styleFrom(
              backgroundColor: targetDisabled ? Colors.orangeAccent : AppTheme.emeraldGreen,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return false;

    try {
      await RestaurantAdminService.setRestaurantDisabled(
        restaurantId: restaurant.id,
        disabled: targetDisabled,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              targetDisabled
                  ? '« ${restaurant.name} » désactivé et caché aux clients.'
                  : '« ${restaurant.name} » réactivé avec succès.',
            ),
            backgroundColor: targetDisabled ? Colors.orangeAccent : AppTheme.emeraldGreen,
          ),
        );
      }
      return true;
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur : $e'), backgroundColor: Colors.redAccent),
        );
      }
      return false;
    }
  }

  static Future<bool> confirmAndDeleteRestaurant(
    BuildContext context,
    RestaurantModel restaurant,
  ) async {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: CircularProgressIndicator(color: AppTheme.emeraldGreen),
      ),
    );

    RestaurantSalesSummary summary;
    try {
      summary = await RestaurantAdminService.inspectRestaurantForDeletion(restaurant.id);
    } catch (e) {
      if (context.mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Impossible de vérifier les ventes : $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
      return false;
    }

    if (!context.mounted) return false;
    Navigator.of(context).pop();

    if (!summary.canDelete) {
      final bool canOfferDisable = restaurant.isVisibleToCustomers;
      final bool? shouldDisableInstead = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppTheme.lighterDarkBackground,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.block, color: Colors.orangeAccent),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Suppression impossible',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: Text(
            '« ${restaurant.name} » a déjà enregistré ${summary.salesCount} vente(s) '
            '(pour des raisons comptables et d’historique, seul un restaurant sans aucune vente peut être supprimé).\n\n'
            '${canOfferDisable ? 'Souhaitez-vous plutôt le désactiver afin de le cacher aux clients ?' : 'Ce restaurant est déjà désactivé et caché aux clients.'}',
            style: const TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.45),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Fermer', style: TextStyle(color: Colors.white70)),
            ),
            if (canOfferDisable)
              ElevatedButton.icon(
                onPressed: () => Navigator.of(ctx).pop(true),
                icon: const Icon(Icons.visibility_off, size: 18),
                label: const Text('Désactiver & cacher'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orangeAccent,
                  foregroundColor: Colors.white,
                ),
              ),
          ],
        ),
      );

      if (shouldDisableInstead == true && context.mounted) {
        await RestaurantAdminService.setRestaurantDisabled(
          restaurantId: restaurant.id,
          disabled: true,
        );
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('« ${restaurant.name} » désactivé et caché aux clients.'),
              backgroundColor: Colors.orangeAccent,
            ),
          );
        }
      }
      return false;
    }

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.lighterDarkBackground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.delete_forever, color: Colors.redAccent),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Supprimer définitivement ?',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          'Aucune vente détectée pour « ${restaurant.name} ».\n\n'
          'Cette action est irréversible et supprimera :\n'
          '• Le restaurant « ${restaurant.name} »\n'
          '• Ses ${summary.productsCount} plat(s) / article(s) de menu et son stock\n'
          '• Les liaisons éventuelles de comptes restaurateur associés.',
          style: const TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annuler', style: TextStyle(color: Colors.white70)),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('Supprimer'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return false;

    try {
      await RestaurantAdminService.deleteRestaurantIfNoSales(restaurant.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Restaurant « ${restaurant.name} » supprimé définitivement.'),
            backgroundColor: AppTheme.emeraldGreen,
          ),
        );
      }
      return true;
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.redAccent),
        );
      }
      return false;
    }
  }
}
