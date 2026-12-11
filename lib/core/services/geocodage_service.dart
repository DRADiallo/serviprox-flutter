// lib/core/services/geocodage_service.dart
//
// Recherche d'un lieu par son nom (quartier, village, ville, commerce…) avec Nominatim,
// le moteur de recherche d'OpenStreetMap. Sert à placer la carte sur une zone sans avoir
// à la chercher à la main (ex. : un prestataire qui habite une zone mais travaille dans une autre).
//
//   GET https://nominatim.openstreetmap.org/search
//       ?q=Santhiaba&format=jsonv2&limit=6&accept-language=fr&dedupe=1&countrycodes=sn
//
// Réponse : un tableau de lieux { lat, lon, name, display_name, boundingbox, … }
//   • lat et lon sont des TEXTES ("12.5833") ;
//   • boundingbox = [latitude min, latitude max, longitude min, longitude max], en texte aussi.
//
// ⚠ RÈGLES DU SERVEUR PUBLIC — https://operations.osmfoundation.org/policies/nominatim/
//   • 1 requête par seconde au maximum pour TOUTE l'application (tous les utilisateurs
//     réunis). Ici, chaque appareil s'impose un délai minimal ; cela ne suffit pas si
//     beaucoup de personnes cherchent en même temps → démonstration / petit trafic ;
//   • pas d'auto-complétion : UNE requête par recherche validée (touche Entrée ou loupe),
//     jamais à chaque lettre tapée ;
//   • l'application doit s'identifier : User-Agent sur mobile ; sur le web, le navigateur
//     envoie lui-même le Referer (il interdit de fixer le User-Agent) ;
//   • les résultats sont gardés en mémoire (jamais deux fois la même requête) ;
//   • la mention « © OpenStreetMap contributors » reste affichée sur la carte ;
//   • aucune donnée personnelle : seul le nom du lieu tapé est envoyé.
//   Pour la production : héberger son propre Nominatim (ou un fournisseur dédié), idéalement
//   derrière un petit relais côté serveur ServiProx avec cache, et changer uniquement `hote`.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

import 'geo_service.dart';

/// Un lieu proposé par la recherche
class LieuTrouve {
  /// Nom court, affiché en gras : « Santhiaba »
  final String titre;

  /// Le reste de l'adresse : « Commune de Ziguinchor, Ziguinchor » (peut être vide)
  final String detail;

  final double latitude;
  final double longitude;

  /// Taille de la zone couverte, en degrés (1° ≈ 111 km) :
  /// ≈ 0 pour un commerce, ≈ 0,01 pour une rue, ≈ 0,2 pour une ville. Null si inconnue.
  final double? etendueDegres;

  const LieuTrouve({
    required this.titre,
    required this.detail,
    required this.latitude,
    required this.longitude,
    this.etendueDegres,
  });

  /// Sous cette étendue (≈ 1 km), le lieu est assez précis pour y poser l'épingle tout seul ;
  /// au-delà (quartier, ville…), on montre la zone et la personne touche l'endroit exact.
  static const double seuilPrecisDegres = 0.01;

  bool get estPrecis {
    final e = etendueDegres;
    return e != null && e <= seuilPrecisDegres;
  }

  PositionGps get position => PositionGps.depuisCarte(latitude, longitude);

  /// Niveau de zoom qui montre tout le lieu sur un écran de téléphone (14 si l'étendue est inconnue).
  /// Un écran d'environ 360 px montre 506 / 2^zoom degrés de longitude ; on garde 25 % de marge.
  double get zoomConseille {
    final e = etendueDegres;
    if (e == null) return 14.0;
    if (e <= 0) return 17.0;
    final zoom = (math.log(506.0 / (1.25 * e)) / math.ln2).floorToDouble();
    return math.max(6.0, math.min(17.0, zoom));
  }
}

/// Erreur lisible par l'utilisateur (message en français, prêt à afficher)
class GeocodageException implements Exception {
  final String message;
  const GeocodageException(this.message);

  @override
  String toString() => message;
}

class GeocodageService {
  GeocodageService._();

  /// Serveur de recherche (Nominatim)
  static const String hote = 'nominatim.openstreetmap.org';

  /// Pays où chercher (code ISO à 2 lettres). Texte vide = chercher dans le monde entier.
  static const String pays = 'sn';

  static const int maxResultats = 6;
  static const int longueurMin = 2;
  static const int longueurMax = 100;

  /// Délai minimal entre deux requêtes (la règle est 1 par seconde ; on garde 10 % de marge)
  static const Duration delaiMini = Duration(milliseconds: 1100);

  static const Duration delaiReponse = Duration(seconds: 12);

  static const String _agent = 'ServiProx/1.0 (memoireserviprox)';
  static const int _tailleMemoire = 40;

  static final Map<String, List<LieuTrouve>> _memoire =
      <String, List<LieuTrouve>>{};
  static DateTime _prochainCreneau = DateTime.fromMillisecondsSinceEpoch(0);

  /// « Santhiaba   Ziguinchor » → « Santhiaba Ziguinchor »
  static String normaliserRequete(String saisie) =>
      saisie.trim().replaceAll(RegExp(r'\s+'), ' ');

  static Uri construireUrl(String requete) {
    return Uri.https(hote, '/search', <String, String>{
      'q': requete,
      'format': 'jsonv2',
      'limit': '$maxResultats',
      'accept-language': 'fr',
      'dedupe': '1',
      if (pays.isNotEmpty) 'countrycodes': pays,
    });
  }

  static dynamic _decoder(String corps) {
    try {
      return jsonDecode(corps);
    } catch (_) {
      throw const GeocodageException(
          'Réponse du service de recherche illisible.');
    }
  }

  /// lat / lon / boundingbox arrivent en texte ; on accepte aussi un nombre
  static double? _nombre(dynamic valeur) {
    double? n;
    if (valeur is num) {
      n = valeur.toDouble();
    } else if (valeur is String) {
      n = double.tryParse(valeur.trim());
    }
    if (n == null || !n.isFinite) return null;
    return n;
  }

  static LieuTrouve? _lireLieu(dynamic element) {
    if (element is! Map) return null;

    final lat = _nombre(element['lat']);
    final lon = _nombre(element['lon']);
    if (lat == null || lon == null) return null;
    if (lat < -90 || lat > 90 || lon < -180 || lon > 180) return null;

    // « Santhiaba, Commune de Ziguinchor, Ziguinchor, Sénégal »
    final parties = (element['display_name'] ?? '')
        .toString()
        .split(',')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();

    var titre = (element['name'] ?? '').toString().trim();
    if (titre.isEmpty && parties.isNotEmpty) titre = parties.first;
    if (titre.isEmpty) return null;

    // Le détail ne répète ni le titre ni le pays (inutile : on cherche au Sénégal)
    if (parties.isNotEmpty && parties.first == titre) parties.removeAt(0);
    if (parties.isNotEmpty && parties.last.toLowerCase() == 'sénégal') {
      parties.removeLast();
    }

    double? etendue;
    final boite = element['boundingbox'];
    if (boite is List && boite.length == 4) {
      final sud = _nombre(boite[0]);
      final nord = _nombre(boite[1]);
      final ouest = _nombre(boite[2]);
      final est = _nombre(boite[3]);
      if (sud != null && nord != null && ouest != null && est != null) {
        etendue = math.max((nord - sud).abs(), (est - ouest).abs());
      }
    }

    return LieuTrouve(
      titre: titre,
      detail: parties.join(', '),
      latitude: lat,
      longitude: lon,
      etendueDegres: etendue,
    );
  }

  /// Transforme la réponse JSON de Nominatim en liste de lieux (les entrées invalides sont ignorées)
  static List<LieuTrouve> lireReponse(String corps) {
    final json = _decoder(corps);
    if (json is! List) {
      throw const GeocodageException(
          'Réponse du service de recherche inattendue.');
    }
    final lieux = <LieuTrouve>[];
    for (final element in json) {
      final lieu = _lireLieu(element);
      if (lieu != null) lieux.add(lieu);
    }
    return lieux;
  }

  /// Réserve un créneau d'envoi : jamais deux requêtes à moins de `delaiMini` d'écart
  static Future<void> _attendreSonTour() async {
    final maintenant = DateTime.now();
    final envoi =
        _prochainCreneau.isAfter(maintenant) ? _prochainCreneau : maintenant;
    _prochainCreneau = envoi.add(delaiMini);
    final attente = envoi.difference(maintenant);
    if (attente > Duration.zero) {
      await Future<void>.delayed(attente);
    }
  }

  static void _retenir(String cle, List<LieuTrouve> lieux) {
    if (_memoire.length >= _tailleMemoire) {
      _memoire.remove(_memoire.keys.first);
    }
    _memoire[cle] = List<LieuTrouve>.unmodifiable(lieux);
  }

  /// Cherche un lieu par son nom. Lève une GeocodageException (message prêt à afficher).
  /// À appeler SEULEMENT quand la personne valide sa recherche (jamais à chaque lettre).
  static Future<List<LieuTrouve>> rechercher(String saisie) async {
    final requete = normaliserRequete(saisie);
    if (requete.length < longueurMin) {
      throw const GeocodageException(
          "Tapez le nom d'un quartier, d'un village ou d'une ville (2 lettres minimum).");
    }
    if (requete.length > longueurMax) {
      throw const GeocodageException(
          'Recherche trop longue : gardez seulement le nom du lieu.');
    }

    final cle = requete.toLowerCase();
    final connu = _memoire[cle];
    if (connu != null) return connu;

    await _attendreSonTour();
    try {
      final reponse = await http.get(construireUrl(requete), headers: {
        'Accept': 'application/json',
        // Les navigateurs interdisent de fixer cet en-tête : on ne l'envoie que sur mobile
        if (!kIsWeb) 'User-Agent': _agent,
      }).timeout(delaiReponse);

      if (reponse.statusCode == 200) {
        final lieux =
            lireReponse(utf8.decode(reponse.bodyBytes, allowMalformed: true));
        _retenir(cle, lieux);
        return lieux;
      }
      if (reponse.statusCode == 429) {
        throw const GeocodageException(
            'Trop de recherches en ce moment : réessayez dans quelques secondes.');
      }
      throw GeocodageException(
          'Service de recherche indisponible (erreur ${reponse.statusCode}). '
          'Vous pouvez toucher directement la carte.');
    } on GeocodageException {
      rethrow;
    } on TimeoutException {
      throw const GeocodageException(
          'Le service de recherche ne répond pas. Réessayez, ou touchez directement la carte.');
    } catch (_) {
      throw const GeocodageException(
          'Recherche impossible : vérifiez votre connexion. '
          'Vous pouvez aussi toucher directement la carte.');
    }
  }
}