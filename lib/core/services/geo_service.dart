// lib/core/services/geo_service.dart
//
// Géolocalisation : position GPS de l'appareil, distance entre deux points,
// durées / distances lisibles et liens (itinéraire OpenStreetMap, téléphone).
//
// • Aucun appel au serveur ServiProx : la position du client reste sur son appareil.
// • Aucun type du paquet « geolocator » ne sort de ce fichier : les écrans manipulent
//   seulement PositionGps et GeoException.

import 'dart:async';
import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';

/// Un point de la Terre (latitude, longitude en degrés)
class PositionGps {
  final double latitude;
  final double longitude;
  const PositionGps(this.latitude, this.longitude);

  /// Point touché sur la carte → coordonnées acceptées par le serveur :
  /// latitude entre −90 et 90, longitude entre −180 et 180 (la carte peut répéter
  /// le monde horizontalement), arrondies à 6 décimales (≈ 10 cm).
  factory PositionGps.depuisCarte(double latitude, double longitude) {
    final lat = math.max(-90.0, math.min(90.0, latitude));
    var lng = (longitude + 180.0) % 360.0;
    if (lng < 0) lng += 360.0;
    lng -= 180.0;
    return PositionGps(_arrondir6(lat), _arrondir6(lng));
  }
}

double _arrondir6(double valeur) => double.parse(valeur.toStringAsFixed(6));

/// Erreur lisible par l'utilisateur : le message est en français, prêt à afficher.
class GeoException implements Exception {
  final String message;
  const GeoException(this.message);

  @override
  String toString() => message;
}

class GeoService {
  GeoService._();

  // Centre de départ de la carte quand aucune position n'est connue : Dakar
  static const double dakarLatitude = 14.6937;
  static const double dakarLongitude = -17.4441;

  static const double _rayonTerreKm = 6371.0088;

  // ── Distance ─────────────────────────────────────────────────

  /// Distance à vol d'oiseau entre deux points (formule de Haversine), en kilomètres.
  static double distanceKm(
      double lat1, double lon1, double lat2, double lon2) {
    final dLat = _enRadians(lat2 - lat1);
    final dLon = _enRadians(lon2 - lon1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_enRadians(lat1)) *
            math.cos(_enRadians(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return _rayonTerreKm * c;
  }

  static double _enRadians(double degres) => degres * math.pi / 180.0;

  /// 0.004 → « moins de 10 m » ; 0.85 → « 850 m » ; 3.24 → « 3,2 km » ; 457.4 → « 457,4 km »
  static String formaterDistance(double km) {
    final metres = (km * 1000 / 10).round() * 10; // arrondi à 10 m
    if (metres < 10) return 'moins de 10 m';
    if (metres < 1000) return '$metres m';
    return '${km.toStringAsFixed(1).replaceAll('.', ',')} km';
  }

  /// 40 s → « 1 min » ; 1080 s → « 18 min » ; 22020 s → « 6 h 07 »
  static String formaterDuree(double secondes) {
    final minutesTotales = (secondes / 60).round();
    if (minutesTotales < 1) return '1 min';
    if (minutesTotales < 60) return '$minutesTotales min';
    final heures = minutesTotales ~/ 60;
    final minutes = minutesTotales % 60;
    return '$heures h ${minutes.toString().padLeft(2, '0')}';
  }

  // ─ Position de l'appareil ─

  /// Demande la position actuelle (et l'autorisation si besoin).
  /// Lève une GeoException avec un message prêt à afficher en cas de problème.
  static Future<PositionGps> positionActuelle() async {
    try {
      final serviceActif = await Geolocator.isLocationServiceEnabled();
      if (!serviceActif) {
        throw const GeoException(
            'La localisation est désactivée sur cet appareil');
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied) {
        throw const GeoException('Autorisation de localisation refusée');
      }
      if (permission == LocationPermission.deniedForever) {
        throw const GeoException(
            'Localisation bloquée : autorisez-la dans les réglages '
            "de l'application ou du navigateur");
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: const Duration(seconds: 15),
        ),
      );
      return PositionGps(position.latitude, position.longitude);
    } on GeoException {
      rethrow;
    } on TimeoutException {
      throw const GeoException(
          "Position introuvable : délai dépassé, réessayez à l'extérieur");
    } catch (_) {
      throw const GeoException("Impossible d'obtenir votre position");
    }
  }

  // ── Liens 

  static String _coordonnee(double valeur) => valeur.toStringAsFixed(6);

  /// Page « itinéraire » d'OpenStreetMap (calcul en voiture) : pour être guidé
  /// pas à pas hors de l'application. Sans point de départ, le site le demande.
  static Uri lienItineraire({
    required double versLatitude,
    required double versLongitude,
    double? depuisLatitude,
    double? depuisLongitude,
  }) {
    final depart = (depuisLatitude != null && depuisLongitude != null)
        ? '${_coordonnee(depuisLatitude)},${_coordonnee(depuisLongitude)}'
        : '';
    return Uri.https('www.openstreetmap.org', '/directions', {
      'engine': 'fossgis_osrm_car',
      'route':
          '$depart;${_coordonnee(versLatitude)},${_coordonnee(versLongitude)}',
    });
  }

  /// « +221 77 123 45 67 » → « +221771234567 » (chiffres et « + » seulement)
  static String telephoneNettoye(String brut) =>
      brut.replaceAll(RegExp(r'[^0-9+]'), '');
}