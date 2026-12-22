import 'package:flutter/material.dart';
import 'package:openfood_models/openfood_models.dart';

IconData planBadgeIconData(String? key) {
  switch (RestaurantPlanHelper.normalizeIconKey(key)) {
    case PlanBadgeIcons.star:
      return Icons.star_rounded;
    case PlanBadgeIcons.workspacePremium:
      return Icons.workspace_premium_rounded;
    case PlanBadgeIcons.diamond:
      return Icons.diamond_outlined;
    case PlanBadgeIcons.rocket:
      return Icons.rocket_launch_outlined;
    case PlanBadgeIcons.bolt:
      return Icons.bolt_rounded;
    case PlanBadgeIcons.militaryTech:
      return Icons.military_tech_rounded;
    case PlanBadgeIcons.verified:
      return Icons.verified_rounded;
    case PlanBadgeIcons.fire:
      return Icons.local_fire_department_rounded;
    case PlanBadgeIcons.store:
    default:
      return Icons.storefront_rounded;
  }
}

Color planBadgeColor(String? hex) {
  return Color(RestaurantPlanHelper.parseHexColorInt(hex));
}

String planBadgeIconLabel(String key) {
  switch (key) {
    case PlanBadgeIcons.star:
      return 'Étoile';
    case PlanBadgeIcons.workspacePremium:
      return 'Médaille';
    case PlanBadgeIcons.diamond:
      return 'Diamant';
    case PlanBadgeIcons.rocket:
      return 'Fusée';
    case PlanBadgeIcons.bolt:
      return 'Éclair';
    case PlanBadgeIcons.militaryTech:
      return 'Trophée';
    case PlanBadgeIcons.verified:
      return 'Vérifié';
    case PlanBadgeIcons.fire:
      return 'Flamme';
    case PlanBadgeIcons.store:
    default:
      return 'Boutique';
  }
}

class RestaurantPlanBadge extends StatelessWidget {
  final String label;
  final String? colorHex;
  final String? iconKey;
  final bool compact;
  final bool isExpired;
  final bool isExpiringSoon;
  final bool solidBackground;
  final String? subtitle;

  const RestaurantPlanBadge({
    super.key,
    required this.label,
    this.colorHex,
    this.iconKey,
    this.compact = false,
    this.isExpired = false,
    this.isExpiringSoon = false,
    this.solidBackground = false,
    this.subtitle,
  });

  factory RestaurantPlanBadge.fromPlan(
    RestaurantPlanModel plan, {
    Key? key,
    bool compact = false,
    bool solidBackground = false,
    String? subtitle,
  }) {
    return RestaurantPlanBadge(
      key: key,
      label: plan.displayBadgeLabel,
      colorHex: plan.badgeColorHex,
      iconKey: plan.badgeIconKey,
      compact: compact,
      solidBackground: solidBackground,
      subtitle: subtitle,
    );
  }

  factory RestaurantPlanBadge.fromRestaurant(
    RestaurantModel restaurant, {
    Key? key,
    bool compact = false,
    bool solidBackground = false,
    bool showValiditySubtitle = false,
  }) {
    final bool expired = restaurant.isPlanExpired;
    final bool expiringSoon = !expired && restaurant.isPlanExpiringSoon;
    return RestaurantPlanBadge(
      key: key,
      label: restaurant.displayPlanBadgeLabel,
      colorHex: restaurant.planBadgeColor ?? PlanBadgeColors.slate,
      iconKey: restaurant.planBadgeIcon ?? PlanBadgeIcons.store,
      compact: compact,
      isExpired: expired,
      isExpiringSoon: expiringSoon,
      solidBackground: solidBackground,
      subtitle: showValiditySubtitle
          ? RestaurantPlanHelper.formatValidityFr(
              durationType: restaurant.planDurationType,
              expiresAt: restaurant.planExpiresAt,
            )
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final Color baseColor =
        isExpired ? Colors.redAccent : planBadgeColor(colorHex);
    final Color bg = solidBackground
        ? Colors.black.withValues(alpha: 0.80)
        : baseColor.withValues(alpha: 0.16);
    final Color borderColor =
        baseColor.withValues(alpha: solidBackground ? 0.85 : 0.55);

    final String effectiveLabel =
        isExpired ? '$label (Expiré)' : label;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 11,
        vertical: compact ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor, width: 1.0),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isExpired
                ? Icons.timer_off_outlined
                : planBadgeIconData(iconKey),
            size: compact ? 12.5 : 15,
            color: baseColor,
          ),
          SizedBox(width: compact ? 4 : 6),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  effectiveLabel,
                  style: TextStyle(
                    color: solidBackground ? Colors.white : baseColor,
                    fontSize: compact ? 10.5 : 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null && subtitle!.trim().isNotEmpty)
                  Text(
                    subtitle!,
                    style: TextStyle(
                      color: isExpired
                          ? Colors.redAccent
                          : (isExpiringSoon
                              ? Colors.orangeAccent
                              : Colors.white70),
                      fontSize: compact ? 9 : 10,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
