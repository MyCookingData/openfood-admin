import 'package:flutter_test/flutter_test.dart';
import 'package:openfood_admin/services/admin_account_helper.dart';
import 'package:openfood_models/openfood_models.dart';

UserModel _makeUser({
  required String id,
  required String name,
  required String email,
  required String role,
  bool isActive = true,
}) {
  return UserModel(
    id: id,
    email: email,
    name: name,
    role: role,
    createdAt: DateTime(2026, 12, 25),
    isActive: isActive,
  );
}

void main() {
  group('AdminAccountHelper Tests', () {
    test('isAdminRole and isUserDataAdmin detect all admin variants', () {
      expect(AdminAccountHelper.isAdminRole('admin'), isTrue);
      expect(AdminAccountHelper.isAdminRole('ADMIN'), isTrue);
      expect(AdminAccountHelper.isAdminRole('superadmin'), isTrue);
      expect(AdminAccountHelper.isAdminRole('99'), isTrue);
      expect(AdminAccountHelper.isAdminRole('customer'), isFalse);
      expect(AdminAccountHelper.isAdminRole('livreur'), isFalse);
      expect(AdminAccountHelper.isAdminRole('restaurant_owner'), isFalse);
      expect(AdminAccountHelper.isAdminRole(null), isFalse);

      expect(AdminAccountHelper.isUserDataAdmin({'role': 'admin'}), isTrue);
      expect(AdminAccountHelper.isUserDataAdmin({'isAdmin': true}), isTrue);
      expect(AdminAccountHelper.isUserDataAdmin({'role': 'customer', 'isAdmin': false}), isFalse);
      expect(AdminAccountHelper.isUserDataAdmin(null), isFalse);
    });

    test('isUserDataDisabled checks isActive and status fields', () {
      expect(AdminAccountHelper.isUserDataDisabled(null), isFalse);
      expect(AdminAccountHelper.isUserDataDisabled({'isActive': true, 'status': 'active'}), isFalse);
      expect(AdminAccountHelper.isUserDataDisabled({'isActive': false}), isTrue);
      expect(AdminAccountHelper.isUserDataDisabled({'status': 'disabled'}), isTrue);
      expect(AdminAccountHelper.isUserDataDisabled({'status': 'INACTIVE'}), isTrue);
    });

    test('canMutateSelfOrTarget prevents self deactivation/demotion/deletion', () {
      expect(AdminAccountHelper.canMutateSelfOrTarget(callerUid: 'u1', targetUid: 'u1'), isFalse);
      expect(AdminAccountHelper.canMutateSelfOrTarget(callerUid: ' u1 ', targetUid: 'u1'), isFalse);
      expect(AdminAccountHelper.canMutateSelfOrTarget(callerUid: 'u1', targetUid: 'u2'), isTrue);
    });

    test('buildRoleUpdatePayload and buildStatusUpdatePayload generate exact fields', () {
      final adminPayload = AdminAccountHelper.buildRoleUpdatePayload('admin');
      expect(adminPayload['role'], 'admin');
      expect(adminPayload['isAdmin'], isTrue);
      expect(adminPayload['restaurantId'], isNull);
      expect(adminPayload['updatedAt'], isA<String>());

      final clientPayload = AdminAccountHelper.buildRoleUpdatePayload('customer');
      expect(clientPayload['role'], 'customer');
      expect(clientPayload['isAdmin'], isFalse);
      expect(clientPayload['restaurantId'], isNull);

      final ownerPayload = AdminAccountHelper.buildRoleUpdatePayload('restaurant_owner');
      expect(ownerPayload['role'], 'restaurant_owner');
      expect(ownerPayload['isAdmin'], isFalse);
      expect(ownerPayload.containsKey('restaurantId'), isFalse);

      final activePayload = AdminAccountHelper.buildStatusUpdatePayload(true);
      expect(activePayload['isActive'], isTrue);
      expect(activePayload['status'], 'active');

      final disabledPayload = AdminAccountHelper.buildStatusUpdatePayload(false);
      expect(disabledPayload['isActive'], isFalse);
      expect(disabledPayload['status'], 'disabled');
    });

    test('filterUsers filters by role and case-insensitive search query', () {
      final users = [
        _makeUser(id: '1', name: 'Coralie Molongo', email: 'cocomolongo@gmail.com', role: 'admin'),
        _makeUser(id: '2', name: 'Marc Resto', email: 'marc@grill.fr', role: 'restaurant_owner'),
        _makeUser(id: '3', name: 'Luc Livreur', email: 'luc@delivery.fr', role: 'livreur'),
        _makeUser(id: '4', name: 'Sonia Client', email: 'sonia@mail.fr', role: 'customer'),
        _makeUser(id: '5', name: 'Paul Legacy', email: 'paul@mail.fr', role: 'client'),
      ];

      expect(
        AdminAccountHelper.filterUsers(users, roleFilter: 'all', searchQuery: '').length,
        5,
      );
      expect(
        AdminAccountHelper.filterUsers(users, roleFilter: 'admin', searchQuery: '').map((u) => u.id),
        ['1'],
      );
      expect(
        AdminAccountHelper.filterUsers(users, roleFilter: 'restaurant_owner', searchQuery: '').map((u) => u.id),
        ['2'],
      );
      expect(
        AdminAccountHelper.filterUsers(users, roleFilter: 'livreur', searchQuery: '').map((u) => u.id),
        ['3'],
      );
      expect(
        AdminAccountHelper.filterUsers(users, roleFilter: 'customer', searchQuery: '').map((u) => u.id),
        ['4', '5'],
      );
      expect(
        AdminAccountHelper.filterUsers(users, roleFilter: 'all', searchQuery: 'MOLONGO').map((u) => u.id),
        ['1'],
      );
      expect(
        AdminAccountHelper.filterUsers(users, roleFilter: 'admin', searchQuery: 'marc'),
        isEmpty,
      );
    });
  });
}
