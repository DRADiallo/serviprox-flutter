// // lib/features/commande/pesee_commande.dart
// //
// // PESÉE / AJUSTEMENT AU BILAN — le modèle partagé par tous les écrans
// // ───────────────────────────────────────────────────────────────────
// // Au bilan, le prestataire constate la quantité réelle de chaque prestation
// // (4 kg annoncés → 5,2 kg pesés). Le client est facturé sur ces quantités.
// //
// // Où voyage l'information ? Dans le champ que le backend gère déjà : `detailPrixReel`
// // (texte JSON envoyé avec /fixer-prix et renvoyé tel quel dans la commande) :
// //
// //   {
// //     "motif": "Après pesée — lavage et repassage : 5,2 kg (annoncé : 4 kg).",
// //     "montantInitial": 1400,        // total à la commande (prestations + frais)
// //     "montantFacture": 1820,        // total facturé au client
// //     "lignes": [                    // seulement les prestations dont la quantité a changé
// //       { "typePrestation": "lavage et repassage", "unite": "kg",
// //         "quantiteDeclaree": 4.0, "quantiteReelle": 5.2, "prixUnitaire": 350.0 }
// //     ],
// //     "fraisCollecte": 500           // seulement s'il y en a (idem fraisLivraison)
// //   }
// //
// // Les anciens bilans (sans "lignes") s'affichent comme avant.
// //
// // Ce fichier contient :
// //   • PeseeLigne / PeseeCommande : lecture du détail, quantités effectives, textes
// //   • DetailPeseeCard            : la carte « Montant ajusté après pesée »
// //                                  (même carte côté client et côté prestataire)
// //
// // Il ne dépend que de AppColors : on peut l'ajouter seul.

// import 'dart:convert';

// import 'package:flutter/material.dart';
// import 'package:google_fonts/google_fonts.dart';

// import '../../core/constants/app_colors.dart';

// double? _nombre(dynamic v) {
//   if (v is num) return v.toDouble();
//   if (v == null) return null;
//   return double.tryParse(v.toString().trim().replaceAll(',', '.'));
// }

// // ═════════════════════════════════════════════════════════
// // Une prestation dont la quantité a été constatée au bilan
// // ═════════════════════════════════════════════════════════

// class PeseeLigne {
//   final String typePrestation;

//   /// « kg », « pièce »… (null si le serveur ne l'a pas fournie et que le
//   /// prestataire ne l'a pas précisée)
//   final String? unite;

//   /// Quantité annoncée à la commande
//   final double quantiteDeclaree;

//   /// Quantité constatée par le prestataire (pesée, comptage)
//   final double quantiteReelle;

//   /// Prix d'une unité (0 = inconnu)
//   final double prixUnitaire;

//   const PeseeLigne({
//     required this.typePrestation,
//     required this.quantiteDeclaree,
//     required this.quantiteReelle,
//     this.unite,
//     this.prixUnitaire = 0,
//   });

//   bool get ajustee => (quantiteReelle - quantiteDeclaree).abs() > 0.0005;

//   /// Positif = plus que prévu, négatif = moins.
//   double get ecart => quantiteReelle - quantiteDeclaree;

//   double get montantDeclare => (quantiteDeclaree * prixUnitaire).roundToDouble();

//   double get montantReel => (quantiteReelle * prixUnitaire).roundToDouble();

//   Map<String, dynamic> toJson() {
//     final u = unite;
//     return <String, dynamic>{
//       'typePrestation': typePrestation,
//       if (u != null && u.isNotEmpty) 'unite': u,
//       'quantiteDeclaree': quantiteDeclaree,
//       'quantiteReelle': quantiteReelle,
//       if (prixUnitaire > 0) 'prixUnitaire': prixUnitaire,
//     };
//   }

//   static PeseeLigne? depuisJson(dynamic e) {
//     if (e is! Map) return null;
//     final nom = e['typePrestation']?.toString().trim() ?? '';
//     final declaree = _nombre(e['quantiteDeclaree']);
//     final reelle = _nombre(e['quantiteReelle']);
//     if (nom.isEmpty || declaree == null || reelle == null) return null;
//     final u = e['unite']?.toString().trim();
//     return PeseeLigne(
//       typePrestation: nom,
//       quantiteDeclaree: declaree,
//       quantiteReelle: reelle,
//       unite: (u == null || u.isEmpty) ? null : u,
//       prixUnitaire: _nombre(e['prixUnitaire']) ?? 0,
//     );
//   }
// }

// // ═══════════════════════════
// // Lecture du détail + textes
// // ══════════════════════════

// class PeseeCommande {
//   PeseeCommande._();

//   // ── detailPrixReel 

//   /// detailPrixReel → map. Un ancien texte libre devient {'motif': texte}.
//   /// null si la commande n'a pas de détail.
//   static Map<String, dynamic>? detail(Map<String, dynamic> commande) {
//     final brut = commande['detailPrixReel'];
//     if (brut == null) return null;
//     if (brut is Map) return Map<String, dynamic>.from(brut);
//     final s = brut.toString().trim();
//     if (s.isEmpty) return null;
//     try {
//       final d = jsonDecode(s);
//       if (d is Map) return Map<String, dynamic>.from(d);
//     } catch (_) {}
//     return <String, dynamic>{'motif': s};
//   }

//   /// Prestations pesées / ajustées au bilan (vide si aucune).
//   static List<PeseeLigne> lignesPesees(Map<String, dynamic> commande) {
//     final brut = detail(commande)?['lignes'];
//     if (brut is! List) return const <PeseeLigne>[];
//     final out = <PeseeLigne>[];
//     for (final e in brut) {
//       final p = PeseeLigne.depuisJson(e);
//       if (p != null) out.add(p);
//     }
//     return out;
//   }

//   /// Seulement celles dont la quantité a changé.
//   static List<PeseeLigne> ajustees(Map<String, dynamic> commande) {
//     return lignesPesees(commande).where((p) => p.ajustee).toList();
//   }

//   // ── Frais ─
//   // Après /fixer-prix, le serveur remet les frais à 0 (ils sont inclus dans le
//   // montant facturé). Le bilan les garde donc aussi dans detailPrixReel.

//   static double fraisCollecte(Map<String, dynamic> commande) =>
//       _frais(commande, 'prixCourseCollecte', 'fraisCollecte');

//   static double fraisLivraison(Map<String, dynamic> commande) =>
//       _frais(commande, 'prixCourseLivraison', 'fraisLivraison');

//   static double _frais(
//       Map<String, dynamic> commande, String champServeur, String champDetail) {
//     final double serveur = _nombre(commande[champServeur]) ?? 0;
//     if (serveur > 0) return serveur;
//     return _nombre(detail(commande)?[champDetail]) ?? 0;
//   }

//   // ── Lignes de la commande ─

//   /// Lignes telles que le serveur les renvoie (liste, ou texte JSON).
//   static List<Map<String, dynamic>> lignesBrutes(Map<String, dynamic> commande) {
//     dynamic brut = commande['lignes'];
//     if (brut is String && brut.isNotEmpty) {
//       try {
//         brut = jsonDecode(brut);
//       } catch (_) {
//         return const <Map<String, dynamic>>[];
//       }
//     }
//     if (brut is! List) return const <Map<String, dynamic>>[];
//     final out = <Map<String, dynamic>>[];
//     for (final e in brut) {
//       if (e is Map) out.add(Map<String, dynamic>.from(e));
//     }
//     return out;
//   }

//   static String _cle(String s) => s.trim().toLowerCase();

//   static PeseeLigne? _prendre(List<PeseeLigne> reserve, String nom) {
//     final k = _cle(nom);
//     for (var i = 0; i < reserve.length; i++) {
//       if (_cle(reserve[i].typePrestation) == k) return reserve.removeAt(i);
//     }
//     return null;
//   }

//   /// Les lignes de la commande AVEC la pesée du bilan appliquée :
//   ///   quantite        → quantité constatée
//   ///   montantLigne    → quantité constatée × prix unitaire
//   ///   quantiteDeclaree, ajustee → ajoutés quand une pesée existe pour la ligne
//   ///   unite           → complétée si le serveur ne l'a pas fournie
//   /// Sans pesée, les lignes sont renvoyées telles quelles.
//   /// Si le serveur a déjà mis à jour la quantité, le résultat est le même.
//   static List<Map<String, dynamic>> lignesEffectives(
//       Map<String, dynamic> commande) {
//     final reserve = List<PeseeLigne>.of(lignesPesees(commande));
//     final out = <Map<String, dynamic>>[];
//     for (final l in lignesBrutes(commande)) {
//       final m = Map<String, dynamic>.from(l);
//       final p = reserve.isEmpty
//           ? null
//           : _prendre(reserve, l['typePrestation']?.toString() ?? '');
//       if (p != null) {
//         final double prixServeur = _nombre(l['prixUnitaire']) ?? 0;
//         final prix = prixServeur > 0 ? prixServeur : p.prixUnitaire;
//         m['quantiteDeclaree'] = p.quantiteDeclaree;
//         m['quantite'] = p.quantiteReelle;
//         if (prix > 0) m['montantLigne'] = (p.quantiteReelle * prix).roundToDouble();
//         final u = m['unite']?.toString().trim() ?? '';
//         final uPesee = p.unite;
//         if (u.isEmpty && uPesee != null && uPesee.isNotEmpty) m['unite'] = uPesee;
//         m['ajustee'] = p.ajustee;
//       }
//       out.add(m);
//     }
//     return out;
//   }

//   // ── Unités ─────────────────────────────────────────────────

//   static const Map<String, String> _accents = <String, String>{
//     'à': 'a',
//     'â': 'a',
//     'ä': 'a',
//     'é': 'e',
//     'è': 'e',
//     'ê': 'e',
//     'ë': 'e',
//     'î': 'i',
//     'ï': 'i',
//     'ô': 'o',
//     'ö': 'o',
//     'ù': 'u',
//     'û': 'u',
//     'ü': 'u',
//     'ç': 'c',
//   };

//   static String _normaliser(String s) {
//     final b = StringBuffer();
//     for (final c in s.trim().toLowerCase().split('')) {
//       b.write(_accents[c] ?? c);
//     }
//     return b.toString();
//   }

//   static const List<String> _unitesPiece = <String>[
//     'piece',
//     'pieces',
//     'pc',
//     'pcs',
//     'article',
//     'articles',
//     'unite',
//     'unites',
//     'element',
//     'elements',
//   ];

//   static const List<String> _unitesPoids = <String>[
//     'kg',
//     'kilo',
//     'kilos',
//     'kilogramme',
//     'kilogrammes',
//     'g',
//     'gramme',
//     'grammes',
//   ];

//   /// « pièce », « Pièces », « PIECE », « pcs »… → true
//   static bool estUnitePiece(String? unite) {
//     if (unite == null) return false;
//     return _unitesPiece.contains(_normaliser(unite));
//   }

//   /// « kg », « KG », « kilos »… → true (une pesée, pas un comptage)
//   static bool estUnitePoids(String? unite) {
//     if (unite == null) return false;
//     return _unitesPoids.contains(_normaliser(unite));
//   }

//   /// Unité prête à afficher : minuscules, « PIECE » → « pièce », pluriel si ≥ 2.
//   static String uniteAffichee(String? unite, double quantite) {
//     final t = (unite ?? '').trim();
//     if (t.isEmpty) return '';
//     var u = t.toLowerCase();
//     if (u == 'piece') u = 'pièce';
//     if (u == 'pieces') u = 'pièces';
//     if (quantite >= 2) {
//       if (u == 'pièce') {
//         u = 'pièces';
//       } else if (u == 'heure') {
//         u = 'heures';
//       } else if (u == 'forfait') {
//         u = 'forfaits';
//       }
//     }
//     return u;
//   }

//   // ── Formats ────────────────────────────────────────────────

//   /// 4 → « 4 » · 5.2 → « 5,2 » · 5.25 → « 5,25 »
//   static String formatQuantite(double q) {
//     if ((q - q.roundToDouble()).abs() < 0.0005) return q.round().toString();
//     var s = q.toStringAsFixed(2);
//     while (s.endsWith('0')) {
//       s = s.substring(0, s.length - 1);
//     }
//     if (s.endsWith('.')) s = s.substring(0, s.length - 1);
//     return s.replaceFirst('.', ',');
//   }

//   /// 5.2 + « kg » → « 5,2 kg » · 3 + « pièce » → « 3 pièces » · sans unité → « 3 »
//   static String quantiteTexte(double q, String? unite) {
//     final u = uniteAffichee(unite, q);
//     final n = formatQuantite(q);
//     return u.isEmpty ? n : '$n $u';
//   }

//   /// Quantité (+ unité) d'une ligne de commande : « 5,2 kg ».
//   static String quantiteAvecUnite(Map<String, dynamic> ligne) {
//     final double q = _nombre(ligne['quantite']) ?? 0;
//     return quantiteTexte(q, ligne['unite']?.toString());
//   }

//   /// 1820 → « 1 820 FCFA »
//   static String formatMontant(double v) {
//     final s = v.round().abs().toString();
//     final b = StringBuffer();
//     for (var i = 0; i < s.length; i++) {
//       if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
//       b.write(s[i]);
//     }
//     final signe = v < 0 ? '−' : '';
//     return '$signe${b.toString()} FCFA';
//   }

//   // ── Textes ─────────────────────────────────────────────────

//   /// Justification proposée au prestataire quand il change des quantités :
//   /// « Après pesée — lavage et repassage : 5,2 kg (annoncé : 4 kg). »
//   static String noteAuto(List<PeseeLigne> liste) {
//     if (liste.isEmpty) return '';
//     final poids = liste.any((p) => estUnitePoids(p.unite));
//     final intro = poids ? 'Après pesée' : 'Après vérification';
//     final morceaux = liste.map((p) =>
//         '${p.typePrestation} : ${quantiteTexte(p.quantiteReelle, p.unite)} '
//         '(annoncé : ${quantiteTexte(p.quantiteDeclaree, p.unite)})');
//     return '$intro — ${morceaux.join(' ; ')}.';
//   }

//   /// Résumé en texte simple (cartes de liste) :
//   ///   lavage et repassage : 4 kg → 5,2 kg
//   ///   <note du prestataire, si elle apporte autre chose que ce détail>
//   /// Vide s'il n'y a rien à dire.
//   static String resume(Map<String, dynamic> commande) {
//     final d = detail(commande);
//     if (d == null) return '';
//     final ajust = ajustees(commande);
//     final motif = (d['motif']?.toString() ?? '').trim();
//     final parts = <String>[
//       for (final p in ajust)
//         '${p.typePrestation} : ${quantiteTexte(p.quantiteDeclaree, p.unite)} '
//             '→ ${quantiteTexte(p.quantiteReelle, p.unite)}',
//     ];
//     if (motif.isNotEmpty && motif != noteAuto(ajust)) parts.add(motif);
//     return parts.join('\n');
//   }
// }

// // ═════════════════════════════════════
// // Carte « Montant ajusté après pesée »
// // ═════════════════════════════════════

// /// La justification du bilan, vue par le client et par le prestataire :
// ///   • chaque prestation pesée : « Annoncé : 4 kg → Constaté : 5,2 kg  +1,2 kg »
// ///   • le montant avant / après
// ///   • la note du prestataire
// /// N'affiche rien quand le bilan n'a rien changé et n'a pas de note.
// /// Remplace la boîte « Montant ajusté après vérification » de l'écran client.
// class DetailPeseeCard extends StatelessWidget {
//   final Map<String, dynamic> commande;

//   /// Espace sous la carte (0 si la carte est masquée)
//   final double bottomGap;

//   const DetailPeseeCard({
//     super.key,
//     required this.commande,
//     this.bottomGap = 10,
//   });

//   static int? _entier(dynamic v) {
//     if (v is num) return v.round();
//     return int.tryParse(v?.toString() ?? '');
//   }

//   @override
//   Widget build(BuildContext context) {
//     final d = PeseeCommande.detail(commande);
//     if (d == null) return const SizedBox.shrink();

//     final ajust = PeseeCommande.ajustees(commande);
//     final motifBrut = (d['motif']?.toString() ?? '').trim();
//     // La note proposée automatiquement répète le détail ci-dessus : on ne l'affiche
//     // que si le prestataire l'a modifiée ou complétée.
//     final motifRedondant =
//         ajust.isNotEmpty && motifBrut == PeseeCommande.noteAuto(ajust);
//     final motif = motifRedondant ? '' : motifBrut;

//     final initial = _entier(d['montantInitial']);
//     final facture = _entier(d['montantFacture']);
//     final modifie = initial != null && facture != null && initial != facture;
//     if (!modifie && motif.isEmpty && ajust.isEmpty) {
//       return const SizedBox.shrink();
//     }

//     final String titre;
//     if (ajust.any((p) => PeseeCommande.estUnitePoids(p.unite))) {
//       titre = 'Montant ajusté après pesée';
//     } else if (modifie || ajust.isNotEmpty) {
//       titre = 'Montant ajusté après vérification';
//     } else {
//       titre = 'Note du prestataire';
//     }

//     final frais = PeseeCommande.fraisCollecte(commande) +
//         PeseeCommande.fraisLivraison(commande);

//     return Container(
//       width: double.infinity,
//       margin: EdgeInsets.only(bottom: bottomGap),
//       padding: const EdgeInsets.all(10),
//       decoration: BoxDecoration(
//         color: AppColors.amberLight,
//         borderRadius: BorderRadius.circular(10),
//         border: Border.all(color: AppColors.amber.withValues(alpha: 0.3)),
//       ),
//       child: Column(
//         crossAxisAlignment: CrossAxisAlignment.start,
//         children: [
//           Row(
//             children: [
//               const Icon(Icons.fact_check_outlined,
//                   size: 15, color: AppColors.amber),
//               const SizedBox(width: 6),
//               Expanded(
//                 child: Text(
//                   titre,
//                   style: GoogleFonts.poppins(
//                     fontSize: 12,
//                     fontWeight: FontWeight.w700,
//                     color: AppColors.amber,
//                   ),
//                 ),
//               ),
//             ],
//           ),
//           for (final p in ajust) _ligne(p),
//           if (modifie) ...[
//             const SizedBox(height: 8),
//             Row(
//               children: [
//                 Text(
//                   PeseeCommande.formatMontant(initial!.toDouble()),
//                   style: GoogleFonts.poppins(
//                     fontSize: 12,
//                     color: AppColors.textMuted,
//                     decoration: TextDecoration.lineThrough,
//                   ),
//                 ),
//                 const Padding(
//                   padding: EdgeInsets.symmetric(horizontal: 6),
//                   child: Icon(Icons.arrow_forward_rounded,
//                       size: 14, color: AppColors.amber),
//                 ),
//                 Text(
//                   PeseeCommande.formatMontant(facture!.toDouble()),
//                   style: GoogleFonts.poppins(
//                     fontSize: 13,
//                     fontWeight: FontWeight.w700,
//                     color: AppColors.textPrimary,
//                   ),
//                 ),
//               ],
//             ),
//           ],
//           if (frais > 0 && (modifie || ajust.isNotEmpty)) ...[
//             const SizedBox(height: 3),
//             Text(
//               'dont frais de collecte / livraison : '
//               '${PeseeCommande.formatMontant(frais)}',
//               style: GoogleFonts.poppins(
//                 fontSize: 11,
//                 color: AppColors.textSecond,
//               ),
//             ),
//           ],
//           if (motif.isNotEmpty) ...[
//             const SizedBox(height: 6),
//             Text(
//               'Motif : $motif',
//               style: GoogleFonts.poppins(
//                 fontSize: 12,
//                 color: AppColors.textPrimary,
//                 height: 1.4,
//               ),
//             ),
//           ],
//         ],
//       ),
//     );
//   }

//   Widget _ligne(PeseeLigne p) {
//     final signe = p.ecart >= 0 ? '+' : '−';
//     final ecart = '$signe${PeseeCommande.quantiteTexte(p.ecart.abs(), p.unite)}';

//     return Padding(
//       padding: const EdgeInsets.only(top: 8),
//       child: Column(
//         crossAxisAlignment: CrossAxisAlignment.start,
//         children: [
//           Text(
//             p.typePrestation,
//             style: GoogleFonts.poppins(
//               fontSize: 12,
//               fontWeight: FontWeight.w600,
//               color: AppColors.textPrimary,
//             ),
//           ),
//           const SizedBox(height: 2),
//           Wrap(
//             spacing: 6,
//             runSpacing: 3,
//             crossAxisAlignment: WrapCrossAlignment.center,
//             children: [
//               Text(
//                 'Annoncé : ${PeseeCommande.quantiteTexte(p.quantiteDeclaree, p.unite)}',
//                 style: GoogleFonts.poppins(
//                   fontSize: 11.5,
//                   color: AppColors.textSecond,
//                 ),
//               ),
//               const Icon(Icons.arrow_forward_rounded,
//                   size: 14, color: AppColors.amber),
//               Text(
//                 'Constaté : ${PeseeCommande.quantiteTexte(p.quantiteReelle, p.unite)}',
//                 style: GoogleFonts.poppins(
//                   fontSize: 11.5,
//                   fontWeight: FontWeight.w700,
//                   color: AppColors.textPrimary,
//                 ),
//               ),
//               Container(
//                 padding:
//                     const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
//                 decoration: BoxDecoration(
//                   color: AppColors.amber.withValues(alpha: 0.15),
//                   borderRadius: BorderRadius.circular(6),
//                 ),
//                 child: Text(
//                   ecart,
//                   style: GoogleFonts.poppins(
//                     fontSize: 10.5,
//                     fontWeight: FontWeight.w700,
//                     color: AppColors.amber,
//                   ),
//                 ),
//               ),
//             ],
//           ),
//           if (p.prixUnitaire > 0)
//             Padding(
//               padding: const EdgeInsets.only(top: 2),
//               child: Text(
//                 '${PeseeCommande.quantiteTexte(p.quantiteReelle, p.unite)} × '
//                 '${PeseeCommande.formatMontant(p.prixUnitaire)} = '
//                 '${PeseeCommande.formatMontant(p.montantReel)}',
//                 style: GoogleFonts.poppins(
//                   fontSize: 11,
//                   color: AppColors.textSecond,
//                 ),
//               ),
//             ),
//         ],
//       ),
//     );
//   }
// }