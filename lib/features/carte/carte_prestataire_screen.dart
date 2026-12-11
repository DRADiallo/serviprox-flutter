// lib/features/carte/carte_prestataire_screen.dart
//
// Carte d'un prestataire : sa position (épingle) et, sur demande, l'ITINÉRAIRE DESSINÉ
// DANS L'APPLICATION depuis la position du client :
//   • tracé sur la carte (routage OSRM, données OpenStreetMap) ;
//   • pastille « durée · distance » au milieu du tracé ;
//   • points A (vous) et B (le prestataire), boutons + / − ;
//   • bouton « OpenStreetMap » pour être guidé pas à pas hors de l'application.
//
// Ce fichier contient aussi les 3 petits éléments dont la fiche prestataire a besoin :
//   • ouvrirCartePrestataire(context, prestataire)  → ouvre cette carte ;
//   • appelerPrestataire(context, telephone)        → lance un appel ;
//   • LigneInfoCliquable                            → ligne « icône + texte » touchable.

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';

import '../../core/constants/app_colors.dart';
import '../../core/services/geo_service.dart';
import '../../core/services/itineraire_service.dart';
import 'osm_widgets.dart';

// ═════════════════════════════════════
// Raccourcis pour la fiche prestataire
// ═════════════════════════════════════

/// Ouvre la carte à partir de l'objet « prestataire » de l'API vitrine
/// (clés lues : latitude, longitude, nomCommercial, adresse ; et, si le client a activé
/// « Autour de moi », clientLatitude / clientLongitude).
void ouvrirCartePrestataire(BuildContext context, Map<String, dynamic> p) {
  final latitude = (p['latitude'] as num?)?.toDouble();
  final longitude = (p['longitude'] as num?)?.toDouble();
  if (latitude == null || longitude == null) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content:
          Text("Ce prestataire n'a pas encore indiqué sa position sur la carte"),
    ));
    return;
  }
  final nomBrut = (p['nomCommercial'] ?? p['nom'] ?? '').toString().trim();
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => CartePrestataireScreen(
        nom: nomBrut.isEmpty ? 'Prestataire' : nomBrut,
        adresse: (p['adresse'] ?? '').toString().trim(),
        latitude: latitude,
        longitude: longitude,
        clientLatitude: (p['clientLatitude'] as num?)?.toDouble(),
        clientLongitude: (p['clientLongitude'] as num?)?.toDouble(),
      ),
    ),
  );
}

/// Lance un appel téléphonique vers le prestataire
Future<void> appelerPrestataire(BuildContext context, String telephone) async {
  final numero = GeoService.telephoneNettoye(telephone);
  if (numero.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text("Ce prestataire n'a pas renseigné son numéro"),
    ));
    return;
  }
  await ouvrirUrlExterne(
    context,
    Uri(scheme: 'tel', path: numero),
    messageErreur: "Impossible de lancer l'appel sur cet appareil",
  );
}

/// Même présentation que `_infoRow` de la fiche, mais touchable :
/// texte en bleu + petite icône d'action à droite (carte, téléphone…).
/// Sans `onTap`, elle s'affiche comme une ligne normale.
class LigneInfoCliquable extends StatelessWidget {
  final IconData icon;
  final String text;
  final IconData? actionIcon;
  final VoidCallback? onTap;

  const LigneInfoCliquable({
    super.key,
    required this.icon,
    required this.text,
    this.actionIcon,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final touchable = onTap != null;
    final ligne = Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 16, color: AppColors.textMuted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: GoogleFonts.poppins(
                fontSize: 12,
                color: touchable ? AppColors.primary : AppColors.textPrimary,
              ),
            ),
          ),
          if (touchable && actionIcon != null) ...[
            const SizedBox(width: 8),
            Icon(actionIcon, size: 18, color: AppColors.primary),
          ],
        ],
      ),
    );
    if (!touchable) return ligne;
    return InkWell(onTap: onTap, child: ligne);
  }
}

// ════════════
// Écran carte
// ═════════════

class CartePrestataireScreen extends StatefulWidget {
  final String nom;
  final String adresse;
  final double latitude;
  final double longitude;

  /// Position du client si elle est déjà connue (liste « Autour de moi ») :
  /// l'itinéraire se calcule alors tout seul à l'ouverture.
  final double? clientLatitude;
  final double? clientLongitude;
  final Color couleur;

  const CartePrestataireScreen({
    super.key,
    required this.nom,
    this.adresse = '',
    required this.latitude,
    required this.longitude,
    this.clientLatitude,
    this.clientLongitude,
    this.couleur = AppColors.primary,
  });

  @override
  State<CartePrestataireScreen> createState() => _CartePrestataireScreenState();
}

class _CartePrestataireScreenState extends State<CartePrestataireScreen> {
  final MapController _carte = MapController();

  PositionGps? _moi;
  Itineraire? _itineraire;
  List<LatLng> _trace = const [];
  bool _calculEnCours = false;
  String? _erreur;

  PositionGps get _prestataire =>
      PositionGps(widget.latitude, widget.longitude);

  LatLng _enLatLng(PositionGps p) => LatLng(p.latitude, p.longitude);

  @override
  void initState() {
    super.initState();
    final lat = widget.clientLatitude;
    final lng = widget.clientLongitude;
    if (lat != null && lng != null) {
      _moi = PositionGps(lat, lng);
      // Position du client déjà connue : l'itinéraire s'affiche sans rien demander
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _calculerItineraire();
      });
    }
  }

  // ── Itinéraire ──
  // Obtient la position du client (GPS) si besoin, puis demande le trajet au service de routage.
  Future<void> _calculerItineraire({bool actualiserPosition = false}) async {
    if (_calculEnCours) return;
    setState(() {
      _calculEnCours = true;
      _erreur = null;
    });
    try {
      final connue = _moi;
      final PositionGps depart = (connue == null || actualiserPosition)
          ? await GeoService.positionActuelle()
          : connue;
      if (!mounted) return;
      setState(() => _moi = depart);

      final itineraire = await ItineraireService.calculer(
        depart: depart,
        arrivee: _prestataire,
      );
      if (!mounted) return;
      final trace = itineraire.points.map(_enLatLng).toList();
      setState(() {
        _itineraire = itineraire;
        _trace = trace;
      });
      _carte.fitCamera(CameraFit.coordinates(
        coordinates: trace,
        padding: const EdgeInsets.fromLTRB(40, 110, 40, 50),
        maxZoom: 17,
      ));
    } on GeoException catch (e) {
      if (!mounted) return;
      setState(() => _erreur = e.message);
    } on ItineraireException catch (e) {
      if (!mounted) return;
      setState(() => _erreur = e.message);
    } finally {
      if (mounted) setState(() => _calculEnCours = false);
    }
  }

  // Guidage pas à pas : la page « itinéraire » d'OpenStreetMap (navigateur ou application OSM)
  void _ouvrirOpenStreetMap() {
    final moi = _moi;
    ouvrirUrlExterne(
      context,
      GeoService.lienItineraire(
        versLatitude: widget.latitude,
        versLongitude: widget.longitude,
        depuisLatitude: moi?.latitude,
        depuisLongitude: moi?.longitude,
      ),
      messageErreur: "Impossible d'ouvrir OpenStreetMap",
    );
  }

  // ─ Catégorie de distance (badge en haut à droite) 
  String _libelleCategorie(double km) {
    if (km <= 3) return 'Tout près';
    if (km <= 15) return 'Proche';
    if (km <= 60) return 'Distance moyenne';
    return 'Longue distance';
  }

  Color _couleurCategorie(double km) {
    if (km <= 15) return AppColors.green;
    if (km <= 60) return AppColors.primary;
    return AppColors.amber;
  }

  // ══════════
  // INTERFACE
  // ═════════
  @override
  Widget build(BuildContext context) {
    final haut = MediaQuery.of(context).padding.top;
    final itineraire = _itineraire;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                _buildCarte(),

                // Retour + nom du prestataire
                Positioned(
                  top: haut + 8,
                  left: 12,
                  right: 12,
                  child: Row(
                    children: [
                      BoutonRondCarte(
                        icone: Icons.arrow_back_ios_new,
                        infobulle: 'Retour',
                        onTap: () => Navigator.pop(context),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: _buildTitre()),
                    ],
                  ),
                ),

                // Zoom + / −
                Positioned(
                  top: haut + 62,
                  left: 12,
                  child: BoutonsZoom(controleur: _carte),
                ),

                // Badge « Longue distance », « Proche »…
                if (itineraire != null)
                  Positioned(
                    top: haut + 62,
                    right: 12,
                    child: _buildBadge(itineraire.distanceKm),
                  ),

                // Mention obligatoire OpenStreetMap
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: AttributionOsm(
                    complement: itineraire == null ? null : 'Itinéraire : OSRM',
                  ),
                ),
              ],
            ),
          ),
          _buildPanneau(),
        ],
      ),
    );
  }

  Widget _buildCarte() {
    final itineraire = _itineraire;
    final moi = _moi;
    final arrivee = LatLng(widget.latitude, widget.longitude);

    return FlutterMap(
      mapController: _carte,
      options: MapOptions(
        initialCenter: arrivee,
        initialZoom: 16,
        minZoom: 3,
        maxZoom: 19,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
      ),
      children: [
        tuilesOsm(),

        // Tracé de l'itinéraire (liseré blanc pour rester lisible sur la carte)
        if (itineraire != null && _trace.length >= 2)
          PolylineLayer(
            polylines: [
              Polyline(
                points: _trace,
                strokeWidth: 6,
                color: AppColors.primary,
                borderStrokeWidth: 2,
                borderColor: Colors.white,
              ),
            ],
          ),

        // Ordre = ordre de superposition (le dernier est dessiné au-dessus)
        MarkerLayer(
          markers: [
            if (itineraire != null)
              Marker(
                point: _enLatLng(itineraire.milieu),
                width: 200,
                height: 34,
                child: PastilleItineraire(
                  duree: GeoService.formaterDuree(itineraire.dureeSecondes),
                  distance: GeoService.formaterDistance(itineraire.distanceKm),
                ),
              ),
            if (moi != null) ...[
              Marker(
                point: _enLatLng(moi),
                width: 22,
                height: 22,
                child: const PointClient(),
              ),
              _etiquetteAuDessus(_enLatLng(moi), 'A · Vous', ecart: 18),
            ],
            Marker(
              point: arrivee,
              width: 44,
              height: 44,
              alignment: Alignment.topCenter,
              child: EpingleCarte(couleur: widget.couleur),
            ),
            _etiquetteAuDessus(arrivee, 'B · ${widget.nom}', ecart: 46),
          ],
        ),
      ],
    );
  }

  // Étiquette posée `ecart` pixels au-dessus du point
  Marker _etiquetteAuDessus(LatLng point, String texte,
      {required double ecart}) {
    return Marker(
      point: point,
      width: 210,
      height: ecart + 40,
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.only(bottom: ecart),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: EtiquetteCarte(texte: texte),
        ),
      ),
    );
  }

  Widget _buildTitre() {
    return Material(
      color: Colors.white,
      elevation: 3,
      borderRadius: BorderRadius.circular(21),
      child: Container(
        height: 42,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Text(
          widget.nom,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Widget _buildBadge(double km) {
    final couleur = _couleurCategorie(km);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: couleur, width: 1.5),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.explore, size: 15, color: couleur),
          const SizedBox(width: 5),
          Text(
            _libelleCategorie(km),
            style: GoogleFonts.poppins(
                fontSize: 12, fontWeight: FontWeight.w700, color: couleur),
          ),
        ],
      ),
    );
  }

  Widget _buildPanneau() {
    final itineraire = _itineraire;
    final moi = _moi;
    final volDOiseau = moi == null
        ? null
        : GeoService.distanceKm(
            moi.latitude, moi.longitude, widget.latitude, widget.longitude);

    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
              color: Colors.black12, blurRadius: 10, offset: Offset(0, -2)),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.nom,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                    fontSize: 15, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(Icons.location_on_outlined,
                        size: 15, color: AppColors.textMuted),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      widget.adresse.isNotEmpty
                          ? widget.adresse
                          : 'Adresse non renseignée',
                      style: GoogleFonts.poppins(
                          fontSize: 12, color: AppColors.textSecond),
                    ),
                  ),
                ],
              ),

              // Résultat du calcul d'itinéraire
              if (itineraire != null) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    _statistique(
                      Icons.schedule,
                      GeoService.formaterDuree(itineraire.dureeSecondes),
                      'en voiture',
                    ),
                    const SizedBox(width: 28),
                    _statistique(
                      Icons.straighten,
                      GeoService.formaterDistance(itineraire.distanceKm),
                      'par la route',
                    ),
                  ],
                ),
              ] else if (volDOiseau != null) ...[
                const SizedBox(height: 10),
                Text(
                  'À ${GeoService.formaterDistance(volDOiseau)} de vous (à vol d\'oiseau)',
                  style: GoogleFonts.poppins(
                      fontSize: 12, color: AppColors.textSecond),
                ),
              ],

              if (_erreur != null) ...[
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 1),
                      child: Icon(Icons.error_outline,
                          size: 15, color: AppColors.red),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _erreur!,
                        style: GoogleFonts.poppins(
                            fontSize: 12, color: AppColors.red),
                      ),
                    ),
                  ],
                ),
              ],

              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: ElevatedButton.icon(
                        onPressed: _calculEnCours
                            ? null
                            : () => _calculerItineraire(
                                actualiserPosition: itineraire != null),
                        icon: _calculEnCours
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.directions, size: 20),
                        label: Text(
                          _calculEnCours
                              ? 'Calcul…'
                              : (itineraire == null ? 'Itinéraire' : 'Actualiser'),
                          style:
                              GoogleFonts.poppins(fontWeight: FontWeight.w600),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: widget.couleur,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: _ouvrirOpenStreetMap,
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: Text('OpenStreetMap',
                          style: GoogleFonts.poppins(
                              fontWeight: FontWeight.w600, fontSize: 13)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: widget.couleur,
                        side: BorderSide(color: widget.couleur),
                        minimumSize: const Size(0, 48),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statistique(IconData icone, String valeur, String legende) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icone, size: 20, color: widget.couleur),
        const SizedBox(width: 6),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(valeur,
                style: GoogleFonts.poppins(
                    fontSize: 15, fontWeight: FontWeight.w700)),
            Text(legende,
                style: GoogleFonts.poppins(
                    fontSize: 11, color: AppColors.textMuted)),
          ],
        ),
      ],
    );
  }
}