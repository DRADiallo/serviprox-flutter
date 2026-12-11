// lib/core/services/itineraire_service.dart
//
// Calcul d'un itinéraire routier entre deux points, à partir des données OpenStreetMap,
// avec OSRM (Open Source Routing Machine) : le trajet se dessine DANS l'application.
//
//   GET https://router.project-osrm.org/route/v1/driving/{lon},{lat};{lon},{lat}
//       ?overview=full&geometries=geojson
//
// Réponse utile : routes[0].distance (mètres), routes[0].duration (secondes),
// routes[0].geometry.coordinates = [[longitude, latitude], …]   ← attention : LON d'abord.
//
// ⚠ Le serveur public (router.project-osrm.org, exploité par FOSSGIS) est un service de
//   démonstration : 1 requête par seconde au maximum, pas de garantie de disponibilité,
//   usage raisonnable. Pour une mise en production : héberger son propre OSRM et changer
//   uniquement la constante `serveur` ci-dessous.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

import 'geo_service.dart';

/// Itinéraire calculé : distance et durée par la route + tracé complet
class Itineraire {
  final double distanceMetres;
  final double dureeSecondes;
  final List<PositionGps> points;

  const Itineraire({
    required this.distanceMetres,
    required this.dureeSecondes,
    required this.points,
  });

  double get distanceKm => distanceMetres / 1000.0;

  /// Point situé à la moitié de la longueur du tracé (pour y poser la pastille « durée · distance »)
  PositionGps get milieu {
    if (points.length < 2) return points.first;
    final segments = <double>[];
    var total = 0.0;
    for (var i = 1; i < points.length; i++) {
      final d = GeoService.distanceKm(points[i - 1].latitude,
          points[i - 1].longitude, points[i].latitude, points[i].longitude);
      segments.add(d);
      total += d;
    }
    var restant = total / 2;
    for (var i = 0; i < segments.length; i++) {
      if (restant <= segments[i] || i == segments.length - 1) {
        final t = segments[i] == 0.0 ? 0.0 : _entre0Et1(restant / segments[i]);
        final a = points[i];
        final b = points[i + 1];
        return PositionGps(
          a.latitude + (b.latitude - a.latitude) * t,
          a.longitude + (b.longitude - a.longitude) * t,
        );
      }
      restant -= segments[i];
    }
    return points[points.length ~/ 2];
  }
}

double _entre0Et1(double valeur) {
  if (valeur < 0.0) return 0.0;
  if (valeur > 1.0) return 1.0;
  return valeur;
}

/// Erreur lisible par l'utilisateur (message en français, prêt à afficher)
class ItineraireException implements Exception {
  final String message;
  const ItineraireException(this.message);

  @override
  String toString() => message;
}

class ItineraireService {
  ItineraireService._();

  /// Serveur de routage (API OSRM v1, profil voiture)
  static const String serveur = 'https://router.project-osrm.org';

  // Au-delà de cette distance à vol d'oiseau, on demande un tracé simplifié
  // (un trajet de plusieurs centaines de km compterait des dizaines de milliers de points).
  static const double _seuilTraceSimplifieKm = 60.0;

  static String _c(double valeur) => valeur.toStringAsFixed(6);

  /// URL de la requête : OSRM attend « longitude,latitude » séparés par « ; »
  static Uri construireUrl({
    required PositionGps depart,
    required PositionGps arrivee,
    required bool traceDetaille,
  }) {
    final coordonnees =
        '${_c(depart.longitude)},${_c(depart.latitude)};${_c(arrivee.longitude)},${_c(arrivee.latitude)}';
    return Uri.parse('$serveur/route/v1/driving/$coordonnees').replace(
      queryParameters: {
        'overview': traceDetaille ? 'full' : 'simplified',
        'geometries': 'geojson',
        'alternatives': 'false',
        'steps': 'false',
      },
    );
  }

  /// Transforme la réponse JSON d'OSRM en Itineraire (ou lève une ItineraireException)
  static dynamic _decoder(String corps) {
    try {
      return jsonDecode(corps);
    } catch (_) {
      throw const ItineraireException("Réponse du service d'itinéraire illisible");
    }
  }

  static Itineraire lireReponse(String corps) {
    final json = _decoder(corps);
    if (json is! Map || json['code'] != 'Ok') {
      throw const ItineraireException(
          'Aucun itinéraire routier trouvé entre ces deux points');
    }
    final routes = json['routes'];
    if (routes is! List || routes.isEmpty || routes.first is! Map) {
      throw const ItineraireException(
          'Aucun itinéraire routier trouvé entre ces deux points');
    }
    final route = routes.first as Map;
    final distance = route['distance'];
    final duree = route['duration'];
    final geometrie = route['geometry'];
    if (distance is! num || duree is! num || geometrie is! Map) {
      throw const ItineraireException("Réponse du service d'itinéraire incomplète");
    }
    final coordonnees = geometrie['coordinates'];
    if (coordonnees is! List) {
      throw const ItineraireException("Réponse du service d'itinéraire incomplète");
    }

    final points = <PositionGps>[];
    for (final c in coordonnees) {
      // GeoJSON : [longitude, latitude]
      if (c is List && c.length >= 2 && c[0] is num && c[1] is num) {
        points.add(PositionGps((c[1] as num).toDouble(), (c[0] as num).toDouble()));
      }
    }
    if (points.length < 2) {
      throw const ItineraireException("Réponse du service d'itinéraire incomplète");
    }
    return Itineraire(
      distanceMetres: distance.toDouble(),
      dureeSecondes: duree.toDouble(),
      points: points,
    );
  }

  /// « NoRoute » / « NoSegment » : OSRM répond 400 avec un code d'erreur dans le JSON
  static String? _codeErreur(String corps) {
    try {
      final json = jsonDecode(corps);
      if (json is Map && json['code'] != null) return json['code'].toString();
    } catch (_) {}
    return null;
  }

  /// Calcule l'itinéraire en voiture de `depart` à `arrivee`.
  static Future<Itineraire> calculer({
    required PositionGps depart,
    required PositionGps arrivee,
  }) async {
    final volDOiseauKm = GeoService.distanceKm(
        depart.latitude, depart.longitude, arrivee.latitude, arrivee.longitude);
    final url = construireUrl(
      depart: depart,
      arrivee: arrivee,
      traceDetaille: volDOiseauKm <= _seuilTraceSimplifieKm,
    );

    try {
      final reponse = await http.get(url, headers: {
        'Accept': 'application/json',
        // Les navigateurs interdisent de fixer cet en-tête : on ne l'envoie que sur mobile
        if (!kIsWeb) 'User-Agent': 'ServiProx/1.0 (memoireserviprox)',
      }).timeout(const Duration(seconds: 15));

      if (reponse.statusCode == 200) {
        return lireReponse(reponse.body);
      }
      if (reponse.statusCode == 429) {
        throw const ItineraireException(
            "Le service d'itinéraire est très sollicité : réessayez dans un instant");
      }
      final code = _codeErreur(reponse.body);
      if (code == 'NoRoute' || code == 'NoSegment') {
        throw const ItineraireException(
            'Aucun itinéraire routier trouvé entre ces deux points');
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
}