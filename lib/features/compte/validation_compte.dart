// lib/features/compte/validation_compte.dart
//
// MON COMPTE : regles de saisie (prenom, nom, telephone, mot de passe).
// Fonctions pures, sans ecran : ce sont les memes regles que celles du serveur (RegleCompte.java).
//
// Chaque regle renvoie le message d'erreur (en francais : c'est la cle du dictionnaire central)
// ou null quand la saisie est valide. L'ecran traduit le message avec tr(context, message).
//
// Aucune regle metier propre a un service : un compte est un compte (Couche 1).

import 'dart:convert';

class ValidationCompte {
  ValidationCompte._();

  static const int nomMin = 2;
  static const int nomMax = 50;
  static const int motDePasseMin = 8;

  // Le serveur ne lit que les 72 premiers octets d'un mot de passe : au-dela, il refuse.
  static const int motDePasseMaxOctets = 72;

  static const String indicatifSenegal = '+221';

  // -- Prenom et nom -------------------------------------------------

  /// Espaces de debut et de fin retires, espaces multiples reduits a un seul.
  static String nettoyer(String? texte) {
    return (texte ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
  }

  static String? nom(String? valeur) {
    final texte = nettoyer(valeur);
    if (texte.isEmpty) {
      return 'Obligatoire';
    }
    if (texte.length < nomMin) {
      return 'Minimum 2 caractères';
    }
    if (texte.length > nomMax) {
      return 'Maximum 50 caractères';
    }
    return null;
  }

  // -- Telephone -----------------------------------------------------

  /// Le numero tel que le serveur l'enregistre : indicatif + chiffres, sans espace.
  ///   "+221 77 111 00 01", "77 111 00 01", "00221771110001"  ->  "+221771110001"
  ///   "+33 6 12 34 56 78"                                    ->  "+33612345678"
  /// Renvoie null si le numero n'est pas valide.
  /// Sans indicatif, 9 chiffres = un numero senegalais. Un numero "221..." doit avoir 12 chiffres.
  static String? normaliserTelephone(String? brut) {
    if (brut == null) {
      return null;
    }
    var t = brut.trim().replaceAll(RegExp(r'[\s.\-]'), '');
    if (t.isEmpty) {
      return null;
    }
    var international = false;
    if (t.startsWith('+')) {
      international = true;
      t = t.substring(1);
    } else if (t.startsWith('00')) {
      international = true;
      t = t.substring(2);
    }
    if (!RegExp(r'^[0-9]+$').hasMatch(t)) {
      return null;
    }
    if (t.length < 8 || t.length > 15) {
      return null;
    }
    if (international) {
      if (t.startsWith('221') && t.length != 12) {
        return null;
      }
      return '+$t';
    }
    if (t.length == 9) {
      return '$indicatifSenegal$t';
    }
    if (t.length == 12 && t.startsWith('221')) {
      return '+$t';
    }
    return null;
  }

  static String? telephone(String? valeur) {
    final texte = (valeur ?? '').trim();
    if (texte.isEmpty) {
      return 'Obligatoire';
    }
    if (RegExp(r'[^0-9+\s.\-]').hasMatch(texte)) {
      return 'Chiffres uniquement';
    }
    final chiffres = texte.replaceAll(RegExp(r'[^0-9]'), '');
    if (chiffres.length < 8) {
      return 'Numéro trop court';
    }
    if (chiffres.length > 15) {
      return 'Numéro trop long';
    }
    if (normaliserTelephone(texte) == null) {
      return 'Format invalide (ex: +221 77 000 00 00)';
    }
    return null;
  }

  /// Deux ecritures du meme numero ("771110001" et "+221 77 111 00 01" : oui) ?
  /// Un ancien numero qui ne se normalise pas est compare tel quel.
  static bool memeNumero(String? a, String? b) {
    final na = normaliserTelephone(a);
    final nb = normaliserTelephone(b);
    if (na != null && nb != null) {
      return na == nb;
    }
    return (a ?? '').trim() == (b ?? '').trim();
  }

  // -- Mot de passe --------------------------------------------------

  static int octets(String texte) => utf8.encode(texte).length;

  static bool aHuitCaracteres(String valeur) => valeur.length >= motDePasseMin;
  static bool aUneMajuscule(String valeur) => RegExp(r'[A-Z]').hasMatch(valeur);
  static bool aUnChiffre(String valeur) => RegExp(r'[0-9]').hasMatch(valeur);

  /// Memes regles que l'inscription : 8 caracteres, 1 majuscule, 1 chiffre.
  static String? nouveauMotDePasse(String? valeur) {
    final v = valeur ?? '';
    if (v.isEmpty) {
      return 'Mot de passe requis';
    }
    if (!aHuitCaracteres(v)) {
      return 'Minimum 8 caractères';
    }
    if (!aUneMajuscule(v)) {
      return 'Au moins 1 majuscule';
    }
    if (!aUnChiffre(v)) {
      return 'Au moins 1 chiffre';
    }
    if (octets(v) > motDePasseMaxOctets) {
      return 'Mot de passe trop long';
    }
    return null;
  }
}