// lib/features/commande/bilan_constat_dialog.dart
//
// BILAN DE LA COMMANDE AVEC CONSTAT DE QUANTITÉ — zéro if(typeService)
// ───────────────────────────────────────────────────────────────────
// Remplace BilanDialog à l'ouverture du bilan (même signature, même résultat) :
//
//   1. CONTENU DÉCLARÉ par le client, en haut (ou « aucun contenu déclaré »),
//      avec un avertissement si « 9 éléments » ≠ « 2 pièces comptées »
//      (seulement si le service le demande : regles.controleContenuDeclare).
//   2. SERVICES : pour chaque prestation, la quantité annoncée et un champ
//      « quantité constatée » (pesée en kg, comptage de pièces, durée en heures…).
//      Le montant de la ligne et le total se recalculent tout seuls.
//   3. MONTANT FACTURÉ : suit le total calculé ; reste modifiable à la main.
//   4. NOTE POUR LE CLIENT : proposée automatiquement après un constat
//      (« Après pesée — lavage et repassage : 5,2 kg (annoncé : 4 kg). »),
//      obligatoire dès qu'un montant ou une quantité change (regles.motifObligatoire).
//
// COUCHE 1 / COUCHE 2 : ce dialogue ne contient AUCUN mot et AUCUNE unité propres à un
// service. Les mots (« Après pesée »…), les unités (kg, pièce, heure…), leurs décimales et
// les contrôles viennent de ConstatConfig (constat_config.dart), lue dans
// commande['constatQuantite'] : une copie de ConfigurationService.constatQuantite, figée à
// la création de la commande. Sans configuration : règles neutres.
//
// Le résultat (BilanConstatResult) hérite de BilanResult : l'écran continue d'utiliser
// `bilan.montant` et `bilan.detailPrixJson`. Le détail du constat voyage dans le champ
// backend existant `detailPrixReel` (voir constat_quantite.dart) — aucune route à ajouter.
//
// Dépendances : bilan_dialog.dart (BilanResult), constat_config.dart, constat_quantite.dart,
// core/widgets/contenu_declare.dart (ArticleDeclare, ContenuDeclare), AppColors.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/constants/app_colors.dart';
import '../../core/widgets/contenu_declare.dart';
import 'bilan_dialog.dart' show BilanResult;
import 'constat_config.dart';
import 'constat_quantite.dart';

double? _num(dynamic v) {
  if (v is num) return v.toDouble();
  if (v == null) return null;
  return double.tryParse(v.toString().trim().replaceAll(',', '.'));
}

// ═══════════════════════════════════════════════════════════════
// Résultat
// ═══════════════════════════════════════════════════════════════

/// Résultat du bilan avec constat : montant facturé, justification, et les quantités
/// constatées. `detailPrixJson` (envoyé en `detailPrix` à /fixer-prix) contient les
/// prestations dont la quantité a changé.
class BilanConstatResult extends BilanResult {
  /// Toutes les prestations avec leur quantité annoncée et constatée
  final List<ConstatLigne> lignes;
  final double fraisCollecte;
  final double fraisLivraison;

  const BilanConstatResult({
    required super.montant,
    required super.montantInitial,
    required super.justification,
    this.lignes = const <ConstatLigne>[],
    this.fraisCollecte = 0,
    this.fraisLivraison = 0,
  });

  /// Vrai si au moins une quantité constatée diffère de la quantité annoncée.
  bool get constatModifie => lignes.any((l) => l.ajustee);

  @override
  String? get detailPrixJson {
    final motif = justification.trim();
    if (!modifie && !constatModifie && motif.isEmpty) return null;

    final json = <String, dynamic>{
      'motif': motif,
      'montantInitial': montantInitial.round(),
      'montantFacture': montant.round(),
    };
    final ajustees = lignes.where((l) => l.ajustee).toList();
    if (ajustees.isNotEmpty) {
      json['lignes'] = ajustees.map((l) => l.toJson()).toList();
    }
    if (fraisCollecte > 0) json['fraisCollecte'] = fraisCollecte.round();
    if (fraisLivraison > 0) json['fraisLivraison'] = fraisLivraison.round();
    return jsonEncode(json);
  }
}

// ═══════════════════════════════════════════════════════════════
// Point d'entrée
// ═══════════════════════════════════════════════════════════════

class BilanConstatDialog {
  BilanConstatDialog._();

  /// Même signature que BilanDialog.show.
  static Future<BilanResult?> show(
    BuildContext context, {
    required Map<String, dynamic> commande,
        double montantInitial = 0,
    bool avecFraisCollecte = false, // true : le bilan permet de saisir les frais de collecte
  }) {
    return showDialog<BilanResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _BilanConstatContenu(
        commande: commande,
        montantInitial: montantInitial,
        avecFraisCollecte: avecFraisCollecte,
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// État d'une ligne de service
// ═══════════════════════════════════════════════════════════════

class _LigneBilan {
  final String nom;
  final double declaree; // quantité annoncée à la commande
  final double prixUnitaire; // 0 = inconnu
  final bool uniteConnue; // false → le prestataire peut choisir l'unité
  final TextEditingController ctrl; // quantité constatée (saisie)
  final ConstatConfig cfg; // règles du service (Couche 2)
  String? unite;

  _LigneBilan({
    required this.nom,
    required this.declaree,
    required this.prixUnitaire,
    required this.ctrl,
    required this.cfg,
    required String? unite,
  })  : unite = (unite == null || unite.trim().isEmpty) ? null : unite.trim(),
        uniteConnue = unite != null && unite.trim().isNotEmpty;

  /// Le prestataire peut constater cette quantité : le service fait un constat et
  /// l'unité n'est pas un forfait.
  bool get constatable => cfg.actif && cfg.constatable(unite);

  /// Quantité saisie, arrondie aux décimales de l'unité (null si vide ou illisible)
  double? get reelle {
    final brut = double.tryParse(
        ctrl.text.replaceAll(' ', '').replaceAll(',', '.').trim());
    return brut == null ? null : cfg.arrondir(unite, brut);
  }

  bool get valide {
    if (!constatable) return true; // quantité annoncée conservée
    final r = reelle;
    return r != null && r > 0;
  }

  /// Quantité utilisée pour les calculs : la saisie, ou à défaut l'annoncée
  /// (le total ne tombe pas à 0 pendant qu'on retape un nombre).
  double get effective {
    if (!constatable) return declaree;
    final r = reelle;
    return (r != null && r > 0) ? r : declaree;
  }

  bool get ajustee =>
      constatable && valide && (effective - declaree).abs() > 0.0005;

  double get montantDeclare => (declaree * prixUnitaire).roundToDouble();

  double get montantReel => (effective * prixUnitaire).roundToDouble();

  void dispose() => ctrl.dispose();
}

class _Rapprochement {
  final int declares;
  final int comptees;
  final int nbLignes;
  final String? unite; // l'unité de comptage (pièce, séance…), telle que la config la nomme
  const _Rapprochement(this.declares, this.comptees, this.nbLignes, this.unite);

  bool get coherent => declares == comptees;

  /// Une seule prestation à la pièce : on peut proposer « Compter 9 pièces ».
  bool get ajustable => nbLignes == 1;
}

/// Limite la saisie aux chiffres et au nombre de décimales de l'unité (0 : entiers seulement).
class _FormatQuantite extends TextInputFormatter {
  final int decimales;
  _FormatQuantite(this.decimales);

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue ancien, TextEditingValue nouveau) {
    final motif = decimales <= 0
        ? RegExp(r'^[0-9]*$')
        : RegExp('^[0-9]*[.,]?[0-9]{0,$decimales}\$');
    return motif.hasMatch(nouveau.text) ? nouveau : ancien;
  }
}

// ═══════════════════════════════════════════════════════════════
// Dialogue
// ═══════════════════════════════════════════════════════════════

class _BilanConstatContenu extends StatefulWidget {
  final Map<String, dynamic> commande;
    final double montantInitial;
  final bool avecFraisCollecte;

  const _BilanConstatContenu({
    required this.commande,
    required this.montantInitial,
    this.avecFraisCollecte = false,
  });

  @override
  State<_BilanConstatContenu> createState() => _BilanConstatContenuState();
}

class _BilanConstatContenuState extends State<_BilanConstatContenu> {
  late final ConstatConfig _cfg; // règles du service (Couche 2), lues dans la commande
  late final List<ArticleDeclare> _articles;
  late final List<_LigneBilan> _lignes;
             double _fraisCollecte = 0; // saisi dans le bilan quand la commande a une collecte à domicile
  late final double _fraisLivraison;
  late final TextEditingController _montantCtrl;
  final TextEditingController _noteCtrl = TextEditingController();

  // Le prestataire a retouché le montant à la main → on ne le recalcule plus.
  bool _montantManuel = false;
  // Le prestataire a écrit lui-même la note → on ne la réécrit plus.
  bool _noteSaisie = false;

  String? _erreurMontant;
  String? _erreurQuantites;
  String? _erreurNote;

  @override
  void initState() {
    super.initState();
    final c = widget.commande;
    _cfg = ConstatQuantite.config(c);
    _articles = ContenuDeclare.parse(c['descriptionColis']?.toString());
    _fraisCollecte = ConstatQuantite.fraisCollecte(c);
    _fraisLivraison = ConstatQuantite.fraisLivraison(c);

    // Lignes avec le constat d'un éventuel bilan précédent déjà appliqué.
    _lignes = <_LigneBilan>[];
    for (final l in ConstatQuantite.lignesEffectives(c)) {
      final double reelle = _num(l['quantite']) ?? 0;
      final double declaree = _num(l['quantiteDeclaree']) ?? reelle;
      _lignes.add(_LigneBilan(
        nom: l['typePrestation']?.toString() ?? '-',
        declaree: declaree,
        prixUnitaire: _num(l['prixUnitaire']) ?? 0,
        cfg: _cfg,
        unite: l['unite']?.toString(),
        ctrl: TextEditingController(text: ConstatQuantite.formatQuantite(reelle)),
      ));
    }

    // Départ : le total calculé ; à défaut (prix libre / devis) le montant connu.
    final calcule = _totalCalcule();
    final depart = calcule > 0 ? calcule : widget.montantInitial;
    _montantCtrl = TextEditingController(
        text: depart > 0 ? depart.round().toString() : '');
    _noteCtrl.text = _noteAutoTexte();
  }

  @override
  void dispose() {
    for (final l in _lignes) {
      l.dispose();
    }
    _montantCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  // ── Calculs ────────────────────────────────────────────────

  /// Total d'après les quantités constatées (+ frais)
  double _totalCalcule() =>
      _lignes.fold<double>(0, (t, l) => t + l.montantReel) +
      _fraisCollecte +
      _fraisLivraison;

  /// Total à la commande, d'après les quantités annoncées (+ frais)
  double _totalInitial() =>
      _lignes.fold<double>(0, (t, l) => t + l.montantDeclare) +
      _fraisCollecte +
      _fraisLivraison;

  double? get _montantSaisi => double.tryParse(
      _montantCtrl.text.replaceAll(' ', '').replaceAll(',', '.'));

  /// Le montant facturé diffère du total à la commande.
  bool get _montantModifie {
    final v = _montantSaisi;
    final ref = _totalInitial();
    return v != null && ref > 0 && (v - ref).abs() > 0.5;
  }

  bool get _constatAjuste => _lignes.any((l) => l.ajustee);

  /// Une justification est exigée dès qu'un montant ou une quantité change,
  /// si le service le demande (regles.motifObligatoire, oui par défaut).
  bool get _noteObligatoire =>
      _cfg.motifObligatoire && (_montantModifie || _constatAjuste);

  /// L'unité de la première ligne dont la quantité a changé (pour choisir les mots du service).
  String? _uniteAjustee() {
    for (final l in _lignes) {
      if (l.ajustee) return l.unite;
    }
    return null;
  }

  List<ConstatLigne> _lignesConstatees() => <ConstatLigne>[
        for (final l in _lignes)
          if (l.valide)
            ConstatLigne(
              typePrestation: l.nom,
              unite: l.unite,
              quantiteDeclaree: l.declaree,
              quantiteReelle: l.effective,
              prixUnitaire: l.prixUnitaire,
            ),
      ];

  String _noteAutoTexte() {
    final t = ConstatQuantite.noteAuto(
        _lignesConstatees().where((p) => p.ajustee).toList(), _cfg);
    return t.length > 300 ? '${t.substring(0, 299)}…' : t;
  }

  /// « 9 éléments déclarés » ↔ « pièces comptées dans les prestations »
  /// Seulement si le service rapproche le contenu déclaré des pièces comptées
  /// (regles.controleContenuDeclare) : une unité de nature COMPTAGE dans la configuration.
  _Rapprochement? _rapprochement() {
    if (!_cfg.controleContenuDeclare) return null;
    final declares = ContenuDeclare.total(_articles);
    if (declares == null) return null;
    var comptees = 0;
    var nb = 0;
    String? unite;
    for (final l in _lignes) {
      if (!_cfg.estComptage(l.unite)) continue;
      final q = l.effective.round();
      if (q <= 0) continue;
      comptees += q;
      nb++;
      unite ??= l.unite;
    }
    if (nb == 0) return null;
    return _Rapprochement(declares, comptees, nb, unite);
  }

  // ── Réactions ──────────────────────────────────────────────

  /// Une quantité (ou une unité) a changé : on recalcule le montant et la note.
  void _recalculer() {
    setState(() {
      _erreurQuantites = null;
      _erreurMontant = null;
      _erreurNote = null;
      if (!_montantManuel) {
        final t = _totalCalcule();
        if (t > 0) _montantCtrl.text = t.round().toString();
      }
      if (!_noteSaisie) _noteCtrl.text = _noteAutoTexte();
    });
  }

  void _surMontantSaisi() {
    setState(() {
      _erreurMontant = null;
      _erreurNote = null;
      final v = _montantSaisi;
      final calcule = _totalCalcule();
      _montantManuel = !(v != null && calcule > 0 && (v - calcule).abs() < 0.5);
    });
  }

  void _surNoteSaisie(String texte) {
    setState(() {
      _noteSaisie = texte.trim().isNotEmpty;
      _erreurNote = null;
    });
  }

  void _revenirAuTotalCalcule() {
    setState(() {
      _montantManuel = false;
      _erreurMontant = null;
      final t = _totalCalcule();
      if (t > 0) _montantCtrl.text = t.round().toString();
    });
  }

  void _compterPieces(int n) {
    for (final l in _lignes) {
      if (_cfg.estComptage(l.unite) && l.constatable) {
        l.ctrl.text = n.toString();
        break;
      }
    }
    _recalculer();
  }

  /// L'unité change : la saisie suit la nature de la nouvelle unité (forfait : retour à
  /// la quantité annoncée ; comptage : entier ; mesure : ses décimales).
  void _alignerSaisie(_LigneBilan l) {
    if (!l.constatable) {
      l.ctrl.text = ConstatQuantite.formatQuantite(l.declaree);
      return;
    }
    final r = l.reelle;
    if (r != null) {
      l.ctrl.text = ConstatQuantite.formatQuantite(r, _cfg.decimales(l.unite));
    }
  }

  void _confirmer() {
    final val = _montantSaisi;
    if (val == null || val <= 0) {
      setState(() => _erreurMontant = 'Saisissez un montant supérieur à 0');
      return;
    }
    if (_lignes.any((l) => !l.valide)) {
      setState(() => _erreurQuantites =
          'Renseignez une quantité supérieure à 0 pour chaque service.');
      return;
    }
    final note = _noteCtrl.text.trim();
    if (_noteObligatoire && note.isEmpty) {
      setState(() => _erreurNote =
          'Justification obligatoire : le montant ou une quantité a changé');
      return;
    }

    Navigator.pop(
      context,
      BilanConstatResult(
        montant: val,
        montantInitial: _totalInitial(),
        justification: note,
        lignes: _lignesConstatees(),
        fraisCollecte: _fraisCollecte,
        fraisLivraison: _fraisLivraison,
      ),
    );
  }

  // ── Affichage ──────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final calcule = _totalCalcule();
    final initial = _totalInitial();
    final ecartTotal = calcule - initial;
    final signeTotal = ecartTotal > 0 ? '+' : '−';
    final constat = _constatAjuste;
    final modifie = _montantModifie;
    final obligatoire = _noteObligatoire;
    final saisi = _montantSaisi;
    final horsCalcul = _montantManuel &&
        saisi != null &&
        calcule > 0 &&
        (saisi - calcule).abs() > 0.5;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      contentPadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      title: Row(children: [
        const Text('🧾', style: TextStyle(fontSize: 20)),
        const SizedBox(width: 8),
        Text('Bilan de la commande',
            style: GoogleFonts.poppins(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary)),
      ]),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── CONTENU DÉCLARÉ ──
              _blocContenu(),

              // ── SERVICES : pesée / ajustement ──
              _etiquette('SERVICES DEMANDÉS'),
              const SizedBox(height: 4),
              if (_cfg.actif)
                Text(
                  _cfg.aideSaisie,
                  style: GoogleFonts.poppins(
                      fontSize: 11, color: AppColors.textSecond, height: 1.4),
                ),
              const SizedBox(height: 10),
              if (_lignes.isEmpty)
                Text('Aucun service renseigné',
                    style: GoogleFonts.poppins(
                        fontSize: 12, color: AppColors.textSecond))
              else
                for (final l in _lignes) _carteLigne(l),
              if (_erreurQuantites != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(_erreurQuantites!,
                      style: GoogleFonts.poppins(
                          fontSize: 11, color: AppColors.red)),
                ),

             // ─//// FRAIS /////─
              if (widget.avecFraisCollecte) ...[
                const Divider(height: 14),
                _champFraisCollecte(),
              ] else if (_fraisCollecte > 0) ...[
                const Divider(height: 14),
                _ligneFrais('Frais collecte', _fraisCollecte),
              ],
              if (_fraisLivraison > 0) ...[
                const SizedBox(height: 6),
                _ligneFrais('Frais livraison', _fraisLivraison),
              ],

              // ── TOTAL CALCULÉ ──
              const Divider(height: 18),
              Row(children: [
                Expanded(
                  child: Text(
                      constat
                          ? _cfg.libelleTotal(_uniteAjustee())
                          : 'Montant total',
                      style: GoogleFonts.poppins(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary)),
                ),
                Text(ConstatQuantite.formatMontant(calcule),
                    style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.green)),
              ]),
              if (initial > 0 && ecartTotal.abs() > 0.5) ...[
                const SizedBox(height: 4),
                Text(
                  'Annoncé à la commande : ${ConstatQuantite.formatMontant(initial)}'
                  '  ($signeTotal${ConstatQuantite.formatMontant(ecartTotal.abs())})',
                  style: GoogleFonts.poppins(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.amber),
                ),
              ],

              const SizedBox(height: 18),

              // ── MONTANT FACTURÉ (modifiable) ──
              _etiquette('Montant total facturé (modifiable)'),
              const SizedBox(height: 6),
              TextFormField(
                controller: _montantCtrl,
                keyboardType: TextInputType.number,
                onChanged: (_) => _surMontantSaisi(),
                style: GoogleFonts.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary),
                decoration: InputDecoration(
                  suffixText: 'FCFA',
                  suffixStyle: GoogleFonts.poppins(
                      fontSize: 13, color: AppColors.textSecond),
                  errorText: _erreurMontant,
                  errorStyle:
                      GoogleFonts.poppins(fontSize: 10, color: AppColors.red),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  filled: true,
                  fillColor: AppColors.greenLight,
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(
                          color: AppColors.green.withValues(alpha: 0.4))),
                  focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide:
                          const BorderSide(color: AppColors.green, width: 1.5)),
                  errorBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: AppColors.red)),
                  focusedErrorBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide:
                          const BorderSide(color: AppColors.red, width: 1.5)),
                ),
              ),

              // Montant retouché à la main : rappel du total calculé
              if (horsCalcul) ...[
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(
                    child: Text(
                      '${_cfg.libelleTotal(_uniteAjustee())} : '
                      '${ConstatQuantite.formatMontant(calcule)}',
                      style: GoogleFonts.poppins(
                          fontSize: 11, color: AppColors.textSecond),
                    ),
                  ),
                  TextButton(
                    onPressed: _revenirAuTotalCalcule,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 28),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text('Revenir au total calculé',
                        style: GoogleFonts.poppins(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.green)),
                  ),
                ]),
              ],

              // Rappel annoncé → facturé
              if (modifie && saisi != null) ...[
                const SizedBox(height: 6),
                Text(
                  'Annoncé : ${ConstatQuantite.formatMontant(initial)}'
                  '  →  facturé : ${ConstatQuantite.formatMontant(saisi)}',
                  style: GoogleFonts.poppins(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.amber),
                ),
              ],

              const SizedBox(height: 14),

              // ── NOTE POUR LE CLIENT ──
              _etiquette(
                obligatoire
                    ? 'JUSTIFICATION DU CHANGEMENT *'
                    : 'NOTE POUR LE CLIENT (facultatif)',
                couleur: obligatoire ? AppColors.amber : AppColors.textSecond,
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: _noteCtrl,
                minLines: 2,
                maxLines: 4,
                maxLength: 300,
                textCapitalization: TextCapitalization.sentences,
                onChanged: _surNoteSaisie,
                style: GoogleFonts.poppins(
                    fontSize: 13, color: AppColors.textPrimary),
                decoration: InputDecoration(
                  hintText: _cfg.exempleMotif,
                  hintStyle: GoogleFonts.poppins(
                      fontSize: 12, color: AppColors.textMuted),
                  errorText: _erreurNote,
                  errorStyle:
                      GoogleFonts.poppins(fontSize: 10, color: AppColors.red),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  filled: true,
                  fillColor: obligatoire ? AppColors.amberLight : Colors.white,
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(
                          color: (obligatoire
                                  ? AppColors.amber
                                  : AppColors.border)
                              .withValues(alpha: 0.6))),
                  focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide:
                          const BorderSide(color: AppColors.amber, width: 1.5)),
                  errorBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: AppColors.red)),
                  focusedErrorBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide:
                          const BorderSide(color: AppColors.red, width: 1.5)),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '💡 Les quantités constatées, le montant et la justification '
                'seront visibles par le client.',
                style: GoogleFonts.poppins(
                    fontSize: 10, color: AppColors.textSecond),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, null),
          child: Text('Annuler',
              style: GoogleFonts.poppins(
                  fontSize: 13, color: AppColors.textSecond)),
        ),
        ElevatedButton(
          onPressed: _confirmer,
          style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.green,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8))),
          child: Text('✓ Confirmer & envoyer',
              style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.white)),
        ),
      ],
    );
  }

  // ── Morceaux d'écran ───────────────────────────────────────

  Widget _etiquette(String texte, {Color? couleur}) {
    return Text(
      texte,
      style: GoogleFonts.poppins(
        fontSize: 10,
        fontWeight: FontWeight.w700,
        color: couleur ?? AppColors.textSecond,
        letterSpacing: 0.6,
      ),
    );
  }

    /// Le prestataire tape (ou efface) le frais de collecte : le montant facturé suit.
  void _surFraisCollecte(String texte) {
    final nouveau =
        double.tryParse(texte.replaceAll(' ', '').replaceAll(',', '.')) ?? 0.0;
    final ecart = nouveau - _fraisCollecte;
    setState(() {
      _fraisCollecte = nouveau;
      _erreurMontant = null;
      _erreurNote = null;
      final saisi = _montantSaisi;
      if (saisi != null) {
        // le frais s'ajoute (ou se retire) du montant, même retouché à la main
        final v = saisi + ecart;
        if (v > 0) _montantCtrl.text = v.round().toString();
      } else {
        final t = _totalCalcule();
        if (t > 0) _montantCtrl.text = t.round().toString();
      }
    });
  }

  /// Le prestataire fixe ce que coûte la collecte à domicile (vide = gratuite) : elle s'ajoute au montant total.
  Widget _champFraisCollecte() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _etiquette('FRAIS DE COLLECTE À DOMICILE'),
        const SizedBox(height: 6),
        TextFormField(
          initialValue:
              _fraisCollecte > 0 ? _fraisCollecte.round().toString() : '',
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(7),
          ],
          onChanged: _surFraisCollecte,
          style: GoogleFonts.poppins(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary),
          decoration: InputDecoration(
            hintText: '0',
            suffixText: 'FCFA',
            suffixStyle:
                GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Ajouté au montant total. Laissez vide si la collecte est gratuite.',
          style: GoogleFonts.poppins(fontSize: 10, color: AppColors.textSecond),
        ),
      ],
    );
  }

  Widget _ligneFrais(String libelle, double montant) {

  Widget _ligneFrais(String libelle, double montant) {
    return Row(children: [
      Expanded(
        child: Text(libelle,
            style: GoogleFonts.poppins(
                fontSize: 12, color: AppColors.textSecond)),
      ),
      Text(ConstatQuantite.formatMontant(montant),
          style: GoogleFonts.poppins(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppColors.amber)),
    ]);
  }

  /// Contenu déclaré par le client (ou mention qu'il n'y en a pas)
  Widget _blocContenu() {
    if (_articles.isEmpty) {
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(children: [
          const Icon(Icons.inventory_2_outlined,
              size: 15, color: AppColors.textMuted),
          const SizedBox(width: 8),
          Expanded(
            child: Text('Contenu déclaré : aucun (le client n’a rien précisé).',
                style: GoogleFonts.poppins(
                    fontSize: 11.5, color: AppColors.textSecond)),
          ),
        ]),
      );
    }

    final total = ContenuDeclare.total(_articles);
    final r = _rapprochement();

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.list_alt_outlined,
                size: 14, color: AppColors.green),
            const SizedBox(width: 6),
            Expanded(
              child: Text('CONTENU DÉCLARÉ PAR LE CLIENT',
                  style: GoogleFonts.poppins(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.green,
                      letterSpacing: 0.8)),
            ),
            if (total != null)
              Text('$total élément${total > 1 ? 's' : ''}',
                  style: GoogleFonts.poppins(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.green)),
          ]),
          const SizedBox(height: 8),
          for (final a in _articles)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 34,
                    child: Text(a.quantite > 0 ? '${a.quantite}×' : '•',
                        style: GoogleFonts.poppins(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.green)),
                  ),
                  Expanded(
                    child: Text(a.designation,
                        style: GoogleFonts.poppins(
                            fontSize: 13, color: AppColors.textPrimary)),
                  ),
                ],
              ),
            ),
          if (r != null && !r.coherent) ...[
            const SizedBox(height: 6),
            _avisRapprochement(r),
          ],
          const SizedBox(height: 6),
          Text(_cfg.rappelVerification,
              style: GoogleFonts.poppins(
                  fontSize: 10.5, color: AppColors.textSecond)),
        ],
      ),
    );
  }

  Widget _avisRapprochement(_Rapprochement r) {
    final el = '${r.declares} élément${r.declares > 1 ? 's' : ''} '
        'déclaré${r.declares > 1 ? 's' : ''}';
    final pi = '${r.comptees} '
        '${_cfg.libelleUnite(r.unite, r.comptees.toDouble())} '
        'dans les prestations';

    return Container(
      width: double.infinity,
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
                  '$el · $pi. Vérifiez avant de confirmer le montant.',
                  style: GoogleFonts.poppins(
                      fontSize: 11.5,
                      height: 1.4,
                      color: AppColors.textPrimary),
                ),
              ),
            ],
          ),
          if (r.ajustable) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => _compterPieces(r.declares),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                foregroundColor: AppColors.amber,
                side: const BorderSide(color: AppColors.amber),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
              child: Text(
                'Compter ${r.declares} '
                '${_cfg.libelleUnite(r.unite, r.declares.toDouble())}',
                style: GoogleFonts.poppins(
                    fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Une prestation : annoncé, champ « quantité constatée », montant recalculé.
  /// Le champ n'existe que si le service fait un constat et si l'unité n'est pas un forfait.
  Widget _carteLigne(_LigneBilan l) {
    final ajustee = l.ajustee;
    final saisieInvalide = l.ctrl.text.trim().isNotEmpty && !l.valide;
    final prix = l.prixUnitaire;
    final unite = l.unite;
    final editable = l.constatable;
    final decimales = _cfg.decimales(unite);

    final annonce = prix > 0
        ? 'Annoncé : ${ConstatQuantite.quantiteTexte(l.declaree, unite, _cfg)} × '
            '${ConstatQuantite.formatMontant(prix)} = '
            '${ConstatQuantite.formatMontant(l.montantDeclare)}'
        : 'Annoncé : ${ConstatQuantite.quantiteTexte(l.declaree, unite, _cfg)}';

    final ecart = l.effective - l.declaree;
    final signe = ecart >= 0 ? '+' : '−';
    final ecartTexte =
        '$signe${ConstatQuantite.quantiteTexte(ecart.abs(), unite, _cfg)}';

    final couleurBord = saisieInvalide
        ? AppColors.red
        : (ajustee ? AppColors.amber : AppColors.border);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: ajustee ? AppColors.amberLight : AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: couleurBord.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(l.nom,
                    style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary)),
              ),
              if (prix > 0) ...[
                const SizedBox(width: 8),
                Text(ConstatQuantite.formatMontant(l.montantReel),
                    style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary)),
              ],
            ],
          ),
          const SizedBox(height: 2),
          Text(annonce,
              style: GoogleFonts.poppins(
                  fontSize: 11, color: AppColors.textSecond)),
          if (_cfg.actif) ...[
            const SizedBox(height: 10),
            _etiquette(editable
                ? _cfg.libelleChamp(unite)
                : 'QUANTITÉ ANNONCÉE (NON MODIFIABLE)'),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (editable)
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: l.ctrl,
                      keyboardType:
                          TextInputType.numberWithOptions(decimal: decimales > 0),
                      inputFormatters: <TextInputFormatter>[
                        _FormatQuantite(decimales),
                      ],
                      onChanged: (_) => _recalculer(),
                      style: GoogleFonts.poppins(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(
                                color: saisieInvalide
                                    ? AppColors.red
                                    : (ajustee
                                        ? AppColors.amber
                                        : AppColors.border))),
                        focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(
                                color: saisieInvalide
                                    ? AppColors.red
                                    : AppColors.amber,
                                width: 1.5)),
                      ),
                    ),
                  ),
                if (l.uniteConnue)
                  Text(_cfg.libelleUnite(unite, l.effective),
                      style: GoogleFonts.poppins(
                          fontSize: 13, color: AppColors.textSecond))
                else if (_cfg.unites.isNotEmpty)
                  _choixUnite(l),
                if (ajustee)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.amber.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(ecartTexte,
                        style: GoogleFonts.poppins(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.amber)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Le serveur n'a pas donné l'unité : le prestataire la choisit parmi celles du service.
  Widget _choixUnite(_LigneBilan l) {
    return DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        value: l.unite,
        isDense: true,
        hint: Text('unité ?',
            style: GoogleFonts.poppins(
                fontSize: 13, color: AppColors.textMuted)),
        items: _cfg.unites
            .map((u) => DropdownMenuItem<String>(
                  value: u.code,
                  child: Text(u.libelle,
                      style: GoogleFonts.poppins(
                          fontSize: 13, color: AppColors.textPrimary)),
                ))
            .toList(),
        onChanged: (v) {
          l.unite = v;
          _alignerSaisie(l);
          _recalculer();
        },
      ),
    );
  }
}