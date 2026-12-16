// lib/features/commande/recap_paiement_prestataire.dart
//
// RÉCAPITULATIF DU PAIEMENT — côté prestataire
// ─────────────────────────────────────────────
// Une seule carte qui rassemble, au moment d'encaisser (statut ATTENTE_PAIEMENT) puis
// une fois la commande clôturée (CLOTUREE) :
//   • les prestations (nom × quantité unité … montant) avec le CONSTAT du bilan appliqué :
//     « Annoncé : 4 kg → constaté : 5,2 kg », et les frais de collecte / livraison ;
//   • le CONTENU DÉCLARÉ par le client (descriptionColis) ;
//   • l'éventuel ajustement fait au bilan (total à la commande → facturé) et sa justification ;
//   • le montant à encaisser (ou encaissé) ;
//   • comment le client paie : espèces, ou en ligne ; une fois payé : opérateur,
//     référence de la transaction, date.
//
// Tout vient de la commande déjà chargée par l'écran (aucun appel réseau supplémentaire).
// La carte lit : statut, lignes, prixCourseCollecte, prixCourseLivraison, montantTotal,
// constatQuantite et detailPrixReel (constat, voir constat_quantite.dart), descriptionColis, acceptePaiementEnLigne,
// operateurPaiement, transactionId, montantPaye, datePaiement.
//
// v2 : ne dépend plus de recap_contenu.dart (remplacé par constat_quantite.dart).
// v3 : plus aucun mot propre à un service — le vocabulaire et les unités du constat
//      viennent de la configuration du service portée par la commande (Couche 2).

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/constants/app_colors.dart';
import '../../core/widgets/contenu_declare.dart';
import 'constat_quantite.dart';

class RecapPaiementPrestataire extends StatelessWidget {
  /// La commande telle que le serveur l'a renvoyée
  final Map<String, dynamic> commande;

  /// Montant confirmé au bilan, tel que l'écran le connaît (0 = on lit montantTotal)
  final double montant;

  const RecapPaiementPrestataire({
    super.key,
    required this.commande,
    this.montant = 0,
  });

  // ── Petits outils ──────────────────────────────────────────

  static double _nombre(dynamic v) {
    if (v is num) return v.toDouble();
    return double.tryParse(v?.toString() ?? '') ?? 0;
  }

  static double _montantLigne(Map<String, dynamic> l) {
    final m = l['montantLigne'];
    if (m is num) return m.toDouble();
    final q = l['quantite'];
    final p = l['prixUnitaire'];
    if (q is num && p is num) return (q * p).toDouble();
    return 0;
  }

  static String _fmt(double v) {
    final s = v.toStringAsFixed(0);
    final b = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
      b.write(s[i]);
    }
    return '${b.toString()} FCFA';
  }

  static String _fmtSigne(double v) =>
      '${v >= 0 ? '+' : '−'} ${_fmt(v.abs())}';

  /// Justification saisie au bilan : detailPrixReel = {"motif": "…", …}
  static String? _motif(dynamic brut) {
    if (brut == null) return null;
    try {
      final data = brut is String ? jsonDecode(brut) : brut;
      if (data is Map) {
        final m = data['motif']?.toString().trim();
        if (m != null && m.isNotEmpty) return m;
      }
    } catch (_) {}
    return null;
  }

  static String _libelleOperateur(String? code) {
    switch (code) {
      case 'WAVE':
        return 'Wave';
      case 'ORANGE_MONEY':
        return 'Orange Money';
      case 'YAS':
        return 'Mixx by Yas';
      case 'ESPECES':
        return 'Espèces';
    }
    if (code == null || code.isEmpty) return '';
    return code.replaceAll('_', ' ');
  }

  /// « 2026-12-11T14:32:05.123 » → « 11/12/2026 à 14h32 » (null si illisible)
  static String? _dateHeure(String? iso) {
    if (iso == null || iso.trim().isEmpty) return null;
    final d = DateTime.tryParse(iso.trim());
    if (d == null) return null;
    String deux(int n) => n.toString().padLeft(2, '0');
    return '${deux(d.day)}/${deux(d.month)}/${d.year} à ${deux(d.hour)}h${deux(d.minute)}';
  }

  // ── Affichage ──────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final statut = commande['statut']?.toString() ?? '';
    final paye = statut == 'CLOTUREE';

    final lignes = ConstatQuantite.lignesEffectives(commande);
    final fraisCollecte = ConstatQuantite.fraisCollecte(commande);
    final fraisLivraison = ConstatQuantite.fraisLivraison(commande);

    var calcule = fraisCollecte + fraisLivraison;
    for (final l in lignes) {
      calcule += _montantLigne(l);
    }

    final enregistre = _nombre(commande['montantTotal']);
    final total =
        montant > 0 ? montant : (enregistre > 0 ? enregistre : calcule);

    // Ajustement fait au bilan : montant à la commande → montant facturé (detailPrixReel).
    final detail = ConstatQuantite.detail(commande);
    final initial = _nombre(detail?['montantInitial']);
    final facture = _nombre(detail?['montantFacture']);
    final ecart = facture - initial;
    final ajuste = initial > 0 && facture > 0 && ecart.abs() > 0.5;

    // La note proposée automatiquement répète le détail « annoncé → constaté » : on ne
    // l'affiche que si le prestataire l'a modifiée ou complétée.
    var motif = _motif(commande['detailPrixReel']);
    final ajustees = ConstatQuantite.ajustees(commande);
    if (motif != null &&
        ajustees.isNotEmpty &&
        motif == ConstatQuantite.noteAuto(ajustees, ConstatQuantite.config(commande))) {
      motif = null;
    }
    final articles =
        ContenuDeclare.parse(commande['descriptionColis']?.toString());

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
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _entete(paye),
          const SizedBox(height: 12),

          // ── Prestations ──
          if (lignes.isEmpty)
            Text(
              'Aucune prestation détaillée.',
              style: GoogleFonts.poppins(
                  fontSize: 12, color: AppColors.textSecond),
            )
          else
            for (final l in lignes) _ligne(l),

          // ── Frais ──
          if (fraisCollecte > 0) _ligneFrais('Frais collecte', fraisCollecte),
          if (fraisLivraison > 0)
            _ligneFrais('Frais livraison', fraisLivraison),

          // ── Contenu déclaré ──
          if (articles.isNotEmpty) ...[
            const Divider(height: 22, color: Color(0xFFE5E7EB)),
            _blocContenu(articles),
          ],

          const Divider(height: 22, color: Color(0xFFE5E7EB)),

          // ── Ajustement fait au bilan ──
          if (ajuste || motif != null) ...[
            if (ajuste) ...[
              _ligneDetail('Total à la commande', _fmt(initial)),
              _ligneDetail('Ajusté au bilan', _fmtSigne(ecart),
                  couleur: AppColors.amber),
            ],
            if (motif != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '« $motif »',
                  style: GoogleFonts.poppins(
                    fontSize: 11.5,
                    fontStyle: FontStyle.italic,
                    color: AppColors.textSecond,
                    height: 1.4,
                  ),
                ),
              ),
            const SizedBox(height: 2),
          ],

          // ── Total ──
          Row(
            children: [
              Expanded(
                child: Text(
                  paye ? 'Montant encaissé' : 'Montant à encaisser',
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Text(
                total > 0 ? _fmt(total) : 'En attente du bilan',
                style: GoogleFonts.poppins(
                  fontSize: total > 0 ? 17 : 13,
                  fontWeight: FontWeight.w800,
                  color: AppColors.green,
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),
          _blocPaiement(paye, total),
        ],
      ),
    );
  }

  Widget _entete(bool paye) {
    final couleur = paye ? AppColors.green : AppColors.amber;
    return Row(
      children: [
        const Icon(Icons.receipt_long_outlined,
            size: 18, color: AppColors.green),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Récapitulatif du paiement',
            style: GoogleFonts.poppins(
              fontWeight: FontWeight.w600,
              fontSize: 14,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: couleur.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            paye ? 'Payé' : 'À encaisser',
            style: GoogleFonts.poppins(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: couleur,
            ),
          ),
        ),
      ],
    );
  }

  Widget _ligne(Map<String, dynamic> l) {
    final nom = l['typePrestation']?.toString() ?? '-';
    final etiquette = '$nom × ${ConstatQuantite.quantiteAvecUnite(l)}';

    // Constat du bilan : « Annoncé : 4 kg → constaté : 5,2 kg »
    String? constat;
    if (l['ajustee'] == true) {
      final declaree = _nombre(l['quantiteDeclaree']);
      final unite = l['unite']?.toString();
      constat = 'Annoncé : ${ConstatQuantite.quantiteTexte(declaree, unite, ConstatQuantite.config(commande))} '
          '→ constaté : ${ConstatQuantite.quantiteAvecUnite(l)}';
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  etiquette,
                  style: GoogleFonts.poppins(
                      fontSize: 13, color: AppColors.textPrimary),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _fmt(_montantLigne(l)),
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          if (constat != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                constat,
                style: GoogleFonts.poppins(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: AppColors.amber,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Contenu déclaré par le client, en lignes compactes.
  Widget _blocContenu(List<ArticleDeclare> articles) {
    final total = ContenuDeclare.total(articles);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.list_alt_outlined,
                size: 14, color: AppColors.green),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'CONTENU DÉCLARÉ PAR LE CLIENT',
                style: GoogleFonts.poppins(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.green,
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
                  color: AppColors.green,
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
                      color: AppColors.green,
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

  Widget _ligneFrais(String libelle, double montant) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              libelle,
              style: GoogleFonts.poppins(
                  fontSize: 12, color: AppColors.textSecond),
            ),
          ),
          Text(
            _fmt(montant),
            style: GoogleFonts.poppins(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppColors.amber,
            ),
          ),
        ],
      ),
    );
  }

  Widget _ligneDetail(String libelle, String valeur, {Color? couleur}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              libelle,
              style: GoogleFonts.poppins(
                  fontSize: 12, color: AppColors.textSecond),
            ),
          ),
          Text(
            valeur,
            style: GoogleFonts.poppins(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: couleur ?? AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  /// Comment le client paie (à encaisser) ou comment il a payé (clôturée)
  Widget _blocPaiement(bool paye, double total) {
    final enLigne = commande['acceptePaiementEnLigne'] == true;
    final operateur = commande['operateurPaiement']?.toString();
    final reference = commande['transactionId']?.toString();
    final date = _dateHeure(commande['datePaiement']?.toString());
    final montantPaye = _nombre(commande['montantPaye']);

    IconData icone;
    Color couleur;
    String titre;
    final details = <String>[];

    if (paye) {
      icone = Icons.check_circle_outline;
      couleur = AppColors.green;
      final nomOperateur = _libelleOperateur(operateur);
      titre = nomOperateur.isEmpty ? 'Paiement reçu' : 'Payé · $nomOperateur';
      if (reference != null && reference.isNotEmpty && reference != 'null') {
        details.add('Référence : $reference');
      }
      if (montantPaye > 0) details.add('Montant payé : ${_fmt(montantPaye)}');
      if (date != null) details.add('Le $date');
    } else if (enLigne) {
      icone = Icons.phone_iphone_outlined;
      couleur = AppColors.amber;
      titre = 'Paiement en ligne';
      details.add(
          "Le client paie depuis l'application (Wave, Orange Money ou Mixx by Yas). "
          "La commande se clôture dès que le paiement est fait.");
    } else {
      icone = Icons.payments_outlined;
      couleur = AppColors.amber;
      titre = 'Paiement en espèces';
      details.add(total > 0
          ? 'Encaissez ${_fmt(total)} auprès du client, puis appuyez sur « Espèces reçues ».'
          : 'Encaissez le montant auprès du client, puis appuyez sur « Espèces reçues ».');
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: couleur.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: couleur.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icone, size: 18, color: couleur),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titre,
                  style: GoogleFonts.poppins(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                for (final d in details)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      d,
                      style: GoogleFonts.poppins(
                        fontSize: 11.5,
                        color: AppColors.textSecond,
                        height: 1.4,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}