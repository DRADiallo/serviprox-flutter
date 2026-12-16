// ═══════════════════════════════════════════════════════════════════
// Liste des missions de l'agent : à accepter · en cours · terminées
// ═══════════════════════════════════════════════════════════════════
//
// Même liste pour tous les services : le titre, l'icône, la couleur et l'avancement de
// chaque mission viennent de sa configuration (Couche 2), jamais d'un test sur le service.

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/geo_service.dart';
import 'mission_agent_api.dart';
import 'mission_detail_screen.dart';
import 'mission_modeles.dart';
import 'mission_widgets.dart';
import 'missions_controller.dart';
import 'suivi_position_agent.dart';

class AgentMissionsListe extends StatefulWidget {
  final MissionsController controleur;

  /// 0 = à accepter, 1 = en cours, 2 = terminées.
  final int ongletInitial;

  const AgentMissionsListe({
    super.key,
    required this.controleur,
    this.ongletInitial = 1,
  });

  @override
  State<AgentMissionsListe> createState() => _AgentMissionsListeState();
}

class _AgentMissionsListeState extends State<AgentMissionsListe>
    with SingleTickerProviderStateMixin {
  late final TabController _onglets;
  final Set<int> _occupes = <int>{};

  @override
  void initState() {
    super.initState();
    _onglets = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.ongletInitial.clamp(0, 2).toInt(),
    );
  }

  @override
  void dispose() {
    _onglets.dispose();
    super.dispose();
  }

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

  Future<void> _repondre(MissionAgent m, bool accepter) async {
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
    setState(() => _occupes.add(m.affectationId));
    try {
      final maj =
          await MissionAgentApi.repondre(m.affectationId, accepter: accepter);
      widget.controleur.remplacer(maj);
      _message(accepter ? 'Mission acceptée' : 'Mission refusée');
      if (accepter && mounted) _onglets.animateTo(1);
    } on MissionApiException catch (e) {
      _message(e.message, erreur: true);
    } finally {
      if (mounted) setState(() => _occupes.remove(m.affectationId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controleur;
    return AnimatedBuilder(
      animation: Listenable.merge([c, SuiviPositionAgent.instance.position]),
      builder: (context, _) {
        final moi = SuiviPositionAgent.instance.position.value;
        final aAccepter = c.aAccepter;
        final actives = c.actives;
        final terminees = c.terminees;
        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            backgroundColor: AppColors.green,
            foregroundColor: Colors.white,
            elevation: 0,
            automaticallyImplyLeading: false,
            title: Text('Mes missions',
                style: GoogleFonts.poppins(
                    fontSize: 17, fontWeight: FontWeight.w600)),
            bottom: TabBar(
              controller: _onglets,
              indicatorColor: Colors.white,
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white70,
              labelStyle: GoogleFonts.poppins(
                  fontSize: 12, fontWeight: FontWeight.w600),
              unselectedLabelStyle: GoogleFonts.poppins(fontSize: 12),
              tabs: [
                Tab(text: 'À accepter (${aAccepter.length})'),
                Tab(text: 'En cours (${actives.length})'),
                Tab(text: 'Terminées (${terminees.length})'),
              ],
            ),
          ),
          body: TabBarView(
            controller: _onglets,
            children: [
              _liste(
                aAccepter,
                moi: moi,
                vide: 'Aucune mission à accepter',
                detailVide:
                    'Quand un prestataire vous confie une mission, elle apparaît ici.',
                icone: Icons.notifications_none,
              ),
              _liste(
                actives,
                moi: moi,
                vide: 'Aucune mission en cours',
                detailVide:
                    'Acceptez une mission pour la voir ici avec son itinéraire.',
                icone: Icons.route_outlined,
              ),
              _liste(
                terminees,
                moi: moi,
                vide: 'Aucune mission terminée',
                detailVide: "L'historique de vos missions s'affichera ici.",
                icone: Icons.history,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _liste(
    List<MissionAgent> missions, {
    required PositionGps? moi,
    required String vide,
    required String detailVide,
    required IconData icone,
  }) {
    final c = widget.controleur;
    final enAttenteDeDonnees = !c.premierChargementFait && c.chargement;

    Widget contenu;
    if (enAttenteDeDonnees && missions.isEmpty) {
      contenu = ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(height: 120),
          Center(child: CircularProgressIndicator()),
        ],
      );
    } else if (missions.isEmpty) {
      contenu = ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 60),
          if (c.erreur != null)
            BandeauInfo(
              icone: Icons.cloud_off_outlined,
              texte: c.erreur!,
              couleur: AppColors.red,
              fond: AppColors.redLight,
              action: TextButton(
                onPressed: () => c.charger(),
                child: const Text('Réessayer'),
              ),
            )
          else ...[
            Icon(icone, size: 52, color: AppColors.textMuted),
            const SizedBox(height: 12),
            Text(vide,
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                    fontSize: 15, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(detailVide,
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                    fontSize: 12, color: AppColors.textSecond)),
          ],
        ],
      );
    } else {
      contenu = ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        itemCount: missions.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (context, i) {
          final m = missions[i];
          return CarteMissionTuile(
            mission: m,
            distanceKm: m.ouverte ? distanceEntre(moi, m.pointCourant?.position) : null,
            occupe: _occupes.contains(m.affectationId),
            onOuvrir: () => ouvrirMission(context, m, controleur: c),
            onAccepter: m.enAttente ? () => _repondre(m, true) : null,
            onRefuser: m.enAttente ? () => _repondre(m, false) : null,
          );
        },
      );
    }

    return RefreshIndicator(
      onRefresh: () => c.charger(silencieux: true),
      child: contenu,
    );
  }
}