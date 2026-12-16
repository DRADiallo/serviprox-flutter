// ═══════════════════════════════════════════════════════════════════
// « Agent en route » : les missions d'une commande, pour le client et le prestataire
// ═══════════════════════════════════════════════════════════════════
//
// Un seul bloc à poser dans un écran de commande. Il ne s'affiche que s'il existe au
// moins une mission pour cette commande : une commande sans agent n'est donc pas
// changée d'un pixel. Il se met à jour tout seul (toutes les 20 s et à chaque
// notification de commande).
//
// Quel que soit le service (pressing, réparation, soins…), les libellés, icônes et
// couleurs viennent de la configuration, jamais d'un test sur le type de service.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:memoireserviprox/core/constants/app_colors.dart';
import 'package:memoireserviprox/core/services/commande_notifier.dart';
import 'package:memoireserviprox/features/agent/mission/mission_agent_api.dart';
import 'package:memoireserviprox/features/agent/mission/mission_modeles.dart';
import 'package:memoireserviprox/features/agent/mission/mission_style.dart';
import 'package:memoireserviprox/features/agent/mission/mission_widgets.dart';

import '../agent/mission/suivi_agent_carte_screen.dart';

class MissionsCommandeCarte extends StatefulWidget {
  final int commandeId;
  final Color couleur;

  /// Le prestataire veut voir qu'un agent a refusé ; le client n'en a pas besoin.
  final bool afficherRefus;

  /// Espace laissé sous le bloc, SEULEMENT quand il s'affiche (sans mission : rien du tout).
  final double espaceApres;

  const MissionsCommandeCarte({
    super.key,
    required this.commandeId,
    this.couleur = AppColors.primary,
    this.afficherRefus = false,
    this.espaceApres = 0,
  });

  @override
  State<MissionsCommandeCarte> createState() => _MissionsCommandeCarteState();
}

class _MissionsCommandeCarteState extends State<MissionsCommandeCarte> {
  List<MissionAgent> _missions = const [];
  bool _enCours = false;
  Timer? _minuteur;

  @override
  void initState() {
    super.initState();
    commandeRefreshTrigger.addListener(_surNotification);
    _minuteur = Timer.periodic(const Duration(seconds: 20), (_) => _charger());
    _charger();
  }

  @override
  void dispose() {
    _minuteur?.cancel();
    commandeRefreshTrigger.removeListener(_surNotification);
    super.dispose();
  }

  void _surNotification() => _charger();

  Future<void> _charger() async {
    if (_enCours) return;
    _enCours = true;
    try {
      final liste =
          await MissionAgentApi.missionsDeLaCommande(widget.commandeId);
      if (!mounted) return;
      setState(() => _missions = liste);
    } on MissionApiException {
      // Silencieux : ce bloc est un complément, jamais une cause d'erreur à l'écran.
    } finally {
      _enCours = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final visibles = _missions
        .where((m) => widget.afficherRefus || !m.refusee)
        .toList();
    if (visibles.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: EdgeInsets.only(bottom: widget.espaceApres),
      child: _carte(visibles),
    );
  }

  Widget _carte(List<MissionAgent> visibles) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 8,
              offset: const Offset(0, 2)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.directions_run, size: 18, color: widget.couleur),
              const SizedBox(width: 8),
              Text('Agents sur cette commande',
                  style: GoogleFonts.poppins(
                      fontSize: 14, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < visibles.length; i++) ...[
            if (i > 0) const Divider(height: 22),
            _ligne(visibles[i]),
          ],
        ],
      ),
    );
  }

  Widget _ligne(MissionAgent m) {
    final couleur = MissionStyle.couleur(m.couleur);
    final nomAgent = (m.agent != null && m.agent!.nom.isNotEmpty)
        ? m.agent!.nom
        : 'Un agent';
    final derniere = m.derniereEtapeFaite;
    String etat;
    if (m.enAttente) {
      etat = 'En attente de la réponse de $nomAgent';
    } else if (m.refusee) {
      etat = '$nomAgent a refusé cette mission';
    } else if (m.terminee) {
      final debut = m.debutMission;
      final fin = m.finMission;
      etat = (fin != null)
          ? 'Terminée à ${MissionStyle.heure(fin)}'
              '${debut != null ? ' · ${MissionStyle.duree(fin.difference(debut))}' : ''}'
          : 'Terminée';
    } else if (derniere != null) {
      etat = '${derniere.libelle}'
          '${derniere.faitLe != null ? ' · ${MissionStyle.heure(derniere.faitLe)}' : ''}';
    } else {
      etat = '$nomAgent a accepté la mission';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: MissionStyle.fond(m.couleur),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(MissionStyle.icone(m.icone), size: 20, color: couleur),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.libelle,
                      style: GoogleFonts.poppins(
                          fontSize: 13, fontWeight: FontWeight.w600)),
                  Text(
                    nomAgent,
                    style: GoogleFonts.poppins(
                        fontSize: 11, color: AppColors.textSecond),
                  ),
                ],
              ),
            ),
            PastilleStatutMission(statut: m.statut),
          ],
        ),
        const SizedBox(height: 8),
        if (m.active) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: m.progression,
              minHeight: 6,
              backgroundColor: AppColors.border,
              valueColor: AlwaysStoppedAnimation<Color>(couleur),
            ),
          ),
          const SizedBox(height: 6),
        ],
        Text(etat,
            style: GoogleFonts.poppins(
                fontSize: 12, color: AppColors.textPrimary)),
        if (m.debutChrono != null) ...[
          const SizedBox(height: 6),
          ChronoMission(depuis: m.debutChrono!, couleur: couleur),
        ],
        if (m.active) ...[
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => SuiviAgentCarteScreen(
                    affectationId: m.affectationId,
                    initiale: m,
                  ),
                ),
              ),
              icon: const Icon(Icons.map_outlined, size: 18),
              label: Text("Suivre l'agent sur la carte",
                  style: GoogleFonts.poppins(
                      fontSize: 12, fontWeight: FontWeight.w600)),
              style: OutlinedButton.styleFrom(
                foregroundColor: couleur,
                side: BorderSide(color: couleur),
                padding: const EdgeInsets.symmetric(vertical: 10),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),
        ],
      ],
    );
  }
}