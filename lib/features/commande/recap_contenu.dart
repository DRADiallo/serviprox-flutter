// lib/features/commande/recap_contenu.dart
//
// LE CONTENU DÉCLARÉ DANS LES RÉCAPITULATIFS
// ───────────────────────────────────────────
// Le client déclare ce qu'il confie (« 4 × Chemises, 3 × Lacoste… », voir
// core/widgets/contenu_declare.dart). Ce fichier le montre là où l'on récapitule
// la commande, et le rapproche des prestations comptées « à la pièce » :
//
//   • écran Nouvelle commande (client)        → ContenuRecapBloc + AvisRapprochement
//   • bilan du prestataire (BilanDialog)      → ContenuBilan
//   • récapitulatif du paiement (prestataire) → recap_paiement_prestataire.dart
//
// Rien n'est enregistré en plus : le contenu voyage dans Commande.descriptionColis
// (champ déjà géré par le backend) ; le rapprochement est calculé à l'affichage.
//
// Rapprochement : « 9 éléments déclarés » mais « 2 pièces » dans les prestations ?
//   → on le signale (jamais de changement de prix en silence). Côté client, si une
//     seule prestation est à la pièce, un bouton « Compter 9 pièces » l'ajuste.
//   → seules les prestations dont l'unité est la pièce sont comparées : un lavage
//     au kilo, un forfait ou une heure n'ont aucun rapport avec un nombre d'éléments.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/constants/app_colors.dart';
import '../../core/widgets/contenu_declare.dart';

// ═══════════════════════════════════════════════════════════════
// Rapprochement contenu déclaré ↔ prestations à la pièce
// ═══════════════════════════════════════════════════════════════

/// Quantité d'une prestation, avec son unité (« pièce », « kg », « forfait »…).
class QuantiteLigne {
  /// null ou vide = unité inconnue (anciennes commandes) → ignorée du rapprochement
  final String? unite;
  final num quantite;
  const QuantiteLigne(this.unite, this.quantite);
}

/// Résultat de la comparaison « éléments déclarés » ↔ « pièces comptées ».
class RapprochementContenu {
  final int declares; // total du contenu déclaré
  final int comptees; // somme des quantités des prestations à la pièce
  final int nbLignes; // nombre de prestations à la pièce

  const RapprochementContenu({
    required this.declares,
    required this.comptees,
    required this.nbLignes,
  });

  bool get coherent => declares == comptees;

  /// Une seule prestation à la pièce : on peut proposer d'ajuster sa quantité.
  bool get ajustable => nbLignes == 1;

  static String _elements(int n) => '$n élément${n > 1 ? 's' : ''}';
  static String _pieces(int n) => '$n pièce${n > 1 ? 's' : ''}';

  /// Texte du bouton d'ajustement : « Compter 9 pièces »
  String get libelleAjustement => 'Compter ${_pieces(declares)}';

  /// Message affiché au client (écran Nouvelle commande)
  String get messageClient =>
      '${_elements(declares)} déclaré${declares > 1 ? 's' : ''}, mais '
      '${_pieces(comptees)} comptée${comptees > 1 ? 's' : ''} dans les prestations.';

  /// Message affiché au prestataire (bilan)
  String get messagePrestataire =>
      '${_elements(declares)} déclaré${declares > 1 ? 's' : ''} · '
      '${_pieces(comptees)} facturée${comptees > 1 ? 's' : ''}. '
      'Vérifiez avant de confirmer le montant.';
}

class ControleContenu {
  ControleContenu._();

  static const List<String> _unitesPiece = <String>[
    'piece',
    'pieces',
    'pc',
    'pcs',
    'article',
    'articles',
    'unite',
    'unites',
    'element',
    'elements',
  ];

  static const Map<String, String> _accents = <String, String>{
    'à': 'a',
    'â': 'a',
    'ä': 'a',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'î': 'i',
    'ï': 'i',
    'ô': 'o',
    'ö': 'o',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ç': 'c',
  };

  static String _sansAccents(String s) {
    final b = StringBuffer();
    for (final c in s.split('')) {
      b.write(_accents[c] ?? c);
    }
    return b.toString();
  }

  /// « pièce », « Pièces », « piece », « pcs »… → true
  static bool estUnitePiece(String? unite) {
    if (unite == null) return false;
    final u = _sansAccents(unite.trim().toLowerCase());
    return _unitesPiece.contains(u);
  }

  /// Compare le contenu déclaré aux prestations à la pièce.
  /// null = rien à comparer (pas de contenu chiffré, ou aucune prestation à la pièce).
  static RapprochementContenu? evaluer(
    List<ArticleDeclare> articles,
    Iterable<QuantiteLigne> lignes,
  ) {
    final declares = ContenuDeclare.total(articles);
    if (declares == null) return null;

    var comptees = 0;
    var nb = 0;
    for (final l in lignes) {
      if (!estUnitePiece(l.unite)) continue;
      final q = l.quantite.round();
      if (q <= 0) continue;
      comptees += q;
      nb++;
    }
    if (nb == 0) return null;

    return RapprochementContenu(
        declares: declares, comptees: comptees, nbLignes: nb);
  }

  /// Lignes d'une commande reçue du serveur (liste, ou texte JSON) → liste de maps.
  static List<Map<String, dynamic>> lignesDe(Map<String, dynamic> commande) {
    dynamic brut = commande['lignes'];
    if (brut is String && brut.isNotEmpty) {
      try {
        brut = jsonDecode(brut);
      } catch (_) {
        return const <Map<String, dynamic>>[];
      }
    }
    if (brut is! List) return const <Map<String, dynamic>>[];

    final out = <Map<String, dynamic>>[];
    for (final e in brut) {
      if (e is Map) out.add(Map<String, dynamic>.from(e));
    }
    return out;
  }

  /// Quantités + unités des lignes d'une commande reçue du serveur.
  static List<QuantiteLigne> quantitesDe(Map<String, dynamic> commande) {
    final out = <QuantiteLigne>[];
    for (final l in lignesDe(commande)) {
      final q = l['quantite'];
      final unite = l['unite']?.toString();
      out.add(QuantiteLigne(
        (unite == null || unite.trim().isEmpty) ? null : unite,
        q is num ? q : 0,
      ));
    }
    return out;
  }
}

// ══════════
// Affichage
// ══════════

/// Contenu déclaré en lignes compactes, pour l'intérieur d'un récapitulatif :
///   CONTENU DÉCLARÉ                    9 éléments
///   4×  Chemises blanches
/// N'affiche rien si la liste est vide.
class ContenuRecapBloc extends StatelessWidget {
  final List<ArticleDeclare> articles;
  final Color accent;
  final String titre;

  const ContenuRecapBloc({
    super.key,
    required this.articles,
    this.accent = AppColors.primary,
    this.titre = 'CONTENU DÉCLARÉ',
  });

  @override
  Widget build(BuildContext context) {
    if (articles.isEmpty) return const SizedBox.shrink();
    final total = ContenuDeclare.total(articles);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.list_alt_outlined, size: 14, color: accent),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                titre,
                style: GoogleFonts.poppins(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: accent,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            if (total != null)
              Text(
                '$total élément${total > 1 ? 's' : ''}',
                style: GoogleFonts.poppins(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: accent,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        for (final a in articles)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 34,
                  child: Text(
                    a.quantite > 0 ? '${a.quantite}×' : '•',
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: accent,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    a.designation,
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Avertissement « 9 éléments déclarés, mais 2 pièces comptées… ».
/// N'affiche rien quand les deux nombres sont égaux.
/// Si [onAjuster] est donné (et qu'une seule prestation est à la pièce), un bouton
/// « Compter 9 pièces » permet de corriger en un toucher.
class AvisRapprochement extends StatelessWidget {
  final RapprochementContenu rapprochement;
  final bool pourPrestataire;
  final VoidCallback? onAjuster;

  const AvisRapprochement({
    super.key,
    required this.rapprochement,
    this.pourPrestataire = false,
    this.onAjuster,
  });

  @override
  Widget build(BuildContext context) {
    final r = rapprochement;
    if (r.coherent) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.amberLight,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.amber.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.info_outline, size: 15, color: AppColors.amber),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  pourPrestataire ? r.messagePrestataire : r.messageClient,
                  style: GoogleFonts.poppins(
                    fontSize: 11.5,
                    height: 1.4,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          if (onAjuster != null && r.ajustable) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: onAjuster,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                foregroundColor: AppColors.amber,
                side: const BorderSide(color: AppColors.amber),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Text(
                r.libelleAjustement,
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Bloc « contenu déclaré par le client » à poser dans le BILAN du prestataire.
/// Il lit tout seul `descriptionColis` et `lignes` de la commande ; n'affiche rien
/// si le client n'a rien déclaré.
class ContenuBilan extends StatelessWidget {
  final Map<String, dynamic> commande;

  const ContenuBilan({super.key, required this.commande});

  @override
  Widget build(BuildContext context) {
    final articles =
        ContenuDeclare.parse(commande['descriptionColis']?.toString());
    if (articles.isEmpty) return const SizedBox.shrink();

    final r =
        ControleContenu.evaluer(articles, ControleContenu.quantitesDe(commande));

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ContenuRecapBloc(
              articles: articles,
              accent: AppColors.green,
              titre: 'CONTENU DÉCLARÉ PAR LE CLIENT',
            ),
            if (r != null && !r.coherent) ...[
              const SizedBox(height: 8),
              AvisRapprochement(rapprochement: r, pourPrestataire: true),
            ],
            const SizedBox(height: 6),
            Text(
              'À vérifier à la remise : quantités, état, pesée.',
              style: GoogleFonts.poppins(
                fontSize: 10.5,
                color: AppColors.textSecond,
              ),
            ),
          ],
        ),
      ),
    );
  }
}