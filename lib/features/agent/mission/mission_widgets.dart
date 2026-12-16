// ═══════════════════════════════════════════════════════════════════
// Composants d'affichage partagés par les écrans de mission
// ═══════════════════════════════════════════════════════════════════
//
// Aucun de ces composants ne connaît un service particulier : ils affichent ce que la
// mission contient (libellés, étapes, preuves, durées) tel que le serveur l'a préparé.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/geo_service.dart';
import 'mission_modeles.dart';
import 'mission_style.dart';

/// « À accepter », « En cours », « Terminée »… dans la couleur du statut.
class PastilleStatutMission extends StatelessWidget {
  final String statut;
  const PastilleStatutMission({super.key, required this.statut});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: MissionStyle.fondStatut(statut),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        MissionStyle.libelleStatut(statut),
        style: GoogleFonts.poppins(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: MissionStyle.couleurStatut(statut),
        ),
      ),
    );
  }
}

/// Une phrase mise en valeur : information, avertissement ou erreur.
class BandeauInfo extends StatelessWidget {
  final IconData icone;
  final String texte;
  final Color couleur;
  final Color fond;
  final Widget? action;

  const BandeauInfo({
    super.key,
    required this.icone,
    required this.texte,
    this.couleur = AppColors.primary,
    this.fond = AppColors.primaryLight,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: fond,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icone, size: 18, color: couleur),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              texte,
              style: GoogleFonts.poppins(
                  fontSize: 12, height: 1.4, color: AppColors.textPrimary),
            ),
          ),
          if (action != null) ...[const SizedBox(width: 8), action!],
        ],
      ),
    );
  }
}

/// Chronomètre qui court depuis `depuis` (durée d'une prestation, d'une intervention…).
class ChronoMission extends StatefulWidget {
  final DateTime depuis;
  final Color couleur;
  const ChronoMission(
      {super.key, required this.depuis, this.couleur = AppColors.green});

  @override
  State<ChronoMission> createState() => _ChronoMissionState();
}

class _ChronoMissionState extends State<ChronoMission> {
  Timer? _minuteur;

  @override
  void initState() {
    super.initState();
    _minuteur = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _minuteur?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ecoule = DateTime.now().difference(widget.depuis);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.timer_outlined, size: 16, color: widget.couleur),
        const SizedBox(width: 4),
        Text(
          MissionStyle.chrono(ecoule),
          style: GoogleFonts.poppins(
              fontSize: 14, fontWeight: FontWeight.w700, color: widget.couleur),
        ),
      ],
    );
  }
}

/// Une mission dans une liste.
class CarteMissionTuile extends StatelessWidget {
  final MissionAgent mission;

  /// Distance (à vol d'oiseau) entre l'agent et le lieu visé, si on la connaît.
  final double? distanceKm;
  final VoidCallback onOuvrir;
  final VoidCallback? onAccepter;
  final VoidCallback? onRefuser;
  final bool occupe;

  const CarteMissionTuile({
    super.key,
    required this.mission,
    required this.onOuvrir,
    this.distanceKm,
    this.onAccepter,
    this.onRefuser,
    this.occupe = false,
  });

  @override
  Widget build(BuildContext context) {
    final m = mission;
    final couleur = MissionStyle.couleur(m.couleur);
    final point = m.pointCourant;
    final adresse = point?.adresse ??
        (m.lieuClient.aAdresse ? m.lieuClient.libelleAdresse : null);
    final etape = m.etapeSuivante;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onOuvrir,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border, width: 0.8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: MissionStyle.fond(m.couleur),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(MissionStyle.icone(m.icone),
                        size: 22, color: couleur),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          m.libelle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                              fontSize: 14, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Commande #${m.commandeId}'
                          '${m.libelleService != null ? ' · ${m.libelleService}' : ''}',
                          style: GoogleFonts.poppins(
                              fontSize: 11, color: AppColors.textSecond),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  PastilleStatutMission(statut: m.statut),
                ],
              ),
              if (m.ouverte) ...[
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(MissionStyle.iconeCible(m.cibleCourante ?? 'CLIENT'),
                        size: 16, color: AppColors.textSecond),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${m.nomCible}'
                        '${adresse != null ? ' · $adresse' : ''}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                            fontSize: 12, color: AppColors.textPrimary),
                      ),
                    ),
                    if (distanceKm != null) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: AppColors.primaryLight,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          GeoService.formaterDistance(distanceKm!),
                          style: GoogleFonts.poppins(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary),
                        ),
                      ),
                    ],
                  ],
                ),
                if (mission.active && etape != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: m.progression,
                            minHeight: 6,
                            backgroundColor: AppColors.border,
                            valueColor: AlwaysStoppedAnimation<Color>(couleur),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '${m.etapesFaites}/${m.etapes.length}',
                        style: GoogleFonts.poppins(
                            fontSize: 11, color: AppColors.textSecond),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Prochaine étape : ${etape.libelle}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                        fontSize: 11, color: AppColors.textSecond),
                  ),
                ],
              ],
              if (m.enAttente && (onAccepter != null || onRefuser != null)) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (onRefuser != null)
                      Expanded(
                        child: OutlinedButton(
                          onPressed: occupe ? null : onRefuser,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.red,
                            side: const BorderSide(color: AppColors.red),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                          ),
                          child: Text('Refuser',
                              style: GoogleFonts.poppins(
                                  fontSize: 13, fontWeight: FontWeight.w600)),
                        ),
                      ),
                    if (onRefuser != null && onAccepter != null)
                      const SizedBox(width: 10),
                    if (onAccepter != null)
                      Expanded(
                        child: ElevatedButton(
                          onPressed: occupe ? null : onAccepter,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.green,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                          ),
                          child: Text('Accepter',
                              style: GoogleFonts.poppins(
                                  fontSize: 13, fontWeight: FontWeight.w600)),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// La liste des étapes d'une mission, avec l'heure de chacune, la preuve attendue
/// et la durée mesurée.
class EtapesTimeline extends StatelessWidget {
  final MissionAgent mission;
  const EtapesTimeline({super.key, required this.mission});

  @override
  Widget build(BuildContext context) {
    final etapes = mission.etapes;
    final couleur = MissionStyle.couleur(mission.couleur);
    final suivante = mission.active || mission.enAttente
        ? mission.prochaineEtape
        : null;

    return Column(
      children: [
        for (var i = 0; i < etapes.length; i++)
          _ligne(
            etapes[i],
            suivante: etapes[i].code == suivante,
            derniere: i == etapes.length - 1,
            couleur: couleur,
            etapeApres: i + 1 < etapes.length ? etapes[i + 1] : null,
          ),
      ],
    );
  }

  Widget _ligne(
    EtapeMission e, {
    required bool suivante,
    required bool derniere,
    required Color couleur,
    EtapeMission? etapeApres,
  }) {
    final fait = e.fait;
    final Color teinte = fait
        ? AppColors.green
        : (suivante ? couleur : AppColors.border);

    // Durée mesurée : de cette étape (chrono) à la suivante.
    Widget? duree;
    if (e.chrono && fait && e.faitLe != null) {
      if (etapeApres != null && etapeApres.fait && etapeApres.faitLe != null) {
        duree = Text(
          'Durée mesurée : ${MissionStyle.duree(etapeApres.faitLe!.difference(e.faitLe!))}',
          style: GoogleFonts.poppins(
              fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.green),
        );
      } else if (mission.ouverte) {
        duree = ChronoMission(depuis: e.faitLe!);
      }
    }

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 30,
            child: Column(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: fait ? AppColors.green : Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: teinte, width: suivante ? 3 : 2),
                  ),
                  child: fait
                      ? const Icon(Icons.check, size: 14, color: Colors.white)
                      : null,
                ),
                if (!derniere)
                  Expanded(
                    child: Container(
                      width: 2,
                      color: fait ? AppColors.green : AppColors.border,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: derniere ? 0 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          e.libelle,
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            fontWeight:
                                suivante ? FontWeight.w700 : FontWeight.w500,
                            color: fait || suivante
                                ? AppColors.textPrimary
                                : AppColors.textSecond,
                          ),
                        ),
                      ),
                      if (e.faitLe != null)
                        Text(
                          MissionStyle.heure(e.faitLe),
                          style: GoogleFonts.poppins(
                              fontSize: 11, color: AppColors.textSecond),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _puce(MissionStyle.iconeCible(e.cible),
                          MissionStyle.libelleCible(e.cible)),
                      if (e.preuve != null)
                        _puce(
                          Icons.photo_camera_outlined,
                          e.preuveObligatoire ? 'Photo exigée' : 'Photo conseillée',
                          fort: e.preuveObligatoire && !fait,
                        ),
                      if (e.chrono) _puce(Icons.timer_outlined, 'Durée mesurée'),
                    ],
                  ),
                  if (duree != null) ...[const SizedBox(height: 6), duree],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _puce(IconData icone, String texte, {bool fort = false}) {
    final couleur = fort ? AppColors.amber : AppColors.textSecond;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: fort ? AppColors.amberLight : const Color(0xFFF1F3F4),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icone, size: 11, color: couleur),
          const SizedBox(width: 3),
          Text(texte,
              style: GoogleFonts.poppins(fontSize: 10, color: couleur)),
        ],
      ),
    );
  }
}

/// Distance (à vol d'oiseau) entre deux positions connues ; null si l'une manque.
double? distanceEntre(PositionGps? a, PositionGps? b) {
  if (a == null || b == null) return null;
  return GeoService.distanceKm(a.latitude, a.longitude, b.latitude, b.longitude);
}