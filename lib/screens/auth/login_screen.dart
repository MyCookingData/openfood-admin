import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../theme/app_theme.dart';
import '../../services/admin_account_helper.dart';
import '../../widgets/glass_container.dart';
import '../dashboard/main_dashboard.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  String _errorMessage = '';
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _showForgotPasswordDialog() async {
    final resetEmailCtrl = TextEditingController(text: _emailController.text.trim());
    String? dialogError;
    bool isSending = false;

    final sentEmail = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          Future<void> submit() async {
            final email = resetEmailCtrl.text.trim().toLowerCase();
            final validEmail = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);
            if (!validEmail) {
              setDialogState(() => dialogError = 'Veuillez saisir une adresse e-mail valide.');
              return;
            }

            setDialogState(() {
              isSending = true;
              dialogError = null;
            });

            try {
              await FirebaseAuth.instance.setLanguageCode('fr');
              await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
              if (ctx.mounted) {
                Navigator.of(ctx).pop(email);
              }
            } on FirebaseAuthException catch (e) {
              String msg;
              switch (e.code) {
                case 'invalid-email':
                  msg = "L'adresse e-mail n'est pas valide.";
                  break;
                case 'user-not-found':
                  msg = 'Aucun compte administrateur trouvé avec cet e-mail.';
                  break;
                case 'too-many-requests':
                  msg = 'Trop de demandes consécutives. Réessayez dans quelques minutes.';
                  break;
                case 'network-request-failed':
                  msg = 'Erreur réseau. Vérifiez votre connexion internet.';
                  break;
                default:
                  msg = e.message ?? "Impossible d'envoyer l'e-mail de réinitialisation.";
              }
              if (ctx.mounted) {
                setDialogState(() {
                  isSending = false;
                  dialogError = msg;
                });
              }
            } catch (e) {
              if (ctx.mounted) {
                setDialogState(() {
                  isSending = false;
                  dialogError = 'Erreur : $e';
                });
              }
            }
          }

          return AlertDialog(
            backgroundColor: AppTheme.darkBackground,
            title: const Row(
              children: [
                Icon(Icons.lock_reset, color: AppTheme.emeraldGreen),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Mot de passe oublié',
                    style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Saisissez votre adresse e-mail administrateur pour recevoir un lien de réinitialisation.',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: resetEmailCtrl,
                    enabled: !isSending,
                    keyboardType: TextInputType.emailAddress,
                    autofocus: resetEmailCtrl.text.trim().isEmpty,
                    onSubmitted: (_) => isSending ? null : submit(),
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Email',
                      labelStyle: const TextStyle(color: Colors.white70),
                      enabledBorder: OutlineInputBorder(
                        borderSide: const BorderSide(color: Colors.white24),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderSide: const BorderSide(color: AppTheme.emeraldGreen),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  if (dialogError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      dialogError!,
                      style: const TextStyle(color: Colors.redAccent, fontSize: 12.5),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSending ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Annuler'),
              ),
              ElevatedButton(
                onPressed: isSending ? null : submit,
                style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emeraldGreen),
                child: isSending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                      )
                    : const Text('Envoyer le lien', style: TextStyle(color: Colors.white)),
              ),
            ],
          );
        },
      ),
    );

    resetEmailCtrl.dispose();

    if (sentEmail != null && sentEmail.isNotEmpty && mounted) {
      if (_emailController.text.trim().isEmpty) {
        _emailController.text = sentEmail;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Si un compte administrateur correspond à "$sentEmail", un e-mail de réinitialisation vient d\'être envoyé. Pensez à vérifier vos spams.',
          ),
          backgroundColor: AppTheme.emeraldGreen,
          duration: const Duration(seconds: 5),
        ),
      );
    }
  }

  Future<void> _login() async {
    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });
    
    final email = _emailController.text.trim().toLowerCase();

    try {
      final userCredential = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: _passwordController.text,
      );

      // Vérification 100% dynamique du rôle et du statut actif dans Firestore
      final uid = userCredential.user?.uid;
      bool isAdmin = false;
      bool isDisabled = false;

      if (uid != null) {
        try {
          final userDoc = await FirebaseFirestore.instance.collection('users').doc(uid).get();
          if (userDoc.exists) {
            final data = userDoc.data();
            isDisabled = AdminAccountHelper.isUserDataDisabled(data);
            isAdmin = AdminAccountHelper.isUserDataAdmin(data);
          }
        } catch (err) {
          debugPrint('Erreur vérification rôle Firestore: $err');
        }
      }

      if (isDisabled) {
        await FirebaseAuth.instance.signOut();
        setState(() {
          _errorMessage = "Ce compte administrateur a été désactivé.";
        });
        return;
      }

      if (!isAdmin) {
        await FirebaseAuth.instance.signOut();
        setState(() {
          _errorMessage = "Accès refusé : Ce compte ne possède pas les droits administrateur (champ role: 'admin' requis dans Firestore).";
        });
        return;
      }

      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const MainDashboard()),
        );
      }
    } on FirebaseAuthException catch (e) {
      String readableMessage = e.message ?? "Erreur d'authentification (${e.code})";
      switch (e.code) {
        case 'user-not-found':
          readableMessage = "Aucun utilisateur trouvé avec cet email.";
          break;
        case 'wrong-password':
          readableMessage = "Le mot de passe est incorrect.";
          break;
        case 'invalid-email':
          readableMessage = "L'adresse email n'est pas valide.";
          break;
        case 'user-disabled':
          readableMessage = "Ce compte a été désactivé.";
          break;
        case 'too-many-requests':
          readableMessage = "Trop de tentatives échouées. Réessayez plus tard.";
          break;
        case 'invalid-credential':
          readableMessage = "Email ou mot de passe incorrect.";
          break;
        case 'unauthorized-domain':
          readableMessage = "Domaine non autorisé dans Firebase Auth.";
          break;
      }
      
      setState(() {
        _errorMessage = readableMessage;
      });
    } catch (e) {
      setState(() {
        _errorMessage = "Erreur : ${e.toString()}";
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [AppTheme.darkBackground, AppTheme.lighterDarkBackground],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          )
        ),
        child: Center(
          child: SizedBox(
            width: 400,
            child: GlassContainer(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    height: 64,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.emeraldGreen.withValues(alpha: 0.35), width: 1.5),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.emeraldGreen.withValues(alpha: 0.2),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Image.asset(
                      'assets/logo_openfood_transparent.png',
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => Image.asset(
                        'assets/logo_long.png',
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Icon(Icons.admin_panel_settings, color: AppTheme.emeraldGreen, size: 40),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'OpenFood Admin',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 32),
                  if (_errorMessage.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        _errorMessage,
                        style: const TextStyle(color: Colors.redAccent),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextField(
                    controller: _emailController,
                    textInputAction: TextInputAction.next,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Email',
                      labelStyle: const TextStyle(color: Colors.white70),
                      enabledBorder: OutlineInputBorder(
                        borderSide: const BorderSide(color: Colors.white24),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderSide: const BorderSide(color: AppTheme.emeraldGreen),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    onSubmitted: (_) => _login(),
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Mot de passe',
                      labelStyle: const TextStyle(color: Colors.white70),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePassword ? Icons.visibility : Icons.visibility_off,
                          color: Colors.white70,
                        ),
                        onPressed: () {
                          setState(() {
                            _obscurePassword = !_obscurePassword;
                          });
                        },
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderSide: const BorderSide(color: Colors.white24),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderSide: const BorderSide(color: AppTheme.emeraldGreen),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _isLoading ? null : _showForgotPasswordDialog,
                      style: TextButton.styleFrom(
                        foregroundColor: AppTheme.emeraldGreen,
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text(
                        'Mot de passe oublié ?',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _login,
                      child: _isLoading
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                            )
                          : const Text('Se connecter'),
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
}

