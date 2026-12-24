// lib/features/auth/service_reinitialisation.dart
//
// MOT DE PASSE OUBLIE : les deux appels au serveur, faits AVANT la connexion (donc sans jeton).
//
//   POST /api/auth/mot-de-passe-oublie          e-mail + telephone
//        -> un code a 6 chiffres est envoye par SMS au numero enregistre sur le compte
//   POST /api/auth/reinitialiser-mot-de-passe   e-mail + telephone + code + nouveau mot de passe
//        -> le nouveau mot de passe est enregistre
//
// Le serveur repond la meme chose que le compte existe ou non (aucune fuite d'information) :
// l'application ne peut pas le savoir et ne le dit pas.
// Le code est valable 10 minutes, 5 essais, une seule utilisation.
//
// Aucune regle metier propre a un service : un compte est un compte (Couche 1).

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:memoireserviprox/features/client/menu_client_outils.dart';

import '../../core/constants/api_constants.dart';

/// Le resultat d'un appel : reussi ou refuse (avec le message a montrer).
class ResultatReinitialisation {
  final bool ok;

  /// Code HTTP du serveur ; 0 quand le serveur n'a pas repondu (reseau coupe).
  final int code;

  /// Message a montrer. Texte francais : c'est la cle du dictionnaire central.
  final String message;

  const ResultatReinitialisation._(this.ok, this.code, this.message);

  factory ResultatReinitialisation.succes() {
    return const ResultatReinitialisation._(true, 200, '');
  }

  factory ResultatReinitialisation.echec(int code, String message) {
    return ResultatReinitialisation._(false, code, message);
  }

  factory ResultatReinitialisation.reseau() {
    return const ResultatReinitialisation._(
        false, 0, 'Connexion impossible. Vérifiez votre réseau puis réessayez.');
  }
}

class ServiceReinitialisation {
  ServiceReinitialisation._();

  static const Duration _delai = Duration(seconds: 20);

  static Uri _adresse(String chemin) => Uri.parse('${ApiConstants.baseUrl}/auth/$chemin');

  /// Message du serveur ({"message": "..."}), sinon le texte par defaut.
  /// Une erreur du serveur (500 et plus) garde le texte par defaut : son message est technique.
  static String _message(http.Response reponse, String parDefaut) {
    if (reponse.statusCode >= 500) {
      return parDefaut;
    }
    try {
      final brut = OutilsMenuClient.lireJson(reponse);
      if (brut is Map) {
        final texte = brut['message'];
        if (texte != null && texte.toString().trim().isNotEmpty) {
          return texte.toString();
        }
      }
    } catch (_) {
      // Corps vide ou pas du JSON : texte par defaut.
    }
    return parDefaut;
  }

  /// Un refus garde son code et son message. Une route absente (404 ou 405) veut dire que le serveur
  /// n'a pas encore ete reconstruit avec cette fonction.
  static ResultatReinitialisation _refus(http.Response reponse, String parDefaut) {
    if (reponse.statusCode == 404 || reponse.statusCode == 405) {
      return ResultatReinitialisation.echec(reponse.statusCode,
          "Service indisponible : le serveur n'est peut-être pas à jour.");
    }
    return ResultatReinitialisation.echec(reponse.statusCode, _message(reponse, parDefaut));
  }

  // -- Etape 1 : demander le code -------------------------------------
  /// [telephone] : le numero tel qu'il est saisi ; le serveur accepte "771110001", "+221 77 111 00 01"...
  /// Un succes ne veut PAS dire que le compte existe : seulement que la demande a une forme correcte.
  static Future<ResultatReinitialisation> demanderCode({
    required String email,
    required String telephone,
  }) async {
    try {
      final r = await http
          .post(
            _adresse('mot-de-passe-oublie'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'email': email, 'telephone': telephone}),
          )
          .timeout(_delai);
      if (r.statusCode == 200) {
        return ResultatReinitialisation.succes();
      }
      return _refus(r, 'Envoi impossible (code ${r.statusCode}).');
    } catch (_) {
      return ResultatReinitialisation.reseau();
    }
  }

  // -- Etape 2 : code + nouveau mot de passe --------------------------
  static Future<ResultatReinitialisation> reinitialiser({
    required String email,
    required String telephone,
    required String code,
    required String nouveauMotDePasse,
  }) async {
    try {
      final r = await http
          .post(
            _adresse('reinitialiser-mot-de-passe'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': email,
              'telephone': telephone,
              'code': code,
              'nouveauMotDePasse': nouveauMotDePasse,
            }),
          )
          .timeout(_delai);
      if (r.statusCode == 200) {
        return ResultatReinitialisation.succes();
      }
      return _refus(r, 'Modification impossible (code ${r.statusCode}).');
    } catch (_) {
      return ResultatReinitialisation.reseau();
    }
  }
}