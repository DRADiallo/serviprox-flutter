// ═══════════════════════════════════════════════════════════════════
// Itinéraire d'une tournée : plusieurs arrêts à la suite
// ═══════════════════════════════════════════════════════════════════
//
// ItineraireService (déjà présent) ne sait relier que deux points. La tournée de l'agent
// en compte davantage : départ (sa position) puis chaque lieu à visiter. Ce service pose
// la question au même serveur de routage public (OSRM) en une seule requête et en
// ramène le tracé complet ainsi que la durée et la distance de CHAQUE tronçon.
//
// Il fournit aussi l'ordre de passage conseillé : on va toujours au lieu non visité le
// plus proche à vol d'oiseau (méthode du plus proche voisin). Ce n'est PAS une
// optimisation de tournée : c'est un ordre raisonnable, simple à expliquer, que
// l'agent peut ignorer.
//
// Le serveur public d'OSRM est un service de démonstration : au plus une requête par
// seconde ; on n'appelle qu'à la demande de l'agent ou quand ses arrêts changent.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

import '../../../core/services/geo_service.dart';
import '../../../core/services/itineraire_service.dart';

/// Un tronçon : du point précédent au suivant.
class TronconTournee {
  final double distanceMetres;
  final double dureeSecondes;
  const TronconTournee(this.distanceMetres, this.dureeSecondes);

  double get distanceKm => distanceMetres / 1000.0;
}

class Tournee {
  final double distanceMetres;
  final double dureeSecondes;
  final List<PositionGps> trace;

  /// Un tronçon par arrêt (le premier part de la position de l'agent).
  final List<TronconTournee> troncons;

  const Tournee({
    required this.distanceMetres,
    required this.dureeSecondes,
    required this.trace,
    required this.troncons,
  });

  double get distanceKm => distanceMetres / 1000.0;
}

class ItineraireTourneeService {
  ItineraireTourneeService._();

  static const String serveur = 'https://router.project-osrm.org';

  /// Nombre maximal d'arrêts demandés d'un coup (le départ est en plus).
  static const int maxArrets = 10;

  static String _c(double valeur) => valeur.toStringAsFixed(6);

  /// Adresse de la requête : départ puis arrêts, dans cet ordre (longitude,latitude).
  static Uri construireUrl(List<PositionGps> points) {
    final coordonnees =
        points.map((p) => '${_c(p.longitude)},${_c(p.latitude)}').join(';');
    return Uri.parse('$serveur/route/v1/driving/$coordonnees').replace(
      queryParameters: {
        'overview': 'full',
        'geometries': 'geojson',
        'alternatives': 'false',
        'steps': 'false',
      },
    );
  }

  /// Lit la réponse d'OSRM ; lève ItineraireException si elle est inutilisable.
  static Tournee lireReponse(String corps, int nombreArrets) {
    dynamic json;
    try {
      json = jsonDecode(corps);
    } catch (_) {
      throw const ItineraireException("Réponse du service d'itinéraire illisible");
    }
    if (json is! Map || json['code'] != 'Ok') {
      throw const ItineraireException(
          'Aucun itinéraire routier trouvé pour cette tournée');
    }
    final routes = json['routes'];
    if (routes is! List || routes.isEmpty || routes.first is! Map) {
      throw const ItineraireException(
          'Aucun itinéraire routier trouvé pour cette tournée');
    }
    final route = routes.first as Map;
    final distance = route['distance'];
    final duree = route['duration'];
    final geometrie = route['geometry'];
    final etapes = route['legs'];
    if (distance is! num ||
        duree is! num ||
        geometrie is! Map ||
        etapes is! List) {
      throw const ItineraireException("Réponse du service d'itinéraire incomplète");
    }
    final coordonnees = geometrie['coordinates'];
    if (coordonnees is! List) {
      throw const ItineraireException("Réponse du service d'itinéraire incomplète");
    }
    final trace = <PositionGps>[];
    for (final c in coordonnees) {
      if (c is List && c.length >= 2 && c[0] is num && c[1] is num) {
        trace.add(PositionGps((c[1] as num).toDouble(), (c[0] as num).toDouble()));
      }
    }
    final troncons = <TronconTournee>[];
    for (final leg in etapes) {
      if (leg is Map && leg['distance'] is num && leg['duration'] is num) {
        troncons.add(TronconTournee((leg['distance'] as num).toDouble(),
            (leg['duration'] as num).toDouble()));
      }
    }
    if (trace.length < 2 || troncons.length != nombreArrets) {
      throw const ItineraireException("Réponse du service d'itinéraire incomplète");
    }
    return Tournee(
      distanceMetres: distance.toDouble(),
      dureeSecondes: duree.toDouble(),
      trace: trace,
      troncons: troncons,
    );
  }

  /// Calcule la tournée : `depart` puis chaque point de `arrets`, dans l'ordre donné.
  static Future<Tournee> calculer({
    required PositionGps depart,
    required List<PositionGps> arrets,
  }) async {
    if (arrets.isEmpty) {
      throw const ItineraireException("Aucun arrêt à relier");
    }
    if (arrets.length > maxArrets) {
      throw const ItineraireException("Trop d'arrêts pour un seul itinéraire");
    }
    final url = construireUrl([depart, ...arrets]);
    try {
      final reponse = await http.get(url, headers: {
        'Accept': 'application/json',
        if (!kIsWeb) 'User-Agent': 'ServiProx/1.0 (memoireserviprox)',
      }).timeout(const Duration(seconds: 20));
      if (reponse.statusCode == 200) {
        return lireReponse(reponse.body, arrets.length);
      }
      if (reponse.statusCode == 429) {
        throw const ItineraireException(
            "Le service d'itinéraire est très sollicité : réessayez dans un instant");
      }
      throw ItineraireException(
          "Service d'itinéraire indisponible (erreur ${reponse.statusCode})");
    } on ItineraireException {
      rethrow;
    } on TimeoutException {
      throw const ItineraireException("Le service d'itinéraire ne répond pas");
    } catch (_) {
      throw const ItineraireException(
          "Itinéraire indisponible : vérifiez votre connexion");
    }
  }

  /// Ordre conseillé : on va toujours à l'élément non visité le plus proche (à vol d'oiseau),
  /// en partant de `depart`. Renvoie les indices de `positions` dans l'ordre de visite.
  /// Fonction pure : mêmes entrées, même ordre ; en cas d'égalité, le plus petit indice gagne.
  static List<int> ordreParProximite(
      PositionGps depart, List<PositionGps> positions) {
    final restants = List<int>.generate(positions.length, (i) => i);
    final ordre = <int>[];
    var courant = depart;
    while (restants.isNotEmpty) {
      var meilleur = restants.first;
      var meilleureDistance = double.infinity;
      for (final i in restants) {
        final d = GeoService.distanceKm(courant.latitude, courant.longitude,
            positions[i].latitude, positions[i].longitude);
        if (d < meilleureDistance) {
          meilleureDistance = d;
          meilleur = i;
        }
      }
      ordre.add(meilleur);
      restants.remove(meilleur);
      courant = positions[meilleur];
    }
    return ordre;
  }
}