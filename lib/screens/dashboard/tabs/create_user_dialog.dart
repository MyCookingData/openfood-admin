import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:openfood_models/openfood_models.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/glass_container.dart';

class CreateUserDialog extends StatefulWidget {
  final String initialRole;
  const CreateUserDialog({
    super.key,
    this.initialRole = 'restaurant_owner',
  });

  @override
  State<CreateUserDialog> createState() => _CreateUserDialogState();
}

class _CreateUserDialogState extends State<CreateUserDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _phoneController = TextEditingController();
  final _stripeAccountController = TextEditingController();
  
  late String _selectedRole;
  String? _selectedRestaurantId;
  DateTime? _selectedDateOfBirth;
  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _selectedRole = widget.initialRole;
  }

  int _computeAge(DateTime dob) {
    final now = DateTime.now();
    var age = now.year - dob.year;
    if (now.month < dob.month || (now.month == dob.month && now.day < dob.day)) {
      age--;
    }
    return age;
  }

  Future<void> _pickDateOfBirth() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDateOfBirth ?? DateTime(now.year - 30, now.month, now.day),
      firstDate: DateTime(1920),
      lastDate: now,
      helpText: 'DATE DE NAISSANCE (OPTIONNEL — CRM BREVO)',
    );
    if (picked != null && mounted) {
      setState(() => _selectedDateOfBirth = picked);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _phoneController.dispose();
    _stripeAccountController.dispose();
    super.dispose();
  }

  Future<void> _createAccount() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedRole == 'restaurant_owner' && _selectedRestaurantId == null) {
      setState(() => _errorMessage = "Veuillez sélectionner un restaurant.");
      return;
    }
    if (_selectedRole == 'livreur' && _phoneController.text.trim().isEmpty) {
      setState(() => _errorMessage = "Le numéro de téléphone est requis pour un livreur.");
      return;
    }
    final stripeAccountId = _stripeAccountController.text.trim();
    if (_selectedRole == 'livreur' && stripeAccountId.isNotEmpty && !DriverPayoutHelper.isValidStripeAccountId(stripeAccountId)) {
      setState(() => _errorMessage = "L'ID Compte Stripe doit commencer par acct_ (ex: acct_1Nxxxx).");
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    FirebaseApp? secondaryApp;
    try {
      final normalizedEmail = _emailController.text.trim().toLowerCase();
      final displayName = _nameController.text.trim();
      final isAdminRole = _selectedRole == 'admin';

      // Initialize secondary app to avoid logging out admin
      secondaryApp = await Firebase.initializeApp(
        name: 'UserCreationApp_${DateTime.now().millisecondsSinceEpoch}',
        options: Firebase.app().options,
      );

      final auth = FirebaseAuth.instanceFor(app: secondaryApp);
      
      final credential = await auth.createUserWithEmailAndPassword(
        email: normalizedEmail,
        password: _passwordController.text,
      );

      final uid = credential.user!.uid;
      await credential.user?.updateDisplayName(displayName);

      // Create UserModel in main firestore
      final userModel = UserModel(
        id: uid,
        email: normalizedEmail,
        name: displayName,
        role: _selectedRole,
        restaurantId: _selectedRole == 'restaurant_owner' ? _selectedRestaurantId : null,
        phone: _phoneController.text.trim().isNotEmpty ? _phoneController.text.trim() : null,
        stripeAccountId: (_selectedRole == 'livreur' && stripeAccountId.isNotEmpty) ? stripeAccountId : null,
        dateOfBirth: _selectedDateOfBirth,
        createdAt: DateTime.now(),
        isActive: true,
      );

      final payload = {
        ...userModel.toJson(),
        'isAdmin': isAdminRole,
        'status': 'active',
        'updatedAt': DateTime.now().toIso8601String(),
      };

      await FirebaseFirestore.instance.collection('users').doc(uid).set(payload);

      if (mounted) {
        Navigator.of(context).pop(true); // Return success
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        String msg;
        switch (e.code) {
          case 'email-already-in-use':
            msg = "Cette adresse e-mail est déjà associée à un compte.";
            break;
          case 'invalid-email':
            msg = "L'adresse e-mail saisie n'a pas un format valide.";
            break;
          case 'weak-password':
            msg = "Le mot de passe doit comporter au moins 6 caractères.";
            break;
          case 'operation-not-allowed':
            msg = "L'authentification par email/mot de passe n'est pas activée.";
            break;
          default:
            msg = e.message ?? "Une erreur est survenue lors de la création du compte.";
        }
        setState(() => _errorMessage = msg);
      }
    } catch (e) {
      if (mounted) {
        final errStr = e.toString();
        if (errStr.contains('email-already-in-use')) {
          setState(() => _errorMessage = "Cette adresse e-mail est déjà associée à un compte.");
        } else {
          setState(() => _errorMessage = "Erreur : $errStr");
        }
      }
    } finally {
      if (secondaryApp != null) {
        try {
          await secondaryApp.delete();
        } catch (_) {}
      }
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 600;

    return Dialog(
      backgroundColor: Colors.transparent,
      child: GlassContainer(
        padding: EdgeInsets.all(isMobile ? 16 : 28),
        child: SingleChildScrollView(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 500),
            child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _selectedRole == 'admin' ? 'Nouvel Administrateur' : 'Nouvel Utilisateur',
                      style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white54),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const Divider(color: Colors.white24, height: 32),
                if (_errorMessage != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: Colors.redAccent.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(_errorMessage!, style: const TextStyle(color: Colors.redAccent)),
                  ),
                _buildTextField('Nom Complet', _nameController, Icons.person),
                const SizedBox(height: 16),
                _buildTextField(
                  'Email',
                  _emailController,
                  Icons.email,
                  extraValidator: (val) {
                    final v = (val ?? '').trim();
                    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v)) {
                      return 'Adresse e-mail invalide';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                _buildTextField(
                  'Mot de passe',
                  _passwordController,
                  Icons.lock,
                  obscure: _obscurePassword,
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword ? Icons.visibility : Icons.visibility_off,
                      color: Colors.white54,
                    ),
                    onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                  ),
                  extraValidator: (val) {
                    if ((val ?? '').length < 6) {
                      return 'Minimum 6 caractères requis';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                const Text('Type de compte :', style: TextStyle(color: Colors.white70)),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _selectedRole,
                  dropdownColor: AppTheme.lighterDarkBackground,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    enabledBorder: OutlineInputBorder(borderSide: const BorderSide(color: Colors.white24), borderRadius: BorderRadius.circular(12)),
                    focusedBorder: OutlineInputBorder(borderSide: const BorderSide(color: AppTheme.emeraldGreen), borderRadius: BorderRadius.circular(12)),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'admin',
                      child: Text(
                        'Administrateur',
                        style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold),
                      ),
                    ),
                    DropdownMenuItem(value: 'restaurant_owner', child: Text('Restaurateur', style: TextStyle(color: Colors.white))),
                    DropdownMenuItem(value: 'livreur', child: Text('Livreur', style: TextStyle(color: Colors.white))),
                  ],
                  onChanged: (val) {
                    if (val != null) setState(() => _selectedRole = val);
                  },
                ),
                const SizedBox(height: 16),
                if (_selectedRole == 'admin') ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.redAccent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.redAccent.withValues(alpha: 0.45)),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.admin_panel_settings, color: Colors.redAccent, size: 20),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Ce compte disposera d\'un accès complet au portail Super Administration (restaurants, commandes, paiements Stripe, utilisateurs et configuration).',
                            style: TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.35),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildTextField('Téléphone (optionnel)', _phoneController, Icons.phone, requiredField: false),
                ] else if (_selectedRole == 'restaurant_owner') ...[
                  const Text('Assigner à un restaurant :', style: TextStyle(color: Colors.white70)),
                  const SizedBox(height: 8),
                  _buildRestaurantDropdown(),
                  const SizedBox(height: 16),
                  _buildTextField('Téléphone (optionnel — CRM/SMS Brevo)', _phoneController, Icons.phone, requiredField: false),
                ] else if (_selectedRole == 'livreur') ...[
                  _buildTextField('Numéro de téléphone', _phoneController, Icons.phone),
                  const SizedBox(height: 16),
                  _buildTextField(
                    'ID Compte Stripe Connect (optionnel, ex: acct_123...)',
                    _stripeAccountController,
                    Icons.payments_outlined,
                    requiredField: false,
                    extraValidator: (val) {
                      final trimmed = val?.trim() ?? '';
                      if (trimmed.isNotEmpty && !DriverPayoutHelper.isValidStripeAccountId(trimmed)) {
                        return 'Format invalide : doit commencer par acct_';
                      }
                      return null;
                    },
                  ),
                ],
                const SizedBox(height: 16),
                InkWell(
                  onTap: _pickDateOfBirth,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.cake_outlined, color: Colors.white54, size: 20),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _selectedDateOfBirth != null
                                ? 'Naissance : ${_selectedDateOfBirth!.day.toString().padLeft(2, '0')}/${_selectedDateOfBirth!.month.toString().padLeft(2, '0')}/${_selectedDateOfBirth!.year} (${_computeAge(_selectedDateOfBirth!)} ans)'
                                : 'Date de naissance (optionnel — CRM Brevo)',
                            style: TextStyle(
                              color: _selectedDateOfBirth != null ? Colors.white : Colors.white54,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                        if (_selectedDateOfBirth != null)
                          IconButton(
                            icon: const Icon(Icons.close, color: Colors.white54, size: 18),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onPressed: () => setState(() => _selectedDateOfBirth = null),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 32),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: _isLoading ? null : _createAccount,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.emeraldGreen,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: _isLoading
                        ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : const Text('Créer le compte', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

  Widget _buildTextField(
    String label,
    TextEditingController controller,
    IconData icon, {
    bool obscure = false,
    bool requiredField = true,
    Widget? suffixIcon,
    String? Function(String?)? extraValidator,
  }) {
    return TextFormField(
      controller: controller,
      obscureText: obscure,
      style: const TextStyle(color: Colors.white),
      validator: (val) {
        if (requiredField && (val == null || val.isEmpty)) return 'Champ requis';
        return extraValidator?.call(val);
      },
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white54),
        prefixIcon: Icon(icon, color: Colors.white54),
        suffixIcon: suffixIcon,
        enabledBorder: OutlineInputBorder(
          borderSide: const BorderSide(color: Colors.white24),
          borderRadius: BorderRadius.circular(12),
        ),
        focusedBorder: OutlineInputBorder(
          borderSide: const BorderSide(color: AppTheme.emeraldGreen),
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }

  Widget _buildRestaurantDropdown() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('restaurants').snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator(color: AppTheme.emeraldGreen));
        
        final restaurants = snapshot.data!.docs.map((doc) {
          final data = doc.data() as Map<String, dynamic>;
          data['id'] = doc.id;
          return RestaurantModel.fromJson(data);
        }).toList();

        return DropdownButtonFormField<String>(
          initialValue: _selectedRestaurantId,
          dropdownColor: AppTheme.lighterDarkBackground,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            enabledBorder: OutlineInputBorder(
              borderSide: const BorderSide(color: Colors.white24),
              borderRadius: BorderRadius.circular(12),
            ),
            focusedBorder: OutlineInputBorder(
              borderSide: const BorderSide(color: AppTheme.emeraldGreen),
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          items: restaurants.map((r) {
            return DropdownMenuItem(
              value: r.id,
              child: Text(r.name, style: const TextStyle(color: Colors.white)),
            );
          }).toList(),
          onChanged: (val) {
            setState(() => _selectedRestaurantId = val);
          },
        );
      },
    );
  }
}
