import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:openfood_models/openfood_models.dart';
import '../services/stripe_connect_service.dart';
import '../theme/app_theme.dart';
import '../utils/csv_downloader.dart';

/// Shared Admin panel for Express Stripe Connect onboarding, live status verification,
/// and e-mail invitation for both restaurants and drivers.
class StripeConnectOnboardingPanel extends StatefulWidget {
  final String entityType; // 'restaurant' | 'driver'
  final String entityId;
  final String partnerName;
  final String currentStripeAccountId;
  final String? initialEmail;
  final ValueChanged<String> onAccountLinked;
  final bool compact;

  const StripeConnectOnboardingPanel({
    super.key,
    required this.entityType,
    required this.entityId,
    required this.partnerName,
    required this.currentStripeAccountId,
    required this.onAccountLinked,
    this.initialEmail,
    this.compact = false,
  });

  @override
  State<StripeConnectOnboardingPanel> createState() => _StripeConnectOnboardingPanelState();
}

class _StripeConnectOnboardingPanelState extends State<StripeConnectOnboardingPanel> {
  bool _busy = false;
  StripeConnectStatus? _status;
  String? _onboardingUrl;
  String? _errorMessage;
  String? _lastLinkedAccountId;
  String? _lookedUpEmail;

  @override
  void initState() {
    super.initState();
    _resolveDefaultEmail();
  }

  @override
  void didUpdateWidget(covariant StripeConnectOnboardingPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entityId != widget.entityId) {
      _status = null;
      _onboardingUrl = null;
      _errorMessage = null;
      _lastLinkedAccountId = null;
      _lookedUpEmail = null;
      _resolveDefaultEmail();
    } else if (oldWidget.currentStripeAccountId.trim() != widget.currentStripeAccountId.trim()) {
      final current = widget.currentStripeAccountId.trim();
      if (current != _lastLinkedAccountId) {
        _status = null;
        _onboardingUrl = null;
        _errorMessage = null;
      }
    }
  }

  Future<void> _resolveDefaultEmail() async {
    final direct = widget.initialEmail?.trim() ?? '';
    if (direct.isNotEmpty) {
      _lookedUpEmail = direct;
      return;
    }
    if (widget.entityType == 'restaurant') {
      final ownerEmail = await StripeConnectService.findRestaurantOwnerEmail(widget.entityId);
      if (mounted && ownerEmail != null && ownerEmail.isNotEmpty) {
        setState(() => _lookedUpEmail = ownerEmail);
      }
    }
  }

  String get _defaultEmail => (widget.initialEmail?.trim().isNotEmpty ?? false)
      ? widget.initialEmail!.trim()
      : (_lookedUpEmail ?? '');

  Future<String?> _promptEmail({
    required String title,
    required String subtitle,
    required String confirmLabel,
    required bool emailRequired,
  }) async {
    final controller = TextEditingController(text: _status?.email?.isNotEmpty == true ? _status!.email! : _defaultEmail);
    String? validationError;

    final result = await showDialog<String?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.darkBackground,
          title: Text(title, style: const TextStyle(color: Colors.white, fontSize: 18)),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(subtitle, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                const SizedBox(height: 14),
                TextField(
                  controller: controller,
                  keyboardType: TextInputType.emailAddress,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    labelText: emailRequired ? 'Adresse e-mail du partenaire *' : 'E-mail du partenaire (optionnel)',
                    labelStyle: const TextStyle(color: Colors.white54),
                    errorText: validationError,
                    enabledBorder: const OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                    focusedBorder: const OutlineInputBorder(borderSide: BorderSide(color: AppTheme.emeraldGreen)),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, null), child: const Text('Annuler')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emeraldGreen),
              onPressed: () {
                final val = controller.text.trim();
                final emailOk = val.contains('@') && val.contains('.');
                if (emailRequired && !emailOk) {
                  setDialogState(() => validationError = 'Veuillez saisir une adresse e-mail valide.');
                  return;
                }
                if (val.isNotEmpty && !emailOk) {
                  setDialogState(() => validationError = 'Adresse e-mail invalide.');
                  return;
                }
                Navigator.pop(ctx, val);
              },
              child: Text(confirmLabel, style: const TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _handleCreateAndLink() async {
    final email = await _promptEmail(
      title: 'Relier à OpenFood via Stripe Connect',
      subtitle: 'Un compte Stripe Express relié à la plateforme OpenFood va être créé pour ${widget.partnerName} '
          'avec génération du lien sécurisé KYC / IBAN.',
      confirmLabel: 'Créer & générer le lien',
      emailRequired: false,
    );
    if (email == null || !mounted) return;

    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    try {
      final res = await StripeConnectService.createAndLink(
        entityType: widget.entityType,
        entityId: widget.entityId,
        email: email.isNotEmpty ? email : null,
        name: widget.partnerName,
      );
      if (!mounted) return;
      _lastLinkedAccountId = res.accountId;
      widget.onAccountLinked(res.accountId);
      setState(() {
        _onboardingUrl = res.onboardingUrl;
        _status = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.created
                ? 'Compte Stripe Express créé et relié (${res.accountId}).'
                : 'Lien d\'inscription généré pour ${res.accountId}.',
          ),
          backgroundColor: AppTheme.emeraldGreen,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleCreateLinkOnly(String accountId) async {
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    try {
      final res = await StripeConnectService.createOnboardingLink(accountId: accountId);
      if (!mounted) return;
      _lastLinkedAccountId = res.accountId;
      setState(() => _onboardingUrl = res.onboardingUrl);
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleCheckStatus(String accountId) async {
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    try {
      final st = await StripeConnectService.getAccountStatus(accountId: accountId);
      if (!mounted) return;
      setState(() => _status = st);
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleSendEmail() async {
    final email = await _promptEmail(
      title: 'Envoyer le lien Stripe Connect par e-mail',
      subtitle: 'Un e-mail depuis noreply@openfood.fr contenant un lien d\'inscription Stripe Express '
          'valable 14 jours (renouvelé automatiquement à chaque clic) sera envoyé à ce partenaire.',
      confirmLabel: 'Envoyer l\'e-mail',
      emailRequired: true,
    );
    if (email == null || email.isEmpty || !mounted) return;

    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    try {
      final res = await StripeConnectService.sendOnboardingEmail(
        email: email,
        entityType: widget.entityType,
        entityId: widget.entityId,
        partnerName: widget.partnerName,
      );
      if (!mounted) return;
      if (res.accountId.isNotEmpty) {
        _lastLinkedAccountId = res.accountId;
        widget.onAccountLinked(res.accountId);
      }
      setState(() => _onboardingUrl = res.onboardingUrl);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('E-mail Stripe Connect envoyé à ${res.to} (${res.accountId}).'),
          backgroundColor: AppTheme.emeraldGreen,
          duration: const Duration(seconds: 4),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyUrl(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Lien d\'inscription Stripe Connect copié.'),
        backgroundColor: AppTheme.emeraldGreen,
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentId = widget.currentStripeAccountId.trim();
    final hasValidFormat = DriverPayoutHelper.isValidStripeAccountId(currentId);
    final pad = widget.compact ? 10.0 : 14.0;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(pad),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.lightBlueAccent.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.link, color: Colors.lightBlueAccent, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Liaison Stripe Connect Express (OpenFood)',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: widget.compact ? 13 : 14.5,
                  ),
                ),
              ),
              if (_busy)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.emeraldGreen),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            hasValidFormat
                ? 'Vérifiez si $currentId est bien rattaché à OpenFood ou générez un lien de configuration IBAN/KYC.'
                : 'Créez un compte Express relié au compte OpenFood et envoyez le lien d\'activation au partenaire.',
            style: TextStyle(color: Colors.white60, fontSize: widget.compact ? 11.5 : 12.5),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!hasValidFormat)
                ElevatedButton.icon(
                  onPressed: _busy ? null : _handleCreateAndLink,
                  icon: const Icon(Icons.add_link, size: 16, color: Colors.white),
                  label: Text(
                    'Créer & relier via Stripe Connect',
                    style: TextStyle(color: Colors.white, fontSize: widget.compact ? 12 : 13),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.emeraldGreen,
                    padding: EdgeInsets.symmetric(horizontal: widget.compact ? 10 : 14, vertical: 9),
                  ),
                )
              else ...[
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _handleCheckStatus(currentId),
                  icon: const Icon(Icons.verified_outlined, size: 16),
                  label: Text(
                    'Vérifier le statut',
                    style: TextStyle(fontSize: widget.compact ? 12 : 13),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.lightBlueAccent,
                    side: const BorderSide(color: Colors.lightBlueAccent),
                    padding: EdgeInsets.symmetric(horizontal: widget.compact ? 10 : 12, vertical: 8),
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => (_status != null && !_status!.connectedToPlatform)
                          ? _handleCreateAndLink()
                          : _handleCreateLinkOnly(currentId),
                  icon: const Icon(Icons.link, size: 16, color: Colors.white),
                  label: Text(
                    (_status != null && !_status!.connectedToPlatform)
                        ? 'Créer & relier à OpenFood'
                        : 'Lien d\'inscription',
                    style: TextStyle(color: Colors.white, fontSize: widget.compact ? 12 : 13),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: (_status != null && !_status!.connectedToPlatform)
                        ? Colors.orangeAccent
                        : AppTheme.emeraldGreen,
                    padding: EdgeInsets.symmetric(horizontal: widget.compact ? 10 : 12, vertical: 8),
                  ),
                ),
              ],
              OutlinedButton.icon(
                onPressed: _busy ? null : _handleSendEmail,
                icon: const Icon(Icons.email_outlined, size: 16),
                label: Text(
                  'Envoyer lien par e-mail',
                  style: TextStyle(fontSize: widget.compact ? 12 : 13),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.emeraldGreen,
                  side: const BorderSide(color: AppTheme.emeraldGreen),
                  padding: EdgeInsets.symmetric(horizontal: widget.compact ? 10 : 12, vertical: 8),
                ),
              ),
            ],
          ),
          if (_errorMessage != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.redAccent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.redAccent.withValues(alpha: 0.5)),
              ),
              child: Text(_errorMessage!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
            ),
          ],
          if (_status != null) ...[
            const SizedBox(height: 10),
            _buildStatusBanner(_status!),
          ],
          if (_onboardingUrl != null && _onboardingUrl!.isNotEmpty) ...[
            const SizedBox(height: 10),
            _buildOnboardingLinkBox(_onboardingUrl!),
          ],
        ],
      ),
    );
  }

  Widget _buildStatusBanner(StripeConnectStatus st) {
    final Color color;
    final IconData icon;
    final String title;
    final String detail;

    if (!st.connectedToPlatform) {
      color = Colors.redAccent;
      icon = Icons.error_outline;
      title = 'Non rattaché à votre compte Stripe OpenFood';
      detail = st.error ??
          'Cet ID ne dépend pas de votre plateforme Connect. Cliquez sur « Créer & relier à OpenFood » pour générer un vrai compte connecté.';
    } else if (st.isReadyForPayouts) {
      color = AppTheme.emeraldGreen;
      icon = Icons.check_circle_outline;
      title = 'Relié à OpenFood & prêt pour les virements';
      detail = 'Transferts : ${st.transfersStatus} • Versements : activés'
          '${st.email != null && st.email!.isNotEmpty ? ' • ${st.email}' : ''}';
    } else {
      color = Colors.orangeAccent;
      icon = Icons.pending_actions;
      title = 'Relié à OpenFood — inscription Stripe incomplète';
      final remaining = st.currentlyDue.isEmpty
          ? 'Le partenaire doit encore valider son identité / IBAN via le lien d\'inscription.'
          : 'Éléments requis par Stripe (${st.currentlyDue.length}) : ${st.currentlyDue.take(3).join(', ')}';
      detail = remaining;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 12.5)),
                const SizedBox(height: 2),
                Text(detail, style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOnboardingLinkBox(String url) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.emeraldGreen.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Lien d\'inscription Stripe Connect (valable 14 jours • auto-renouvelé au clic) :',
            style: TextStyle(color: AppTheme.emeraldGreen, fontSize: 12, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          SelectableText(
            url,
            style: const TextStyle(color: Colors.white70, fontSize: 11.5),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: () => _copyUrl(url),
                icon: const Icon(Icons.copy, size: 14),
                label: const Text('Copier', style: TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white24),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => openExternalUrl(url),
                icon: const Icon(Icons.open_in_new, size: 14),
                label: const Text('Ouvrir', style: TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.lightBlueAccent,
                  side: const BorderSide(color: Colors.lightBlueAccent),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
              ),
              ElevatedButton.icon(
                onPressed: _busy ? null : _handleSendEmail,
                icon: const Icon(Icons.email_outlined, size: 14, color: Colors.white),
                label: const Text('Envoyer par e-mail', style: TextStyle(fontSize: 12, color: Colors.white)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.emeraldGreen,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
