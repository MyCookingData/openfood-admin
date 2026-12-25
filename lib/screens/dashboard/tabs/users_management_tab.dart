import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../services/admin_account_helper.dart';
import '../../../services/user_admin_service.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/glass_container.dart';
import '../../../widgets/stripe_connect_onboarding_panel.dart';
import 'package:openfood_models/openfood_models.dart';
import 'create_user_dialog.dart';

class UsersManagementTab extends StatefulWidget {
  const UsersManagementTab({super.key});

  @override
  State<UsersManagementTab> createState() => _UsersManagementTabState();
}

class _UsersManagementTabState extends State<UsersManagementTab> {
  final _searchCtrl = TextEditingController();
  String _roleFilter = 'all';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openCreateDialog({String initialRole = 'restaurant_owner'}) async {
    final created = await showDialog<bool>(
      context: context,
      builder: (context) => CreateUserDialog(initialRole: initialRole),
    );
    if (created == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            initialRole == 'admin'
                ? 'Compte administrateur créé avec succès.'
                : 'Compte utilisateur créé avec succès.',
          ),
          backgroundColor: AppTheme.emeraldGreen,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUid = FirebaseAuth.instance.currentUser?.uid;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 700;

        return Padding(
          padding: EdgeInsets.all(isMobile ? 12.0 : 24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Gestion des Utilisateurs',
                    style: TextStyle(
                      fontSize: isMobile ? 22 : 32,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      ElevatedButton.icon(
                        onPressed: () => _openCreateDialog(initialRole: 'admin'),
                        icon: const Icon(Icons.admin_panel_settings, size: 18),
                        label: Text(isMobile ? 'Admin' : 'Nouvel Admin'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.redAccent.shade200,
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 20, vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: () => _openCreateDialog(),
                        icon: const Icon(Icons.person_add, size: 18),
                        label: Text(isMobile ? 'Nouveau' : 'Nouvel Utilisateur'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.emeraldGreen,
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.symmetric(horizontal: isMobile ? 14 : 24, vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _searchCtrl,
                style: const TextStyle(color: Colors.white, fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'Rechercher par nom ou e-mail...',
                  hintStyle: const TextStyle(color: Colors.white38),
                  prefixIcon: const Icon(Icons.search, color: Colors.white54, size: 20),
                  suffixIcon: _searchCtrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, color: Colors.white54, size: 18),
                          onPressed: () => setState(() => _searchCtrl.clear()),
                        )
                      : null,
                  isDense: true,
                  filled: true,
                  fillColor: Colors.black.withValues(alpha: 0.2),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppTheme.emeraldGreen),
                  ),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance.collection('users').snapshots(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) return Center(child: Text('Erreur: ${snapshot.error}', style: const TextStyle(color: Colors.red)));
                    if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator(color: AppTheme.emeraldGreen));

                    final allUsers = snapshot.data?.docs.map((doc) {
                      final data = Map<String, dynamic>.from(doc.data() as Map<String, dynamic>);
                      data['id'] = doc.id;
                      if (AdminAccountHelper.isUserDataAdmin(data) && !AdminAccountHelper.isAdminRole(data['role']?.toString())) {
                        data['role'] = 'admin';
                      }
                      if (AdminAccountHelper.isUserDataDisabled(data)) {
                        data['isActive'] = false;
                      }
                      return UserModel.fromJson(data);
                    }).toList() ?? [];

                    final adminCount = AdminAccountHelper.filterUsers(allUsers, roleFilter: 'admin', searchQuery: '').length;
                    final restoCount = AdminAccountHelper.filterUsers(allUsers, roleFilter: 'restaurant_owner', searchQuery: '').length;
                    final driverCount = AdminAccountHelper.filterUsers(allUsers, roleFilter: 'livreur', searchQuery: '').length;
                    final customerCount = AdminAccountHelper.filterUsers(allUsers, roleFilter: 'customer', searchQuery: '').length;

                    final users = AdminAccountHelper.filterUsers(
                      allUsers,
                      roleFilter: _roleFilter,
                      searchQuery: _searchCtrl.text,
                    )..sort((a, b) {
                        final aAdmin = AdminAccountHelper.isAdminRole(a.role) ? 0 : 1;
                        final bAdmin = AdminAccountHelper.isAdminRole(b.role) ? 0 : 1;
                        if (aAdmin != bAdmin) return aAdmin.compareTo(bAdmin);
                        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
                      });

                    Widget buildFilterChip(String key, String label, Color accent) {
                      final selected = _roleFilter == key;
                      return ChoiceChip(
                        label: Text(
                          label,
                          style: TextStyle(
                            color: selected ? Colors.white : Colors.white70,
                            fontSize: 12,
                            fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                          ),
                        ),
                        selected: selected,
                        selectedColor: accent.withValues(alpha: 0.35),
                        backgroundColor: Colors.black26,
                        side: BorderSide(
                          color: selected ? accent : Colors.white24,
                        ),
                        onSelected: (_) => setState(() => _roleFilter = key),
                      );
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            buildFilterChip('all', 'Tous (${allUsers.length})', AppTheme.emeraldGreen),
                            buildFilterChip('admin', 'Administrateurs ($adminCount)', Colors.redAccent),
                            buildFilterChip('restaurant_owner', 'Restaurateurs ($restoCount)', Colors.amber),
                            buildFilterChip('livreur', 'Livreurs ($driverCount)', Colors.blueAccent),
                            buildFilterChip('customer', 'Clients ($customerCount)', Colors.tealAccent),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Expanded(
                          child: users.isEmpty
                              ? const GlassContainer(
                                  padding: EdgeInsets.all(24),
                                  child: Center(
                                    child: Text("Aucun utilisateur trouvé pour ce filtre.", style: TextStyle(color: Colors.white70)),
                                  ),
                                )
                              : ListView.builder(
                                  itemCount: users.length,
                                  itemBuilder: (context, index) {
                                    final user = users[index];
                                    final isAdmin = AdminAccountHelper.isAdminRole(user.role);
                                    final isSelf = currentUid != null && currentUid == user.id;

                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 12.0),
                                      child: InkWell(
                                        onTap: () => _showUserDetails(context, user),
                                        borderRadius: BorderRadius.circular(16),
                                        child: GlassContainer(
                                          padding: EdgeInsets.all(isMobile ? 12 : 16),
                                          child: Row(
                                            children: [
                                              CircleAvatar(
                                                backgroundColor: _getRoleColor(user.role).withValues(alpha: 0.2),
                                                child: Icon(
                                                  isAdmin ? Icons.admin_panel_settings : Icons.person,
                                                  color: _getRoleColor(user.role),
                                                ),
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Wrap(
                                                      spacing: 8,
                                                      runSpacing: 4,
                                                      crossAxisAlignment: WrapCrossAlignment.center,
                                                      children: [
                                                        Text(
                                                          user.name.isNotEmpty ? user.name : 'Utilisateur Anonyme',
                                                          style: TextStyle(color: Colors.white, fontSize: isMobile ? 15 : 18, fontWeight: FontWeight.bold),
                                                        ),
                                                        if (isSelf)
                                                          Container(
                                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                            decoration: BoxDecoration(
                                                              color: AppTheme.emeraldGreen.withValues(alpha: 0.2),
                                                              borderRadius: BorderRadius.circular(4),
                                                              border: Border.all(color: AppTheme.emeraldGreen.withValues(alpha: 0.6)),
                                                            ),
                                                            child: const Text('VOUS', style: TextStyle(color: AppTheme.emeraldGreen, fontSize: 10, fontWeight: FontWeight.bold)),
                                                          ),
                                                        if (!user.isActive)
                                                          Container(
                                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                            decoration: BoxDecoration(color: Colors.redAccent.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(4)),
                                                            child: const Text('DÉSACTIVÉ', style: TextStyle(color: Colors.redAccent, fontSize: 10, fontWeight: FontWeight.bold)),
                                                          ),
                                                        if (user.role.toLowerCase() == 'livreur')
                                                          Container(
                                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                            decoration: BoxDecoration(
                                                              color: (DriverPayoutHelper.isValidStripeAccountId(user.stripeAccountId)
                                                                      ? AppTheme.emeraldGreen
                                                                      : Colors.orangeAccent)
                                                                  .withValues(alpha: 0.16),
                                                              borderRadius: BorderRadius.circular(4),
                                                            ),
                                                            child: Text(
                                                              DriverPayoutHelper.isValidStripeAccountId(user.stripeAccountId)
                                                                  ? 'Stripe Connect OK'
                                                                  : 'Stripe non configuré',
                                                              style: TextStyle(
                                                                color: DriverPayoutHelper.isValidStripeAccountId(user.stripeAccountId)
                                                                    ? AppTheme.emeraldGreen
                                                                    : Colors.orangeAccent,
                                                                fontSize: 10,
                                                                fontWeight: FontWeight.bold,
                                                              ),
                                                            ),
                                                          ),
                                                      ],
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text(user.email, style: const TextStyle(color: Colors.white54, fontSize: 13), overflow: TextOverflow.ellipsis),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                                decoration: BoxDecoration(
                                                  color: _getRoleColor(user.role).withValues(alpha: 0.2),
                                                  borderRadius: BorderRadius.circular(12),
                                                  border: Border.all(color: _getRoleColor(user.role)),
                                                ),
                                                child: Text(user.role.toUpperCase(), style: TextStyle(color: _getRoleColor(user.role), fontWeight: FontWeight.bold, fontSize: 11)),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showUserDetails(BuildContext context, UserModel user) {
    showDialog(
      context: context,
      builder: (context) => _UserDetailsDialog(user: user),
    );
  }

  Color _getRoleColor(String role) {
    switch (role.toLowerCase()) {
      case 'admin':
        return Colors.redAccent;
      case 'livreur':
        return Colors.blueAccent;
      case 'restaurant_owner':
        return Colors.amber;
      default:
        return AppTheme.emeraldGreen;
    }
  }
}

class _UserDetailsDialog extends StatefulWidget {
  final UserModel user;
  const _UserDetailsDialog({required this.user});

  @override
  State<_UserDetailsDialog> createState() => _UserDetailsDialogState();
}

class _UserDetailsDialogState extends State<_UserDetailsDialog> {
  bool _isDeleting = false;
  bool _isSendingReset = false;
  bool _isSavingDob = false;
  bool _isUpdatingRole = false;
  DateTime? _overrideDob;
  String? _overrideName;
  String? _overrideRole;

  String get _effectiveName => _overrideName ?? widget.user.name;
  String get _effectiveRole => _overrideRole ?? widget.user.role;
  DateTime? get _effectiveDob => _overrideDob ?? widget.user.dateOfBirth;

  Future<void> _editDisplayName() async {
    final ctrl = TextEditingController(text: _effectiveName);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.darkBackground,
        title: const Text('Modifier le nom', style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            labelText: 'Nom complet',
            labelStyle: TextStyle(color: Colors.white70),
            enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
            focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emeraldGreen),
            child: const Text('Enregistrer', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (updated == null || updated.isEmpty || !mounted) return;
    try {
      await FirebaseFirestore.instance.collection('users').doc(widget.user.id).set({
        'name': updated,
        'updatedAt': DateTime.now().toIso8601String(),
      }, SetOptions(merge: true));
      if (!mounted) return;
      setState(() => _overrideName = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nom mis à jour.'), backgroundColor: AppTheme.emeraldGreen),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur : $e'), backgroundColor: Colors.redAccent),
      );
    }
  }

  Future<void> _changeRoleWithConfirmation({required bool promoteToAdmin}) async {
    final callerUid = FirebaseAuth.instance.currentUser?.uid;
    if (!AdminAccountHelper.canMutateSelfOrTarget(callerUid: callerUid, targetUid: widget.user.id)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Impossible de modifier vos propres droits administrateur.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    String targetRole = promoteToAdmin ? 'admin' : 'customer';
    final displayName = _effectiveName.isNotEmpty ? _effectiveName : widget.user.email;

    final confirmedRole = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.darkBackground,
          title: Row(
            children: [
              Icon(
                promoteToAdmin ? Icons.admin_panel_settings : Icons.remove_moderator_outlined,
                color: promoteToAdmin ? Colors.redAccent : Colors.orangeAccent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  promoteToAdmin ? 'Promouvoir Administrateur' : 'Retirer les droits Admin',
                  style: const TextStyle(color: Colors.white, fontSize: 18),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                promoteToAdmin
                    ? 'Donner les droits Super Administrateur complets à "$displayName" ?'
                    : 'Retirer les droits administrateur de "$displayName" et attribuer un nouveau rôle :',
                style: const TextStyle(color: Colors.white70, fontSize: 13.5),
              ),
              if (!promoteToAdmin) ...[
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: targetRole,
                  dropdownColor: AppTheme.lighterDarkBackground,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Nouveau rôle',
                    labelStyle: TextStyle(color: Colors.white70),
                    enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                    focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'customer', child: Text('Client')),
                    DropdownMenuItem(value: 'restaurant_owner', child: Text('Restaurateur')),
                    DropdownMenuItem(value: 'livreur', child: Text('Livreur')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => targetRole = v);
                  },
                ),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, targetRole),
              style: ElevatedButton.styleFrom(
                backgroundColor: promoteToAdmin ? Colors.redAccent : Colors.orangeAccent,
              ),
              child: Text(
                promoteToAdmin ? 'Promouvoir' : 'Confirmer',
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );

    if (confirmedRole == null || !mounted) return;
    setState(() => _isUpdatingRole = true);
    try {
      final payload = AdminAccountHelper.buildRoleUpdatePayload(confirmedRole);
      await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.user.id)
          .set(payload, SetOptions(merge: true));
      if (!mounted) return;
      setState(() => _overrideRole = confirmedRole);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            confirmedRole == 'admin'
                ? '"$displayName" est désormais Administrateur.'
                : 'Droits administrateur retirés (rôle : $confirmedRole).',
          ),
          backgroundColor: AppTheme.emeraldGreen,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur : $e'), backgroundColor: Colors.redAccent),
      );
    } finally {
      if (mounted) setState(() => _isUpdatingRole = false);
    }
  }

  Widget _buildRoleManagementSection(bool isSelf) {
    final isAdmin = AdminAccountHelper.isAdminRole(_effectiveRole);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: (isAdmin ? Colors.redAccent : AppTheme.emeraldGreen).withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: (isAdmin ? Colors.redAccent : AppTheme.emeraldGreen).withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isAdmin ? Icons.admin_panel_settings : Icons.verified_user_outlined,
                color: isAdmin ? Colors.redAccent : AppTheme.emeraldGreen,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Rôle : ${_effectiveRole.toUpperCase()}${isSelf ? ' (Votre compte)' : ''}',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: Tooltip(
              message: isSelf
                  ? 'Impossible de modifier vos propres droits administrateur.'
                  : (isAdmin ? 'Retirer l\'accès administrateur' : 'Accorder l\'accès Super Administration'),
              child: ElevatedButton.icon(
                onPressed: (_isUpdatingRole || _isDeleting || isSelf)
                    ? null
                    : () => _changeRoleWithConfirmation(promoteToAdmin: !isAdmin),
                icon: _isUpdatingRole
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : Icon(
                        isAdmin ? Icons.remove_moderator_outlined : Icons.admin_panel_settings,
                        size: 16,
                      ),
                label: Text(
                  isSelf
                      ? 'Compte administrateur actif'
                      : (isAdmin ? 'Retirer droits Admin' : 'Promouvoir Admin'),
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: isAdmin ? Colors.orange.shade800 : Colors.redAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  int _computeAge(DateTime dob) {
    final now = DateTime.now();
    var age = now.year - dob.year;
    if (now.month < dob.month || (now.month == dob.month && now.day < dob.day)) {
      age--;
    }
    return age;
  }

  String _formatDob() {
    final dob = _effectiveDob;
    if (dob == null) return 'Non renseignée';
    final d = dob.day.toString().padLeft(2, '0');
    final m = dob.month.toString().padLeft(2, '0');
    return '$d/$m/${dob.year} (${_computeAge(dob)} ans)';
  }

  Future<void> _pickAndSaveDateOfBirth() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _effectiveDob ?? DateTime(now.year - 30, now.month, now.day),
      firstDate: DateTime(1920),
      lastDate: now,
      helpText: 'DATE DE NAISSANCE (CRM BREVO)',
    );
    if (picked == null || !mounted) return;
    setState(() => _isSavingDob = true);
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.user.id)
          .set({'dateOfBirth': picked.toIso8601String()}, SetOptions(merge: true));
      if (!mounted) return;
      setState(() => _overrideDob = picked);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Date de naissance enregistrée (synchronisée au prochain batch Brevo).'),
          backgroundColor: AppTheme.emeraldGreen,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur sauvegarde date : $e'), backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) setState(() => _isSavingDob = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;
    final isMobile = screenSize.width < 768;
    final isSelf = FirebaseAuth.instance.currentUser?.uid == widget.user.id;

    return Dialog(
      backgroundColor: Colors.transparent,
      child: GlassContainer(
        padding: EdgeInsets.all(isMobile ? 16 : 28),
        child: Container(
          constraints: BoxConstraints(
            maxWidth: 800,
            maxHeight: screenSize.height * 0.9,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header
              Wrap(
                spacing: 12,
                runSpacing: 12,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: isMobile ? 22 : 28,
                        backgroundColor: Colors.white12,
                        child: Icon(Icons.person, color: Colors.white, size: isMobile ? 22 : 28),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_effectiveName.isNotEmpty ? _effectiveName : 'Anonyme', style: TextStyle(fontSize: isMobile ? 18 : 22, fontWeight: FontWeight.bold, color: Colors.white)),
                              IconButton(
                                tooltip: 'Modifier le nom',
                                icon: const Icon(Icons.edit, color: Colors.white54, size: 16),
                                padding: const EdgeInsets.only(left: 6),
                                constraints: const BoxConstraints(),
                                onPressed: _editDisplayName,
                              ),
                            ],
                          ),
                          Text(widget.user.email, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                        ],
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (widget.user.email.trim().isNotEmpty)
                        TextButton.icon(
                          icon: _isSendingReset
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.lightBlueAccent),
                                )
                              : const Icon(Icons.lock_reset, color: Colors.lightBlueAccent, size: 16),
                          label: Text(
                            _isSendingReset ? 'Envoi...' : 'Réinitialiser MDP',
                            style: const TextStyle(color: Colors.lightBlueAccent, fontSize: 13),
                          ),
                          onPressed: (_isDeleting || _isSendingReset) ? null : _sendPasswordResetEmail,
                        ),
                      if (widget.user.isActive)
                        Tooltip(
                          message: isSelf
                              ? 'Impossible de désactiver votre propre compte administrateur actif.'
                              : 'Désactiver ce compte',
                          child: TextButton.icon(
                            icon: Icon(Icons.block, color: isSelf ? Colors.white30 : Colors.orange, size: 16),
                            label: Text('Désactiver', style: TextStyle(color: isSelf ? Colors.white30 : Colors.orange, fontSize: 13)),
                            onPressed: (_isDeleting || _isSendingReset || isSelf) ? null : () => _toggleUserStatus(context, false),
                          ),
                        )
                      else
                        TextButton.icon(
                          icon: const Icon(Icons.check_circle, color: Colors.green, size: 16),
                          label: const Text('Activer', style: TextStyle(color: Colors.green, fontSize: 13)),
                          onPressed: (_isDeleting || _isSendingReset) ? null : () => _toggleUserStatus(context, true),
                        ),
                      Tooltip(
                        message: isSelf
                            ? 'Impossible de supprimer votre propre compte administrateur actif.'
                            : 'Supprimer de Firestore et de Firebase Authentication',
                        child: TextButton.icon(
                          icon: _isDeleting
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.redAccent),
                                )
                              : Icon(Icons.delete, color: isSelf ? Colors.white30 : Colors.red, size: 16),
                          label: Text(
                            _isDeleting ? 'Suppression...' : 'Supprimer',
                            style: TextStyle(color: isSelf ? Colors.white30 : Colors.red, fontSize: 13),
                          ),
                          onPressed: (_isDeleting || _isSendingReset || isSelf) ? null : () => _deleteUser(context),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white54),
                        onPressed: _isDeleting ? null : () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ],
              ),
              const Divider(color: Colors.white24, height: 28),
              
              // Contenu (Data orders + adresses)
              Expanded(
                child: StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance.collection('orders').where('userId', isEqualTo: widget.user.id).snapshots(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) return Text('Erreur récupération commandes: ${snapshot.error}', style: const TextStyle(color: Colors.red));
                    if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator(color: AppTheme.emeraldGreen));

                    final docs = snapshot.data?.docs ?? [];
                    final orders = docs.map((doc) => OrderModel.fromFirestore(doc)).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
                    
                    // Extraction des adresses uniques
                    final Set<String> uniqueAddresses = {};
                    for (var o in orders) {
                      if (o.deliveryAddress != null && o.deliveryAddress!.isNotEmpty) {
                        uniqueAddresses.add(o.deliveryAddress!);
                      }
                    }

                    if (isMobile) {
                      return ListView(
                        children: [
                          _buildRoleManagementSection(isSelf),
                          const Divider(color: Colors.white24, height: 24),
                          const Text('Historique des commandes', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          if (orders.isEmpty)
                            const Text("Aucune commande n'a été passée par cet utilisateur.", style: TextStyle(color: Colors.white54, fontSize: 13))
                          else
                            ...orders.take(5).map((order) => ListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              leading: const Icon(Icons.receipt, color: AppTheme.emeraldGreen, size: 20),
                              title: Text(order.restaurantName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                              subtitle: Text('${order.items.length} articles • ${_getStatusText(order.status)}', style: const TextStyle(color: Colors.white54, fontSize: 12)),
                              trailing: Text('${order.totalAmount.toStringAsFixed(2)} €', style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold)),
                            )),
                          const Divider(color: Colors.white24, height: 24),
                          const Text('Carnet d\'Adresses', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          if (uniqueAddresses.isEmpty)
                            const Text("Aucune adresse enregistrée.", style: TextStyle(color: Colors.white54, fontSize: 13))
                          else
                            ...uniqueAddresses.map((addr) => Padding(
                              padding: const EdgeInsets.only(bottom: 6.0),
                              child: Row(
                                children: [
                                  const Icon(Icons.location_on, color: Colors.blueAccent, size: 16),
                                  const SizedBox(width: 8),
                                  Expanded(child: Text(addr, style: const TextStyle(color: Colors.white70, fontSize: 13))),
                                ],
                              ),
                            )),
                          const Divider(color: Colors.white24, height: 24),
                          const Text('Métriques', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          _buildMetricRow('Total dépensé', '${orders.fold<double>(0, (total, item) => total + item.totalAmount).toStringAsFixed(2)} €'),
                          const SizedBox(height: 6),
                          _buildMetricRow('Nombre de commandes', '${orders.length}'),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  'Naissance : ${_formatDob()}',
                                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                                ),
                              ),
                              TextButton.icon(
                                onPressed: _isSavingDob ? null : _pickAndSaveDateOfBirth,
                                icon: const Icon(Icons.cake_outlined, size: 15, color: AppTheme.emeraldGreen),
                                label: const Text('Modifier', style: TextStyle(color: AppTheme.emeraldGreen, fontSize: 12)),
                              ),
                            ],
                          ),
                          if (widget.user.role.toLowerCase() == 'livreur') ...[
                            const Divider(color: Colors.white24, height: 24),
                            _DriverStripeConfigSection(user: widget.user),
                          ],
                        ],
                      );
                    }

                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Historique des commandes
                        Expanded(
                          flex: 2,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Historique des commandes', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 16),
                              Expanded(
                                child: orders.isEmpty 
                                  ? const Text("Aucune commande n'a été passée par cet utilisateur.", style: TextStyle(color: Colors.white54))
                                  : ListView.separated(
                                      itemCount: orders.length,
                                      separatorBuilder: (_, _) => const Divider(color: Colors.white12),
                                      itemBuilder: (context, index) {
                                        final order = orders[index];
                                        return ListTile(
                                          contentPadding: EdgeInsets.zero,
                                          leading: const Icon(Icons.receipt, color: AppTheme.emeraldGreen),
                                          title: Text(order.restaurantName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                                          subtitle: Text('${order.items.length} articles • Statut: ${_getStatusText(order.status)}', style: const TextStyle(color: Colors.white54)),
                                          trailing: Text('${order.totalAmount.toStringAsFixed(2)} €', style: const TextStyle(color: AppTheme.emeraldGreen, fontWeight: FontWeight.bold, fontSize: 16)),
                                        );
                                      },
                                    ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 32),
                        // Adresses et infos
                        Expanded(
                          flex: 2,
                          child: SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildRoleManagementSection(isSelf),
                                const Divider(color: Colors.white24, height: 24),
                                const Text('Carnet d\'Adresses (Récentes)', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                                const SizedBox(height: 12),
                                if (uniqueAddresses.isEmpty)
                                  const Text("Aucune adresse enregistrée.", style: TextStyle(color: Colors.white54))
                                else
                                  ...uniqueAddresses.map(
                                    (addr) => Padding(
                                      padding: const EdgeInsets.only(bottom: 8.0),
                                      child: Container(
                                        padding: const EdgeInsets.all(10),
                                        decoration: BoxDecoration(
                                          color: Colors.white12,
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(color: Colors.white24),
                                        ),
                                        child: Row(
                                          children: [
                                            const Icon(Icons.location_on, color: Colors.blueAccent, size: 18),
                                            const SizedBox(width: 8),
                                            Expanded(child: Text(addr, style: const TextStyle(color: Colors.white70, fontSize: 13))),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                const Divider(color: Colors.white24, height: 28),
                                const Text('Métriques', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                                const SizedBox(height: 12),
                                _buildMetricRow('Total dépensé', '${orders.fold<double>(0, (total, item) => total + item.totalAmount).toStringAsFixed(2)} €'),
                                const SizedBox(height: 8),
                                _buildMetricRow('Nombre de commandes', '${orders.length}'),
                                const SizedBox(height: 8),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Naissance : ${_formatDob()}',
                                        style: const TextStyle(color: Colors.white70),
                                      ),
                                    ),
                                    TextButton.icon(
                                      onPressed: _isSavingDob ? null : _pickAndSaveDateOfBirth,
                                      icon: const Icon(Icons.cake_outlined, size: 16, color: AppTheme.emeraldGreen),
                                      label: const Text('Modifier', style: TextStyle(color: AppTheme.emeraldGreen, fontSize: 12.5)),
                                    ),
                                  ],
                                ),
                                if (widget.user.role.toLowerCase() == 'livreur') ...[
                                  const Divider(color: Colors.white24, height: 24),
                                  _DriverStripeConfigSection(user: widget.user),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMetricRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: Colors.white70)),
        Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
      ],
    );
  }

  String _getStatusText(int status) {
    switch (status) {
      case 0: return 'En attente';
      case 1: return 'En préparation';
      case 2: return 'En livraison';
      case 3: return 'Livrée';
      case 4: return 'Annulée';
      default: return 'Inconnu';
    }
  }

  Future<void> _sendPasswordResetEmail() async {
    final email = widget.user.email.trim();
    if (email.isEmpty) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.darkBackground,
        title: const Row(
          children: [
            Icon(Icons.lock_reset, color: Colors.lightBlueAccent),
            SizedBox(width: 8),
            Expanded(
              child: Text('Réinitialiser le mot de passe', style: TextStyle(color: Colors.white, fontSize: 18)),
            ),
          ],
        ),
        content: Text(
          'Envoyer un lien de réinitialisation de mot de passe à "$email" ?',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emeraldGreen),
            child: const Text('Envoyer le lien', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    setState(() => _isSendingReset = true);
    try {
      await FirebaseAuth.instance.setLanguageCode('fr');
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Lien de réinitialisation envoyé à "$email" (pensez aux spams).'),
            backgroundColor: AppTheme.emeraldGreen,
          ),
        );
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erreur envoi : ${e.message ?? e.code}'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erreur envoi : $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSendingReset = false);
    }
  }

  Future<void> _toggleUserStatus(BuildContext context, bool newStatus) async {
    if (!newStatus &&
        !AdminAccountHelper.canMutateSelfOrTarget(
          callerUid: FirebaseAuth.instance.currentUser?.uid,
          targetUid: widget.user.id,
        )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Impossible de désactiver votre propre compte administrateur actif.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.user.id)
          .set(AdminAccountHelper.buildStatusUpdatePayload(newStatus), SetOptions(merge: true));
      if (context.mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Statut utilisateur mis à jour: ${newStatus ? "Actif" : "Désactivé"}'), backgroundColor: AppTheme.emeraldGreen),
        );
      }
    } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erreur: $e')));
    }
  }

  Future<void> _deleteUser(BuildContext context) async {
    if (FirebaseAuth.instance.currentUser?.uid == widget.user.id) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Impossible de supprimer votre propre compte administrateur actif.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    final displayName = widget.user.name.isNotEmpty ? widget.user.name : widget.user.email;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.darkBackground,
        title: const Text('Confirmer la suppression', style: TextStyle(color: Colors.white)),
        content: Text(
          'Êtes-vous sûr de vouloir supprimer définitivement "$displayName" ?\n\n'
          'Le compte sera supprimé à la fois de Firestore ET de Firebase Authentication. Cette action est irréversible.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    setState(() => _isDeleting = true);
    try {
      final result = await UserAdminService.deleteUserAccount(
        uid: widget.user.id,
        email: widget.user.email,
      );
      if (mounted) {
        Navigator.of(this.context).pop();
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(
            content: Text(
              result.authDeleted
                  ? 'Compte supprimé (Firestore + Firebase Authentication).'
                  : 'Profil Firestore supprimé (le compte n\'existait déjà plus dans Firebase Authentication).',
            ),
            backgroundColor: AppTheme.emeraldGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isDeleting = false);
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(
            content: Text('Erreur suppression : ${e.toString().replaceFirst("Exception: ", "")}'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }
}

class _DriverStripeConfigSection extends StatefulWidget {
  final UserModel user;
  const _DriverStripeConfigSection({required this.user});

  @override
  State<_DriverStripeConfigSection> createState() => _DriverStripeConfigSectionState();
}

class _DriverStripeConfigSectionState extends State<_DriverStripeConfigSection> {
  late TextEditingController _ctrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.user.stripeAccountId ?? '');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final val = _ctrl.text.trim();
    if (val.isNotEmpty && !DriverPayoutHelper.isValidStripeAccountId(val)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('ID Compte Stripe invalide : il doit commencer par acct_ (ex: acct_1Nxxxx)'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await FirebaseFirestore.instance.collection('users').doc(widget.user.id).update({
        'stripeAccountId': val.isNotEmpty ? val : null,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(val.isNotEmpty
                ? 'Compte Stripe Connect enregistré pour ${widget.user.name}.'
                : 'Compte Stripe Connect retiré.'),
            backgroundColor: AppTheme.emeraldGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur : $e'), backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Paiements & Stripe Connect',
          style: TextStyle(color: AppTheme.emeraldGreen, fontSize: 15, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _ctrl,
          style: const TextStyle(color: Colors.white, fontSize: 13),
          decoration: const InputDecoration(
            labelText: 'ID Compte Stripe (acct_...)',
            labelStyle: TextStyle(color: Colors.white54, fontSize: 12),
            isDense: true,
            enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
            focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.save, size: 15),
            label: const Text('Enregistrer ID Stripe', style: TextStyle(fontSize: 12)),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.emeraldGreen,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 10),
            ),
          ),
        ),
        const SizedBox(height: 10),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _ctrl,
          builder: (context, value, _) {
            return StripeConnectOnboardingPanel(
              compact: true,
              entityType: 'driver',
              entityId: widget.user.id,
              partnerName: widget.user.name.isNotEmpty ? widget.user.name : 'Livreur',
              initialEmail: widget.user.email,
              currentStripeAccountId: value.text.trim(),
              onAccountLinked: (accountId) {
                setState(() => _ctrl.text = accountId);
              },
            );
          },
        ),
      ],
    );
  }
}
