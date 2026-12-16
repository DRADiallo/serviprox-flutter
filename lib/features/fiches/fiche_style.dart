// ═══════════════════════════════════════════════════════════════════
// Apparence d'une fiche : traduit les CLÉS de la Couche 2 en icône et en couleur
// ═══════════════════════════════════════════════════════════════════
//
// La configuration d'un service ne contient pas de code d'interface : elle dit seulement
// « icone: diagnostic », « couleur: ambre ». C'est ici, et seulement ici, que ces mots
// deviennent une icône et une couleur. Une clé inconnue donne l'apparence par défaut :
// une fiche nouvelle s'affiche correctement sans modifier ce fichier.
//
//   icone   : demande, diagnostic, outil, reception, rdv, soin, validation
//   couleur : bleu, ambre, vert, violet, rouge

import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';

class FicheStyle {
  FicheStyle._();

  static String _cle(String? brut) => (brut ?? '').trim().toLowerCase();

  static IconData icone(String? cle) {
    switch (_cle(cle)) {
      case 'demande':
        return Icons.assignment_outlined;
      case 'diagnostic':
        return Icons.search;
      case 'outil':
        return Icons.build_outlined;
      case 'reception':
        return Icons.inventory_2_outlined;
      case 'rdv':
        return Icons.event_outlined;
      case 'soin':
        return Icons.volunteer_activism_outlined;
      case 'validation':
        return Icons.verified_outlined;
      default:
        return Icons.description_outlined;
    }
  }

  /// La couleur demandée par la fiche, ou [parDefaut] (la couleur du rôle) si elle n'en demande pas.
  static Color couleur(String? cle, {Color parDefaut = AppColors.primary}) {
    switch (_cle(cle)) {
      case 'vert':
        return AppColors.green;
      case 'violet':
        return AppColors.purple;
      case 'ambre':
        return AppColors.amber;
      case 'rouge':
        return AppColors.red;
      case 'bleu':
        return AppColors.primary;
      default:
        return parDefaut;
    }
  }

  /// La teinte claire qui va avec la couleur (fond des pastilles).
  static Color fond(String? cle, {Color parDefaut = AppColors.primaryLight}) {
    switch (_cle(cle)) {
      case 'vert':
        return AppColors.greenLight;
      case 'violet':
        return AppColors.purpleLight;
      case 'ambre':
        return AppColors.amberLight;
      case 'rouge':
        return AppColors.redLight;
      case 'bleu':
        return AppColors.primaryLight;
      default:
        return parDefaut;
    }
  }
}