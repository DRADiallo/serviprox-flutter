// ═══════════════════════════════════════════════════════════════════
// Appels serveur des fiches d'étape (/api/fiches/…)
// ═══════════════════════════════════════════════════════════════════
//
// Le serveur lit l'identité et le rôle dans le jeton : l'application n'envoie jamais son
// rôle. Les erreurs arrivent sous la forme {"error": "message en français"} et sont
// relevées telles quelles dans FicheApiException (prêtes à afficher). Un créneau déjà pris
// répond 409 avec "conflit": true : FicheApiException.conflit vaut alors true.

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/constants/api_constants.dart';
import '../../core/services/auth_storage.dart';
import 'fiche_modeles.dart';

class FicheApiException implements Exception {
  final String message;
  final int? statut;

  /// Le créneau choisi chevauche un rendez-vous déjà confirmé.
  final bool conflit;

  const FicheApiException(this.message, {this.statut, this.conflit = false});

  @override
  String toString() => message;
}

class FicheApi {
  FicheApi._();

  static String get _racine => '${ApiConstants.baseUrl}/fiches';
  static const Duration _delai = Duration(seconds: 20);

  static Future<dynamic> _requete(
    String methode,
    String chemin, {
    Map<String, String>? parametres,
    Object? corps,
  }) async {
    final token = await AuthStorage.getToken();
    var uri = Uri.parse('$_racine$chemin');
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
      throw const FicheApiException(
          'Le serveur ne répond pas. Réessayez dans un instant.');
    } catch (_) {
      throw const FicheApiException(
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
    var conflit = false;
    if (decode is Map && statut < 500) {
      final brut = decode['error'] ?? decode['message'];
      if (brut != null && brut.toString().trim().isNotEmpty) {
        message = brut.toString().trim();
      }
      conflit = statut == 409 && decode['conflit'] == true;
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
    throw FicheApiException(message, statut: statut, conflit: conflit);
  }

  static List<FicheEtape> _fiches(dynamic json) {
    if (json is! List) return const [];
    final liste = <FicheEtape>[];
    for (final e in json) {
      if (e is Map) {
        final f = FicheEtape.depuisJson(Map<String, dynamic>.from(e));
        if (f.code.isNotEmpty) liste.add(f);
      }
    }
    return liste;
  }

  // ═══ Lectures ═══

  /// Les fiches de la commande que la personne a le droit de voir, dans l'ordre du déroulement.
  static Future<List<FicheEtape>> deLaCommande(int commandeId) async =>
      _fiches(await _requete('GET', '/commande/$commandeId'));

  /// Peut-on quitter l'étape en cours ? (un conseil : l'application décide quoi en faire)
  static Future<FicheBlocage> blocage(int commandeId) async {
    final json = await _requete('GET', '/commande/$commandeId/blocage');
    if (json is Map) {
      return FicheBlocage.depuisJson(Map<String, dynamic>.from(json));
    }
    return FicheBlocage.aucun;
  }

  /// Les fiches que le client remplit en commandant chez ce prestataire (liste vide : aucune).
  static Future<List<FicheEtape>> deCreation(int prestataireId) async =>
      _fiches(await _requete('GET', '/prestataire/$prestataireId/creation'));

  /// L'agenda du prestataire : ses rendez-vous confirmés et les demandes des clients.
  static Future<List<RendezVousAgenda>> agenda(int prestataireId,
      {DateTime? du, DateTime? au}) async {
    final parametres = <String, String>{
      if (du != null) 'du': FicheFormat.iso(du),
      if (au != null) 'au': FicheFormat.iso(au),
    };
    final json = await _requete('GET', '/prestataire/$prestataireId/agenda',
        parametres: parametres);
    final r = <RendezVousAgenda>[];
    if (json is List) {
      for (final e in json) {
        if (e is Map) {
          final rv = RendezVousAgenda.depuisJson(Map<String, dynamic>.from(e));
          if (rv != null) r.add(rv);
        }
      }
    }
    return r;
  }

  // ═══ Écritures ═══

  /// Remplit ou corrige une fiche. [forcer] : garder un créneau qui en chevauche un autre.
  static Future<FicheEtape> enregistrer(
    int commandeId,
    String code,
    Map<String, dynamic> valeurs, {
    bool forcer = false,
  }) async {
    final json = await _requete(
      'PUT',
      '/commande/$commandeId/${Uri.encodeComponent(code)}',
      parametres: {'forcer': forcer ? 'true' : 'false'},
      corps: {'valeurs': valeurs},
    );
    if (json is Map) {
      return FicheEtape.depuisJson(Map<String, dynamic>.from(json));
    }
    throw const FicheApiException('Réponse du serveur illisible.');
  }

  /// Contrôle, AVANT de créer la commande, ce que le client a saisi dans les fiches de création.
  /// Lève FicheApiException (message prêt à afficher) si une saisie est refusée.
  static Future<void> verifierCreation(
      int prestataireId, Map<String, Map<String, dynamic>> fiches) async {
    await _requete('POST', '/prestataire/$prestataireId/creation/verifier',
        corps: {'fiches': fiches});
  }
}