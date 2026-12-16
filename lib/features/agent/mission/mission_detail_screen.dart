// ═══════════════════════════════════════════════════════════════════
// Détail d'une mission : carte, itinéraire en direct, étapes, preuves, incident
// ═══════════════════════════════════════════════════════════════════
//
// UN SEUL écran pour TOUTES les missions (collecte, livraison, prise en charge,
// intervention sur site, soins à domicile…). Il ne sait pas de quel service il s'agit :
//   • les libellés, l'ordre des étapes, la photo exigée, le chronomètre viennent de la
//     Couche 2, déjà préparés par le serveur (MissionAgent) ;
//   • la carte montre l'agent (position en direct), le lieu visé en ce moment
//     (« pointCourant », qui change de lieu au fil des étapes) et l'itinéraire routier ;
//   • le bouton du bas valide TOUJOURS l'étape suivante, dans l'ordre : le serveur refuse
//     de sauter une étape ou de valider sans la preuve exigée.
//
// Itinéraire : serveur public OSRM, recalculé seulement si le lieu visé change ou si
// l'agent s'est déplacé de plus de 150 m depuis 30 s (pour respecter ce service gratuit).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/auth_storage.dart';
import '../../../core/services/geo_service.dart';
import '../../../core/services/geocodage_service.dart';
import '../../../core/services/itineraire_service.dart';
import '../../../core/widgets/contenu_declare.dart';
import '../../carte/osm_widgets.dart';
import '../../carte/selecteur_position_screen.dart';
import '../photo_preuve_screen.dart';
import 'mission_actions.dart';
import 'mission_agent_api.dart';
import 'mission_modeles.dart';
import 'mission_style.dart';
import 'mission_widgets.dart';
import 'missions_controller.dart';
import 'suivi_position_agent.dart';

class MissionDetailScreen extends StatefulWidget {
  final int affectationId;

  /// Copie déjà connue (affichage immédiat pendant le rechargement).
  final MissionAgent? initiale;

  /// Pour que la liste se mette à jour dès qu'une action réussit.
  final MissionsController? controleur;

  const MissionDetailScreen({
    super.key,
    required this.affectationId,
    this.initiale,
    this.controleur,
  });

  @override
  State<MissionDetailScreen> createState() => _MissionDetailScreenState();
}

class _MissionDetailScreenState extends State<MissionDetailScreen> {
  /// Distance en dessous de laquelle on considère l'agent « sur place ».
  static const double _rayonArriveeMetres = 150;

  MissionAgent? _mission;
  String? _erreur;
  bool _premierChargement = true;
  bool _action = false;
  Timer? _minuteur;

  final MapController _carte = MapController();
  bool _carteprete = false;
  bool _cadrageFait = false;

  PositionGps? _moi;

  Itineraire? _itineraire;
  String? _erreurItineraire;
  bool _calculEnCours = false;
  String? _cleCible;
  PositionGps? _departCalcul;
  DateTime? _dernierCalcul;

  /// Position trouvée par la recherche d'adresse pour un lieu sans coordonnées
  /// (gardée sur cet écran seulement quand elle ne peut pas être enregistrée).
  PositionGps? _positionLocale;
  String? _cibleDeLaPositionLocale;

  @override
  void initState() {
    super.initState();
    _mission = widget.initiale;
    _premierChargement = widget.initiale == null;
    _moi = SuiviPositionAgent.instance.position.value;
    SuiviPositionAgent.instance.position.addListener(_surPosition);
    _assurerSuivi();
    _charger();
    _minuteur = Timer.periodic(
        const Duration(seconds: 15), (_) => _charger(silencieux: true));
  }

  @override
  void dispose() {
    _minuteur?.cancel();
    SuiviPositionAgent.instance.position.removeListener(_surPosition);
    super.dispose();
  }

  Future<void> _assurerSuivi() async {
    final id = await AuthStorage.getUserId();
    if (id != null) {
      // Sans effet si le suivi tourne déjà pour cet agent.
      await SuiviPositionAgent.instance.demarrer(id);
    }
  }

  // ═══ Données ═══

  Future<void> _charger({bool silencieux = false}) async {
    try {
      final m = await MissionAgentApi.mission(widget.affectationId);
      if (!mounted) return;
      _appliquer(m);
    } on MissionApiException catch (e) {
      if (!mounted) return;
      if (!silencieux || _mission == null) setState(() => _erreur = e.message);
    } finally {
      if (mounted && _premierChargement) {
        setState(() => _premierChargement = false);
      }
    }
  }

  /// Prend en compte une version à jour de la mission.
  void _appliquer(MissionAgent m) {
    final cibleAvant = _mission?.cibleCourante;
    setState(() {
      _mission = m;
      _erreur = null;
      if (_cibleDeLaPositionLocale != m.cibleCourante ||
          (m.pointCourant?.aPosition ?? false)) {
        _positionLocale = null;
        _cibleDeLaPositionLocale = null;
      }
    });
    widget.controleur?.remplacer(m);
    if (cibleAvant != m.cibleCourante) {
      // La destination a changé (ex. du client vers l'atelier) : nouvel itinéraire et nouveau cadrage.
      _cadrageFait = false;
      _cleCible = null;
    }
    _evaluerItineraire();
  }

  // ═══ Position, itinéraire ═══

  PositionGps? get _cible =>
      _mission?.pointCourant?.position ?? _positionLocale;

  void _surPosition() {
    if (!mounted) return;
    setState(() => _moi = SuiviPositionAgent.instance.position.value);
    _evaluerItineraire();
  }

  String _cle(PositionGps p) =>
      '${p.latitude.toStringAsFixed(5)},${p.longitude.toStringAsFixed(5)}';

  void _evaluerItineraire({bool forcer = false}) {
    final cible = _cible;
    final moi = _moi;
    final m = _mission;
    if (m == null || !m.ouverte || cible == null || moi == null) return;
    final cibleChangee = _cle(cible) != _cleCible;
    final deplacementM = _departCalcul == null
        ? double.infinity
        : GeoService.distanceKm(moi.latitude, moi.longitude,
                _departCalcul!.latitude, _departCalcul!.longitude) *
            1000;
    final ecoule = _dernierCalcul == null
        ? const Duration(days: 1)
        : DateTime.now().difference(_dernierCalcul!);
    if (forcer ||
        cibleChangee ||
        (deplacementM > 150 && ecoule > const Duration(seconds: 30))) {
      _calculerItineraire();
    }
  }

  Future<void> _calculerItineraire() async {
    final cible = _cible;
    final moi = _moi;
    if (cible == null || moi == null || _calculEnCours) return;
    setState(() {
      _calculEnCours = true;
      _erreurItineraire = null;
    });
    try {
      final it = await ItineraireService.calculer(depart: moi, arrivee: cible);
      if (!mounted) return;
      setState(() {
        _itineraire = it;
        _cleCible = _cle(cible);
        _departCalcul = moi;
        _dernierCalcul = DateTime.now();
      });
      if (!_cadrageFait) _cadrer();
    } on ItineraireException catch (e) {
      if (!mounted) return;
      setState(() {
        _itineraire = null;
        _erreurItineraire = e.message;
        _cleCible = _cle(cible); // pas de nouvel essai avant un vrai déplacement
        _departCalcul = moi;
        _dernierCalcul = DateTime.now();
      });
      if (!_cadrageFait) _cadrer();
    } finally {
      if (mounted) setState(() => _calculEnCours = false);
    }
  }

  List<LatLng> get _trace => _itineraire == null
      ? const []
      : _itineraire!.points.map((p) => LatLng(p.latitude, p.longitude)).toList();

  /// Cadre la carte sur l'agent et sa destination (ou sur l'itinéraire).
  void _cadrer() {
    if (!_carteprete) return;
    final points = <LatLng>[];
    final trace = _trace;
    if (trace.length >= 2) {
      points.addAll(trace);
    } else {
      final moi = _moi;
      final cible = _cible;
      if (moi != null) points.add(LatLng(moi.latitude, moi.longitude));
      if (cible != null) points.add(LatLng(cible.latitude, cible.longitude));
    }
    if (points.isEmpty) return;
    _cadrageFait = true;
    if (points.length == 1) {
      _carte.move(points.first, 16);
      return;
    }
    _carte.fitCamera(CameraFit.coordinates(
      coordinates: points,
      padding: const EdgeInsets.fromLTRB(40, 70, 40, 50),
      maxZoom: 17,
    ));
  }

  double? get _distanceVersCibleM {
    final cible = _cible;
    final moi = _moi;
    if (cible == null || moi == null) return null;
    return GeoService.distanceKm(
            moi.latitude, moi.longitude, cible.latitude, cible.longitude) *
        1000;
  }

  // ═══ Actions de l'agent ═══

  void _message(String texte, {bool erreur = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(texte, style: GoogleFonts.poppins(fontSize: 12)),
        backgroundColor: erreur ? AppColors.red : AppColors.green,
        behavior: SnackBarBehavior.floating,
      ));
  }

  Future<void> _executer(Future<MissionAgent> Function() appel,
      {String? succes}) async {
    if (_action) return;
    setState(() => _action = true);
    try {
      final m = await appel();
      if (!mounted) return;
      _appliquer(m);
      if (succes != null) _message(succes);
    } on MissionApiException catch (e) {
      _message(e.message, erreur: true);
    } finally {
      if (mounted) setState(() => _action = false);
    }
  }

  Future<void> _repondre(bool accepter) async {
    final m = _mission;
    if (m == null) return;
    if (!accepter) {
      final confirme = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Refuser cette mission ?',
              style: GoogleFonts.poppins(fontWeight: FontWeight.w700)),
          content: Text(
              'Le prestataire sera prévenu et pourra la confier à un autre agent.',
              style: GoogleFonts.poppins(fontSize: 13)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Annuler')),
            TextButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Refuser',
                    style: TextStyle(color: AppColors.red))),
          ],
        ),
      );
      if (confirme != true) return;
    }
    await _executer(
      () => MissionAgentApi.repondre(m.affectationId, accepter: accepter),
      succes: accepter ? 'Mission acceptée' : 'Mission refusée',
    );
    if (!accepter && mounted && (_mission?.refusee ?? false)) {
      Navigator.pop(context);
    }
  }

  Future<bool> _envoyerPhoto(MissionAgent m, EtapeMission e) async {
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PhotoPreuveScreen(
          commandeId: m.commandeId,
          typePreuve: e.preuve!,
          titre: e.libelle,
        ),
      ),
    );
    return ok == true;
  }

  Future<void> _validerSuivante({bool photoDejaEnvoyee = false}) async {
    final m = _mission;
    final e = m?.etapeSuivante;
    if (m == null || e == null || _action) return;
    if (e.preuve != null && e.preuveObligatoire && !photoDejaEnvoyee) {
      final envoyee = await _envoyerPhoto(m, e);
      if (!envoyee || !mounted) return;
    }
    await _executer(
      () => MissionAgentApi.validerEtape(m.affectationId, e.code),
      succes: '✓ ${e.libelle}',
    );
    if (mounted && (_mission?.terminee ?? false)) {
      _message('Mission terminée, bravo !');
    }
  }

  Future<void> _photoFacultative() async {
    final m = _mission;
    final e = m?.etapeSuivante;
    if (m == null || e == null || e.preuve == null) return;
    final ok = await _envoyerPhoto(m, e);
    if (ok) _message('Photo enregistrée');
  }

  // ── Incident ──

  static const List<String> _motifsIncident = [
    'Client injoignable',
    'Adresse introuvable',
    'Personne sur place',
    'Contenu non conforme',
    'Problème de véhicule',
    'Autre problème',
  ];

  Future<void> _signalerIncident() async {
    final m = _mission;
    if (m == null) return;
    String? motif;
    final details = TextEditingController();
    final envoye = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (feuille) => StatefulBuilder(
        builder: (feuille, majFeuille) => Padding(
          padding: EdgeInsets.fromLTRB(
              16, 16, 16, 16 + MediaQuery.of(feuille).viewInsets.bottom),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Signaler un problème',
                    style: GoogleFonts.poppins(
                        fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text('Le prestataire est prévenu immédiatement.',
                    style: GoogleFonts.poppins(
                        fontSize: 12, color: AppColors.textSecond)),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final choix in _motifsIncident)
                      ChoiceChip(
                        label: Text(choix,
                            style: GoogleFonts.poppins(fontSize: 12)),
                        selected: motif == choix,
                        onSelected: (_) => majFeuille(() => motif = choix),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: details,
                  maxLines: 3,
                  maxLength: 300,
                  decoration: InputDecoration(
                    hintText: 'Précisions (facultatif)',
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: motif == null
                        ? null
                        : () => Navigator.pop(feuille, true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.red,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text('Envoyer au prestataire',
                        style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w600)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final texte = details.text;
    details.dispose();
    if (envoye != true || motif == null) return;
    final choisi = motif!;
    await _executer(
      () => MissionAgentApi.signalerIncident(m.affectationId, choisi,
          details: texte),
      succes: 'Problème signalé au prestataire',
    );
  }

  // ═══ Localiser un lieu sans coordonnées ═══

  Future<void> _poserEpingle() async {
    final m = _mission;
    if (m == null) return;
    final p = await Navigator.push<PositionGps>(
      context,
      MaterialPageRoute(
        builder: (_) => SelecteurPositionRechercheScreen(
          titre: m.cibleCourante == 'PRESTATAIRE'
              ? "Position de l'atelier"
              : 'Position du client',
          couleur: MissionStyle.couleur(m.couleur),
        ),
      ),
    );
    if (p != null && mounted) await _retenirPosition(p);
  }

  Future<void> _chercherAdresse() async {
    final m = _mission;
    final adresse = m?.pointCourant?.adresse;
    if (m == null || adresse == null) return;
    List<LieuTrouve> lieux;
    try {
      lieux = await GeocodageService.rechercher(adresse);
    } on GeocodageException catch (e) {
      _message(e.message, erreur: true);
      return;
    } catch (_) {
      _message('Recherche impossible pour le moment', erreur: true);
      return;
    }
    if (!mounted) return;
    if (lieux.isEmpty) {
      _message('Adresse introuvable sur la carte : posez l\'épingle ou appelez le client',
          erreur: true);
      return;
    }
    final choix = await showModalBottomSheet<LieuTrouve>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (feuille) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          children: [
            Text('Quel est le bon endroit ?',
                style: GoogleFonts.poppins(
                    fontSize: 15, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text('Résultats pour « $adresse »',
                style: GoogleFonts.poppins(
                    fontSize: 12, color: AppColors.textSecond)),
            const SizedBox(height: 8),
            for (final l in lieux)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.place_outlined,
                    color: AppColors.primary),
                title: Text(l.titre,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                        fontSize: 13, fontWeight: FontWeight.w600)),
                subtitle: Text(l.detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                        fontSize: 11, color: AppColors.textSecond)),
                onTap: () => Navigator.pop(feuille, l),
              ),
          ],
        ),
      ),
    );
    if (choix != null && mounted) await _retenirPosition(choix.position);
  }

  /// Le client : la position est enregistrée pour la commande (tous les agents la verront).
  /// L'atelier : elle reste sur cet écran (c'est au prestataire de placer son atelier).
  Future<void> _retenirPosition(PositionGps p) async {
    final m = _mission;
    if (m == null) return;
    if (m.cibleCourante == 'PRESTATAIRE') {
      setState(() {
        _positionLocale = p;
        _cibleDeLaPositionLocale = m.cibleCourante;
        _cadrageFait = false;
        _cleCible = null;
      });
      _evaluerItineraire(forcer: true);
      _message("Position retenue pour cette mission (l'atelier n'est pas géolocalisé)");
      return;
    }
    if (_action) return;
    setState(() => _action = true);
    try {
      await MissionAgentApi.enregistrerLieu(
        m.commandeId,
        adresse: m.lieuClient.adresse,
        latitude: p.latitude,
        longitude: p.longitude,
        repere: m.lieuClient.repere,
      );
      _message('Position du client enregistrée');
      _cadrageFait = false;
      _cleCible = null;
      await _charger(silencieux: true);
    } on MissionApiException catch (e) {
      _message(e.message, erreur: true);
    } finally {
      if (mounted) setState(() => _action = false);
    }
  }

  // ═══ Affichage ═══

  @override
  Widget build(BuildContext context) {
    final m = _mission;
    if (m == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: Colors.white,
          foregroundColor: AppColors.textPrimary,
          elevation: 0,
          title: Text('Mission',
              style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
        ),
        body: Center(
          child: _premierChargement
              ? const CircularProgressIndicator()
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.cloud_off_outlined,
                          size: 44, color: AppColors.textMuted),
                      const SizedBox(height: 12),
                      Text(_erreur ?? 'Mission introuvable',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.poppins(
                              fontSize: 13, color: AppColors.textSecond)),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () {
                          setState(() => _premierChargement = true);
                          _charger();
                        },
                        child: const Text('Réessayer'),
                      ),
                    ],
                  ),
                ),
        ),
      );
    }

    final hauteurCarte =
        (MediaQuery.of(context).size.height * 0.36).clamp(220.0, 360.0).toDouble();
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          SizedBox(height: hauteurCarte, child: _buildCarte(m)),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _charger(),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                children: _sections(m),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _buildBarreAction(m),
    );
  }

  // ── Carte ──

  Widget _buildCarte(MissionAgent m) {
    final moi = _moi;
    final cible = _cible;
    final couleur = MissionStyle.couleur(m.couleur);
    final centre = cible != null
        ? LatLng(cible.latitude, cible.longitude)
        : (moi != null
            ? LatLng(moi.latitude, moi.longitude)
            : LatLng(GeoService.dakarLatitude, GeoService.dakarLongitude));
    final trace = _trace;
    final it = _itineraire;

    // Les deux lieux de la mission, le lieu visé en couleur, l'autre en gris.
    final client = m.lieuClient.position;
    final atelier = m.lieuPrestataire.position;
    final visantClient = m.cibleCourante != 'PRESTATAIRE';

    return Stack(
      children: [
        FlutterMap(
          mapController: _carte,
          options: MapOptions(
            initialCenter: centre,
            initialZoom: cible != null || moi != null ? 15 : 12,
            minZoom: 3,
            maxZoom: 19,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
            onMapReady: () {
              _carteprete = true;
              if (!_cadrageFait) _cadrer();
            },
          ),
          children: [
            tuilesOsm(),
            if (trace.length >= 2)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: trace,
                    strokeWidth: 6,
                    color: couleur,
                    borderStrokeWidth: 2,
                    borderColor: Colors.white,
                  ),
                ],
              ),
            MarkerLayer(
              markers: [
                if (it != null && trace.length >= 2)
                  Marker(
                    point: LatLng(it.milieu.latitude, it.milieu.longitude),
                    width: 200,
                    height: 34,
                    child: PastilleItineraire(
                      duree: GeoService.formaterDuree(it.dureeSecondes),
                      distance: GeoService.formaterDistance(it.distanceKm),
                    ),
                  ),
                if (client != null)
                  Marker(
                    point: LatLng(client.latitude, client.longitude),
                    width: 44,
                    height: 44,
                    alignment: Alignment.topCenter,
                    child: EpingleCarte(
                        couleur: visantClient && m.ouverte
                            ? couleur
                            : AppColors.textMuted),
                  ),
                if (client != null)
                  _etiquetteAuDessus(
                      LatLng(client.latitude, client.longitude),
                      m.lieuClient.nom ?? 'Client',
                      ecart: 46),
                if (atelier != null)
                  Marker(
                    point: LatLng(atelier.latitude, atelier.longitude),
                    width: 44,
                    height: 44,
                    alignment: Alignment.topCenter,
                    child: EpingleCarte(
                        couleur: !visantClient && m.ouverte
                            ? couleur
                            : AppColors.textMuted),
                  ),
                if (atelier != null)
                  _etiquetteAuDessus(
                      LatLng(atelier.latitude, atelier.longitude),
                      m.lieuPrestataire.nom ?? 'Atelier',
                      ecart: 46),
                if (_positionLocale != null)
                  Marker(
                    point: LatLng(
                        _positionLocale!.latitude, _positionLocale!.longitude),
                    width: 44,
                    height: 44,
                    alignment: Alignment.topCenter,
                    child: EpingleCarte(couleur: couleur),
                  ),
                if (moi != null) ...[
                  Marker(
                    point: LatLng(moi.latitude, moi.longitude),
                    width: 22,
                    height: 22,
                    child: const PointClient(),
                  ),
                  _etiquetteAuDessus(LatLng(moi.latitude, moi.longitude), 'Vous',
                      ecart: 18),
                ],
              ],
            ),
          ],
        ),
        Positioned(
          right: 0,
          bottom: 0,
          child: AttributionOsm(complement: 'Itinéraire OSRM'),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BoutonRondCarte(
                  icone: Icons.arrow_back,
                  infobulle: 'Retour',
                  onTap: () => Navigator.pop(context),
                ),
                const Spacer(),
                Column(
                  children: [
                    BoutonsZoom(controleur: _carte),
                    const SizedBox(height: 8),
                    BoutonRondCarte(
                      icone: Icons.my_location,
                      infobulle: 'Recentrer',
                      onTap: () {
                        _cadrageFait = false;
                        _cadrer();
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (m.ouverte && cible != null && moi != null)
          Positioned(
            left: 10,
            bottom: 28,
            child: _statutItineraire(),
          ),
      ],
    );
  }

  Widget _statutItineraire() {
    if (_calculEnCours) {
      return _puceCarte(
          const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2)),
          'Calcul de l\'itinéraire…');
    }
    if (_erreurItineraire != null) {
      return InkWell(
        onTap: () => _evaluerItineraire(forcer: true),
        child: _puceCarte(
            const Icon(Icons.refresh, size: 14, color: AppColors.amber),
            'Itinéraire indisponible · réessayer'),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _puceCarte(Widget icone, String texte) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          icone,
          const SizedBox(width: 6),
          Text(texte,
              style: GoogleFonts.poppins(
                  fontSize: 11, color: AppColors.textPrimary)),
        ],
      ),
    );
  }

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

  // ── Panneau ──

  List<Widget> _sections(MissionAgent m) {
    final couleur = MissionStyle.couleur(m.couleur);
    final articles = ContenuDeclare.parse(m.contenu);
    return [
      // En-tête
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: MissionStyle.fond(m.couleur),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(MissionStyle.icone(m.icone), color: couleur, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(m.libelle,
                    style: GoogleFonts.poppins(
                        fontSize: 16, fontWeight: FontWeight.w700)),
                Text(
                  'Commande #${m.commandeId}'
                  '${m.libelleService != null ? ' · ${m.libelleService}' : ''}',
                  style: GoogleFonts.poppins(
                      fontSize: 12, color: AppColors.textSecond),
                ),
              ],
            ),
          ),
          PastilleStatutMission(statut: m.statut),
        ],
      ),
      const SizedBox(height: 14),

      if (m.terminee) _carteFin(m),
      if (m.refusee)
        const BandeauInfo(
          icone: Icons.block,
          texte: 'Vous avez refusé cette mission.',
          couleur: AppColors.red,
          fond: AppColors.redLight,
        ),

      // Destination
      if (m.ouverte) ...[
        _carteDestination(m),
        const SizedBox(height: 12),
      ],

      // Chronomètre
      if (m.debutChrono != null) ...[
        _carteChrono(m),
        const SizedBox(height: 12),
      ],

      // Consignes
      if (m.consignes != null && m.ouverte) ...[
        BandeauInfo(
          icone: Icons.info_outline,
          texte: m.consignes!,
          couleur: AppColors.amber,
          fond: AppColors.amberLight,
        ),
        const SizedBox(height: 12),
      ],

      // Contenu
      if (m.contenu != null || m.modeDepot != null) ...[
        _carteBlanche(
          titre: 'Commande',
          icone: Icons.inventory_2_outlined,
          enfants: [
            if (articles.isNotEmpty)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final a in articles)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: AppColors.primaryLight,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        a.quantite > 0
                            ? '${a.quantite} × ${a.designation}'
                            : a.designation,
                        style: GoogleFonts.poppins(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppColors.primaryDark),
                      ),
                    ),
                ],
              ),
            if (m.modeDepot != null) ...[
              const SizedBox(height: 8),
              Text('Mode : ${m.modeDepot}',
                  style: GoogleFonts.poppins(
                      fontSize: 12, color: AppColors.textSecond)),
            ],
          ],
        ),
        const SizedBox(height: 12),
      ],

      // Étapes
      _carteBlanche(
        titre: 'Étapes de la mission',
        icone: Icons.format_list_numbered,
        enfants: [
          if (m.etapes.isEmpty)
            Text('Aucune étape définie.',
                style: GoogleFonts.poppins(
                    fontSize: 12, color: AppColors.textSecond))
          else
            EtapesTimeline(mission: m),
        ],
      ),
      const SizedBox(height: 12),

      // Personnes et lieux
      _carteBlanche(
        titre: 'Contacts et lieux',
        icone: Icons.people_outline,
        enfants: [
          _ligneContact(
            etiquette: 'Client',
            nom: m.client?.nom ?? m.lieuClient.nom,
            telephone: m.client?.telephone ?? m.lieuClient.telephone,
            adresse: m.lieuClient.adresse,
            repere: m.lieuClient.repere,
            icone: Icons.home_outlined,
          ),
          const Divider(height: 22),
          _ligneContact(
            etiquette: 'Prestataire',
            nom: m.prestataire?.nom ?? m.lieuPrestataire.nom,
            telephone: m.prestataire?.telephone ?? m.lieuPrestataire.telephone,
            adresse: m.lieuPrestataire.adresse,
            icone: Icons.storefront_outlined,
          ),
        ],
      ),

      if (m.ouverte) ...[
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: _action ? null : _signalerIncident,
          icon: const Icon(Icons.report_problem_outlined, size: 18),
          label: Text('Signaler un problème',
              style: GoogleFonts.poppins(
                  fontSize: 13, fontWeight: FontWeight.w600)),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.red,
            side: const BorderSide(color: AppColors.red),
            padding: const EdgeInsets.symmetric(vertical: 12),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ],
    ];
  }

  Widget _carteBlanche({
    required String titre,
    required IconData icone,
    required List<Widget> enfants,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icone, size: 18, color: AppColors.textSecond),
              const SizedBox(width: 8),
              Text(titre,
                  style: GoogleFonts.poppins(
                      fontSize: 13, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 12),
          ...enfants,
        ],
      ),
    );
  }

  Widget _ligneContact({
    required String etiquette,
    required String? nom,
    required String? telephone,
    required String? adresse,
    String? repere,
    required IconData icone,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icone, size: 20, color: AppColors.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(etiquette,
                  style: GoogleFonts.poppins(
                      fontSize: 10, color: AppColors.textSecond)),
              Text(nom ?? 'Non renseigné',
                  style: GoogleFonts.poppins(
                      fontSize: 13, fontWeight: FontWeight.w600)),
              if (adresse != null)
                Text(adresse,
                    style: GoogleFonts.poppins(
                        fontSize: 12, color: AppColors.textSecond)),
              if (repere != null)
                Text('Repère : $repere',
                    style: GoogleFonts.poppins(
                        fontSize: 12, color: AppColors.textSecond)),
              if (telephone != null)
                Text(telephone,
                    style: GoogleFonts.poppins(
                        fontSize: 12, color: AppColors.textPrimary)),
            ],
          ),
        ),
        if (telephone != null)
          IconButton(
            tooltip: 'Appeler',
            onPressed: () => MissionActions.appeler(context, telephone),
            icon: const Icon(Icons.call, color: AppColors.green),
          ),
      ],
    );
  }

  Widget _carteDestination(MissionAgent m) {
    final point = m.pointCourant;
    final couleur = MissionStyle.couleur(m.couleur);
    final it = _itineraire;
    final sansPosition = point == null || !point.aPosition;
    final localise = _positionLocale != null;
    final lieuPourNavigation = (point != null && (point.aPosition || point.aAdresse))
        ? point
        : null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: couleur.withValues(alpha: 0.5), width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(MissionStyle.iconeCible(m.cibleCourante),
                  size: 18, color: couleur),
              const SizedBox(width: 8),
              Text(
                m.enAttente
                    ? 'Destination de la mission'
                    : MissionStyle.libelleCible(m.cibleCourante),
                style: GoogleFonts.poppins(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: couleur),
              ),
              const Spacer(),
              if (it != null)
                Text(
                  '${GeoService.formaterDistance(it.distanceKm)} · '
                  '${GeoService.formaterDuree(it.dureeSecondes)}',
                  style: GoogleFonts.poppins(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary),
                )
              else if (_distanceVersCibleM != null)
                Text(
                  'À ${GeoService.formaterDistance(_distanceVersCibleM! / 1000)}',
                  style: GoogleFonts.poppins(
                      fontSize: 12, color: AppColors.textSecond),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(m.nomCible,
              style: GoogleFonts.poppins(
                  fontSize: 15, fontWeight: FontWeight.w700)),
          if (point?.adresse != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(point!.adresse!,
                  style: GoogleFonts.poppins(
                      fontSize: 13, color: AppColors.textPrimary)),
            ),
          if (point?.repere != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('Repère : ${point!.repere}',
                  style: GoogleFonts.poppins(
                      fontSize: 12, color: AppColors.textSecond)),
            ),
          if (sansPosition && !localise) ...[
            const SizedBox(height: 10),
            BandeauInfo(
              icone: Icons.location_searching,
              texte: point == null || point.inconnu
                  ? "Aucune adresse connue : appelez pour savoir où aller, ou posez l'épingle sur la carte."
                  : "La position exacte n'est pas connue : seule l'adresse écrite l'est. "
                      "Cherchez-la sur la carte ou posez l'épingle.",
              couleur: AppColors.amber,
              fond: AppColors.amberLight,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (point != null && point.aAdresse)
                  _boutonPetit(Icons.search, "Chercher l'adresse",
                      _action ? null : _chercherAdresse),
                _boutonPetit(Icons.push_pin_outlined, "Poser l'épingle",
                    _action ? null : _poserEpingle),
              ],
            ),
          ],
          if (_erreurItineraire != null && !sansPosition) ...[
            const SizedBox(height: 8),
            Text(_erreurItineraire!,
                style: GoogleFonts.poppins(fontSize: 11, color: AppColors.amber)),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _boutonAction(
                  Icons.call,
                  'Appeler',
                  AppColors.green,
                  () => MissionActions.appeler(context, m.telephoneCible),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _boutonAction(
                  Icons.chat_outlined,
                  'WhatsApp',
                  const Color(0xFF128C7E),
                  () => MissionActions.whatsapp(context, m.telephoneCible,
                      message:
                          'Bonjour, je suis votre agent pour la commande #${m.commandeId}.'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _boutonAction(
                  Icons.navigation_outlined,
                  'Naviguer',
                  AppColors.primary,
                  lieuPourNavigation == null && !localise
                      ? null
                      : () => MissionActions.navigationExterne(
                            context,
                            lieu: localise
                                ? LieuMission(
                                    latitude: _positionLocale!.latitude,
                                    longitude: _positionLocale!.longitude,
                                    precision: 'EXACTE')
                                : lieuPourNavigation!,
                            depuis: _moi,
                          ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _boutonPetit(IconData icone, String texte, VoidCallback? onTap) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icone, size: 16),
      label: Text(texte, style: GoogleFonts.poppins(fontSize: 12)),
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.primary,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  Widget _boutonAction(
      IconData icone, String texte, Color couleur, VoidCallback? onTap) {
    return Material(
      color: onTap == null ? const Color(0xFFF1F3F4) : couleur.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            children: [
              Icon(icone,
                  size: 20, color: onTap == null ? AppColors.textMuted : couleur),
              const SizedBox(height: 2),
              Text(texte,
                  style: GoogleFonts.poppins(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: onTap == null ? AppColors.textMuted : couleur)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _carteChrono(MissionAgent m) {
    final debut = m.debutChrono!;
    final etape = m.derniereEtapeFaite;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.greenLight,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.timer_outlined, color: AppColors.green),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(etape?.libelle ?? 'Durée en cours',
                    style: GoogleFonts.poppins(
                        fontSize: 12, fontWeight: FontWeight.w600)),
                Text('Démarré à ${MissionStyle.heure(debut)}',
                    style: GoogleFonts.poppins(
                        fontSize: 11, color: AppColors.textSecond)),
              ],
            ),
          ),
          ChronoMission(depuis: debut),
        ],
      ),
    );
  }

  Widget _carteFin(MissionAgent m) {
    final debut = m.debutMission;
    final fin = m.finMission;
    final total = (debut != null && fin != null) ? fin.difference(debut) : null;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.greenLight,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle, color: AppColors.green, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Mission terminée',
                    style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.green)),
                if (total != null)
                  Text(
                    'De ${MissionStyle.heure(debut)} à ${MissionStyle.heure(fin)} · '
                    '${MissionStyle.duree(total)}',
                    style: GoogleFonts.poppins(
                        fontSize: 12, color: AppColors.textSecond),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Barre d'action (toujours visible en bas) ──

  Widget _buildBarreAction(MissionAgent m) {
    Widget? contenu;
    final etape = m.etapeSuivante;

    if (m.enAttente) {
      contenu = Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _action ? null : () => _repondre(false),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.red,
                side: const BorderSide(color: AppColors.red),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: Text('Refuser',
                  style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: ElevatedButton(
              onPressed: _action ? null : () => _repondre(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.green,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: _action
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : Text('Accepter la mission',
                      style: GoogleFonts.poppins(fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      );
    } else if (m.active && etape != null) {
      final d = _distanceVersCibleM;
      final surPlace = d != null && d <= _rayonArriveeMetres;
      final conseil = etape.arrivee && surPlace;
      final couleur =
          conseil ? AppColors.green : MissionStyle.couleur(m.couleur);
      final photoExigee = etape.preuve != null && etape.preuveObligatoire;

      String? indication;
      if (etape.arrivee && d != null) {
        indication = surPlace
            ? 'Vous êtes sur place (${GeoService.formaterDistance(d / 1000)})'
            : 'Encore ${GeoService.formaterDistance(d / 1000)} avant le lieu';
      }

      contenu = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'Étape ${m.etapesFaites + 1} sur ${m.etapes.length}',
                style: GoogleFonts.poppins(
                    fontSize: 11, color: AppColors.textSecond),
              ),
              if (indication != null) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '· $indication',
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: surPlace ? AppColors.green : AppColors.textSecond),
                  ),
                ),
              ],
              const Spacer(),
              if (etape.preuve != null && !etape.preuveObligatoire)
                TextButton.icon(
                  onPressed: _action ? null : _photoFacultative,
                  icon: const Icon(Icons.photo_camera_outlined, size: 16),
                  label: Text('Ajouter une photo',
                      style: GoogleFonts.poppins(fontSize: 11)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          ElevatedButton.icon(
            onPressed: _action ? null : () => _validerSuivante(),
            icon: _action
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : Icon(photoExigee
                    ? Icons.photo_camera_outlined
                    : Icons.check_circle_outline),
            label: Text(
              photoExigee ? '${etape.libelle} · photo' : etape.libelle,
              style:
                  GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: couleur,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
          if (photoExigee)
            TextButton(
              onPressed:
                  _action ? null : () => _validerSuivante(photoDejaEnvoyee: true),
              child: Text("J'ai déjà envoyé la photo",
                  style: GoogleFonts.poppins(
                      fontSize: 11, color: AppColors.textSecond)),
            ),
        ],
      );
    } else if (m.terminee || m.refusee) {
      contenu = SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          onPressed: () => Navigator.pop(context),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: Text('Retour aux missions',
              style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
        ),
      );
    }
    if (contenu == null) return const SizedBox.shrink();

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.border, width: 0.8)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: SafeArea(top: false, child: contenu),
    );
  }
}

/// Ouvre le détail d'une mission depuis n'importe quelle liste.
Future<void> ouvrirMission(
  BuildContext context,
  MissionAgent mission, {
  MissionsController? controleur,
}) {
  return Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => MissionDetailScreen(
        affectationId: mission.affectationId,
        initiale: mission,
        controleur: controleur,
      ),
    ),
  );
}