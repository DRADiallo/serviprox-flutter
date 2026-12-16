// ═══════════════════════════════════════════════════════════════════
// Ma tournée : tous les lieux à visiter, dans l'ordre, sur une seule carte
// ═══════════════════════════════════════════════════════════════════
//
// Reprend les missions acceptées de l'agent (collecte, livraison, intervention…) : pour
// chacune, le LIEU VISÉ EN CE MOMENT (le client, ou l'atelier selon l'étape en cours).
// Ordre conseillé : du plus proche au plus éloigné, à partir de la position de l'agent
// (ou l'ordre de passage fixé par le prestataire s'il y en a un). L'itinéraire complet,
// la distance, la durée et l'heure d'arrivée estimée à chaque arrêt viennent d'OSRM.
//
// Ce que cet écran n'est pas : un optimiseur de tournée (problème du voyageur de
// commerce). C'est un ordre raisonnable que l'agent peut changer.

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/geo_service.dart';
import '../../../core/services/itineraire_service.dart';
import '../../carte/osm_widgets.dart';
import 'itineraire_tournee_service.dart';
import 'mission_detail_screen.dart';
import 'mission_modeles.dart';
import 'mission_style.dart';
import 'mission_widgets.dart';
import 'missions_controller.dart';
import 'suivi_position_agent.dart';

class TourneeScreen extends StatefulWidget {
  final MissionsController controleur;
  const TourneeScreen({super.key, required this.controleur});

  @override
  State<TourneeScreen> createState() => _TourneeScreenState();
}

class _Arret {
  final MissionAgent mission;
  final PositionGps position;
  const _Arret(this.mission, this.position);
}

class _Plan {
  final List<_Arret> arrets;
  final List<MissionAgent> sansPosition;

  /// Missions localisées en plus des 10 que le serveur de routage accepte d'un coup.
  final int horsLimite;
  const _Plan(this.arrets, this.sansPosition, this.horsLimite);
}

class _TourneeScreenState extends State<TourneeScreen> {
  final MapController _carte = MapController();
  bool _carteprete = false;

  /// Faux : le plus proche d'abord. Vrai : l'ordre de passage donné par le prestataire.
  bool _ordrePrestataire = false;
  bool _ordreChoisiParAgent = false;

  Tournee? _tournee;
  String? _signatureTournee;
  String? _signatureEssayee;
  String? _erreur;
  bool _calcul = false;
  PositionGps? _departCalcul;
  DateTime? _heureCalcul;
  String? _signatureCadree;

  @override
  void initState() {
    super.initState();
    widget.controleur.addListener(_actualiser);
    SuiviPositionAgent.instance.position.addListener(_actualiser);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _evaluerCalcul();
    });
  }

  @override
  void dispose() {
    widget.controleur.removeListener(_actualiser);
    SuiviPositionAgent.instance.position.removeListener(_actualiser);
    super.dispose();
  }

  void _actualiser() {
    if (!mounted) return;
    setState(() {});
    _evaluerCalcul();
  }

  // ═══ Plan de la tournée ═══

  bool get _ordrePrestataireDisponible =>
      widget.controleur.actives.any((m) => m.ordrePassage != null);

  /// L'agent n'a rien choisi : l'ordre du prestataire s'il existe, sinon le plus proche.
  bool get _utiliserOrdrePrestataire =>
      _ordreChoisiParAgent ? _ordrePrestataire : _ordrePrestataireDisponible;

  _Plan _plan(PositionGps? moi) {
    final arrets = <_Arret>[];
    final sans = <MissionAgent>[];
    for (final m in widget.controleur.actives) {
      final p = m.pointCourant?.position;
      if (p == null) {
        sans.add(m);
      } else {
        arrets.add(_Arret(m, p));
      }
    }
    var ordonnes = _ordonner(arrets, moi);
    var horsLimite = 0;
    if (ordonnes.length > ItineraireTourneeService.maxArrets) {
      horsLimite = ordonnes.length - ItineraireTourneeService.maxArrets;
      ordonnes = ordonnes.sublist(0, ItineraireTourneeService.maxArrets);
    }
    return _Plan(ordonnes, sans, horsLimite);
  }

  /// La mission déjà commencée passe en premier ; ensuite l'ordre choisi.
  List<_Arret> _ordonner(List<_Arret> arrets, PositionGps? moi) {
    if (arrets.length < 2) return arrets;
    final enCours = arrets.where((a) => a.mission.enCours).toList();
    final autres = arrets.where((a) => !a.mission.enCours).toList();
    final premiers = _trier(enCours, moi);
    final depart = premiers.isNotEmpty ? premiers.last.position : moi;
    return [...premiers, ..._trier(autres, depart)];
  }

  List<_Arret> _trier(List<_Arret> liste, PositionGps? depart) {
    if (liste.length < 2) return liste;
    if (_utiliserOrdrePrestataire) {
      final rang = <int, int>{};
      for (var i = 0; i < liste.length; i++) {
        rang[liste[i].mission.affectationId] = i;
      }
      final copie = List<_Arret>.of(liste);
      copie.sort((a, b) {
        final oa = a.mission.ordrePassage ?? 1 << 30;
        final ob = b.mission.ordrePassage ?? 1 << 30;
        if (oa != ob) return oa.compareTo(ob);
        return rang[a.mission.affectationId]!
            .compareTo(rang[b.mission.affectationId]!);
      });
      return copie;
    }
    final origine = depart ?? liste.first.position;
    final ordre = ItineraireTourneeService.ordreParProximite(
        origine, liste.map((a) => a.position).toList());
    return [for (final i in ordre) liste[i]];
  }

  String _signatureDe(List<_Arret> arrets) => arrets
      .map((a) =>
          '${a.mission.affectationId}@${a.position.latitude.toStringAsFixed(5)},'
          '${a.position.longitude.toStringAsFixed(5)}')
      .join('|');

  // ═══ Itinéraire ═══

  void _evaluerCalcul({bool forcer = false}) {
    final moi = SuiviPositionAgent.instance.position.value;
    if (moi == null || _calcul) return;
    final plan = _plan(moi);
    if (plan.arrets.isEmpty) return;
    final signature = _signatureDe(plan.arrets);
    final deplacementM = _departCalcul == null
        ? double.infinity
        : GeoService.distanceKm(moi.latitude, moi.longitude,
                _departCalcul!.latitude, _departCalcul!.longitude) *
            1000;
    final ecoule = _heureCalcul == null
        ? const Duration(days: 1)
        : DateTime.now().difference(_heureCalcul!);
    if (forcer ||
        signature != _signatureEssayee ||
        (deplacementM > 500 && ecoule > const Duration(seconds: 60))) {
      _calculer(plan, moi, signature);
    }
  }

  Future<void> _calculer(_Plan plan, PositionGps moi, String signature) async {
    if (_calcul) return;
    setState(() {
      _calcul = true;
      _erreur = null;
    });
    try {
      final t = await ItineraireTourneeService.calculer(
        depart: moi,
        arrets: plan.arrets.map((a) => a.position).toList(),
      );
      if (!mounted) return;
      setState(() {
        _tournee = t;
        _signatureTournee = signature;
        _signatureEssayee = signature;
        _departCalcul = moi;
        _heureCalcul = DateTime.now();
      });
      if (_signatureCadree != signature) _cadrer();
    } on ItineraireException catch (e) {
      if (!mounted) return;
      setState(() {
        _tournee = null;
        _signatureTournee = null;
        _signatureEssayee = signature; // pas de nouvel essai avant un vrai changement
        _departCalcul = moi;
        _heureCalcul = DateTime.now();
        _erreur = e.message;
      });
      if (_signatureCadree != signature) _cadrer();
    } finally {
      if (mounted) setState(() => _calcul = false);
    }
  }

  /// Cadre la carte sur toute la tournée.
  void _cadrer() {
    if (!_carteprete) return;
    final moi = SuiviPositionAgent.instance.position.value;
    final plan = _plan(moi);
    final points = <LatLng>[];
    final t = _tournee;
    if (t != null && _signatureTournee == _signatureDe(plan.arrets)) {
      points.addAll(t.trace.map((p) => LatLng(p.latitude, p.longitude)));
    } else {
      if (moi != null) points.add(LatLng(moi.latitude, moi.longitude));
      for (final a in plan.arrets) {
        points.add(LatLng(a.position.latitude, a.position.longitude));
      }
    }
    if (points.isEmpty) return;
    _signatureCadree = _signatureDe(plan.arrets);
    if (points.length == 1) {
      _carte.move(points.first, 15);
      return;
    }
    _carte.fitCamera(CameraFit.coordinates(
      coordinates: points,
      padding: const EdgeInsets.fromLTRB(40, 40, 40, 40),
      maxZoom: 16,
    ));
  }

  /// Lance le guidage pas à pas de TOUTE la tournée dans Google Maps.
  void _lancerNavigation(_Plan plan) {
    if (plan.arrets.isEmpty) return;
    String c(PositionGps p) =>
        '${p.latitude.toStringAsFixed(6)},${p.longitude.toStringAsFixed(6)}';
    final destination = plan.arrets.last.position;
    final etapes = plan.arrets
        .sublist(0, plan.arrets.length - 1)
        .map((a) => c(a.position))
        .join('|');
    final uri = Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': c(destination),
      if (etapes.isNotEmpty) 'waypoints': etapes,
      'travelmode': 'driving',
    });
    ouvrirUrlExterne(context, uri,
        messageErreur: "Impossible d'ouvrir Google Maps");
  }

  // ═══ Affichage ═══

  @override
  Widget build(BuildContext context) {
    final moi = SuiviPositionAgent.instance.position.value;
    final plan = _plan(moi);
    final signature = _signatureDe(plan.arrets);
    final tournee = (_tournee != null && _signatureTournee == signature)
        ? _tournee
        : null;
    final montrerCarte = plan.arrets.isNotEmpty;
    final hauteurCarte =
        (MediaQuery.of(context).size.height * 0.34).clamp(200.0, 330.0).toDouble();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.green,
        foregroundColor: Colors.white,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Text('Ma tournée',
            style:
                GoogleFonts.poppins(fontSize: 17, fontWeight: FontWeight.w600)),
        actions: [
          IconButton(
            tooltip: "Recalculer l'itinéraire",
            onPressed: (_calcul || plan.arrets.isEmpty)
                ? null
                : () async {
                    await SuiviPositionAgent.instance.releverEtEnvoyer();
                    _evaluerCalcul(forcer: true);
                  },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          if (montrerCarte)
            SizedBox(height: hauteurCarte, child: _buildCarte(plan, moi, tournee)),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async {
                await widget.controleur.charger(silencieux: true);
                await SuiviPositionAgent.instance.releverEtEnvoyer();
                _evaluerCalcul(forcer: true);
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                children: _contenu(plan, moi, tournee),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCarte(_Plan plan, PositionGps? moi, Tournee? tournee) {
    final premier = plan.arrets.first.position;
    final centre = moi != null
        ? LatLng(moi.latitude, moi.longitude)
        : LatLng(premier.latitude, premier.longitude);
    final trace = tournee == null
        ? const <LatLng>[]
        : tournee.trace.map((p) => LatLng(p.latitude, p.longitude)).toList();

    return Stack(
      children: [
        FlutterMap(
          mapController: _carte,
          options: MapOptions(
            initialCenter: centre,
            initialZoom: 13,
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
                    color: AppColors.primary,
                    borderStrokeWidth: 2,
                    borderColor: Colors.white,
                  ),
                ],
              ),
            MarkerLayer(
              markers: [
                if (moi != null)
                  Marker(
                    point: LatLng(moi.latitude, moi.longitude),
                    width: 22,
                    height: 22,
                    child: const PointClient(),
                  ),
                for (var i = 0; i < plan.arrets.length; i++)
                  Marker(
                    point: LatLng(plan.arrets[i].position.latitude,
                        plan.arrets[i].position.longitude),
                    width: 34,
                    height: 34,
                    child: _numero(i + 1, plan.arrets[i].mission),
                  ),
              ],
            ),
          ],
        ),
        Positioned(
          right: 0,
          bottom: 0,
          child: AttributionOsm(
              complement: tournee == null ? null : 'Itinéraire : OSRM'),
        ),
        Positioned(
          top: 10,
          right: 10,
          child: Column(
            children: [
              BoutonsZoom(controleur: _carte),
              const SizedBox(height: 8),
              BoutonRondCarte(
                icone: Icons.fit_screen,
                infobulle: 'Tout voir',
                onTap: _cadrer,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _numero(int numero, MissionAgent m) {
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: MissionStyle.couleur(m.couleur),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
      ),
      child: Text(
        '$numero',
        style: GoogleFonts.poppins(
            fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white),
      ),
    );
  }

  List<Widget> _contenu(_Plan plan, PositionGps? moi, Tournee? tournee) {
    final liste = <Widget>[];
    final aucune =
        plan.arrets.isEmpty && plan.sansPosition.isEmpty;

    if (aucune) {
      liste.add(const SizedBox(height: 50));
      liste.add(const Icon(Icons.route_outlined,
          size: 52, color: AppColors.textMuted));
      liste.add(const SizedBox(height: 12));
      liste.add(Text('Aucune mission à parcourir',
          textAlign: TextAlign.center,
          style:
              GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w600)));
      liste.add(const SizedBox(height: 6));
      liste.add(Text(
          'Acceptez une mission : sa destination et votre itinéraire apparaîtront ici.',
          textAlign: TextAlign.center,
          style: GoogleFonts.poppins(
              fontSize: 12, color: AppColors.textSecond)));
      return liste;
    }

    // Résumé
    liste.add(_resume(plan, tournee));
    liste.add(const SizedBox(height: 12));

    if (moi == null) {
      liste.add(BandeauInfo(
        icone: Icons.location_off_outlined,
        texte: SuiviPositionAgent.instance.probleme.value ??
            "Votre position n'est pas encore connue : l'itinéraire ne peut pas être calculé.",
        couleur: AppColors.amber,
        fond: AppColors.amberLight,
        action: TextButton(
          onPressed: () async {
            await SuiviPositionAgent.instance.releverEtEnvoyer();
            _evaluerCalcul(forcer: true);
          },
          child: const Text('Réessayer'),
        ),
      ));
      liste.add(const SizedBox(height: 12));
    }

    if (_erreur != null) {
      liste.add(BandeauInfo(
        icone: Icons.alt_route,
        texte: "$_erreur. L'ordre reste valable à vol d'oiseau.",
        couleur: AppColors.amber,
        fond: AppColors.amberLight,
      ));
      liste.add(const SizedBox(height: 12));
    }

    // Choix de l'ordre
    if (plan.arrets.length > 1 && _ordrePrestataireDisponible) {
      liste.add(Wrap(
        spacing: 8,
        children: [
          ChoiceChip(
            label: Text('Ordre du prestataire',
                style: GoogleFonts.poppins(fontSize: 12)),
            selected: _utiliserOrdrePrestataire,
            onSelected: (_) => _choisirOrdre(true),
          ),
          ChoiceChip(
            label: Text("Plus proche d'abord",
                style: GoogleFonts.poppins(fontSize: 12)),
            selected: !_utiliserOrdrePrestataire,
            onSelected: (_) => _choisirOrdre(false),
          ),
        ],
      ));
      liste.add(const SizedBox(height: 12));
    }

    // Arrêts
    var cumul = 0.0;
    for (var i = 0; i < plan.arrets.length; i++) {
      final a = plan.arrets[i];
      TronconTournee? troncon;
      if (tournee != null && i < tournee.troncons.length) {
        troncon = tournee.troncons[i];
        cumul += troncon.dureeSecondes;
      }
      final arrivee = (troncon != null)
          ? DateTime.now().add(Duration(seconds: cumul.round()))
          : null;
      liste.add(_ligneArret(i + 1, a, troncon, arrivee, moi));
      liste.add(const SizedBox(height: 10));
    }

    if (plan.horsLimite > 0) {
      liste.add(BandeauInfo(
        icone: Icons.info_outline,
        texte:
            "${plan.horsLimite} autre(s) mission(s) ne sont pas dans cet itinéraire (10 arrêts au maximum). "
            "Terminez-en quelques-unes pour les voir.",
      ));
      liste.add(const SizedBox(height: 12));
    }

    if (plan.arrets.isNotEmpty) {
      liste.add(ElevatedButton.icon(
        onPressed: () => _lancerNavigation(plan),
        icon: const Icon(Icons.navigation_outlined),
        label: Text('Lancer le guidage de toute la tournée',
            style:
                GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600)),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ));
      liste.add(const SizedBox(height: 4));
      liste.add(Text(
        'Ouvre Google Maps avec tous les arrêts. Les heures indiquées sont des estimations '
        'de trajet, sans le temps passé sur place.',
        textAlign: TextAlign.center,
        style: GoogleFonts.poppins(fontSize: 10, color: AppColors.textSecond),
      ));
    }

    // Missions sans position
    if (plan.sansPosition.isNotEmpty) {
      liste.add(const SizedBox(height: 18));
      liste.add(Text('Position inconnue',
          style:
              GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700)));
      liste.add(const SizedBox(height: 4));
      liste.add(Text(
          "Ouvrez la mission pour chercher l'adresse sur la carte ou poser l'épingle.",
          style: GoogleFonts.poppins(
              fontSize: 11, color: AppColors.textSecond)));
      liste.add(const SizedBox(height: 8));
      for (final m in plan.sansPosition) {
        liste.add(Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: CarteMissionTuile(
            mission: m,
            onOuvrir: () =>
                ouvrirMission(context, m, controleur: widget.controleur),
          ),
        ));
      }
    }
    return liste;
  }

  void _choisirOrdre(bool prestataire) {
    setState(() {
      _ordreChoisiParAgent = true;
      _ordrePrestataire = prestataire;
    });
    _evaluerCalcul(forcer: true);
  }

  Widget _resume(_Plan plan, Tournee? tournee) {
    Widget corps;
    if (_calcul) {
      corps = Row(
        children: [
          const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 10),
          Text("Calcul de l'itinéraire…",
              style: GoogleFonts.poppins(fontSize: 13)),
        ],
      );
    } else if (tournee != null) {
      corps = Row(
        children: [
          const Icon(Icons.alt_route, color: AppColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${plan.arrets.length} arrêt${plan.arrets.length > 1 ? 's' : ''} · '
              '${GeoService.formaterDistance(tournee.distanceKm)} · '
              '${GeoService.formaterDuree(tournee.dureeSecondes)} de route',
              style: GoogleFonts.poppins(
                  fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      );
    } else {
      corps = Row(
        children: [
          const Icon(Icons.pin_drop_outlined, color: AppColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${plan.arrets.length} arrêt${plan.arrets.length > 1 ? 's' : ''} à visiter'
              '${plan.sansPosition.isNotEmpty ? ' · ${plan.sansPosition.length} sans position' : ''}',
              style: GoogleFonts.poppins(
                  fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border, width: 0.8),
      ),
      child: corps,
    );
  }

  Widget _ligneArret(int numero, _Arret a, TronconTournee? troncon,
      DateTime? arrivee, PositionGps? moi) {
    final m = a.mission;
    final distanceDirecte = distanceEntre(moi, a.position);
    final adresse = m.pointCourant?.adresse;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => ouvrirMission(context, m, controleur: widget.controleur),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border, width: 0.8),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 34, height: 34, child: _numero(numero, m)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(m.libelle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                            fontSize: 13, fontWeight: FontWeight.w700)),
                    Text(
                      '${m.nomCible}${adresse != null ? ' · $adresse' : ''}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                          fontSize: 12, color: AppColors.textSecond),
                    ),
                    if (m.etapeSuivante != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text('Ensuite : ${m.etapeSuivante!.libelle}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                                fontSize: 11, color: AppColors.primary)),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (arrivee != null)
                    Text('≈ ${MissionStyle.heure(arrivee)}',
                        style: GoogleFonts.poppins(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary)),
                  if (troncon != null)
                    Text(
                      '${GeoService.formaterDistance(troncon.distanceKm)} · '
                      '${GeoService.formaterDuree(troncon.dureeSecondes)}',
                      style: GoogleFonts.poppins(
                          fontSize: 10, color: AppColors.textSecond),
                    )
                  else if (distanceDirecte != null)
                    Text('à ${GeoService.formaterDistance(distanceDirecte)}',
                        style: GoogleFonts.poppins(
                            fontSize: 10, color: AppColors.textSecond)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}