// lib/features/carte/adresse_collecte_carte.dart
//
// Carte « ADRESSE DE COLLECTE » de l'écran Nouvelle commande :
//
//   ┌──────────────────────────┬──────────────────────────┐
//   │ champ d'adresse          │  carte OpenStreetMap     │
//   │ [Localiser] [Ma position]│  épingle = lieu de       │
//   │ repère + messages        │  collecte (touchez pour  │
//   │                          │  la déplacer)            │
//   └──────────────────────────┴──────────────────────────┘
//
// Écran large : champ à gauche, carte à droite (« on divise au milieu »).
// Écran étroit (téléphone) : le champ au-dessus, la carte en dessous.
//
// • « Localiser sur la carte » cherche l'adresse tapée (voir geocodage_adresse.dart) ;
//   rien n'est envoyé tant que la personne n'a pas appuyé (pas de recherche à chaque lettre).
// • Un lieu précis (rue, commerce…) → l'épingle se place toute seule ; une zone vaste
//   (quartier, ville) → la carte montre la zone et la personne touche l'endroit exact.
// • Toucher la carte pose / déplace l'épingle ; « Ma position » utilise le GPS.
// • Le texte de l'adresse reste dans le contrôleur de l'écran (c'est lui qui l'envoie) ;
//   la position choisie est remontée par onPositionChange (null = pas d'épingle).
//
// ⚠ Recherche d'adresse = Nominatim (serveur public d'OpenStreetMap). Règles à respecter :
//   https://operations.osmfoundation.org/policies/nominatim/
//   1 requête/seconde pour toute l'application, pas d'auto-complétion, application
//   identifiée, résultats gardés en mémoire, mention © OpenStreetMap visible, aucune donnée
//   personnelle envoyée. Démonstration / petit trafic ; en production : relais côté serveur.

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';

import '../../core/constants/app_colors.dart';
import '../../core/services/geo_service.dart';
import '../../core/services/geocodage_service.dart';
import 'geocodage_adresse.dart';
import 'osm_widgets.dart';

class AdresseCollecteCarte extends StatefulWidget {
  /// Texte de l'adresse : partagé avec l'écran, qui l'envoie au serveur.
  final TextEditingController controleur;

  /// Appelé quand l'épingle est posée, déplacée ou retirée (null = plus d'épingle).
  final ValueChanged<PositionGps?> onPositionChange;

  /// Épingle déjà posée (quand le widget est recréé : changement de mode, rotation…).
  final PositionGps? positionInitiale;

  /// Où centrer la carte tant qu'il n'y a pas d'épingle (ex. : l'atelier du prestataire).
  final PositionGps? centreInitial;

  final String titre;
  final String indice;
  final Color couleur;

  /// Largeur utile (en pixels) à partir de laquelle le champ et la carte sont côte à côte.
  final double largeurDeuxColonnes;

  const AdresseCollecteCarte({
    super.key,
    required this.controleur,
    required this.onPositionChange,
    this.positionInitiale,
    this.centreInitial,
    this.titre = 'ADRESSE DE COLLECTE',
    this.indice = 'Ex : Villa 23, Almadies, près du rond-point…',
    this.couleur = AppColors.primary,
    this.largeurDeuxColonnes = 560,
  });

  @override
  State<AdresseCollecteCarte> createState() => _AdresseCollecteCarteState();
}

class _AdresseCollecteCarteState extends State<AdresseCollecteCarte> {
  final MapController _carte = MapController();
  final FocusNode _focus = FocusNode();

  // Épingle posée (null = aucune)
  PositionGps? _epingle;

  // Zone trouvée mais trop vaste pour une épingle automatique (quartier, ville…)
  LieuTrouve? _zone;

  // « Repère placé sur : Almadies, Dakar »
  String? _libelle;

  // Information ou erreur affichée sous les boutons
  String? _message;
  bool _messageErreur = false;

  // Épingle posée à la main (toucher / GPS) : une modification du texte ne la remet pas en cause
  bool _manuelle = false;

  // Adresse (normalisée) au moment où l'épingle a été posée
  String? _texteReference;

  bool _recherche = false;
  bool _gps = false;

  @override
  void initState() {
    super.initState();
    _epingle = widget.positionInitiale;
    _manuelle = widget.positionInitiale != null;
    if (_epingle != null) {
      _texteReference = GeocodageService.normaliserRequete(widget.controleur.text);
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  // ── État : un seul endroit change l'épingle, la zone et les messages ──

  void _appliquer(
    PositionGps? point, {
    LieuTrouve? zone,
    String? libelle,
    String? message,
    bool erreur = false,
    bool manuelle = false,
  }) {
    setState(() {
      _epingle = point;
      _zone = zone;
      _libelle = libelle;
      _message = message;
      _messageErreur = erreur;
      _manuelle = manuelle;
      if (point != null) {
        _texteReference =
            GeocodageService.normaliserRequete(widget.controleur.text);
      }
    });
    widget.onPositionChange(point);
  }

  void _afficherMessage(String texte, {bool erreur = false}) {
    setState(() {
      _message = texte;
      _messageErreur = erreur;
    });
  }

  // La carte n'existe pas encore (ou vient d'être recréée) : le prochain affichage la centre
  void _deplacer(double latitude, double longitude, double zoom) {
    try {
      _carte.move(LatLng(latitude, longitude), zoom);
    } catch (_) {}
  }

  // ── Actions ────────────────────────────────────────────────

  // Un toucher sur la carte pose (ou déplace) l'épingle
  void _poser(double latitude, double longitude) {
    _focus.unfocus();
    _appliquer(
      PositionGps.depuisCarte(latitude, longitude),
      libelle: 'Repère posé sur la carte',
      manuelle: true,
    );
  }

  void _retirer() {
    _appliquer(null);
  }

  Future<void> _maPosition() async {
    if (_gps) return;
    _focus.unfocus();
    setState(() => _gps = true);
    try {
      final gps = await GeoService.positionActuelle();
      if (!mounted) return;
      final point = PositionGps.depuisCarte(gps.latitude, gps.longitude);
      _appliquer(
        point,
        libelle: 'Repère placé sur votre position actuelle',
        manuelle: true,
      );
      _deplacer(point.latitude, point.longitude, 17);
    } on GeoException catch (e) {
      if (!mounted) return;
      _afficherMessage(e.message, erreur: true);
    } finally {
      if (mounted) setState(() => _gps = false);
    }
  }

  Future<void> _localiser() async {
    if (_recherche) return;
    final saisie = widget.controleur.text;
    final propre = GeocodageService.normaliserRequete(saisie);
    _focus.unfocus();

    if (propre.length < 3) {
      _afficherMessage("Saisissez d'abord l'adresse de collecte.", erreur: true);
      return;
    }

    // Épingle déjà posée pour cette adresse : on recentre, sans interroger le serveur
    final actuel = _epingle;
    if (actuel != null && propre == _texteReference) {
      _deplacer(actuel.latitude, actuel.longitude, 17);
      return;
    }

    if (GeocodageAdresse.variantes(saisie).isEmpty) {
      _afficherMessage(
          "Ajoutez le nom du quartier ou de la ville pour localiser l'adresse.",
          erreur: true);
      return;
    }

    setState(() {
      _recherche = true;
      _message = null;
    });

    AdresseLocalisee? trouve;
    String? erreur;
    try {
      trouve = await GeocodageAdresse.localiser(saisie);
    } on GeocodageException catch (e) {
      erreur = e.message;
    } catch (_) {
      erreur = 'Localisation impossible pour le moment. '
          'Touchez la carte pour poser le repère.';
    }
    if (!mounted) return;
    setState(() => _recherche = false);

    if (erreur != null) {
      _afficherMessage(erreur, erreur: true);
      return;
    }
    if (trouve == null) {
      _afficherMessage(
          'Adresse introuvable. Touchez la carte pour poser le repère, '
          'ou précisez le quartier.',
          erreur: true);
      return;
    }

    final lieu = trouve.lieu;
    final detail = lieu.detail.isEmpty ? '' : ', ${lieu.detail}';
    final nom = '${lieu.titre}$detail';
    _deplacer(lieu.latitude, lieu.longitude, lieu.zoomConseille);

    if (lieu.estPrecis) {
      _appliquer(
        lieu.position,
        libelle: trouve.complete
            ? 'Repère placé sur : $nom'
            : 'Repère placé près de : $nom',
        message: 'Touchez la carte pour le déplacer si besoin.',
      );
    } else {
      _appliquer(
        null,
        zone: lieu,
        message: 'Zone trouvée : $nom. '
            "Touchez la carte pour poser le repère à l'endroit exact.",
      );
    }
  }

  // ── Affichage ──────────────────────────────────────────────

  LatLng get _centre {
    final e = _epingle;
    if (e != null) return LatLng(e.latitude, e.longitude);
    final z = _zone;
    if (z != null) return LatLng(z.latitude, z.longitude);
    final c = widget.centreInitial;
    if (c != null) return LatLng(c.latitude, c.longitude);
    return LatLng(GeoService.dakarLatitude, GeoService.dakarLongitude);
  }

  double get _zoomInitial {
    if (_epingle != null) return 16;
    final z = _zone;
    if (z != null) return z.zoomConseille;
    if (widget.centreInitial != null) return 13;
    return 12;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border, width: 0.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.location_on_outlined, color: widget.couleur, size: 16),
              const SizedBox(width: 6),
              Text(
                widget.titre,
                style: GoogleFonts.poppins(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: widget.couleur,
                  letterSpacing: 1.1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, contraintes) {
              if (contraintes.maxWidth >= widget.largeurDeuxColonnes) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _buildColonneAdresse()),
                    const SizedBox(width: 16),
                    Expanded(child: _buildCarte(280)),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildColonneAdresse(),
                  const SizedBox(height: 12),
                  _buildCarte(230),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  // ── Colonne « adresse » : champ, boutons, messages ─────────

  Widget _buildColonneAdresse() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: widget.controleur,
          focusNode: _focus,
          maxLines: 3,
          style:
              GoogleFonts.poppins(fontSize: 14, color: AppColors.textPrimary),
          decoration: InputDecoration(
            hintText: widget.indice,
            hintStyle:
                GoogleFonts.poppins(fontSize: 13, color: AppColors.textMuted),
            filled: true,
            fillColor: AppColors.background,
            contentPadding: const EdgeInsets.all(14),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.border, width: 0.5),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.border, width: 0.5),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: widget.couleur, width: 1.5),
            ),
          ),
        ),
        const SizedBox(height: 10),
        // Se met à jour à chaque lettre tapée, mais SANS aucune requête réseau
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: widget.controleur,
          builder: (context, valeur, _) => _buildActions(valeur.text),
        ),
        const SizedBox(height: 8),
        _buildInformations(),
      ],
    );
  }

  Widget _buildActions(String texte) {
    final propre = GeocodageService.normaliserRequete(texte);
    final tropCourt = propre.length < 3;
    final adresseChangee = _epingle != null &&
        !_manuelle &&
        !_recherche &&
        propre != _texteReference;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ElevatedButton.icon(
              onPressed: (_recherche || tropCourt) ? null : _localiser,
              icon: _recherche
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.search, size: 18),
              label: Text(
                _recherche ? 'Recherche…' : 'Localiser sur la carte',
                style: GoogleFonts.poppins(
                    fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: widget.couleur,
                foregroundColor: Colors.white,
                disabledBackgroundColor: AppColors.border,
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                elevation: 0,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
            OutlinedButton.icon(
              onPressed: _gps ? null : _maPosition,
              icon: _gps
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: widget.couleur),
                    )
                  : const Icon(Icons.my_location, size: 18),
              label: Text(
                'Ma position',
                style: GoogleFonts.poppins(
                    fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: widget.couleur,
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                side: BorderSide(color: widget.couleur.withValues(alpha: 0.5)),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
        ),
        if (adresseChangee) ...[
          const SizedBox(height: 8),
          Text(
            "L'adresse a changé : appuyez sur « Localiser » pour mettre la carte à jour.",
            style: GoogleFonts.poppins(
                fontSize: 11, color: AppColors.amber, height: 1.4),
          ),
        ],
      ],
    );
  }

  Widget _buildInformations() {
    final e = _epingle;
    final petit = GoogleFonts.poppins(
        fontSize: 11.5, color: AppColors.textSecond, height: 1.4);

    final enfants = <Widget>[];

    if (e != null) {
      enfants.add(Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.place, size: 15, color: widget.couleur),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              _libelle ?? 'Repère placé sur la carte',
              style: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
                height: 1.4,
              ),
            ),
          ),
        ],
      ));
      enfants.add(Row(
        children: [
          Expanded(
            child: Text(
              '${e.latitude.toStringAsFixed(5)}, ${e.longitude.toStringAsFixed(5)}',
              style: GoogleFonts.poppins(
                  fontSize: 11, color: AppColors.textMuted),
            ),
          ),
          TextButton(
            onPressed: _retirer,
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: AppColors.red,
            ),
            child: Text('Retirer le repère',
                style: GoogleFonts.poppins(
                    fontSize: 11.5, fontWeight: FontWeight.w600)),
          ),
        ],
      ));
    }

    final message = _message;
    if (message != null) {
      enfants.add(Text(
        message,
        style: _messageErreur
            ? GoogleFonts.poppins(
                fontSize: 11.5, color: AppColors.red, height: 1.4)
            : petit,
      ));
    }

    if (enfants.isEmpty) {
      enfants.add(Text(
        "Saisissez l'adresse puis appuyez sur « Localiser sur la carte », "
        'ou touchez la carte pour poser le repère vous-même.',
        style: petit,
      ));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: enfants,
    );
  }

  // ── Colonne « carte » ──────────────────────────────────────

  Widget _buildCarte(double hauteur) {
    final e = _epingle;

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        height: hauteur,
        child: Stack(
          fit: StackFit.expand,
          children: [
            FlutterMap(
              mapController: _carte,
              options: MapOptions(
                initialCenter: _centre,
                initialZoom: _zoomInitial,
                minZoom: 3,
                maxZoom: 19,
                // Pas de zoom à la molette : sur le web, elle sert à faire défiler la page
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all &
                      ~InteractiveFlag.rotate &
                      ~InteractiveFlag.scrollWheelZoom,
                ),
                onTap: (tapPosition, point) =>
                    _poser(point.latitude, point.longitude),
              ),
              children: [
                tuilesOsm(),
                if (e != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: LatLng(e.latitude, e.longitude),
                        width: 44,
                        height: 44,
                        alignment: Alignment.topCenter,
                        child: EpingleCarte(couleur: widget.couleur),
                      ),
                    ],
                  ),
              ],
            ),
            if (e == null)
              Positioned(
                left: 8,
                top: 8,
                right: 58,
                child: IgnorePointer(
                  child: Wrap(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.black87,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          'Touchez la carte pour poser le repère',
                          style: GoogleFonts.poppins(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w500,
                              color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Positioned(
              right: 8,
              top: 8,
              child: BoutonsZoom(controleur: _carte),
            ),
            const Positioned(
              right: 0,
              bottom: 0,
              child: AttributionOsm(complement: 'Recherche : Nominatim'),
            ),
          ],
        ),
      ),
    );
  }
}