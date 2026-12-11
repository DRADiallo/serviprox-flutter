// lib/features/carte/osm_widgets.dart
//
// Petits éléments communs aux écrans carte (OpenStreetMap) :
// fond de carte, mention « © OpenStreetMap », épingle, point « vous », étiquettes,
// pastille « durée · distance », boutons + / − et ouverture d'un lien externe.
//
// Aucune logique métier ici : uniquement de l'affichage.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/constants/app_colors.dart';

/// Ouvre un lien hors de l'application (navigateur, application Téléphone…).
/// Affiche un message si rien ne peut l'ouvrir.
Future<void> ouvrirUrlExterne(
  BuildContext context,
  Uri uri, {
  String messageErreur = "Impossible d'ouvrir ce lien",
}) async {
  final messager = ScaffoldMessenger.of(context);
  var reussi = false;
  try {
    reussi = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    reussi = false;
  }
  if (!reussi) {
    messager.showSnackBar(SnackBar(content: Text(messageErreur)));
  }
}

/// Fond de carte OpenStreetMap.
/// ⚠ Le serveur de tuiles public d'OpenStreetMap est réservé à un usage raisonnable
/// (démonstration, petit trafic) et exige la mention « © OpenStreetMap contributors »
/// (AttributionOsm). Pour une grosse mise en production : un fournisseur de tuiles dédié.
TileLayer tuilesOsm() => TileLayer(
      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      userAgentPackageName: 'com.example.memoireserviprox',
    );

/// Mention obligatoire « © OpenStreetMap contributors » (touchable → page de licence)
class AttributionOsm extends StatelessWidget {
  final String? complement;
  const AttributionOsm({super.key, this.complement});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.85),
      borderRadius: const BorderRadius.only(topLeft: Radius.circular(8)),
      child: InkWell(
        onTap: () => ouvrirUrlExterne(
            context, Uri.https('www.openstreetmap.org', '/copyright')),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Text(
            complement == null
                ? '© OpenStreetMap contributors'
                : '© OpenStreetMap contributors · $complement',
            style: GoogleFonts.poppins(fontSize: 10, color: AppColors.textSecond),
          ),
        ),
      ),
    );
  }
}

/// Épingle (la pointe du bas désigne l'endroit)
class EpingleCarte extends StatelessWidget {
  final Color couleur;
  const EpingleCarte({super.key, this.couleur = AppColors.primary});

  @override
  Widget build(BuildContext context) {
    return Icon(
      Icons.location_on,
      size: 44,
      color: couleur,
      shadows: const [
        Shadow(color: Colors.black38, blurRadius: 6, offset: Offset(0, 2)),
      ],
    );
  }
}

/// Point bleu « vous êtes ici »
class PointClient extends StatelessWidget {
  const PointClient({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.primary,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
      ),
    );
  }
}

/// Étiquette sombre posée au-dessus d'un point (« A · Vous », « B · Pressing Teranga »…)
class EtiquetteCarte extends StatelessWidget {
  final String texte;
  const EtiquetteCarte({super.key, required this.texte});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black87,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        texte,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.poppins(
            fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white),
      ),
    );
  }
}

/// Pastille posée au milieu du tracé : « 18 min · 6,2 km »
class PastilleItineraire extends StatelessWidget {
  final String duree;
  final String distance;
  const PastilleItineraire(
      {super.key, required this.duree, required this.distance});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: AppColors.primaryDark,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white, width: 1.5),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
        ),
        // FittedBox : une très longue distance (« 12 h 45 · 1 234,5 km ») rétrécit au lieu de déborder
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.schedule, size: 13, color: Colors.white),
              const SizedBox(width: 4),
              Text(
                '$duree · $distance',
                style: GoogleFonts.poppins(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bouton rond blanc posé sur la carte (retour, etc.)
class BoutonRondCarte extends StatelessWidget {
  final IconData icone;
  final VoidCallback onTap;
  final String? infobulle;
  const BoutonRondCarte(
      {super.key, required this.icone, required this.onTap, this.infobulle});

  @override
  Widget build(BuildContext context) {
    final bouton = Material(
      color: Colors.white,
      elevation: 3,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 42,
          height: 42,
          child: Icon(icone, size: 20, color: AppColors.textPrimary),
        ),
      ),
    );
    return infobulle == null ? bouton : Tooltip(message: infobulle!, child: bouton);
  }
}

/// Boutons « + » et « − » (zoom) superposés
class BoutonsZoom extends StatelessWidget {
  final MapController controleur;
  final double zoomMin;
  final double zoomMax;
  const BoutonsZoom({
    super.key,
    required this.controleur,
    this.zoomMin = 3,
    this.zoomMax = 19,
  });

  void _changer(double variation) {
    final camera = controleur.camera;
    final zoom = math.max(zoomMin, math.min(zoomMax, camera.zoom + variation));
    controleur.move(camera.center, zoom);
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 3,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: () => _changer(1),
            child: const SizedBox(
              width: 42,
              height: 42,
              child: Icon(Icons.add, size: 22, color: AppColors.textPrimary),
            ),
          ),
          const Divider(height: 1, thickness: 1, color: AppColors.border),
          InkWell(
            onTap: () => _changer(-1),
            child: const SizedBox(
              width: 42,
              height: 42,
              child: Icon(Icons.remove, size: 22, color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}