import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

class DeleteUserResult {
  final String uid;
  final bool authDeleted;
  final String authStatus;
  final bool firestoreDeleted;

  const DeleteUserResult({
    required this.uid,
    required this.authDeleted,
    required this.authStatus,
    required this.firestoreDeleted,
  });
}

/// Admin client for server-side user deletion across both Firebase Auth and Firestore.
class UserAdminService {
  static const String _deleteEndpoint = 'https://openfood.fr/api/delete_user_account.php';

  static Future<DeleteUserResult> deleteUserAccount({
    required String uid,
    String? email,
  }) async {
    final token = await FirebaseAuth.instance.currentUser?.getIdToken(true);
    if (token == null || token.isEmpty) {
      throw Exception('Session expirée. Veuillez vous reconnecter.');
    }

    final cleanEmail = email?.trim() ?? '';
    final response = await http.post(
      Uri.parse(_deleteEndpoint),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
        'X-Firebase-Token': token,
      },
      body: jsonEncode({
        'uid': uid.trim(),
        if (cleanEmail.isNotEmpty) 'email': cleanEmail,
      }),
    );

    Map<String, dynamic> decoded = {};
    try {
      final raw = jsonDecode(response.body);
      if (raw is Map<String, dynamic>) {
        decoded = raw;
      }
    } catch (_) {
      throw Exception('Réponse serveur invalide (HTTP ${response.statusCode}).');
    }

    if (response.statusCode != 200 || decoded['success'] != true) {
      final errMsg = decoded['error']?.toString() ?? 'Erreur suppression compte (HTTP ${response.statusCode}).';
      throw Exception(errMsg);
    }

    return DeleteUserResult(
      uid: decoded['uid']?.toString() ?? uid,
      authDeleted: decoded['authDeleted'] == true,
      authStatus: decoded['authStatus']?.toString() ?? 'deleted',
      firestoreDeleted: decoded['firestoreDeleted'] == true,
    );
  }
}
