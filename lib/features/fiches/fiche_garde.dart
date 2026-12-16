// ═══════════════════════════════════════════════════════════════════
// Garde-fou avant de faire avancer une commande : les fiches obligatoires sont-elles remplies ?
// ═══════════════════════════════════════════════════════════════════
//
//   if (!await FicheGarde.autorise(context, _cmd['id'], couleur: AppColors.green)) return;
//
// • Une fiche obligatoire de l'étape en cours manque ET c'est à la personne de la remplir :
//   l'application s'arrête et lui propose de la remplir tout de suite (« blocage dur »).
// • Elle manque mais c'est à quelqu'un d'autre de la remplir : on prévient, la personne peut
//   continuer quand même (« blocage souple »).
// • Si le serveur des fiches ne répond pas, ou si la commande n'a aucune fiche, on laisse passer :
//   ce garde-fou ne doit jamais empêcher de travailler (le serveur reste le seul juge du statut).

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/constants/app_colors.dart';
import 'fiche_api.dart';
import 'fiche_modeles.dart';
import 'fiche_saisie.dart';

class FicheGarde {
  FicheGarde._();

  static int? _entier(Object? brut) {
    if (brut is num) return brut.toInt();
    if (brut == null) return null;
    return int.tryParse(brut.toString());
  }

  /// Vrai pendant qu'une vérification est en cours : un double appui sur « Avancer » ne doit pas
  /// ouvrir deux fenêtres l'une sur l'autre.
  static bool _occupe = false;

  /// true : on peut faire avancer la commande ; false : on s'arrête ici.
  static Future<bool> autorise(
    BuildContext context,
    Object? commandeId, {
    Color couleur = AppColors.primary,
  }) async {
    final id = _entier(commandeId);
    if (id == null) return true;
    if (_occupe) return false;
    _occupe = true;
    try {
      return await _verifier(context, id, couleur);
    } finally {
      _occupe = false;
    }
  }

  static Future<bool> _verifier(
      BuildContext context, int id, Color couleur) async {
    // Quelques tours : après avoir rempli la fiche, on revérifie (une photo peut manquer encore).
    for (var tour = 0; tour < 4; tour++) {
      FicheBlocage blocage;
      try {
        blocage = await FicheApi.blocage(id);
      } catch (_) {
        return true;
      }
      if (!blocage.bloque) return true;
      if (!context.mounted) return false;

      if (!blocage.dur) {
        return _dialogueSouple(context, blocage, couleur);
      }

      final remplir = await _dialogueDur(context, blocage, couleur);
      if (remplir != true) return false;
      if (!context.mounted) return false;
      final enregistree = await _remplir(context, id, blocage, couleur);
      if (!enregistree) return false;
    }
    return false;
  }

  /// Ouvre la première fiche manquante que la personne a le droit de remplir.
  static Future<bool> _remplir(
    BuildContext context,
    int commandeId,
    FicheBlocage blocage,
    Color couleur,
  ) async {
    List<FicheEtape> fiches;
    try {
      fiches = await FicheApi.deLaCommande(commandeId);
    } catch (_) {
      return false;
    }
    FicheEtape? cible;
    for (final ref in blocage.fiches) {
      for (final f in fiches) {
        if (f.code == ref.code && f.modifiable) {
          cible = f;
          break;
        }
      }
      if (cible != null) break;
    }
    if (cible == null || !context.mounted) return false;
    final enregistree = await FicheSaisie.ouvrir(context, cible, couleur: couleur);
    return enregistree != null;
  }

  static Future<bool?> _dialogueDur(
      BuildContext context, FicheBlocage blocage, Color couleur) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.assignment_late_outlined, color: couleur),
            const SizedBox(width: 8),
            Expanded(
              child: Text('Fiche à remplir',
                  style: GoogleFonts.poppins(
                      fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
        content: Text(blocage.message,
            style: GoogleFonts.poppins(
                fontSize: 13, color: AppColors.textPrimary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Plus tard',
                style: GoogleFonts.poppins(
                    fontWeight: FontWeight.w600, color: AppColors.textSecond)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: couleur,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            child: Text('Remplir maintenant',
                style: GoogleFonts.poppins(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  static Future<bool> _dialogueSouple(
      BuildContext context, FicheBlocage blocage, Color couleur) async {
    final continuer = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.info_outline, color: AppColors.amber),
            const SizedBox(width: 8),
            Expanded(
              child: Text('Fiche pas encore remplie',
                  style: GoogleFonts.poppins(
                      fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
        content: Text(blocage.message,
            style: GoogleFonts.poppins(
                fontSize: 13, color: AppColors.textPrimary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Attendre',
                style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: couleur,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            child: Text('Continuer quand même',
                style: GoogleFonts.poppins(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    return continuer == true;
  }
}