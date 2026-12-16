// ═══════════════════════════════════════════════════════════════════
// Les fiches d'une commande, dans l'écran de détail (client, prestataire, agent)
// ═══════════════════════════════════════════════════════════════════
//
//   FichesCommandeCarte(commandeId: id, role: FicheActeur.prestataire, couleur: AppColors.green)
//
// La carte n'affiche que ce que le serveur autorise la personne à voir. Elle n'apparaît pas du tout
// quand la commande n'a aucune fiche (le pressing, par exemple) : aucun changement pour ces services.
// Elle se rafraîchit toute seule (toutes les 20 s et à chaque notification de commande) : une fiche
// devient « à remplir » dès que la commande atteint son étape.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/constants/app_colors.dart';
import '../../core/services/commande_notifier.dart';
import 'agenda_prestataire_screen.dart';
import 'fiche_api.dart';
import 'fiche_lecture.dart';
import 'fiche_modeles.dart';
import 'fiche_saisie.dart';
import 'fiche_style.dart';

class FichesCommandeCarte extends StatefulWidget {
  final int commandeId;

  /// Le rôle de la personne qui regarde : sert seulement à formuler les textes (« à remplir par… »).
  final String role;
  final Color couleur;

  /// Pour le lien « Mon agenda » (prestataire, fiches avec date et heure).
  final int? prestataireId;

  /// Appelé après une fiche enregistrée : l'écran peut se rafraîchir.
  final VoidCallback? onChange;

  /// Espace laissé sous la carte, SEULEMENT quand elle s'affiche.
  final double espaceApres;

  const FichesCommandeCarte({
    super.key,
    required this.commandeId,
    required this.role,
    this.couleur = AppColors.primary,
    this.prestataireId,
    this.onChange,
    this.espaceApres = 16,
  });

  @override
  State<FichesCommandeCarte> createState() => _FichesCommandeCarteEtat();
}

class _FichesCommandeCarteEtat extends State<FichesCommandeCarte> {
  List<FicheEtape> _fiches = const [];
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
      final liste = await FicheApi.deLaCommande(widget.commandeId);
      if (!mounted) return;
      setState(() => _fiches = liste);
    } catch (_) {
      // Silencieux : ce bloc est un complément, jamais une cause d'erreur à l'écran.
    } finally {
      _enCours = false;
    }
  }

  Future<void> _ouvrir(FicheEtape fiche) async {
    if (fiche.modifiable) {
      final enregistree =
          await FicheSaisie.ouvrir(context, fiche, couleur: widget.couleur);
      if (enregistree != null) {
        await _charger();
        widget.onChange?.call();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Fiche enregistrée ✓',
                style: GoogleFonts.poppins(color: Colors.white)),
            backgroundColor: AppColors.green,
          ));
        }
      }
    } else if (fiche.remplie) {
      await afficherFicheEnLecture(context, fiche, couleur: widget.couleur);
    }
  }

  bool get _afficherAgenda {
    if (widget.prestataireId == null) return false;
    if (widget.role != FicheActeur.prestataire) return false;
    for (final f in _fiches) {
      var date = false;
      var heure = false;
      for (final c in f.champs) {
        if (c.type == FicheType.date) date = true;
        if (c.type == FicheType.heure) heure = true;
      }
      if (date && heure) return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    if (_fiches.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(bottom: widget.espaceApres),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.assignment_outlined, size: 18, color: widget.couleur),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Fiches de la commande',
                      style: GoogleFonts.poppins(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary)),
                ),
                if (_afficherAgenda)
                  TextButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => AgendaPrestataireScreen(
                            prestataireId: widget.prestataireId!),
                      ),
                    ),
                    icon: Icon(Icons.event_outlined,
                        size: 16, color: widget.couleur),
                    label: Text('Mon agenda',
                        style: GoogleFonts.poppins(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: widget.couleur)),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            for (var i = 0; i < _fiches.length; i++) ...[
              if (i > 0) const Divider(height: 18, color: AppColors.border),
              _ligne(_fiches[i]),
            ],
          ],
        ),
      ),
    );
  }

  /// « diagnostic » reste tel quel ; un code de statut « ATTENTE_PAIEMENT » devient « attente paiement ».
  static String _nomEtape(String etape) {
    final brut = etape.trim();
    if (brut.isEmpty) return 'suivante';
    if (brut == brut.toUpperCase()) return brut.toLowerCase().replaceAll('_', ' ');
    return brut;
  }

  /// Ce que la ligne dit de l'état de la fiche, et si elle attire l'attention.
  String _etat(FicheEtape f) {
    if (f.remplie) {
      final par = f.auteurRole == null
          ? ''
          : ' par ${FicheActeur.libelle(f.auteurRole)}';
      if (f.photoManquante) return 'Remplie$par · photo à ajouter';
      return f.passee && !f.modifiable ? 'Remplie$par · figée' : 'Remplie$par';
    }
    if (!f.atteinte) return "À venir (étape « ${_nomEtape(f.etape)} »)";
    if (f.modifiable) {
      return f.bloqueMaintenant
          ? 'À remplir · obligatoire pour continuer'
          : 'À remplir';
    }
    return 'En attente de ${FicheActeur.libelle(f.acteur)}';
  }

  Widget _ligne(FicheEtape f) {
    final teinte = FicheStyle.couleur(f.couleur, parDefaut: widget.couleur);
    final attention = !f.remplie && f.modifiable;
    final action = f.modifiable
        ? (f.remplie ? 'Modifier' : 'Remplir')
        : (f.remplie ? 'Voir' : null);

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: action == null ? null : () => _ouvrir(f),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: teinte.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                f.remplie && !f.photoManquante
                    ? Icons.check_circle_outline
                    : FicheStyle.icone(f.icone),
                size: 20,
                color: teinte,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(f.titre,
                      style: GoogleFonts.poppins(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary)),
                  const SizedBox(height: 2),
                  Text(_etat(f),
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        fontWeight: attention ? FontWeight.w600 : FontWeight.w400,
                        color: attention ? teinte : AppColors.textSecond,
                      )),
                ],
              ),
            ),
            if (action != null)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: attention ? teinte : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: attention ? teinte : AppColors.border),
                ),
                child: Text(action,
                    style: GoogleFonts.poppins(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: attention ? Colors.white : teinte,
                    )),
              ),
          ],
        ),
      ),
    );
  }
}