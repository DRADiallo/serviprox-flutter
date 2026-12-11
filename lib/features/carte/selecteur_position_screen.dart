// lib/features/carte/selecteur_position_recherche_screen.dart
//
// Écran « Choisir sur la carte » AVEC RECHERCHE PAR NOM DE LIEU.
//
// Pour qui ne maîtrise pas la carte, ou dont l'atelier n'est pas là où il se trouve
// en ce moment (il habite une zone, travaille dans une autre) :
//   1. il tape un quartier, un village ou une ville, puis Entrée (ou la loupe) ;
//   2. il touche un des lieux proposés → la carte se place dessus ;
//   3. • lieu précis (commerce, rue…) : l'épingle se pose toute seule ;
//      • lieu vaste (quartier, ville…) : on montre la zone, il touche l'endroit exact ;
//   4. « Valider » renvoie un PositionGps à l'écran précédent (Navigator.pop).
// Le toucher sur la carte et le bouton « Ma position » (GPS) fonctionnent toujours.
//
// Rien n'est envoyé au serveur ServiProx ici : c'est l'écran « Présentation de mon service »
// qui enregistre la position avec le reste (même PUT /api/vitrine/prestataires/{id}/profil).
// La recherche interroge Nominatim (OpenStreetMap) : voir core/services/geocodage_service.dart.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';

import '../../core/constants/app_colors.dart';
import '../../core/services/geo_service.dart';
import '../../core/services/geocodage_service.dart';
import 'osm_widgets.dart';

class SelecteurPositionRechercheScreen extends StatefulWidget {
  /// Position déjà enregistrée (la carte s'ouvre dessus) ; null = pas encore de position
  final double? latitude;
  final double? longitude;
  final String titre;
  final Color couleur;

  const SelecteurPositionRechercheScreen({
    super.key,
    this.latitude,
    this.longitude,
    this.titre = 'Position de ma place / mon atelier',
    this.couleur = AppColors.green,
  });

  @override
  State<SelecteurPositionRechercheScreen> createState() =>
      _SelecteurPositionRechercheScreenState();
}

class _SelecteurPositionRechercheScreenState
    extends State<SelecteurPositionRechercheScreen> {
  final MapController _carte = MapController();
  final TextEditingController _champ = TextEditingController();
  final FocusNode _focus = FocusNode();

  // Position retenue (l'épingle) ; null = pas encore d'épingle
  PositionGps? _choix;

  // Nom du lieu quand l'épingle vient d'un résultat de recherche
  String? _libelleChoix;

  // Lieu trop vaste pour une épingle automatique (quartier, ville…) : la carte montre la zone
  LieuTrouve? _zoneAffichee;

  bool _gpsEnCours = false;

  bool _rechercheEnCours = false;
  List<LieuTrouve> _resultats = const <LieuTrouve>[];
  String? _messageRecherche;

  @override
  void initState() {
    super.initState();
    final lat = widget.latitude;
    final lng = widget.longitude;
    if (lat != null && lng != null) {
      _choix = PositionGps(lat, lng);
    }
  }

  @override
  void dispose() {
    _champ.dispose();
    _focus.dispose();
    super.dispose();
  }

  // Un seul endroit change l'état « épingle / zone / liste de résultats » :
  // ce que la carte montre et ce que dit le panneau du bas restent toujours d'accord.
  void _appliquerChoix(PositionGps? point, {String? libelle, LieuTrouve? zone}) {
    setState(() {
      _choix = point;
      _libelleChoix = libelle;
      _zoneAffichee = zone;
      _resultats = const <LieuTrouve>[];
      _messageRecherche = null;
    });
  }

  // Un toucher sur la carte pose (ou déplace) l'épingle
  void _poser(double latitude, double longitude) {
    _focus.unfocus();
    _appliquerChoix(PositionGps.depuisCarte(latitude, longitude));
  }

  Future<void> _utiliserMaPosition() async {
    if (_gpsEnCours) return;
    _focus.unfocus();
    setState(() => _gpsEnCours = true);
    try {
      final gps = await GeoService.positionActuelle();
      if (!mounted) return;
      final point = PositionGps.depuisCarte(gps.latitude, gps.longitude);
      _appliquerChoix(point);
      _carte.move(LatLng(point.latitude, point.longitude), 17);
    } on GeoException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _gpsEnCours = false);
    }
  }

  // ── Recherche d'un lieu par son nom ──────────────────────────

  Future<void> _rechercher() async {
    if (_rechercheEnCours) return;
    final saisie = _champ.text;
    _focus.unfocus();
    setState(() {
      _rechercheEnCours = true;
      _resultats = const <LieuTrouve>[];
      _messageRecherche = null;
    });

    var lieux = const <LieuTrouve>[];
    String? message;
    try {
      lieux = await GeocodageService.rechercher(saisie);
      if (lieux.isEmpty) {
        final requete = GeocodageService.normaliserRequete(saisie);
        message = 'Aucun lieu trouvé pour « $requete ». '
            'Essayez un autre nom, ou ajoutez la ville (ex. : Santhiaba, Ziguinchor).';
      }
    } on GeocodageException catch (e) {
      message = e.message;
    } catch (_) {
      message = 'Recherche impossible pour le moment. '
          'Vous pouvez toucher directement la carte.';
    }

    if (!mounted) return;
    setState(() {
      _rechercheEnCours = false;
      _resultats = lieux;
      _messageRecherche = message;
    });
  }

  void _viderRecherche() {
    _champ.clear();
    setState(() {
      _resultats = const <LieuTrouve>[];
      _messageRecherche = null;
    });
  }

  // Un lieu choisi dans la liste : la carte s'y place.
  // Précis (commerce, rue…) → épingle automatique ; vaste (quartier, ville…) → on montre la zone.
  void _choisirLieu(LieuTrouve lieu) {
    _focus.unfocus();
    _carte.move(LatLng(lieu.latitude, lieu.longitude), lieu.zoomConseille);
    if (lieu.estPrecis) {
      final detail = lieu.detail.isEmpty ? '' : ', ${lieu.detail}';
      _appliquerChoix(lieu.position, libelle: '${lieu.titre}$detail');
    } else {
      _appliquerChoix(null, zone: lieu);
    }
  }

  void _valider() {
    final choix = _choix;
    if (choix == null) return;
    Navigator.pop(context, choix);
  }

  // ── Affichage ────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final choix = _choix;
    final haut = MediaQuery.of(context).padding.top;
    final centre = choix != null
        ? LatLng(choix.latitude, choix.longitude)
        : LatLng(GeoService.dakarLatitude, GeoService.dakarLongitude);

    return Scaffold(
      backgroundColor: AppColors.background,
      // Le clavier recouvre le bas de l'écran au lieu de rétrécir la carte
      resizeToAvoidBottomInset: false,
      body: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, contraintes) {
                // Hauteur laissée à la liste des résultats, sous la barre de recherche
                final reste = contraintes.maxHeight - haut - 150;
                final hauteurListe = math.max(0.0, math.min(300.0, reste));

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    FlutterMap(
                      mapController: _carte,
                      options: MapOptions(
                        initialCenter: centre,
                        initialZoom: choix != null ? 16 : 12,
                        minZoom: 3,
                        maxZoom: 19,
                        interactionOptions: const InteractionOptions(
                          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                        ),
                        onTap: (tapPosition, point) =>
                            _poser(point.latitude, point.longitude),
                      ),
                      children: [
                        tuilesOsm(),
                        if (choix != null)
                          MarkerLayer(
                            markers: [
                              Marker(
                                point: LatLng(choix.latitude, choix.longitude),
                                width: 44,
                                height: 44,
                                alignment: Alignment.topCenter,
                                child: EpingleCarte(couleur: widget.couleur),
                              ),
                            ],
                          ),
                      ],
                    ),

                    // Retour + titre, barre de recherche, résultats
                    Positioned(
                      top: haut + 8,
                      left: 12,
                      right: 12,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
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
                          const SizedBox(height: 10),
                          _buildBarreRecherche(),
                          _buildResultats(hauteurListe),
                        ],
                      ),
                    ),

                    // Zoom + / − (en bas à droite, au-dessus de la mention OpenStreetMap)
                    Positioned(
                      right: 12,
                      bottom: 34,
                      child: BoutonsZoom(controleur: _carte),
                    ),

                    // Mentions obligatoires OpenStreetMap
                    const Positioned(
                      right: 0,
                      bottom: 0,
                      child: AttributionOsm(complement: 'Recherche : Nominatim'),
                    ),
                  ],
                );
              },
            ),
          ),
          _buildPanneau(),
        ],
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
          widget.titre,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Widget _buildBarreRecherche() {
    return Row(
      children: [
        Expanded(
          child: Material(
            color: Colors.white,
            elevation: 3,
            borderRadius: BorderRadius.circular(24),
            child: SizedBox(
              height: 48,
              child: Row(
                children: [
                  const SizedBox(width: 14),
                  const Icon(Icons.search, size: 20, color: AppColors.textMuted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _champ,
                      focusNode: _focus,
                      textInputAction: TextInputAction.search,
                      textCapitalization: TextCapitalization.words,
                      // Les noms de quartiers et de villages sont « corrigés » à tort par les claviers
                      autocorrect: false,
                      onSubmitted: (_) => _rechercher(),
                      // Le texte change : les anciens résultats ne correspondent plus
                      onChanged: (_) => setState(() {
                        _resultats = const <LieuTrouve>[];
                        _messageRecherche = null;
                      }),
                      style: GoogleFonts.poppins(
                          fontSize: 13, color: AppColors.textPrimary),
                      decoration: InputDecoration.collapsed(
                        hintText: 'Quartier, village ou ville (ex. : Santhiaba)',
                        hintStyle: GoogleFonts.poppins(
                            fontSize: 12.5, color: AppColors.textMuted),
                      ),
                    ),
                  ),
                  if (_champ.text.isNotEmpty)
                    IconButton(
                      tooltip: 'Effacer',
                      icon: const Icon(Icons.close,
                          size: 18, color: AppColors.textMuted),
                      onPressed: _viderRecherche,
                    )
                  else
                    const SizedBox(width: 14),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        _buildBoutonRechercher(),
      ],
    );
  }

  Widget _buildBoutonRechercher() {
    return Tooltip(
      message: 'Rechercher',
      child: Material(
        color: widget.couleur,
        elevation: 3,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: _rechercheEnCours ? null : _rechercher,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: _rechercheEnCours
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.search, size: 22, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }

  // Liste des lieux trouvés, ou message (rien trouvé / erreur)
  Widget _buildResultats(double hauteurMax) {
    final message = _messageRecherche;
    if (_resultats.isEmpty && message == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: hauteurMax),
        child: Material(
          color: Colors.white,
          elevation: 4,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: _resultats.isNotEmpty
              ? ListView.separated(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: _resultats.length,
                  separatorBuilder: (context, index) => const Divider(
                      height: 1, thickness: 1, color: AppColors.border),
                  itemBuilder: (context, index) =>
                      _buildLigneResultat(_resultats[index]),
                )
              : Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.info_outline,
                          size: 18, color: AppColors.textMuted),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          message ?? '',
                          style: GoogleFonts.poppins(
                              fontSize: 12, color: AppColors.textSecond),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildLigneResultat(LieuTrouve lieu) {
    return InkWell(
      onTap: () => _choisirLieu(lieu),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(Icons.place_outlined, size: 20, color: widget.couleur),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    lieu.titre,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary),
                  ),
                  if (lieu.detail.isNotEmpty)
                    Text(
                      lieu.detail,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                          fontSize: 11, color: AppColors.textMuted),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPanneau() {
    final choix = _choix;
    final zone = _zoneAffichee;
    final libelle = _libelleChoix;

    final IconData icone;
    final Color couleurIcone;
    final String principal;
    String? secondaire;

    if (choix != null) {
      final coordonnees = '${choix.latitude.toStringAsFixed(5)}, '
          '${choix.longitude.toStringAsFixed(5)}';
      icone = Icons.location_on;
      couleurIcone = widget.couleur;
      if (libelle != null) {
        principal = 'Position choisie : $libelle';
        secondaire = '$coordonnees · touchez la carte pour la déplacer';
      } else {
        principal = 'Position choisie : $coordonnees';
      }
    } else if (zone != null) {
      icone = Icons.touch_app;
      couleurIcone = AppColors.textMuted;
      principal = 'Zone affichée : ${zone.titre}';
      secondaire = "Touchez la carte à l'endroit exact de votre atelier.";
    } else {
      icone = Icons.touch_app;
      couleurIcone = AppColors.textMuted;
      principal = 'Touchez la carte pour placer votre atelier';
      secondaire = 'Ou cherchez un quartier, un village, une ville ci-dessus.';
    }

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
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icone, size: 18, color: couleurIcone),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          principal,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                              fontSize: 12, color: AppColors.textSecond),
                        ),
                        if (secondaire != null)
                          Text(
                            secondaire,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                                fontSize: 11, color: AppColors.textMuted),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: OutlinedButton.icon(
                        onPressed: _gpsEnCours ? null : _utiliserMaPosition,
                        icon: _gpsEnCours
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.my_location, size: 18),
                        label: Text('Ma position',
                            style: GoogleFonts.poppins(
                                fontWeight: FontWeight.w600, fontSize: 13)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: widget.couleur,
                          side: BorderSide(color: widget.couleur),
                          minimumSize: const Size(0, 48),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: ElevatedButton(
                        onPressed: choix == null ? null : _valider,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: widget.couleur,
                          foregroundColor: Colors.white,
                        ),
                        child: Text('Valider',
                            style:
                                GoogleFonts.poppins(fontWeight: FontWeight.w600)),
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
}

// // lib/features/carte/selecteur_position_recherche_screen.dart
// //
// // Écran « Choisir sur la carte » AVEC RECHERCHE PAR NOM DE LIEU.
// //
// // Pour qui ne maîtrise pas la carte, ou dont l'atelier n'est pas là où il se trouve
// // en ce moment (il habite une zone, travaille dans une autre) :
// //   1. il tape un quartier, un village ou une ville, puis Entrée (ou la loupe) ;
// //   2. il touche un des lieux proposés → la carte se place dessus ;
// //   3. • lieu précis (commerce, rue…) : l'épingle se pose toute seule ;
// //      • lieu vaste (quartier, ville…) : on montre la zone, il touche l'endroit exact ;
// //   4. « Valider » renvoie un PositionGps à l'écran précédent (Navigator.pop).
// // Le toucher sur la carte et le bouton « Ma position » (GPS) fonctionnent toujours.
// //
// // Rien n'est envoyé au serveur ServiProx ici : c'est l'écran « Présentation de mon service »
// // qui enregistre la position avec le reste (même PUT /api/vitrine/prestataires/{id}/profil).
// // La recherche interroge Nominatim (OpenStreetMap) : voir core/services/geocodage_service.dart.

// import 'dart:math' as math;

// import 'package:flutter/material.dart';
// import 'package:flutter_map/flutter_map.dart';
// import 'package:google_fonts/google_fonts.dart';
// import 'package:latlong2/latlong.dart';

// import '../../core/constants/app_colors.dart';
// import '../../core/services/geo_service.dart';
// import '../../core/services/geocodage_service.dart';
// import 'osm_widgets.dart';

// class SelecteurPositionRechercheScreen extends StatefulWidget {
//   /// Position déjà enregistrée (la carte s'ouvre dessus) ; null = pas encore de position
//   final double? latitude;
//   final double? longitude;
//   final String titre;
//   final Color couleur;

//   const SelecteurPositionRechercheScreen({
//     super.key,
//     this.latitude,
//     this.longitude,
//     this.titre = 'Position de ma place / mon atelier',
//     this.couleur = AppColors.green,
//   });

//   @override
//   State<SelecteurPositionRechercheScreen> createState() =>
//       _SelecteurPositionRechercheScreenState();
// }

// class _SelecteurPositionRechercheScreenState
//     extends State<SelecteurPositionRechercheScreen> {
//   final MapController _carte = MapController();
//   final TextEditingController _champ = TextEditingController();
//   final FocusNode _focus = FocusNode();

//   // Position retenue (l'épingle) ; null = pas encore d'épingle
//   PositionGps? _choix;

//   // Nom du lieu quand l'épingle vient d'un résultat de recherche
//   String? _libelleChoix;

//   // Lieu trop vaste pour une épingle automatique (quartier, ville…) : la carte montre la zone
//   LieuTrouve? _zoneAffichee;

//   bool _gpsEnCours = false;

//   bool _rechercheEnCours = false;
//   List<LieuTrouve> _resultats = const <LieuTrouve>[];
//   String? _messageRecherche;

//   @override
//   void initState() {
//     super.initState();
//     final lat = widget.latitude;
//     final lng = widget.longitude;
//     if (lat != null && lng != null) {
//       _choix = PositionGps(lat, lng);
//     }
//   }

//   @override
//   void dispose() {
//     _champ.dispose();
//     _focus.dispose();
//     super.dispose();
//   }

//   // Un seul endroit change l'état « épingle / zone / liste de résultats » :
//   // ce que la carte montre et ce que dit le panneau du bas restent toujours d'accord.
//   void _appliquerChoix(PositionGps? point, {String? libelle, LieuTrouve? zone}) {
//     setState(() {
//       _choix = point;
//       _libelleChoix = libelle;
//       _zoneAffichee = zone;
//       _resultats = const <LieuTrouve>[];
//       _messageRecherche = null;
//     });
//   }

//   // Un toucher sur la carte pose (ou déplace) l'épingle
//   void _poser(double latitude, double longitude) {
//     _focus.unfocus();
//     _appliquerChoix(PositionGps.depuisCarte(latitude, longitude));
//   }

//   Future<void> _utiliserMaPosition() async {
//     if (_gpsEnCours) return;
//     _focus.unfocus();
//     setState(() => _gpsEnCours = true);
//     try {
//       final gps = await GeoService.positionActuelle();
//       if (!mounted) return;
//       final point = PositionGps.depuisCarte(gps.latitude, gps.longitude);
//       _appliquerChoix(point);
//       _carte.move(LatLng(point.latitude, point.longitude), 17);
//     } on GeoException catch (e) {
//       if (!mounted) return;
//       ScaffoldMessenger.of(context)
//           .showSnackBar(SnackBar(content: Text(e.message)));
//     } finally {
//       if (mounted) setState(() => _gpsEnCours = false);
//     }
//   }

//   // ── Recherche d'un lieu par son nom ──────────────────────────

//   Future<void> _rechercher() async {
//     if (_rechercheEnCours) return;
//     final saisie = _champ.text;
//     _focus.unfocus();
//     setState(() {
//       _rechercheEnCours = true;
//       _resultats = const <LieuTrouve>[];
//       _messageRecherche = null;
//     });

//     var lieux = const <LieuTrouve>[];
//     String? message;
//     try {
//       lieux = await GeocodageService.rechercher(saisie);
//       if (lieux.isEmpty) {
//         final requete = GeocodageService.normaliserRequete(saisie);
//         message = 'Aucun lieu trouvé pour « $requete ». '
//             'Essayez un autre nom, ou ajoutez la ville (ex. : Santhiaba, Ziguinchor).';
//       }
//     } on GeocodageException catch (e) {
//       message = e.message;
//     } catch (_) {
//       message = 'Recherche impossible pour le moment. '
//           'Vous pouvez toucher directement la carte.';
//     }

//     if (!mounted) return;
//     setState(() {
//       _rechercheEnCours = false;
//       _resultats = lieux;
//       _messageRecherche = message;
//     });
//   }

//   void _viderRecherche() {
//     _champ.clear();
//     setState(() {
//       _resultats = const <LieuTrouve>[];
//       _messageRecherche = null;
//     });
//   }

//   // Un lieu choisi dans la liste : la carte s'y place.
//   // Précis (commerce, rue…) → épingle automatique ; vaste (quartier, ville…) → on montre la zone.
//   void _choisirLieu(LieuTrouve lieu) {
//     _focus.unfocus();
//     _carte.move(LatLng(lieu.latitude, lieu.longitude), lieu.zoomConseille);
//     if (lieu.estPrecis) {
//       final detail = lieu.detail.isEmpty ? '' : ', ${lieu.detail}';
//       _appliquerChoix(lieu.position, libelle: '${lieu.titre}$detail');
//     } else {
//       _appliquerChoix(null, zone: lieu);
//     }
//   }

//   void _valider() {
//     final choix = _choix;
//     if (choix == null) return;
//     Navigator.pop(context, choix);
//   }

//   // ── Affichage ────────────────────────────────────────────────

//   @override
//   Widget build(BuildContext context) {
//     final choix = _choix;
//     final haut = MediaQuery.of(context).padding.top;
//     final centre = choix != null
//         ? LatLng(choix.latitude, choix.longitude)
//         : LatLng(GeoService.dakarLatitude, GeoService.dakarLongitude);

//     return Scaffold(
//       backgroundColor: AppColors.background,
//       // Le clavier recouvre le bas de l'écran au lieu de rétrécir la carte
//       resizeToAvoidBottomInset: false,
//       body: Column(
//         children: [
//           Expanded(
//             child: LayoutBuilder(
//               builder: (context, contraintes) {
//                 // Hauteur laissée à la liste des résultats, sous la barre de recherche
//                 final reste = contraintes.maxHeight - haut - 150;
//                 final hauteurListe = math.max(0.0, math.min(300.0, reste));

//                 return Stack(
//                   fit: StackFit.expand,
//                   children: [
//                     FlutterMap(
//                       mapController: _carte,
//                       options: MapOptions(
//                         initialCenter: centre,
//                         initialZoom: choix != null ? 16 : 12,
//                         minZoom: 3,
//                         maxZoom: 19,
//                         interactionOptions: const InteractionOptions(
//                           flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
//                         ),
//                         onTap: (tapPosition, point) =>
//                             _poser(point.latitude, point.longitude),
//                       ),
//                       children: [
//                         tuilesOsm(),
//                         if (choix != null)
//                           MarkerLayer(
//                             markers: [
//                               Marker(
//                                 point: LatLng(choix.latitude, choix.longitude),
//                                 width: 44,
//                                 height: 44,
//                                 alignment: Alignment.topCenter,
//                                 child: EpingleCarte(couleur: widget.couleur),
//                               ),
//                             ],
//                           ),
//                       ],
//                     ),

//                     // Retour + titre, barre de recherche, résultats
//                     Positioned(
//                       top: haut + 8,
//                       left: 12,
//                       right: 12,
//                       child: Column(
//                         mainAxisSize: MainAxisSize.min,
//                         crossAxisAlignment: CrossAxisAlignment.stretch,
//                         children: [
//                           Row(
//                             children: [
//                               BoutonRondCarte(
//                                 icone: Icons.arrow_back_ios_new,
//                                 infobulle: 'Retour',
//                                 onTap: () => Navigator.pop(context),
//                               ),
//                               const SizedBox(width: 10),
//                               Expanded(child: _buildTitre()),
//                             ],
//                           ),
//                           const SizedBox(height: 10),
//                           _buildBarreRecherche(),
//                           _buildResultats(hauteurListe),
//                         ],
//                       ),
//                     ),

//                     // Zoom + / − (en bas à droite, au-dessus de la mention OpenStreetMap)
//                     Positioned(
//                       right: 12,
//                       bottom: 34,
//                       child: BoutonsZoom(controleur: _carte),
//                     ),

//                     // Mentions obligatoires OpenStreetMap
//                     const Positioned(
//                       right: 0,
//                       bottom: 0,
//                       child: AttributionOsm(complement: 'Recherche : Nominatim'),
//                     ),
//                   ],
//                 );
//               },
//             ),
//           ),
//           _buildPanneau(),
//         ],
//       ),
//     );
//   }

//   Widget _buildTitre() {
//     return Material(
//       color: Colors.white,
//       elevation: 3,
//       borderRadius: BorderRadius.circular(21),
//       child: Container(
//         height: 42,
//         alignment: Alignment.centerLeft,
//         padding: const EdgeInsets.symmetric(horizontal: 14),
//         child: Text(
//           widget.titre,
//           maxLines: 1,
//           overflow: TextOverflow.ellipsis,
//           style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600),
//         ),
//       ),
//     );
//   }

//   Widget _buildBarreRecherche() {
//     return Row(
//       children: [
//         Expanded(
//           child: Material(
//             color: Colors.white,
//             elevation: 3,
//             borderRadius: BorderRadius.circular(24),
//             child: SizedBox(
//               height: 48,
//               child: Row(
//                 children: [
//                   const SizedBox(width: 14),
//                   const Icon(Icons.search, size: 20, color: AppColors.textMuted),
//                   const SizedBox(width: 8),
//                   Expanded(
//                     child: TextField(
//                       controller: _champ,
//                       focusNode: _focus,
//                       textInputAction: TextInputAction.search,
//                       textCapitalization: TextCapitalization.words,
//                       // Les noms de quartiers et de villages sont « corrigés » à tort par les claviers
//                       autocorrect: false,
//                       onSubmitted: (_) => _rechercher(),
//                       // Le texte change : les anciens résultats ne correspondent plus
//                       onChanged: (_) => setState(() {
//                         _resultats = const <LieuTrouve>[];
//                         _messageRecherche = null;
//                       }),
//                       style: GoogleFonts.poppins(
//                           fontSize: 13, color: AppColors.textPrimary),
//                       decoration: InputDecoration.collapsed(
//                         hintText: 'Quartier, village ou ville (ex. : Santhiaba)',
//                         hintStyle: GoogleFonts.poppins(
//                             fontSize: 12.5, color: AppColors.textMuted),
//                       ),
//                     ),
//                   ),
//                   if (_champ.text.isNotEmpty)
//                     IconButton(
//                       tooltip: 'Effacer',
//                       icon: const Icon(Icons.close,
//                           size: 18, color: AppColors.textMuted),
//                       onPressed: _viderRecherche,
//                     )
//                   else
//                     const SizedBox(width: 14),
//                 ],
//               ),
//             ),
//           ),
//         ),
//         const SizedBox(width: 8),
//         _buildBoutonRechercher(),
//       ],
//     );
//   }

//   Widget _buildBoutonRechercher() {
//     return Tooltip(
//       message: 'Rechercher',
//       child: Material(
//         color: widget.couleur,
//         elevation: 3,
//         shape: const CircleBorder(),
//         child: InkWell(
//           customBorder: const CircleBorder(),
//           onTap: _rechercheEnCours ? null : _rechercher,
//           child: SizedBox(
//             width: 48,
//             height: 48,
//             child: Center(
//               child: _rechercheEnCours
//                   ? const SizedBox(
//                       width: 20,
//                       height: 20,
//                       child: CircularProgressIndicator(
//                           strokeWidth: 2, color: Colors.white),
//                     )
//                   : const Icon(Icons.search, size: 22, color: Colors.white),
//             ),
//           ),
//         ),
//       ),
//     );
//   }

//   // Liste des lieux trouvés, ou message (rien trouvé / erreur)
//   Widget _buildResultats(double hauteurMax) {
//     final message = _messageRecherche;
//     if (_resultats.isEmpty && message == null) return const SizedBox.shrink();

//     return Padding(
//       padding: const EdgeInsets.only(top: 8),
//       child: ConstrainedBox(
//         constraints: BoxConstraints(maxHeight: hauteurMax),
//         child: Material(
//           color: Colors.white,
//           elevation: 4,
//           borderRadius: BorderRadius.circular(14),
//           clipBehavior: Clip.antiAlias,
//           child: _resultats.isNotEmpty
//               ? ListView.separated(
//                   shrinkWrap: true,
//                   padding: EdgeInsets.zero,
//                   itemCount: _resultats.length,
//                   separatorBuilder: (context, index) => const Divider(
//                       height: 1, thickness: 1, color: AppColors.border),
//                   itemBuilder: (context, index) =>
//                       _buildLigneResultat(_resultats[index]),
//                 )
//               : Padding(
//                   padding: const EdgeInsets.all(14),
//                   child: Row(
//                     crossAxisAlignment: CrossAxisAlignment.start,
//                     children: [
//                       const Icon(Icons.info_outline,
//                           size: 18, color: AppColors.textMuted),
//                       const SizedBox(width: 10),
//                       Expanded(
//                         child: Text(
//                           message ?? '',
//                           style: GoogleFonts.poppins(
//                               fontSize: 12, color: AppColors.textSecond),
//                         ),
//                       ),
//                     ],
//                   ),
//                 ),
//         ),
//       ),
//     );
//   }

//   Widget _buildLigneResultat(LieuTrouve lieu) {
//     return InkWell(
//       onTap: () => _choisirLieu(lieu),
//       child: Padding(
//         padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
//         child: Row(
//           crossAxisAlignment: CrossAxisAlignment.start,
//           children: [
//             Padding(
//               padding: const EdgeInsets.only(top: 1),
//               child: Icon(Icons.place_outlined, size: 20, color: widget.couleur),
//             ),
//             const SizedBox(width: 10),
//             Expanded(
//               child: Column(
//                 crossAxisAlignment: CrossAxisAlignment.start,
//                 children: [
//                   Text(
//                     lieu.titre,
//                     maxLines: 1,
//                     overflow: TextOverflow.ellipsis,
//                     style: GoogleFonts.poppins(
//                         fontSize: 13,
//                         fontWeight: FontWeight.w600,
//                         color: AppColors.textPrimary),
//                   ),
//                   if (lieu.detail.isNotEmpty)
//                     Text(
//                       lieu.detail,
//                       maxLines: 2,
//                       overflow: TextOverflow.ellipsis,
//                       style: GoogleFonts.poppins(
//                           fontSize: 11, color: AppColors.textMuted),
//                     ),
//                 ],
//               ),
//             ),
//           ],
//         ),
//       ),
//     );
//   }

//   Widget _buildPanneau() {
//     final choix = _choix;
//     final zone = _zoneAffichee;
//     final libelle = _libelleChoix;

//     final IconData icone;
//     final Color couleurIcone;
//     final String principal;
//     String? secondaire;

//     if (choix != null) {
//       final coordonnees = '${choix.latitude.toStringAsFixed(5)}, '
//           '${choix.longitude.toStringAsFixed(5)}';
//       icone = Icons.location_on;
//       couleurIcone = widget.couleur;
//       if (libelle != null) {
//         principal = 'Position choisie : $libelle';
//         secondaire = '$coordonnees · touchez la carte pour la déplacer';
//       } else {
//         principal = 'Position choisie : $coordonnees';
//       }
//     } else if (zone != null) {
//       icone = Icons.touch_app;
//       couleurIcone = AppColors.textMuted;
//       principal = 'Zone affichée : ${zone.titre}';
//       secondaire = "Touchez la carte à l'endroit exact de votre atelier.";
//     } else {
//       icone = Icons.touch_app;
//       couleurIcone = AppColors.textMuted;
//       principal = 'Touchez la carte pour placer votre atelier';
//       secondaire = 'Ou cherchez un quartier, un village, une ville ci-dessus.';
//     }

//     return Container(
//       width: double.infinity,
//       decoration: const BoxDecoration(
//         color: Colors.white,
//         boxShadow: [
//           BoxShadow(
//               color: Colors.black12, blurRadius: 10, offset: Offset(0, -2)),
//         ],
//       ),
//       child: SafeArea(
//         top: false,
//         child: Padding(
//           padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
//           child: Column(
//             mainAxisSize: MainAxisSize.min,
//             crossAxisAlignment: CrossAxisAlignment.start,
//             children: [
//               Row(
//                 crossAxisAlignment: CrossAxisAlignment.start,
//                 children: [
//                   Icon(icone, size: 18, color: couleurIcone),
//                   const SizedBox(width: 8),
//                   Expanded(
//                     child: Column(
//                       crossAxisAlignment: CrossAxisAlignment.start,
//                       children: [
//                         Text(
//                           principal,
//                           maxLines: 2,
//                           overflow: TextOverflow.ellipsis,
//                           style: GoogleFonts.poppins(
//                               fontSize: 12, color: AppColors.textSecond),
//                         ),
//                         if (secondaire != null)
//                           Text(
//                             secondaire,
//                             maxLines: 2,
//                             overflow: TextOverflow.ellipsis,
//                             style: GoogleFonts.poppins(
//                                 fontSize: 11, color: AppColors.textMuted),
//                           ),
//                       ],
//                     ),
//                   ),
//                 ],
//               ),
//               const SizedBox(height: 12),
//               Row(
//                 children: [
//                   Expanded(
//                     child: SizedBox(
//                       height: 48,
//                       child: OutlinedButton.icon(
//                         onPressed: _gpsEnCours ? null : _utiliserMaPosition,
//                         icon: _gpsEnCours
//                             ? const SizedBox(
//                                 width: 16,
//                                 height: 16,
//                                 child: CircularProgressIndicator(strokeWidth: 2),
//                               )
//                             : const Icon(Icons.my_location, size: 18),
//                         label: Text('Ma position',
//                             style: GoogleFonts.poppins(
//                                 fontWeight: FontWeight.w600, fontSize: 13)),
//                         style: OutlinedButton.styleFrom(
//                           foregroundColor: widget.couleur,
//                           side: BorderSide(color: widget.couleur),
//                           minimumSize: const Size(0, 48),
//                         ),
//                       ),
//                     ),
//                   ),
//                   const SizedBox(width: 10),
//                   Expanded(
//                     child: SizedBox(
//                       height: 48,
//                       child: ElevatedButton(
//                         onPressed: choix == null ? null : _valider,
//                         style: ElevatedButton.styleFrom(
//                           backgroundColor: widget.couleur,
//                           foregroundColor: Colors.white,
//                         ),
//                         child: Text('Valider',
//                             style:
//                                 GoogleFonts.poppins(fontWeight: FontWeight.w600)),
//                       ),
//                     ),
//                   ),
//                 ],
//               ),
//             ],
//           ),
//         ),
//       ),
//     );
//   }
// }

