// ═══════════════════════════════════════════════════════════════════
// Appels serveur du module « mission » (/api/mission-agent/…)
// ═══════════════════════════════════════════════════════════════════
//
// Le serveur lit l'identité et le rôle dans le jeton : l'application n'envoie jamais
// son rôle. Les erreurs arrivent sous la forme {"error": "message en français"} et
// sont relevées telles quelles dans MissionApiException (prêtes à afficher).

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/constants/api_constants.dart';
import '../../../core/services/auth_storage.dart';
import 'mission_modeles.dart';

class MissionApiException implements Exception {
  final String message;
  final int? statut;
  const MissionApiException(this.message, {this.statut});

  @override
  String toString() => message;
}

class MissionAgentApi {
  MissionAgentApi._();

  static String get _racine => '${ApiConstants.baseUrl}/mission-agent';
  static const Duration _delai = Duration(seconds: 20);

  static Future<dynamic> _requete(
    String methode,
    String chemin, {
    Map<String, String>? parametres,
    Object? corps,
    String? racine,
  }) async {
    final token = await AuthStorage.getToken();
    var uri = Uri.parse('${racine ?? _racine}$chemin');
    if (parametres != null && parametres.isNotEmpty) {
      uri = uri.replace(queryParameters: parametres);
    }
    final entetes = <String, String>{
      'Accept': 'application/json',
      'Authorization': 'Bearer ${token ?? ''}',
      if (corps != null) 'Content-Type': 'application/json',
    };
    final contenu = corps == null ? null : jsonEncode(corps);

    http.Response reponse;
    try {
      switch (methode) {
        case 'GET':
          reponse = await http.get(uri, headers: entetes).timeout(_delai);
          break;
        case 'POST':
          reponse = await http
              .post(uri, headers: entetes, body: contenu)
              .timeout(_delai);
          break;
        default:
          reponse = await http
              .put(uri, headers: entetes, body: contenu)
              .timeout(_delai);
      }
    } on TimeoutException {
      throw const MissionApiException(
          'Le serveur ne répond pas. Réessayez dans un instant.');
    } catch (_) {
      throw const MissionApiException(
          'Connexion impossible. Vérifiez votre réseau.');
    }

    dynamic decode;
    if (reponse.bodyBytes.isNotEmpty) {
      try {
        decode = jsonDecode(utf8.decode(reponse.bodyBytes));
      } catch (_) {
        decode = null;
      }
    }

    final statut = reponse.statusCode;
    if (statut >= 200 && statut < 300) return decode;

    String? message;
    if (decode is Map && statut < 500) {
      final brut = decode['error'] ?? decode['message'];
      if (brut != null && brut.toString().trim().isNotEmpty) {
        message = brut.toString().trim();
      }
    }
    if (message == null || message == 'Bad Request') {
      switch (statut) {
        case 400:
          message = 'Demande invalide.';
          break;
        case 401:
          message = 'Session expirée : reconnectez-vous.';
          break;
        case 403:
          message = 'Accès refusé.';
          break;
        case 404:
          message = 'Élément introuvable.';
          break;
        default:
          message = 'Erreur du serveur ($statut). Réessayez dans un instant.';
      }
    }
    throw MissionApiException(message, statut: statut);
  }

  static MissionAgent _mission(dynamic json) {
    if (json is Map) {
      return MissionAgent.depuisJson(Map<String, dynamic>.from(json));
    }
    throw const MissionApiException('Réponse du serveur illisible.');
  }

  static List<MissionAgent> _missions(dynamic json) {
    if (json is! List) return const [];
    final liste = <MissionAgent>[];
    for (final e in json) {
      if (e is Map) {
        liste.add(MissionAgent.depuisJson(Map<String, dynamic>.from(e)));
      }
    }
    return liste;
  }

  // ═══ Lectures ═══

  /// Toutes les missions d'un agent, les plus récentes d'abord.
  static Future<List<MissionAgent>> missionsDeLAgent(int agentId) async =>
      _missions(await _requete('GET', '/agent/$agentId'));

  static Future<MissionAgent> mission(int affectationId) async =>
      _mission(await _requete('GET', '/$affectationId'));

  /// Les missions d'une commande (visibles du client, du prestataire et des agents concernés).
  static Future<List<MissionAgent>> missionsDeLaCommande(
          int commandeId) async =>
      _missions(await _requete('GET', '/commande/$commandeId'));

  // ═══ L'agent répond, avance, signale ═══

  static Future<MissionAgent> repondre(int affectationId,
          {required bool accepter}) async =>
      _mission(await _requete('PUT', '/$affectationId/reponse',
          parametres: {'decision': accepter ? 'CONFIRMER' : 'REFUSER'}));

  static Future<MissionAgent> validerEtape(
          int affectationId, String codeEtape) async =>
      _mission(await _requete('PUT', '/$affectationId/etape',
          parametres: {'code': codeEtape}));

  static Future<MissionAgent> signalerIncident(int affectationId, String motif,
          {String? details}) async =>
      _mission(await _requete('POST', '/$affectationId/incident', parametres: {
        'motif': motif,
        if (details != null && details.trim().isNotEmpty)
          'details': details.trim(),
      }));

  // ═══ Le lieu du client ═══

  /// Le lieu enregistré pour la commande, ou null s'il n'y en a pas encore.
  static Future<LieuCommande?> lieu(int commandeId) async =>
      LieuCommande.depuisJson(await _requete('GET', '/commande/$commandeId/lieu'));

  /// Enregistre le lieu (remplacement complet). Latitude et longitude vont ensemble.
  static Future<void> enregistrerLieu(
    int commandeId, {
    String? adresse,
    double? latitude,
    double? longitude,
    String? repere,
  }) async {
    await _requete('PUT', '/commande/$commandeId/lieu', corps: {
      'adresse': adresse,
      'latitude': latitude,
      'longitude': longitude,
      'repere': repere,
    });
  }

  // ═══ Le prestataire confie une mission ═══

  static Future<List<TypeMissionPropose>> types(int commandeId) async {
    final json = await _requete('GET', '/commande/$commandeId/types');
    final liste = <TypeMissionPropose>[];
    if (json is List) {
      for (final e in json) {
        final t = TypeMissionPropose.depuisJson(e);
        if (t != null) liste.add(t);
      }
    }
    return liste;
  }

  static Future<MissionAgent> assigner(
          int commandeId, int agentId, String typeMission) async =>
      _mission(await _requete('POST', '/commande/$commandeId/assigner',
          parametres: {'agentId': '$agentId', 'typeMission': typeMission}));

  // ═══ Position et disponibilité de l'agent ═══

  /// Disponibilité enregistrée pour cet agent (endpoint existant GET /api/agent/{id}).
  /// Vrai par défaut : un agent nouvellement créé est disponible.
  static Future<bool> disponibilite(int agentId) async {
    final json = await _requete('GET', '/$agentId',
        racine: '${ApiConstants.baseUrl}/agent');
    if (json is Map) {
      final v = json['disponibilite'];
      if (v is bool) return v;
      if (v is String) return v.toLowerCase() == 'true';
    }
    return true;
  }

  static Future<void> envoyerPosition(
      int agentId, double latitude, double longitude) async {
    await _requete('PUT', '/agent/$agentId/position', parametres: {
      'latitude': latitude.toStringAsFixed(6),
      'longitude': longitude.toStringAsFixed(6),
    });
  }

  static Future<bool> changerDisponibilite(int agentId, bool disponible) async {
    final json = await _requete('PUT', '/agent/$agentId/disponibilite',
        parametres: {'disponible': disponible ? 'true' : 'false'});
    if (json is Map && json['disponible'] is bool) {
      return json['disponible'] as bool;
    }
    return disponible;
  }
}