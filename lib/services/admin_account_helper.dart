import 'package:openfood_models/openfood_models.dart';

class AdminAccountHelper {
  static bool isAdminRole(String? role) {
    final normalized = (role ?? '').trim().toLowerCase();
    return normalized == 'admin' ||
        normalized == 'superadmin' ||
        normalized == '99';
  }

  static bool isUserDataAdmin(Map<String, dynamic>? data) {
    if (data == null) return false;
    if (data['isAdmin'] == true) return true;
    return isAdminRole(data['role']?.toString());
  }

  static bool isUserDataDisabled(Map<String, dynamic>? data) {
    if (data == null) return false;
    if (data['isActive'] == false) return true;
    final status = (data['status'] ?? '').toString().trim().toLowerCase();
    return status == 'disabled' || status == 'inactive';
  }

  static bool canMutateSelfOrTarget({
    required String? callerUid,
    required String targetUid,
  }) {
    if (callerUid == null || callerUid.trim().isEmpty) return true;
    return callerUid.trim() != targetUid.trim();
  }

  static Map<String, dynamic> buildRoleUpdatePayload(String newRole) {
    final normalized = newRole.trim().toLowerCase();
    final isAdmin = isAdminRole(normalized);
    final payload = <String, dynamic>{
      'role': normalized,
      'isAdmin': isAdmin,
      'updatedAt': DateTime.now().toIso8601String(),
    };
    if (normalized != 'restaurant_owner') {
      payload['restaurantId'] = null;
    }
    return payload;
  }

  static Map<String, dynamic> buildStatusUpdatePayload(bool isActive) {
    return <String, dynamic>{
      'isActive': isActive,
      'status': isActive ? 'active' : 'disabled',
      'updatedAt': DateTime.now().toIso8601String(),
    };
  }

  static List<UserModel> filterUsers(
    List<UserModel> users, {
    required String roleFilter,
    required String searchQuery,
  }) {
    final filter = roleFilter.trim().toLowerCase();
    final query = searchQuery.trim().toLowerCase();

    return users.where((u) {
      final role = u.role.trim().toLowerCase();
      final bool matchesRole;
      switch (filter) {
        case 'all':
        case '':
          matchesRole = true;
          break;
        case 'admin':
          matchesRole = isAdminRole(role);
          break;
        case 'restaurant_owner':
          matchesRole = role == 'restaurant_owner' || role == 'restaurateur';
          break;
        case 'livreur':
          matchesRole = role == 'livreur';
          break;
        case 'customer':
          matchesRole = !isAdminRole(role) &&
              role != 'restaurant_owner' &&
              role != 'restaurateur' &&
              role != 'livreur';
          break;
        default:
          matchesRole = role == filter;
      }
      if (!matchesRole) return false;

      if (query.isEmpty) return true;
      return u.name.toLowerCase().contains(query) ||
          u.email.toLowerCase().contains(query);
    }).toList();
  }
}
