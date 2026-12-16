// ═══════════════════════════════════════════════════════════════════
// Lecture d'une fiche remplie : « libellé : valeur », sans logique de service
// ═══════════════════════════════════════════════════════════════════

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/constants/app_colors.dart';
import 'fiche_modeles.dart';
import 'fiche_style.dart';

class FicheLecture extends StatelessWidget {
  final FicheEtape fiche;
  final Color couleur;

  const FicheLecture({
    super.key,
    required this.fiche,
    this.couleur = AppColors.primary,
  });

  @override
  Widget build(BuildContext context) {
    final lignes = <Widget>[];
    for (final champ in fiche.champs) {
      final brut = fiche.valeurs[champ.code];
      if (brut == null) continue;
      final texte = FicheFormat.valeur(champ, brut);
      if (texte.trim().isEmpty) continue;
      lignes.add(_ligne(champ.label, texte));
    }
    if (fiche.preuve != null) {
      lignes.add(_ligne('Photo', fiche.preuveFournie ? 'Ajoutée ✓' : 'Pas encore ajoutée'));
    }
    if (lignes.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text('Aucune information saisie.',
            style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond)),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: lignes);
  }

  Widget _ligne(String label, String valeur) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: GoogleFonts.poppins(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textSecond)),
          const SizedBox(height: 2),
          Text(valeur,
              style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary)),
        ],
      ),
    );
  }
}

/// Ouvre une fiche en lecture seule dans une feuille.
Future<void> afficherFicheEnLecture(BuildContext context, FicheEtape fiche,
    {Color couleur = AppColors.primary}) {
  final teinte = FicheStyle.couleur(fiche.couleur, parDefaut: couleur);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      return Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: teinte.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(FicheStyle.icone(fiche.icone),
                        size: 20, color: teinte),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(fiche.titre,
                        style: GoogleFonts.poppins(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Flexible(
                child: SingleChildScrollView(
                  child: FicheLecture(fiche: fiche, couleur: teinte),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}