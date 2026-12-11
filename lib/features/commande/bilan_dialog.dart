// lib/features/commande/bilan_dialog.dart
// Dialogue « Bilan de la commande » (prestataire) — zéro if(typeService).
// Justification obligatoire si le montant facturé diffère du total calculé
// (ajustement après pesée ou vérification). Elle voyage dans le champ backend
// existant `detailPrixReel` : {"motif": "...", "montantInitial": 1200, "montantFacture": 1500}

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/constants/app_colors.dart';

/// Résultat du bilan : montant facturé + justification saisie.
class BilanResult {
  final double montant;         // montant total facturé (saisi)
  final double montantInitial;  // total calculé (services + frais) avant ajustement
  final String justification;   // texte saisi (vide si rien)

  const BilanResult({
    required this.montant,
    required this.montantInitial,
    required this.justification,
  });

  /// Vrai si le prestataire a modifié le montant par rapport au total calculé.
  bool get modifie =>
      montantInitial > 0 && (montant - montantInitial).abs() > 0.5;

  /// Valeur à envoyer au backend (paramètre `detailPrix` de /fixer-prix).
  /// null si rien à transmettre (montant inchangé et aucune note).
  String? get detailPrixJson {
    final motif = justification.trim();
    if (!modifie && motif.isEmpty) return null;
    return jsonEncode({
      'motif': motif,
      'montantInitial': montantInitial.round(),
      'montantFacture': montant.round(),
    });
  }
}

class BilanDialog {
  static Future<BilanResult?> show(
    BuildContext context, {
    required Map<String, dynamic> commande,
    double montantInitial = 0,
  }) {
    return showDialog<BilanResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _BilanDialogContent(
        commande: commande,
        montantInitial: montantInitial,
      ),
    );
  }
}

class _BilanDialogContent extends StatefulWidget {
  final Map<String, dynamic> commande;
  final double montantInitial;
  const _BilanDialogContent({required this.commande, required this.montantInitial});
  @override
  State<_BilanDialogContent> createState() => _BilanDialogContentState();
}

class _BilanDialogContentState extends State<_BilanDialogContent> {
  late TextEditingController _ctrl;
  final TextEditingController _justifCtrl = TextEditingController();
  String? _erreurJustif;

  @override
  void initState() {
    super.initState();
    final total = widget.montantInitial > 0 ? widget.montantInitial : _total();
    _ctrl = TextEditingController(text: total > 0 ? total.toStringAsFixed(0) : '');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _justifCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _lignes {
    final raw = widget.commande['lignes'];
    if (raw == null) return [];
    if (raw is List) return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    if (raw is String && raw.isNotEmpty) {
      try { return (jsonDecode(raw) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList(); }
      catch (_) { return []; }
    }
    return [];
  }

  // getters frais :
  double get _fraisCollecte  => (widget.commande['prixCourseCollecte']  as num?)?.toDouble() ?? 0;
  double get _fraisLivraison => (widget.commande['prixCourseLivraison'] as num?)?.toDouble() ?? 0;

  // Total calculé = services + frais.
  // FIX : le DTO backend expose `montantLigne` (quantité × prix unitaire).
  // L'ancien code lisait `prixTotal` / `montant` (absents) → total affiché = 0.
  double _total() {
    double t = 0;
    for (final l in _lignes) {
      t += ((l['montantLigne'] ?? l['prixTotal'] ?? l['montant']) as num?)?.toDouble() ?? 0;
    }
    return t + _fraisCollecte + _fraisLivraison;
  }

  // Montant saisi par le prestataire (null si invalide)
  double? get _montantSaisi =>
      double.tryParse(_ctrl.text.replaceAll(' ', '').replaceAll(',', '.'));

  // Le montant facturé diffère du total calculé → justification obligatoire.
  bool get _montantModifie {
    final v = _montantSaisi;
    final ref = _total();
    return v != null && ref > 0 && (v - ref).abs() > 0.5;
  }

  String _fmt(double v) {
    final s = v.toStringAsFixed(0);
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(' ');
      buf.write(s[i]);
    }
    return '${buf.toString()} FCFA';
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      contentPadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      title: Row(children: [
        const Text('🧾', style: TextStyle(fontSize: 20)),
        const SizedBox(width: 8),
        Text('Bilan de la commande',
            style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700,
                color: AppColors.textPrimary)),
      ]),
      content: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

          // ── SERVICES DEMANDÉS ──
          Text('SERVICES DEMANDÉS',
              style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w700,
                  color: AppColors.textSecond, letterSpacing: 0.6)),
          const SizedBox(height: 8),

          if (_lignes.isEmpty)
            Text('Aucun service renseigné',
                style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond))
          else
            ..._lignes.map((l) {
              final nom  = l['typePrestation'] as String? ?? '-';
              final qte   = (l['quantite']  as num?)?.toDouble() ?? 0;
              final unite = l['unite']      as String? ?? '';
              final prix = (l['montantLigne']  as num?)?.toDouble() ?? 0;
              final label = unite.isNotEmpty
                  ? '$nom × ${qte % 1 == 0 ? qte.toInt() : qte} $unite'
                  : nom;
              return Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Row(children: [
                  Expanded(child: Text(label,
                      style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textPrimary))),
                  Text(_fmt(prix), style: GoogleFonts.poppins(
                      fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                ]),
              );
            }),

          // ── FRAIS ──
          if (_fraisCollecte > 0) ...[
            const Divider(height: 14),
            Row(children: [
              Expanded(child: Text('Frais collecte',
                  style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond))),
              Text(_fmt(_fraisCollecte), style: GoogleFonts.poppins(
                  fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.amber)),
            ]),
          ],
          if (_fraisLivraison > 0) ...[
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: Text('Frais livraison',
                  style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond))),
              Text(_fmt(_fraisLivraison), style: GoogleFonts.poppins(
                  fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.amber)),
            ]),
          ],

          // ── TOTAL CALCULÉ ──
          const Divider(height: 18),
          Row(children: [
            Expanded(child: Text('Montant total',
                style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary))),
            Text(_fmt(_total()), style: GoogleFonts.poppins(
                fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.green)),
          ]),

          const SizedBox(height: 18),

          // ── CHAMP MODIFIABLE ──
          Text('Montant total facturé (modifiable)',
              style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w700,
                  color: AppColors.textSecond, letterSpacing: 0.5)),
          const SizedBox(height: 6),
          TextFormField(
            controller: _ctrl,
            keyboardType: TextInputType.number,
            // rafraîchit le libellé « justification » dès que le montant change
            onChanged: (_) => setState(() => _erreurJustif = null),
            style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700,
                color: AppColors.textPrimary),
            decoration: InputDecoration(
              suffixText: 'FCFA',
              suffixStyle: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              filled: true,
              fillColor: AppColors.greenLight,
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: AppColors.green.withOpacity(0.4))),
              focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: AppColors.green, width: 1.5)),
            ),
          ),

          // Rappel annoncé → facturé quand le prestataire change le montant
          if (_montantModifie) ...[
            const SizedBox(height: 6),
            Text('Annoncé : ${_fmt(_total())}  →  facturé : ${_fmt(_montantSaisi!)}',
                style: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.w600,
                    color: AppColors.amber)),
          ],

          const SizedBox(height: 14),

          // ── JUSTIFICATION (après pesée / vérification) ──
          Text(
              _montantModifie
                  ? 'JUSTIFICATION DU CHANGEMENT *'
                  : 'NOTE POUR LE CLIENT (facultatif)',
              style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w700,
                  color: _montantModifie ? AppColors.amber : AppColors.textSecond,
                  letterSpacing: 0.5)),
          const SizedBox(height: 6),
          TextFormField(
            controller: _justifCtrl,
            minLines: 2,
            maxLines: 3,
            maxLength: 300,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) {
              if (_erreurJustif != null) setState(() => _erreurJustif = null);
            },
            style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textPrimary),
            decoration: InputDecoration(
              hintText: 'Ex : Après pesée, 5,2 kg au lieu de 4 kg annoncés',
              hintStyle: GoogleFonts.poppins(fontSize: 12, color: AppColors.textMuted),
              errorText: _erreurJustif,
              errorStyle: GoogleFonts.poppins(fontSize: 10, color: Colors.red),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              filled: true,
              fillColor: _montantModifie ? AppColors.amberLight : Colors.white,
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(
                      color: (_montantModifie ? AppColors.amber : AppColors.border)
                          .withOpacity(0.6))),
              focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: AppColors.amber, width: 1.5)),
              errorBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: Colors.red)),
              focusedErrorBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: Colors.red, width: 1.5)),
            ),
          ),
          const SizedBox(height: 6),
          Text('💡 Ce montant et sa justification seront visibles par le client.',
              style: GoogleFonts.poppins(fontSize: 10, color: AppColors.textSecond)),
          const SizedBox(height: 16),
        ]),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, null),
          child: Text('Annuler',
              style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond)),
        ),
        ElevatedButton(
          onPressed: () {
            final val = _montantSaisi;
            if (val == null || val <= 0) return;

            final justif = _justifCtrl.text.trim();
            // Montant changé → le prestataire doit expliquer pourquoi au client
            if (_montantModifie && justif.isEmpty) {
              setState(() => _erreurJustif =
                  'Justification obligatoire : le montant a changé');
              return;
            }

            Navigator.pop(
              context,
              BilanResult(
                montant: val,
                montantInitial: _total(),
                justification: justif,
              ),
            );
          },
          style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.green,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
          child: Text('✓ Confirmer & envoyer',
              style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600,
                  color: Colors.white)),
        ),
      ],
    );
  }
}





// // lib/features/prestataire/bilan_dialog.dart
// import 'dart:convert';
// import 'package:flutter/material.dart';
// import 'package:google_fonts/google_fonts.dart';
// import '../../core/constants/app_colors.dart';

// class BilanDialog {
//   static Future<double?> show(
//     BuildContext context, {
//     required Map<String, dynamic> commande,
//     double montantInitial = 0,
//   }) {
//     return showDialog<double>(
//       context: context,
//       barrierDismissible: false,
//       builder: (_) => _BilanDialogContent(
//         commande: commande,
//         montantInitial: montantInitial,
//       ),
//     );
//   }
// }

// class _BilanDialogContent extends StatefulWidget {
//   final Map<String, dynamic> commande;
//   final double montantInitial;
//   const _BilanDialogContent({required this.commande, required this.montantInitial});
//   @override
//   State<_BilanDialogContent> createState() => _BilanDialogContentState();
// }

// class _BilanDialogContentState extends State<_BilanDialogContent> {
//   late TextEditingController _ctrl;

//   @override
//   void initState() {
//     super.initState();
//     final total = widget.montantInitial > 0 ? widget.montantInitial : _total();
//     _ctrl = TextEditingController(text: total > 0 ? total.toStringAsFixed(0) : '');
//   }

//   @override
//   void dispose() { _ctrl.dispose(); super.dispose(); }

//   List<Map<String, dynamic>> get _lignes {
//     final raw = widget.commande['lignes'];
//     if (raw == null) return [];
//     if (raw is List) return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
//     if (raw is String && raw.isNotEmpty) {
//       try { return (jsonDecode(raw) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList(); }
//       catch (_) { return []; }
//     }
//     return [];
//   }

//   // getters frais :
// double get _fraisCollecte  => (widget.commande['prixCourseCollecte']  as num?)?.toDouble() ?? 0;
// double get _fraisLivraison => (widget.commande['prixCourseLivraison'] as num?)?.toDouble() ?? 0;

//   double _total() {
//     double t = 0;
//     for (final l in _lignes) {
//       t += ((l['prixTotal'] ?? l['montant']) as num?)?.toDouble() ?? 0;
//     }
//     return t + _fraisCollecte + _fraisLivraison;
//   }

//   String _fmt(double v) {
//     final s = v.toStringAsFixed(0);
//     final buf = StringBuffer();
//     for (int i = 0; i < s.length; i++) {
//       if (i > 0 && (s.length - i) % 3 == 0) buf.write(' ');
//       buf.write(s[i]);
//     }
//     return '${buf.toString()} FCFA';
//   }

//   @override
//   Widget build(BuildContext context) {
//     return AlertDialog(
//       shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
//       contentPadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
//       title: Row(children: [
//         const Text('🧾', style: TextStyle(fontSize: 20)),
//         const SizedBox(width: 8),
//         Text('Bilan de la commande',
//             style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700,
//                 color: AppColors.textPrimary)),
//       ]),
//       content: SingleChildScrollView(
//         child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

//           // ── SERVICES DEMANDÉS ──
//           Text('SERVICES DEMANDÉS',
//               style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w700,
//                   color: AppColors.textSecond, letterSpacing: 0.6)),
//           const SizedBox(height: 8),

//           if (_lignes.isEmpty)
//             Text('Aucun service renseigné',
//                 style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond))
//           else
//             ..._lignes.map((l) {
//               final nom  = l['typePrestation'] as String? ?? '-';
//               final qte   = (l['quantite']  as num?)?.toDouble() ?? 0;
//               final unite = l['unite']      as String? ?? '';
//               final prix = (l['montantLigne']  as num?)?.toDouble() ?? 0;
//               final label = unite.isNotEmpty
//                   ? '$nom × ${qte % 1 == 0 ? qte.toInt() : qte} $unite'
//                   : nom;
//               return Padding(
//                 padding: const EdgeInsets.only(bottom: 7),
//                 child: Row(children: [
//                   Expanded(child: Text(label,
//                       style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textPrimary))),
//                   Text(_fmt(prix), style: GoogleFonts.poppins(
//                       fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
//                 ]),
//               );
//             }),

//           // ── FRAIS ──
//           if (_fraisCollecte > 0) ...[
//             const Divider(height: 14),
//             Row(children: [
//               Expanded(child: Text('Frais collecte',
//                   style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond))),
//               Text(_fmt(_fraisCollecte), style: GoogleFonts.poppins(
//                   fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.amber)),
//             ]),
//           ],
//           if (_fraisLivraison > 0) ...[
//             const SizedBox(height: 6),
//             Row(children: [
//               Expanded(child: Text('Frais livraison',
//                   style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond))),
//               Text(_fmt(_fraisLivraison), style: GoogleFonts.poppins(
//                   fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.amber)),
//             ]),
//           ],

//           // ── TOTAL CALCULÉ ──
//           const Divider(height: 18),
//           Row(children: [
//             Expanded(child: Text('Montant total',
//                 style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700,
//                     color: AppColors.textPrimary))),
//             Text(_fmt(_total()), style: GoogleFonts.poppins(
//                 fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.green)),
//           ]),

//           const SizedBox(height: 18),

//           // ── CHAMP MODIFIABLE ──
//           Text('Montant total facturé (modifiable)',
//               style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w700,
//                   color: AppColors.textSecond, letterSpacing: 0.5)),
//           const SizedBox(height: 6),
//           TextFormField(
//             controller: _ctrl,
//             keyboardType: TextInputType.number,
//             style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700,
//                 color: AppColors.textPrimary),
//             decoration: InputDecoration(
//               suffixText: 'FCFA',
//               suffixStyle: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
//               contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
//               filled: true,
//               fillColor: AppColors.greenLight,
//               enabledBorder: OutlineInputBorder(
//                   borderRadius: BorderRadius.circular(8),
//                   borderSide: BorderSide(color: AppColors.green.withOpacity(0.4))),
//               focusedBorder: OutlineInputBorder(
//                   borderRadius: BorderRadius.circular(8),
//                   borderSide: BorderSide(color: AppColors.green, width: 1.5)),
//             ),
//           ),
//           const SizedBox(height: 6),
//           Text('💡 Ce montant sera visible par le client.',
//               style: GoogleFonts.poppins(fontSize: 10, color: AppColors.textSecond)),
//           const SizedBox(height: 16),
//         ]),
//       ),
//       actions: [
//         TextButton(
//           onPressed: () => Navigator.pop(context, null),
//           child: Text('Annuler',
//               style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond)),
//         ),
//         ElevatedButton(
//           onPressed: () {
//             final val = double.tryParse(_ctrl.text.replaceAll(' ', '').replaceAll(',', '.'));
//             if (val == null || val <= 0) return;
//             Navigator.pop(context, val);
//           },
//           style: ElevatedButton.styleFrom(
//               backgroundColor: AppColors.green,
//               shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
//           child: Text('✓ Confirmer & envoyer',
//               style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600,
//                   color: Colors.white)),
//         ),
//       ],
//     );
//   }
// }