// lib/features/client/menu_client_outils.dart
//
// MENU CLIENT : petits outils partages par les ecrans du menu
// (Notifications, Mon profil, Mes evaluations, Parametres).
//
//   SessionMenuClient : le jeton et le numero de l'utilisateur, lus une seule fois
//   OutilsMenuClient  : dates, montants, initiales, message d'erreur du serveur, message a l'ecran
//
// Aucune regle metier ici et aucun if(typeService) : ce sont des outils d'affichage.

import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:memoireserviprox/core/i18n/texte.dart';

import '../../core/constants/app_colors.dart';
import '../../core/services/auth_storage.dart';

/// La session ouverte : jeton + numero de l'utilisateur. Null si personne n'est connecte.
class SessionMenuClient {
  final String token;
  final int userId;

  const SessionMenuClient(this.token, this.userId);

  static Future<SessionMenuClient?> lire() async {
    final token = await AuthStorage.getToken();
    final userId = await AuthStorage.getUserId();
    if (token == null || token.isEmpty || userId == null) {
      return null;
    }
    return SessionMenuClient(token, userId);
  }

  /// En-tete d'une requete sans corps (GET, DELETE, PUT sans corps).
  Map<String, String> get entetes => {'Authorization': 'Bearer $token'};

  /// En-tete d'une requete qui envoie du JSON (POST, PUT avec corps).
  Map<String, String> get entetesJson => {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      };
}

class OutilsMenuClient {
  OutilsMenuClient._();

  // -- Lecture d'une reponse du serveur -------------------------------

  /// Corps JSON d'une reponse, decode en UTF-8 (les accents restent corrects).
  static dynamic lireJson(http.Response reponse) {
    return jsonDecode(utf8.decode(reponse.bodyBytes));
  }

  /// Message a montrer quand le serveur refuse : le champ "error" s'il y en a un, sinon le texte par defaut.
  /// Une erreur du serveur (code 500 et plus) garde toujours le texte par defaut : son message est technique.
  static String messageErreur(http.Response reponse, String parDefaut) {
    if (reponse.statusCode >= 500) {
      return parDefaut;
    }
    try {
      final brut = lireJson(reponse);
      if (brut is Map) {
        final texte = brut['error'] ?? brut['message'];
        if (texte != null && texte.toString().trim().isNotEmpty) {
          return texte.toString();
        }
      }
    } catch (_) {
      // Corps vide ou pas du JSON : on garde le texte par defaut.
    }
    return parDefaut;
  }

  static int? entier(dynamic valeur) {
    if (valeur is num) {
      return valeur.toInt();
    }
    if (valeur == null) {
      return null;
    }
    return int.tryParse(valeur.toString());
  }

  // -- Dates ----------------------------------------------------------

  /// Date envoyee par le serveur : texte ISO ("2026-12-21T16:48:12.123456789") ou liste [2026,12,21,16,48,12].
  static DateTime? lireDate(dynamic valeur) {
    if (valeur == null) {
      return null;
    }
    if (valeur is List && valeur.length >= 3) {
      final n = valeur.map((e) => e is num ? e.toInt() : 0).toList();
      int partie(int i) => i < n.length ? n[i] : 0;
      return DateTime(partie(0), partie(1), partie(2), partie(3), partie(4), partie(5));
    }
    var texte = valeur.toString().trim();
    if (texte.isEmpty) {
      return null;
    }
    // Java peut ecrire jusqu'a 9 chiffres apres la seconde ; Dart en accepte 6.
    texte = texte.replaceFirstMapped(RegExp(r'(\.\d{6})\d+'), (m) => m.group(1) ?? '');
    return DateTime.tryParse(texte);
  }

  static String deuxChiffres(int n) => n < 10 ? '0$n' : '$n';

  /// "Aujourd'hui", "Hier" ou "21/12/2026".
  static String libelleJour(DateTime date, DateTime maintenant) {
    final jour = DateTime.utc(date.year, date.month, date.day);
    final aujourdhui = DateTime.utc(maintenant.year, maintenant.month, maintenant.day);
    final ecart = aujourdhui.difference(jour).inDays;
    if (ecart == 0) {
      return "Aujourd'hui";
    }
    if (ecart == 1) {
      return 'Hier';
    }
    return dateCourte(date);
  }

  /// "21/12/2026"
  static String dateCourte(DateTime date) {
    return '${deuxChiffres(date.day)}/${deuxChiffres(date.month)}/${date.year}';
  }

  /// "16:48"
  static String heure(DateTime date) {
    return '${deuxChiffres(date.hour)}:${deuxChiffres(date.minute)}';
  }

  // -- Montants et noms -----------------------------------------------

  /// 12500 -> "12 500 FCFA"
  static String montant(num valeur) {
    final entierArrondi = valeur.round();
    final signe = entierArrondi < 0 ? '-' : '';
    final chiffres = entierArrondi.abs().toString();
    final tampon = StringBuffer();
    for (var i = 0; i < chiffres.length; i++) {
      if (i > 0 && (chiffres.length - i) % 3 == 0) {
        tampon.write(' ');
      }
      tampon.write(chiffres[i]);
    }
    return '$signe${tampon.toString()} FCFA';
  }

  /// ("Rokhya", "Diop") -> "RD"
  static String initiales(String prenom, String nom) {
    final p = prenom.trim().isNotEmpty ? prenom.trim()[0].toUpperCase() : '';
    final n = nom.trim().isNotEmpty ? nom.trim()[0].toUpperCase() : '';
    final texte = '$p$n';
    return texte.isEmpty ? '?' : texte;
  }

  // -- Message a l'ecran ----------------------------------------------

  /// Petit message en bas de l'ecran (vert = reussi, rouge = erreur).
  /// A appeler seulement si l'ecran est encore affiche (if (!mounted) return; avant).
  static void afficher(BuildContext context, String texte, {bool erreur = false}) {
    final messager = ScaffoldMessenger.maybeOf(context);
    if (messager == null) {
      return;
    }
    messager.hideCurrentSnackBar();
    messager.showSnackBar(
      SnackBar(
        content: Text(
          texte,
          style: GoogleFonts.poppins(fontSize: 12, color: Colors.white),
        ),
        backgroundColor: erreur ? AppColors.red : AppColors.green,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}