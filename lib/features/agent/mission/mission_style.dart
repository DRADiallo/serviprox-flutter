// ═══════════════════════════════════════════════════════════════════
// Apparence d'une mission : traduit les CLÉS de la Couche 2 en icône et en couleur
// ═══════════════════════════════════════════════════════════════════
//
// La configuration d'un service ne contient pas de code d'interface : elle dit seulement
// « icone: domicile », « couleur: vert ». C'est ici, et seulement ici, que ces mots
// deviennent une icône et une couleur. Une clé inconnue donne l'apparence par défaut :
// un service nouveau s'affiche correctement sans modifier ce fichier (il pourra
// simplement choisir parmi ces clés).
//
//   icone   : domicile, livraison, outil, soin, atelier, mission
//   couleur : vert, bleu, violet, ambre, rouge

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';

class MissionStyle {
  MissionStyle._();

  static String _cle(String? brut) => (brut ?? '').trim().toLowerCase();

  static IconData icone(String? cle) {
    switch (_cle(cle)) {
      case 'domicile':
        return Icons.home_outlined;
      case 'livraison':
        return Icons.local_shipping_outlined;
      case 'outil':
        return Icons.build_outlined;
      case 'soin':
        return Icons.volunteer_activism_outlined;
      case 'atelier':
        return Icons.storefront_outlined;
      default:
        return Icons.assignment_outlined;
    }
  }

  static Color couleur(String? cle) {
    switch (_cle(cle)) {
      case 'vert':
        return AppColors.green;
      case 'violet':
        return AppColors.purple;
      case 'ambre':
        return AppColors.amber;
      case 'rouge':
        return AppColors.red;
      default:
        return AppColors.primary;
    }
  }

  static Color fond(String? cle) {
    switch (_cle(cle)) {
      case 'vert':
        return AppColors.greenLight;
      case 'violet':
        return AppColors.purpleLight;
      case 'ambre':
        return AppColors.amberLight;
      case 'rouge':
        return AppColors.redLight;
      default:
        return AppColors.primaryLight;
    }
  }

  // ── Statut de la mission (vocabulaire de Couche 1, identique pour tous les services) ──

  static String libelleStatut(String statut) {
    switch (statut) {
      case 'EN_ATTENTE':
        return 'À accepter';
      case 'CONFIRMEE':
        return 'Acceptée';
      case 'EN_COURS':
        return 'En cours';
      case 'TERMINEE':
        return 'Terminée';
      case 'REFUSEE':
        return 'Refusée';
      default:
        return statut;
    }
  }

  static Color couleurStatut(String statut) {
    switch (statut) {
      case 'EN_ATTENTE':
        return AppColors.amber;
      case 'CONFIRMEE':
        return AppColors.primary;
      case 'EN_COURS':
        return AppColors.green;
      case 'REFUSEE':
        return AppColors.red;
      default:
        return AppColors.textSecond;
    }
  }

  static Color fondStatut(String statut) {
    switch (statut) {
      case 'EN_ATTENTE':
        return AppColors.amberLight;
      case 'CONFIRMEE':
        return AppColors.primaryLight;
      case 'EN_COURS':
        return AppColors.greenLight;
      case 'REFUSEE':
        return AppColors.redLight;
      default:
        return const Color(0xFFEEEEEE);
    }
  }

  // ── Cible d'une étape ──

  static IconData iconeCible(String? cible) =>
      cible == 'PRESTATAIRE' ? Icons.storefront_outlined : Icons.home_outlined;

  static String libelleCible(String? cible) {
    switch (cible) {
      case 'PRESTATAIRE':
        return "À l'atelier";
      case 'CLIENT':
        return 'Chez le client';
      default:
        return 'Destination';
    }
  }

  /// Heure « 09:05 » ; chaîne vide si inconnue.
  static String heure(DateTime? d) {
    if (d == null) return '';
    final h = d.hour.toString().padLeft(2, '0');
    final m = d.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  /// Durée « 1 h 05 », « 12 min », « 45 s ».
  static String duree(Duration d) {
    if (d.inSeconds < 60) return '${d.inSeconds < 0 ? 0 : d.inSeconds} s';
    if (d.inMinutes < 60) return '${d.inMinutes} min';
    final h = d.inHours;
    final m = d.inMinutes % 60;
    return '$h h ${m.toString().padLeft(2, '0')}';
  }

  /// Chronomètre « 12:34 » (minutes:secondes) ou « 1:02:03 ».
  static String chrono(Duration d) {
    final total = d.inSeconds < 0 ? 0 : d.inSeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }
}