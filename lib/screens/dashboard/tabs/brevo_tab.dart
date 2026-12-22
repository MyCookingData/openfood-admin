import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../../services/brevo_service.dart';
import '../../../services/web_alert_bridge.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/glass_container.dart';

/// Onglet Admin dédié à la liaison API Brevo v3 :
/// - Clé API stockée uniquement côté serveur OVH (_brevo_secret.json protégé .htaccess)
/// - Expéditeurs e-mail/SMS & interrupteurs par module
/// - Synchronisation CRM Contacts & Listes (Clients, Restaurants, Livreurs)
/// - Centre de test E-mail & envoi SMS transactionnel
class BrevoTab extends StatefulWidget {
  const BrevoTab({super.key});

  @override
  State<BrevoTab> createState() => _BrevoTabState();
}

class _BrevoTabState extends State<BrevoTab> {
  BrevoStatus? _status;
  bool _loading = true;
  bool _savingKey = false;
  bool _savingSettings = false;
  bool _clearingKey = false;
  bool _sendingTestEmail = false;
  bool _sendingSms = false;
  bool _runningWeeklyRestos = false;
  bool _runningWeeklyDrivers = false;
  String? _syncingSegment;
  String? _error;

  bool _obscureKey = true;
  final _apiKeyCtrl = TextEditingController();
  final _senderNameCtrl = TextEditingController(text: 'OpenFood');
  final _senderEmailCtrl = TextEditingController(text: 'noreply@openfood.fr');
  final _replyToEmailCtrl = TextEditingController(text: 'contact@openfood.fr');
  final _smsSenderCtrl = TextEditingController(text: 'OpenFood');

  bool _enabled = true;
  bool _transactionalEmailEnabled = true;
  bool _eventsEnabled = true;
  bool _crmSyncEnabled = true;
  bool _smsEnabled = true;

  final _testEmailCtrl = TextEditingController();
  final _testSmsPhoneCtrl = TextEditingController();
  final _testSmsMsgCtrl = TextEditingController(
    text: 'Test SMS OpenFood × Brevo : votre passerelle SMS est opérationnelle.',
  );

  @override
  void initState() {
    super.initState();
    _testEmailCtrl.text = FirebaseAuth.instance.currentUser?.email ?? '';
    _loadStatus();
  }

  @override
  void dispose() {
    _apiKeyCtrl.dispose();
    _senderNameCtrl.dispose();
    _senderEmailCtrl.dispose();
    _replyToEmailCtrl.dispose();
    _smsSenderCtrl.dispose();
    _testEmailCtrl.dispose();
    _testSmsPhoneCtrl.dispose();
    _testSmsMsgCtrl.dispose();
    super.dispose();
  }

  void _applyStatus(BrevoStatus st) {
    _status = st;
    _enabled = st.enabled;
    _transactionalEmailEnabled = st.transactionalEmailEnabled;
    _eventsEnabled = st.eventsEnabled;
    _crmSyncEnabled = st.crmSyncEnabled;
    _smsEnabled = st.smsEnabled;
    _senderNameCtrl.text = st.senderName;
    _senderEmailCtrl.text = st.senderEmail;
    _replyToEmailCtrl.text = st.replyToEmail;
    _smsSenderCtrl.text = st.smsSender;
  }

  void _toast(String msg, {bool isError = false, bool isWarning = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: isError
              ? Colors.redAccent
              : (isWarning ? Colors.orangeAccent : AppTheme.emeraldGreen),
          duration: const Duration(seconds: 5),
        ),
      );
  }

  String _formatIsoLocal(String iso) {
    if (iso.trim().isEmpty) return 'Jamais';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return iso;
    return DateFormat('dd/MM/yyyy à HH:mm').format(dt.toLocal());
  }

  Future<void> _loadStatus() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final st = await BrevoService.getStatus();
      if (!mounted) return;
      setState(() {
        _applyStatus(st);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _saveApiKey() async {
    final key = _apiKeyCtrl.text.trim();
    if (key.isEmpty) {
      _toast('Veuillez coller une clé API Brevo (xkeysib-...).', isWarning: true);
      return;
    }
    setState(() => _savingKey = true);
    try {
      final st = await BrevoService.saveConfig(
        apiKey: key,
        enabled: true,
        transactionalEmailEnabled: _transactionalEmailEnabled,
        eventsEnabled: _eventsEnabled,
        crmSyncEnabled: _crmSyncEnabled,
        smsEnabled: _smsEnabled,
        senderName: _senderNameCtrl.text,
        senderEmail: _senderEmailCtrl.text,
        replyToEmail: _replyToEmailCtrl.text,
        smsSender: _smsSenderCtrl.text,
      );
      if (!mounted) return;
      _apiKeyCtrl.clear();
      setState(() => _applyStatus(st));
      _toast(
        st.accountConnected
            ? 'Clé API Brevo validée et enregistrée côté serveur (${st.account?.email ?? ''}).'
            : 'Clé API enregistrée.',
      );
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _savingKey = false);
    }
  }

  Future<void> _confirmClearApiKey() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.lighterDarkBackground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Supprimer la clé API Brevo ?',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: const Text(
          'La clé API sera effacée du serveur OVH. Les e-mails transactionnels basculeront automatiquement sur le relais OVH par défaut.',
          style: TextStyle(color: Colors.white70, fontSize: 13.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annuler', style: TextStyle(color: Colors.white60)),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.delete_outline, size: 17),
            label: const Text('Supprimer'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _clearingKey = true);
    try {
      final st = await BrevoService.clearApiKey();
      if (!mounted) return;
      setState(() => _applyStatus(st));
      _toast('Clé API Brevo supprimée. Mode OVH par défaut réactivé.', isWarning: true);
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _clearingKey = false);
    }
  }

  Future<void> _saveSettings() async {
    setState(() => _savingSettings = true);
    try {
      final st = await BrevoService.saveConfig(
        enabled: _enabled,
        transactionalEmailEnabled: _transactionalEmailEnabled,
        eventsEnabled: _eventsEnabled,
        crmSyncEnabled: _crmSyncEnabled,
        smsEnabled: _smsEnabled,
        senderName: _senderNameCtrl.text,
        senderEmail: _senderEmailCtrl.text,
        replyToEmail: _replyToEmailCtrl.text,
        smsSender: _smsSenderCtrl.text,
      );
      if (!mounted) return;
      setState(() => _applyStatus(st));
      _toast('Paramètres Brevo enregistrés et synchronisés.');
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _savingSettings = false);
    }
  }

  Future<void> _syncContacts(String segment) async {
    if (_status?.hasApiKey != true) {
      _toast('Configurez d’abord une clé API Brevo valide.', isWarning: true);
      return;
    }
    setState(() => _syncingSegment = segment);
    try {
      final res = await BrevoService.syncContacts(segment: segment);
      if (!mounted) return;
      setState(() {
        final cur = _status;
        if (cur != null) {
          _status = BrevoStatus(
            hasApiKey: cur.hasApiKey,
            maskedApiKey: cur.maskedApiKey,
            enabled: cur.enabled,
            transactionalEmailEnabled: cur.transactionalEmailEnabled,
            eventsEnabled: cur.eventsEnabled,
            crmSyncEnabled: cur.crmSyncEnabled,
            smsEnabled: cur.smsEnabled,
            senderName: cur.senderName,
            senderEmail: cur.senderEmail,
            replyToEmail: cur.replyToEmail,
            smsSender: cur.smsSender,
            accountConnected: cur.accountConnected,
            account: cur.account,
            accountError: cur.accountError,
            listStats: res.listStats,
            lastSyncAt: res.lastSyncAt,
            lastSyncSummary: res.summary,
            updatedAt: cur.updatedAt,
          );
        }
      });
      final s = res.summary;
      _toast(
        'Synchro CRM terminée : ${s.syncedCount}/${s.totalTargeted} contact(s) synchronisé(s)'
        '${s.retriedWithoutSms > 0 ? ' • ${s.retriedWithoutSms} sans SMS (doublon tél.)' : ''}'
        '${s.failedCount > 0 ? ' • ${s.failedCount} échec(s)' : ''}',
        isWarning: s.failedCount > 0,
      );
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _syncingSegment = null);
    }
  }

  Future<void> _sendTestEmail() async {
    final to = _testEmailCtrl.text.trim();
    if (to.isEmpty || !to.contains('@')) {
      _toast('Saisissez une adresse e-mail de destination valide.', isWarning: true);
      return;
    }
    setState(() => _sendingTestEmail = true);
    try {
      final msgId = await BrevoService.sendTestEmail(to);
      _toast(
        'E-mail de test envoyé via Brevo à $to'
        '${msgId.isNotEmpty ? ' (ID: $msgId)' : ''}.',
      );
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _sendingTestEmail = false);
    }
  }

  Future<void> _sendTestSms() async {
    final phone = _testSmsPhoneCtrl.text.trim();
    final msg = _testSmsMsgCtrl.text.trim();
    if (phone.isEmpty || msg.isEmpty) {
      _toast('Renseignez un numéro de téléphone et un message SMS.', isWarning: true);
      return;
    }
    setState(() => _sendingSms = true);
    try {
      final res = await BrevoService.sendSms(
        toPhone: phone,
        message: msg,
        tag: 'openfood_admin_test',
        forceTest: true,
      );
      if (res.success) {
        _toast(
          'SMS envoyé via Brevo'
          '${res.remainingCredits != null ? ' (crédits restants : ${res.remainingCredits!.toStringAsFixed(0)})' : ''}.',
        );
      } else {
        _toast(res.error ?? 'Échec envoi SMS Brevo.', isError: true);
      }
    } finally {
      if (mounted) setState(() => _sendingSms = false);
    }
  }

  Future<void> _runWeeklyRestos() async {
    setState(() => _runningWeeklyRestos = true);
    try {
      final res = await BrevoService.runWeeklyRestaurantInvoices();
      final sent = (res['sentCount'] as num?)?.toInt() ?? 0;
      final skipped = (res['skippedCount'] as num?)?.toInt() ?? 0;
      final failed = (res['failedCount'] as num?)?.toInt() ?? 0;
      final wk = res['weekKey']?.toString() ?? '';
      _toast(
        'Factures hebdo Restaurants ($wk) : $sent envoyée(s), $skipped ignorée(s)'
        '${failed > 0 ? ', $failed échec(s)' : ''}.',
        isWarning: failed > 0,
      );
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _runningWeeklyRestos = false);
    }
  }

  Future<void> _runWeeklyDrivers() async {
    setState(() => _runningWeeklyDrivers = true);
    try {
      final res = await BrevoService.runWeeklyDriverRecaps();
      final sent = (res['sentCount'] as num?)?.toInt() ?? 0;
      final skipped = (res['skippedCount'] as num?)?.toInt() ?? 0;
      final failed = (res['failedCount'] as num?)?.toInt() ?? 0;
      final wk = res['weekKey']?.toString() ?? '';
      _toast(
        'Récaps & badges Livreurs ($wk) : $sent envoyé(s), $skipped ignoré(s)'
        '${failed > 0 ? ', $failed échec(s)' : ''}.',
        isWarning: failed > 0,
      );
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _runningWeeklyDrivers = false);
    }
  }

  InputDecoration _inputDeco(String label, {String? hint, Widget? suffixIcon}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: const TextStyle(color: Colors.white70, fontSize: 13),
      hintStyle: const TextStyle(color: Colors.white30, fontSize: 12.5),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: Colors.black.withValues(alpha: 0.25),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppTheme.emeraldGreen),
      ),
      isDense: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 760;

        return SingleChildScrollView(
          padding: EdgeInsets.all(isMobile ? 12 : 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Wrap(
                spacing: 12,
                runSpacing: 12,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Brevo — E-mails, CRM & SMS',
                        style: TextStyle(
                          fontSize: isMobile ? 22 : 30,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Connectez votre compte Brevo pour fiabiliser les e-mails, synchroniser vos contacts et envoyer des SMS.',
                        style: TextStyle(color: Colors.white60, fontSize: 13),
                      ),
                    ],
                  ),
                  ElevatedButton.icon(
                    onPressed: _loading ? null : _loadStatus,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Actualiser'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.1),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: CircularProgressIndicator(color: AppTheme.emeraldGreen)),
                )
              else if (_error != null)
                GlassContainer(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.error_outline, color: Colors.orangeAccent),
                          SizedBox(width: 8),
                          Text(
                            'Impossible de contacter l’API Brevo OpenFood',
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(_error!, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                      const SizedBox(height: 12),
                      const Text(
                        'Vérifiez que brevo_admin.php et _brevo_helpers.php ont bien été déployés sur OVH (/www/api/).',
                        style: TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                      const SizedBox(height: 14),
                      ElevatedButton.icon(
                        onPressed: _loadStatus,
                        icon: const Icon(Icons.refresh, size: 17),
                        label: const Text('Réessayer'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.emeraldGreen,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ],
                  ),
                )
              else ...[
                _buildStatusBanner(),
                const SizedBox(height: 16),
                _buildApiKeyCard(),
                const SizedBox(height: 16),
                _buildSettingsCard(isMobile),
                const SizedBox(height: 16),
                _buildCrmSyncCard(isMobile),
                const SizedBox(height: 16),
                _buildTestCenterCard(isMobile),
                const SizedBox(height: 16),
                _buildAutomationsCard(isMobile),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildStatusBanner() {
    final st = _status!;
    final connected = st.accountConnected;
    final hasKey = st.hasApiKey;
    final badgeColor = connected
        ? AppTheme.emeraldGreen
        : (hasKey ? Colors.orangeAccent : Colors.blueGrey);
    final statusTitle = connected
        ? 'Connecté à Brevo'
        : (hasKey
            ? 'Clé enregistrée mais connexion refusée'
            : 'Mode OVH par défaut (clé Brevo non renseignée)');

    final acct = st.account;

    return GlassContainer(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.18),
                      shape: BoxShape.circle,
                      border: Border.all(color: badgeColor.withValues(alpha: 0.6)),
                    ),
                    child: Icon(
                      connected ? Icons.verified_outlined : Icons.info_outline,
                      color: badgeColor,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          statusTitle,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15.5),
                        ),
                        if (connected && acct != null)
                          Text(
                            '${acct.companyName.isNotEmpty ? '${acct.companyName} • ' : ''}${acct.email}',
                            style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                          )
                        else if (st.accountError != null && st.accountError!.isNotEmpty)
                          Text(
                            st.accountError!,
                            style: const TextStyle(color: Colors.orangeAccent, fontSize: 12),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if (connected && acct != null)
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _creditChip(
                      icon: Icons.email_outlined,
                      label: 'Crédits E-mail',
                      value: acct.emailCredits != null ? '${acct.emailCredits}' : 'Selon forfait',
                      color: AppTheme.emeraldGreen,
                    ),
                    _creditChip(
                      icon: Icons.sms_outlined,
                      label: 'Crédits SMS',
                      value: acct.smsCredits != null ? '${acct.smsCredits}' : '0 / N/A',
                      color: Colors.lightBlueAccent,
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _quickLinkChip('Clés API Brevo', 'https://app.brevo.com/settings/keys/api', Icons.vpn_key_outlined),
              _quickLinkChip('Expéditeurs & Domaines', 'https://app.brevo.com/senders', Icons.domain_verification_outlined),
              _quickLinkChip('Listes Contacts', 'https://app.brevo.com/contact/list', Icons.groups_outlined),
              _quickLinkChip('Campagnes E-mail', 'https://app.brevo.com/camp/lists/email', Icons.campaign_outlined),
            ],
          ),
        ],
      ),
    );
  }

  Widget _creditChip({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 16),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(color: Colors.white60, fontSize: 10.5)),
              Text(value, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 13.5)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _quickLinkChip(String label, String url, IconData icon) {
    return ActionChip(
      avatar: Icon(icon, size: 15, color: AppTheme.emeraldGreen),
      label: Text(label, style: const TextStyle(color: Colors.white, fontSize: 12)),
      backgroundColor: Colors.white.withValues(alpha: 0.06),
      side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
      onPressed: () => openExternalWebUrl(url),
    );
  }

  Widget _buildApiKeyCard() {
    final st = _status!;
    return GlassContainer(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.vpn_key_outlined, color: AppTheme.emeraldGreen, size: 20),
              SizedBox(width: 8),
              Text(
                '1. Clé API Brevo v3',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Stockage sécurisé : la clé est enregistrée uniquement côté serveur OVH (_brevo_secret.json bloqué par .htaccess). Elle n’est jamais écrite dans Firestore ni renvoyée en clair au navigateur.',
            style: TextStyle(color: Colors.white60, fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          if (st.hasApiKey)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: AppTheme.emeraldGreen.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppTheme.emeraldGreen.withValues(alpha: 0.3)),
              ),
              child: Text(
                'Clé actuellement enregistrée : ${st.maskedApiKey}',
                style: const TextStyle(color: AppTheme.emeraldGreen, fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          TextField(
            controller: _apiKeyCtrl,
            obscureText: _obscureKey,
            style: const TextStyle(color: Colors.white, fontSize: 13.5),
            decoration: _inputDeco(
              st.hasApiKey ? 'Remplacer la clé API Brevo' : 'Clé API Brevo (xkeysib-...)',
              hint: 'xkeysib-xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx',
              suffixIcon: IconButton(
                icon: Icon(
                  _obscureKey ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                  color: Colors.white60,
                  size: 19,
                ),
                onPressed: () => setState(() => _obscureKey = !_obscureKey),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ElevatedButton.icon(
                onPressed: _savingKey ? null : _saveApiKey,
                icon: _savingKey
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.verified_user_outlined, size: 18),
                label: Text(_savingKey ? 'Vérification...' : 'Enregistrer & Vérifier la clé'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.emeraldGreen,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              if (st.hasApiKey)
                OutlinedButton.icon(
                  onPressed: _clearingKey ? null : _confirmClearApiKey,
                  icon: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
                  label: const Text('Supprimer la clé', style: TextStyle(color: Colors.redAccent)),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Colors.redAccent),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsCard(bool isMobile) {
    return GlassContainer(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.tune_outlined, color: AppTheme.emeraldGreen, size: 20),
              SizedBox(width: 8),
              Text(
                '2. Expéditeurs & Modules actifs',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: isMobile ? double.infinity : 260,
                child: TextField(
                  controller: _senderNameCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13.5),
                  decoration: _inputDeco('Nom expéditeur e-mail', hint: 'OpenFood'),
                ),
              ),
              SizedBox(
                width: isMobile ? double.infinity : 260,
                child: TextField(
                  controller: _senderEmailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  style: const TextStyle(color: Colors.white, fontSize: 13.5),
                  decoration: _inputDeco('E-mail expéditeur (vérifié Brevo)', hint: 'noreply@openfood.fr'),
                ),
              ),
              SizedBox(
                width: isMobile ? double.infinity : 260,
                child: TextField(
                  controller: _replyToEmailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  style: const TextStyle(color: Colors.white, fontSize: 13.5),
                  decoration: _inputDeco('E-mail de réponse (Reply-To)', hint: 'contact@openfood.fr'),
                ),
              ),
              SizedBox(
                width: isMobile ? double.infinity : 220,
                child: TextField(
                  controller: _smsSenderCtrl,
                  maxLength: 11,
                  style: const TextStyle(color: Colors.white, fontSize: 13.5),
                  decoration: _inputDeco('Expéditeur SMS (max 11 car.)', hint: 'OpenFood').copyWith(counterText: ''),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Activer l’intégration Brevo', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
            subtitle: const Text('Interrupteur global : désactivé = repli intégral sur OVH.', style: TextStyle(color: Colors.white60, fontSize: 12)),
            value: _enabled,
            activeThumbColor: AppTheme.emeraldGreen,
            onChanged: (v) => setState(() => _enabled = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('E-mails transactionnels (commandes, factures, Stripe Connect, rapport J+5)', style: TextStyle(color: Colors.white, fontSize: 13.5)),
            subtitle: const Text('Bascule automatiquement sur @mail() OVH en cas de panne ou quota Brevo.', style: TextStyle(color: Colors.white60, fontSize: 12)),
            value: _transactionalEmailEnabled,
            activeThumbColor: AppTheme.emeraldGreen,
            onChanged: _enabled ? (v) => setState(() => _transactionalEmailEnabled = v) : null,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Événements comportementaux temps réel (/v3/events)', style: TextStyle(color: Colors.white, fontSize: 13.5)),
            subtitle: const Text('Envoie order_placed, order_completed, order_cancelled, promo_used, review_submitted et app_opened en direct (+ retry auto).', style: TextStyle(color: Colors.white60, fontSize: 12)),
            value: _eventsEnabled,
            activeThumbColor: AppTheme.emeraldGreen,
            onChanged: _enabled ? (v) => setState(() => _eventsEnabled = v) : null,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Synchronisation CRM Contacts & Listes', style: TextStyle(color: Colors.white, fontSize: 13.5)),
            subtitle: const Text('Met à jour automatiquement vos listes Clients, Restaurants et Livreurs (+ suppression RGPD).', style: TextStyle(color: Colors.white60, fontSize: 12)),
            value: _crmSyncEnabled,
            activeThumbColor: AppTheme.emeraldGreen,
            onChanged: _enabled ? (v) => setState(() => _crmSyncEnabled = v) : null,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('SMS transactionnels Brevo', style: TextStyle(color: Colors.white, fontSize: 13.5)),
            subtitle: const Text('Active le bouton « Envoyer via Brevo » dans le Suivi Livreurs et le centre de test ci-dessous.', style: TextStyle(color: Colors.white60, fontSize: 12)),
            value: _smsEnabled,
            activeThumbColor: AppTheme.emeraldGreen,
            onChanged: _enabled ? (v) => setState(() => _smsEnabled = v) : null,
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            onPressed: _savingSettings ? null : _saveSettings,
            icon: _savingSettings
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.save_outlined, size: 18),
            label: Text(_savingSettings ? 'Enregistrement...' : 'Enregistrer les paramètres'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.emeraldGreen,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCrmSyncCard(bool isMobile) {
    final st = _status!;
    final isSyncing = _syncingSegment != null;
    final lastSummary = st.lastSyncSummary;

    Widget statTile(String segKey, String title, IconData icon, Color color) {
      final info = st.listStats[segKey];
      final countText = info?.totalSubscribers != null ? '${info!.totalSubscribers}' : '—';
      final idText = info?.id != null ? 'Liste #${info!.id}' : 'Non créée';
      return Expanded(
        flex: isMobile ? 0 : 1,
        child: Container(
          width: isMobile ? double.infinity : null,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withValues(alpha: 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: color, size: 19),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(countText, style: TextStyle(color: color, fontSize: 26, fontWeight: FontWeight.bold)),
              const SizedBox(height: 2),
              Text(idText, style: const TextStyle(color: Colors.white54, fontSize: 11.5)),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: (!st.hasApiKey || isSyncing) ? null : () => _syncContacts(segKey),
                icon: _syncingSegment == segKey
                    ? SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: color))
                    : Icon(Icons.sync, size: 15, color: color),
                label: Text('Sync', style: TextStyle(color: color, fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: color.withValues(alpha: 0.5)),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  minimumSize: Size.zero,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return GlassContainer(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.groups_outlined, color: AppTheme.emeraldGreen, size: 20),
                  SizedBox(width: 8),
                  Text(
                    '3. Synchronisation CRM Contacts & Listes',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ],
              ),
              ElevatedButton.icon(
                onPressed: (!st.hasApiKey || isSyncing) ? null : () => _syncContacts('all'),
                icon: _syncingSegment == 'all'
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.sync_rounded, size: 18),
                label: Text(_syncingSegment == 'all' ? 'Synchronisation...' : 'Synchroniser tout l’écosystème'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.emeraldGreen,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Dernière synchronisation : ${_formatIsoLocal(st.lastSyncAt)}'
            '${lastSummary != null ? ' • ${lastSummary.syncedCount}/${lastSummary.totalTargeted} réussis' : ''}'
            '${lastSummary != null && lastSummary.failedCount > 0 ? ' (${lastSummary.failedCount} échec(s))' : ''}',
            style: const TextStyle(color: Colors.white60, fontSize: 12.5),
          ),
          const SizedBox(height: 14),
          if (isMobile)
            Column(
              children: [
                statTile('customers', 'OpenFood — Clients', Icons.people_outline, AppTheme.emeraldGreen),
                const SizedBox(height: 10),
                statTile('restaurants', 'OpenFood — Restaurants', Icons.storefront_outlined, Colors.orangeAccent),
                const SizedBox(height: 10),
                statTile('drivers', 'OpenFood — Livreurs', Icons.delivery_dining, Colors.lightBlueAccent),
              ],
            )
          else
            Row(
              children: [
                statTile('customers', 'OpenFood — Clients', Icons.people_outline, AppTheme.emeraldGreen),
                const SizedBox(width: 12),
                statTile('restaurants', 'OpenFood — Restaurants', Icons.storefront_outlined, Colors.orangeAccent),
                const SizedBox(width: 12),
                statTile('drivers', 'OpenFood — Livreurs', Icons.delivery_dining, Colors.lightBlueAccent),
              ],
            ),
          if (lastSummary != null && lastSummary.errors.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.orangeAccent.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.35)),
              ),
              child: Text(
                'Détails erreurs (extrait) :\n${lastSummary.errors.take(5).join('\n')}',
                style: const TextStyle(color: Colors.orangeAccent, fontSize: 11.5),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: const [
              _AttrBadge('AGE dynamique'),
              _AttrBadge('DATE_OF_BIRTH'),
              _AttrBadge('FAVORITE_RESTAURANT'),
              _AttrBadge('TOTAL_ORDERS'),
              _AttrBadge('LIFETIME_VALUE'),
              _AttrBadge('CA_SEMAINE'),
              _AttrBadge('COMMISSION'),
              _AttrBadge('VIREMENT_NET'),
              _AttrBadge('TICKET_MOYEN_30J'),
              _AttrBadge('WEEKLY_DELIVERIES'),
              _AttrBadge('GAINS_SEMAINE'),
              _AttrBadge('BADGE_CURRENT'),
              _AttrBadge('LOYALTY_POINTS'),
              _AttrBadge('AVG_RATING'),
              _AttrBadge('TAUX_PONCTUALITE'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTestCenterCard(bool isMobile) {
    final smsLen = _testSmsMsgCtrl.text.length;
    final smsSegments = smsLen == 0 ? 0 : (smsLen / 160).ceil();

    final emailBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(Icons.mark_email_read_outlined, color: AppTheme.emeraldGreen, size: 18),
            SizedBox(width: 8),
            Text('E-mail de test Brevo', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14)),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _testEmailCtrl,
          keyboardType: TextInputType.emailAddress,
          style: const TextStyle(color: Colors.white, fontSize: 13.5),
          decoration: _inputDeco('Destinataire', hint: 'votre-email@domaine.fr'),
        ),
        const SizedBox(height: 10),
        ElevatedButton.icon(
          onPressed: _sendingTestEmail ? null : _sendTestEmail,
          icon: _sendingTestEmail
              ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.send_outlined, size: 17),
          label: Text(_sendingTestEmail ? 'Envoi...' : 'Envoyer un e-mail de test'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.emeraldGreen,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      ],
    );

    final smsBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(Icons.sms_outlined, color: Colors.lightBlueAccent, size: 18),
            SizedBox(width: 8),
            Text('SMS Brevo (test ou envoi rapide)', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14)),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _testSmsPhoneCtrl,
          keyboardType: TextInputType.phone,
          style: const TextStyle(color: Colors.white, fontSize: 13.5),
          decoration: _inputDeco('Téléphone (DROM-COM / France)', hint: '0696123456 ou +596696123456'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _testSmsMsgCtrl,
          maxLines: 3,
          maxLength: 640,
          onChanged: (_) => setState(() {}),
          style: const TextStyle(color: Colors.white, fontSize: 13),
          decoration: _inputDeco('Message SMS').copyWith(
            counterText: '$smsLen car. • ~$smsSegments SMS',
            counterStyle: const TextStyle(color: Colors.white54, fontSize: 11),
          ),
        ),
        const SizedBox(height: 8),
        ElevatedButton.icon(
          onPressed: _sendingSms ? null : _sendTestSms,
          icon: _sendingSms
              ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
              : const Icon(Icons.sms, size: 17),
          label: Text(_sendingSms ? 'Envoi...' : 'Envoyer le SMS via Brevo'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.lightBlueAccent,
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      ],
    );

    return GlassContainer(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.science_outlined, color: AppTheme.emeraldGreen, size: 20),
              SizedBox(width: 8),
              Text(
                '4. Centre de Test & SMS Direct',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (isMobile)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                emailBlock,
                const Divider(color: Colors.white12, height: 28),
                smsBlock,
              ],
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: emailBlock),
                const SizedBox(width: 24),
                Expanded(child: smsBlock),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildAutomationsCard(bool isMobile) {
    Widget cronRow(String label, String schedule, String path) {
      return Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.22),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: Row(
          children: [
            const Icon(Icons.schedule, color: AppTheme.emeraldGreen, size: 17),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$label ($schedule)', style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600)),
                  Text(path, style: const TextStyle(color: Colors.white60, fontSize: 11.5, fontFamily: 'monospace')),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.copy, color: Colors.white60, size: 17),
              tooltip: 'Copier le chemin Cron OVH',
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: path));
                _toast('Chemin copié : $path');
              },
            ),
          ],
        ),
      );
    }

    return GlassContainer(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.auto_mode_outlined, color: AppTheme.emeraldGreen, size: 20),
              SizedBox(width: 8),
              Text(
                '5. Automatisations Planifiées (Crons OVH & Rapports Hebdo)',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Déclenchements automatiques à configurer dans l’espace client OVH (Hébergement → Tâches Cron). Les journaux d’exécution sont enregistrés dans Firestore (brevo_job_logs) avec alerte e-mail si taux d’échec > 5 %.',
            style: TextStyle(color: Colors.white60, fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          cronRow('Synchro nocturne CRM & âge dynamique', 'Chaque nuit à 02h00', 'www/api/cron_brevo_daily_sync.php'),
          cronRow('Factures hebdo Restaurants (PDF) + Récaps Livreurs', 'Chaque lundi à 08h00', 'www/api/cron_brevo_weekly_reports.php'),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ElevatedButton.icon(
                onPressed: _runningWeeklyRestos ? null : _runWeeklyRestos,
                icon: _runningWeeklyRestos
                    ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.picture_as_pdf_outlined, size: 17),
                label: Text(_runningWeeklyRestos ? 'Envoi...' : 'Envoyer factures hebdo Restaurants (PDF + Push)'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orangeAccent,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              ElevatedButton.icon(
                onPressed: _runningWeeklyDrivers ? null : _runWeeklyDrivers,
                icon: _runningWeeklyDrivers
                    ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.workspace_premium_outlined, size: 17),
                label: Text(_runningWeeklyDrivers ? 'Envoi...' : 'Envoyer récaps & badges Livreurs (Email + Push)'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.lightBlueAccent,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AttrBadge extends StatelessWidget {
  final String label;
  const _AttrBadge(this.label);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.emeraldGreen.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppTheme.emeraldGreen.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: const TextStyle(color: AppTheme.emeraldGreen, fontSize: 10.5, fontWeight: FontWeight.w600),
      ),
    );
  }
}
