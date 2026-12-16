// ═══════════════════════════════════════════════════════════════════
// Suivre l'agent sur la carte (client et prestataire)
// ═══════════════════════════════════════════════════════════════════
//
// Montre où se trouve l'agent, où il va, combien de temps il lui faut encore, et où en
// est sa mission étape par étape. La position vient du serveur : l'agent l'y envoie
// toutes les ~12 secondes tant que son application est ouverte ; cet écran la relit
// toutes les 8 secondes. Ce n'est donc pas un suivi « à la seconde » : l'agent qui ferme
// l'application ou perd le réseau cesse d'apparaître à jour.
//
// Même écran pour tous les services : le titre, l'icône, la couleur et les étapes
// viennent de la configuration (Couche 2) déjà préparée par le serveur.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';
import 'package:memoireserviprox/core/constants/app_colors.dart';
import 'package:memoireserviprox/core/services/geo_service.dart';
import 'package:memoireserviprox/core/services/itineraire_service.dart';
import 'package:memoireserviprox/features/agent/mission/mission_actions.dart';
import 'package:memoireserviprox/features/agent/mission/mission_agent_api.dart';
import 'package:memoireserviprox/features/agent/mission/mission_modeles.dart';
import 'package:memoireserviprox/features/agent/mission/mission_style.dart';
import 'package:memoireserviprox/features/agent/mission/mission_widgets.dart';
import 'package:memoireserviprox/features/carte/osm_widgets.dart';



class SuiviAgentCarteScreen extends StatefulWidget {
  final int affectationId;
  final MissionAgent? initiale;

  const SuiviAgentCarteScreen({
    super.key,
    required this.affectationId,
    this.initiale,
  });

  @override
  State<SuiviAgentCarteScreen> createState() => _SuiviAgentCarteScreenState();
}

class _SuiviAgentCarteScreenState extends State<SuiviAgentCarteScreen> {
  MissionAgent? _mission;
  String? _erreur;
  bool _premierChargement = true;
  Timer? _minuteur;

  final MapController _carte = MapController();
  bool _carteprete = false;
  String? _cleCadrage;

  Itineraire? _itineraire;
  bool _calcul = false;
  PositionGps? _departCalcul;
  String? _cleCible;
  DateTime? _dernierCalcul;

  @override
  void initState() {
    super.initState();
    _mission = widget.initiale;
    _premierChargement = widget.initiale == null;
    _charger();
    _minuteur =
        Timer.periodic(const Duration(seconds: 8), (_) => _charger(silencieux: true));
  }

  @override
  void dispose() {
    _minuteur?.cancel();
    super.dispose();
  }

  Future<void> _charger({bool silencieux = false}) async {
    try {
      final m = await MissionAgentApi.mission(widget.affectationId);
      if (!mounted) return;
      setState(() {
        _mission = m;
        _erreur = null;
      });
      _evaluerItineraire();
      _cadrerSiNouveau();
    } on MissionApiException catch (e) {
      if (!mounted) return;
      if (!silencieux || _mission == null) setState(() => _erreur = e.message);
    } finally {
      if (mounted && _premierChargement) {
        setState(() => _premierChargement = false);
      }
    }
  }

  // ═══ Positions ═══

  /// La position de l'agent n'est montrée que pendant la mission.
  PositionGps? get _agent {
    final m = _mission;
    if (m == null || !m.active) return null;
    return m.agent?.position;
  }

  PositionGps? get _cible {
    final m = _mission;
    if (m == null) return null;
    return m.pointCourant?.position ?? m.lieuClient.position;
  }

  String _cle(PositionGps p) =>
      '${p.latitude.toStringAsFixed(5)},${p.longitude.toStringAsFixed(5)}';

  // ═══ Itinéraire (de l'agent vers sa destination) ═══

  void _evaluerItineraire() {
    final agent = _agent;
    final cible = _cible;
    if (agent == null || cible == null || _calcul) return;
    final cibleChangee = _cle(cible) != _cleCible;
    final deplacementM = _departCalcul == null
        ? double.infinity
        : GeoService.distanceKm(agent.latitude, agent.longitude,
                _departCalcul!.latitude, _departCalcul!.longitude) *
            1000;
    final ecoule = _dernierCalcul == null
        ? const Duration(days: 1)
        : DateTime.now().difference(_dernierCalcul!);
    if (cibleChangee ||
        (deplacementM > 150 && ecoule > const Duration(seconds: 30))) {
      _calculerItineraire(agent, cible);
    }
  }

  Future<void> _calculerItineraire(PositionGps agent, PositionGps cible) async {
    setState(() => _calcul = true);
    try {
      final it = await ItineraireService.calculer(depart: agent, arrivee: cible);
      if (!mounted) return;
      setState(() => _itineraire = it);
    } on ItineraireException {
      if (!mounted) return;
      // Pas de tracé : la carte montre quand même l'agent et la destination.
      setState(() => _itineraire = null);
    } finally {
      if (mounted) {
        setState(() {
          _calcul = false;
          _departCalcul = agent;
          _cleCible = _cle(cible);
          _dernierCalcul = DateTime.now();
        });
      }
    }
  }

  // ═══ Carte ═══

  /// Cadre la carte une fois par destination (ensuite l'utilisateur la déplace librement).
  void _cadrerSiNouveau() {
    final cible = _cible;
    if (cible == null) return;
    final cle = '${_cle(cible)}|${_agent != null}';
    if (cle != _cleCadrage) _cadrer();
  }

  void _cadrer() {
    if (!_carteprete) return;
    final cible = _cible;
    final agent = _agent;
    final points = <LatLng>[];
    if (cible != null) points.add(LatLng(cible.latitude, cible.longitude));
    if (agent != null) points.add(LatLng(agent.latitude, agent.longitude));
    if (points.isEmpty) return;
    _cleCadrage = '${cible != null ? _cle(cible) : ''}|${agent != null}';
    if (points.length == 1) {
      _carte.move(points.first, 16);
      return;
    }
    _carte.fitCamera(CameraFit.coordinates(
      coordinates: points,
      padding: const EdgeInsets.fromLTRB(50, 60, 50, 50),
      maxZoom: 16,
    ));
  }

  // ═══ Affichage ═══

  @override
  Widget build(BuildContext context) {
    final m = _mission;
    if (m == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: _barre(null),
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
        (MediaQuery.of(context).size.height * 0.42).clamp(240.0, 420.0).toDouble();
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: _barre(m),
      body: Column(
        children: [
          SizedBox(height: hauteurCarte, child: _buildCarte(m)),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _charger(),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                children: _panneau(m),
              ),
            ),
          ),
        ],
      ),
    );
  }

  PreferredSizeWidget _barre(MissionAgent? m) {
    return AppBar(
      backgroundColor: m == null ? AppColors.primary : MissionStyle.couleur(m.couleur),
      foregroundColor: Colors.white,
      elevation: 0,
      title: Text(m == null ? "Suivi de l'agent" : m.libelle,
          style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w600)),
    );
  }

  Widget _buildCarte(MissionAgent m) {
    final agent = _agent;
    final cible = _cible;
    final couleur = MissionStyle.couleur(m.couleur);
    final centre = cible != null
        ? LatLng(cible.latitude, cible.longitude)
        : (agent != null
            ? LatLng(agent.latitude, agent.longitude)
            : LatLng(GeoService.dakarLatitude, GeoService.dakarLongitude));
    final it = _itineraire;
    final trace = (it == null || agent == null)
        ? const <LatLng>[]
        : it.points.map((p) => LatLng(p.latitude, p.longitude)).toList();
    final nomAgent = (m.agent != null && m.agent!.nom.isNotEmpty)
        ? m.agent!.nom
        : 'Agent';

    return Stack(
      children: [
        FlutterMap(
          mapController: _carte,
          options: MapOptions(
            initialCenter: centre,
            initialZoom: cible != null || agent != null ? 15 : 12,
            minZoom: 3,
            maxZoom: 19,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
            onMapReady: () {
              _carteprete = true;
              _cadrer();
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
                if (cible != null)
                  Marker(
                    point: LatLng(cible.latitude, cible.longitude),
                    width: 44,
                    height: 44,
                    alignment: Alignment.topCenter,
                    child: EpingleCarte(couleur: couleur),
                  ),
                if (cible != null)
                  _etiquetteAuDessus(
                      LatLng(cible.latitude, cible.longitude), m.nomCible,
                      ecart: 46),
                if (agent != null)
                  Marker(
                    point: LatLng(agent.latitude, agent.longitude),
                    width: 40,
                    height: 40,
                    child: Container(
                      decoration: BoxDecoration(
                        color: couleur,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                        boxShadow: const [
                          BoxShadow(color: Colors.black38, blurRadius: 6)
                        ],
                      ),
                      child: Icon(MissionStyle.icone(m.icone),
                          size: 20, color: Colors.white),
                    ),
                  ),
                if (agent != null)
                  _etiquetteAuDessus(
                      LatLng(agent.latitude, agent.longitude), nomAgent,
                      ecart: 22),
              ],
            ),
          ],
        ),
        Positioned(
          right: 0,
          bottom: 0,
          child: AttributionOsm(complement: it == null ? null : 'Itinéraire OSRM'),
        ),
        Positioned(
          top: 10,
          right: 10,
          child: Column(
            children: [
              BoutonsZoom(controleur: _carte),
              const SizedBox(height: 8),
              BoutonRondCarte(
                icone: Icons.my_location,
                infobulle: 'Recentrer',
                onTap: _cadrer,
              ),
            ],
          ),
        ),
        if (m.active && agent == null)
          Positioned(
            left: 12,
            right: 12,
            bottom: 28,
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
              ),
              child: Text(
                "La position de l'agent n'est pas encore disponible. Elle apparaît dès que son application l'envoie.",
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                    fontSize: 11, color: AppColors.textSecond),
              ),
            ),
          ),
      ],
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

  List<Widget> _panneau(MissionAgent m) {
    final couleur = MissionStyle.couleur(m.couleur);
    final it = _itineraire;
    final nomAgent = (m.agent != null && m.agent!.nom.isNotEmpty)
        ? m.agent!.nom
        : 'Votre agent';
    final telephone = m.agent?.telephone;

    String etat;
    if (m.enAttente) {
      etat = "$nomAgent n'a pas encore accepté la mission.";
    } else if (m.terminee) {
      etat = 'Mission terminée.';
    } else if (m.refusee) {
      etat = '$nomAgent a refusé la mission.';
    } else if (it != null) {
      final arrivee = DateTime.now().add(Duration(seconds: it.dureeSecondes.round()));
      etat = 'Arrivée estimée dans ${GeoService.formaterDuree(it.dureeSecondes)} '
          '(vers ${MissionStyle.heure(arrivee)}) · ${GeoService.formaterDistance(it.distanceKm)}';
    } else if (_calcul) {
      etat = "Calcul de l'itinéraire…";
    } else {
      etat = m.derniereEtapeFaite != null
          ? m.derniereEtapeFaite!.libelle
          : '$nomAgent a accepté la mission.';
    }

    return [
      Container(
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
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: MissionStyle.fond(m.couleur),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child:
                      Icon(MissionStyle.icone(m.icone), color: couleur, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(nomAgent,
                          style: GoogleFonts.poppins(
                              fontSize: 14, fontWeight: FontWeight.w700)),
                      Text(m.libelle,
                          style: GoogleFonts.poppins(
                              fontSize: 12, color: AppColors.textSecond)),
                    ],
                  ),
                ),
                PastilleStatutMission(statut: m.statut),
              ],
            ),
            const SizedBox(height: 12),
            Text(etat,
                style: GoogleFonts.poppins(
                    fontSize: 13, fontWeight: FontWeight.w600)),
            if (m.debutChrono != null) ...[
              const SizedBox(height: 8),
              ChronoMission(depuis: m.debutChrono!, couleur: couleur),
            ],
            if (telephone != null && m.ouverte) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => MissionActions.appeler(context, telephone),
                      icon: const Icon(Icons.call, size: 18),
                      label: Text('Appeler',
                          style: GoogleFonts.poppins(fontSize: 12)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.green,
                        side: const BorderSide(color: AppColors.green),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => MissionActions.whatsapp(context, telephone),
                      icon: const Icon(Icons.chat_outlined, size: 18),
                      label: Text('WhatsApp',
                          style: GoogleFonts.poppins(fontSize: 12)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF128C7E),
                        side: const BorderSide(color: Color(0xFF128C7E)),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 12),
      Container(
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
            Text('Étapes',
                style: GoogleFonts.poppins(
                    fontSize: 13, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            if (m.etapes.isEmpty)
              Text('Aucune étape définie.',
                  style: GoogleFonts.poppins(
                      fontSize: 12, color: AppColors.textSecond))
            else
              EtapesTimeline(mission: m),
          ],
        ),
      ),
      const SizedBox(height: 10),
      Text(
        "La position de l'agent est mise à jour toutes les ~12 secondes tant que son application est ouverte.",
        textAlign: TextAlign.center,
        style: GoogleFonts.poppins(fontSize: 10, color: AppColors.textSecond),
      ),
    ];
  }
}