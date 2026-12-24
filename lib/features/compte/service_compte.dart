// lib/features/compte/service_compte.dart
//
// MON COMPTE : les appels au serveur, pour TOUS les roles (client, prestataire, agent).
//
//   GET  /api/compte/moi             mes coordonnees
//   PUT  /api/compte/moi             modifier prenom, nom, telephone (le mot de passe est demande si le telephone change)
//   POST /api/compte/mot-de-passe    changer mon mot de passe
//
// Le compte concerne est toujours celui du jeton : aucune adresse ne contient d'identifiant.
// Apres une modification reussie, le prenom et le nom gardes sur le telephone sont mis a jour
// (en-tete du menu, accueil).
//
// Aucune regle metier propre a un service : un compte est un compte (Couche 1).

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:memoireserviprox/features/client/menu_client_outils.dart';

import '../../core/constants/api_constants.dart';
import '../../core/services/auth_storage.dart';

/// Les coordonnees d'un compte, telles que le serveur les renvoie.
class CompteInfo {
  final int id;
  final String prenom;
  final String nom;
  final String email;
  final String telephone;
  final String role;
  final String statut;
  final DateTime? dateCreation;

  const CompteInfo({
    required this.id,
    required this.prenom,
    required this.nom,
    required this.email,
    required this.telephone,
    required this.role,
    required this.statut,
    required this.dateCreation,
  });

  static CompteInfo? depuisJson(dynamic brut) {
    if (brut is! Map) {
      return null;
    }
    final m = Map<String, dynamic>.from(brut);
    String texte(dynamic valeur) => (valeur ?? '').toString().trim();
    return CompteInfo(
      id: OutilsMenuClient.entier(m['id']) ?? 0,
      prenom: texte(m['prenom']),
      nom: texte(m['nom']),
      email: texte(m['email']),
      telephone: texte(m['telephone']),
      role: texte(m['role']),
      statut: texte(m['statut']),
      dateCreation: OutilsMenuClient.lireDate(m['dateCreation']),
    );
  }
}

/// Le resultat d'un appel : reussi (avec le compte, s'il y en a un) ou refuse (avec le message a montrer).
class ResultatCompte {
  final bool ok;

  /// Code HTTP du serveur ; 0 quand le serveur n'a pas repondu (reseau coupe).
  final int code;

  /// Message a montrer (celui du serveur, ou un texte par defaut). Texte francais : cle du dictionnaire.
  final String message;
  final CompteInfo? compte;

  const ResultatCompte._(this.ok, this.code, this.message, this.compte);

  factory ResultatCompte.succes({CompteInfo? compte, String message = ''}) {
    return ResultatCompte._(true, 200, message, compte);
  }

  factory ResultatCompte.echec(int code, String message) {
    return ResultatCompte._(false, code, message, null);
  }

  factory ResultatCompte.session() {
    return ResultatCompte._(false, 401, 'Votre session a expiré. Reconnectez-vous.', null);
  }

  factory ResultatCompte.reseau() {
    return ResultatCompte._(
        false, 0, 'Connexion impossible. Vérifiez votre réseau puis réessayez.', null);
  }
}

class ServiceCompte {
  ServiceCompte._();

  static const Duration _delai = Duration(seconds: 20);

  static Uri _adresse(String chemin) => Uri.parse('${ApiConstants.baseUrl}/compte/$chemin');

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

  /// 401 = jeton refuse (session expiree). Les autres refus gardent leur code et leur message :
  /// un mot de passe faux renvoie 400, un numero deja pris 409, une route absente 403 ou 404.
  static ResultatCompte _refus(http.Response reponse, String parDefaut) {
    if (reponse.statusCode == 401) {
      return ResultatCompte.session();
    }
    return ResultatCompte.echec(reponse.statusCode, _message(reponse, parDefaut));
  }

  // -- Lire mes coordonnees -------------------------------------------
  static Future<ResultatCompte> lire() async {
    final session = await SessionMenuClient.lire();
    if (session == null) {
      return ResultatCompte.session();
    }
    try {
      final r = await http
          .get(_adresse('moi'), headers: session.entetes)
          .timeout(_delai);
      if (r.statusCode == 200) {
        final compte = CompteInfo.depuisJson(OutilsMenuClient.lireJson(r));
        if (compte != null) {
          return ResultatCompte.succes(compte: compte);
        }
      }
      return _refus(r, 'Impossible de charger votre compte (code ${r.statusCode}).');
    } catch (_) {
      return ResultatCompte.reseau();
    }
  }

  // -- Modifier prenom, nom, telephone --------------------------------
  /// Un champ null n'est pas envoye (le serveur le laisse inchange).
  /// [motDePasse] : le mot de passe actuel, obligatoire seulement si le telephone change.
  static Future<ResultatCompte> modifier({
    String? prenom,
    String? nom,
    String? telephone,
    String? motDePasse,
  }) async {
    final session = await SessionMenuClient.lire();
    if (session == null) {
      return ResultatCompte.session();
    }
    final corps = <String, String>{};
    if (prenom != null) {
      corps['prenom'] = prenom;
    }
    if (nom != null) {
      corps['nom'] = nom;
    }
    if (telephone != null) {
      corps['telephone'] = telephone;
    }
    if (motDePasse != null) {
      corps['motDePasse'] = motDePasse;
    }
    try {
      final r = await http
          .put(_adresse('moi'), headers: session.entetesJson, body: jsonEncode(corps))
          .timeout(_delai);
      if (r.statusCode == 200) {
        final compte = CompteInfo.depuisJson(OutilsMenuClient.lireJson(r));
        if (compte != null) {
          // Garde le nouveau nom sur le telephone : en-tete du menu et accueil.
          final role = await AuthStorage.getRole();
          final emailLocal = await AuthStorage.getEmail();
          await AuthStorage.saveUserData(
            token: session.token,
            userId: session.userId,
            nom: compte.nom,
            prenom: compte.prenom,
            email: compte.email.isNotEmpty ? compte.email : emailLocal,
            role: role,
          );
          return ResultatCompte.succes(compte: compte);
        }
      }
      return _refus(r, 'Enregistrement impossible (code ${r.statusCode}).');
    } catch (_) {
      return ResultatCompte.reseau();
    }
  }

  // -- Changer mon mot de passe ---------------------------------------
  static Future<ResultatCompte> changerMotDePasse({
    required String ancien,
    required String nouveau,
  }) async {
    final session = await SessionMenuClient.lire();
    if (session == null) {
      return ResultatCompte.session();
    }
    try {
      final r = await http
          .post(
            _adresse('mot-de-passe'),
            headers: session.entetesJson,
            body: jsonEncode({'ancienMotDePasse': ancien, 'nouveauMotDePasse': nouveau}),
          )
          .timeout(_delai);
      if (r.statusCode == 200) {
        return ResultatCompte.succes(message: 'Mot de passe modifié.');
      }
      return _refus(r, 'Modification impossible (code ${r.statusCode}).');
    } catch (_) {
      return ResultatCompte.reseau();
    }
  }
}