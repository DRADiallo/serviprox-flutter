// lib/features/prestataire/commande_detail_screen.dart   ← NOM CORRIGÉ (c minuscule)
//
// ✅ ARCHITECTURE THÈSE : Zéro if(typeService)
// etapesEffectives = _configEtapes → reçus du parent (depuis la config prestataire)
// _fullEtapes      = smart : si etapesEffectives contient CREE → liste directe
//                           sinon → ['CREE','CONFIRMEE', ..._configEtapes, 'CLOTUREE']
//                           ATTENTE_PAIEMENT : inclus UNIQUEMENT si dans la config
//                           → chaque prestataire choisit son flux
// _etapeIndex      = switch(statut) + indexOf(.toUpperCase()) pour EN_COURS
// _prochainStep    = config-driven : si ATTENTE_PAIEMENT ∈ _fullEtapes → va au paiement
//                                    sinon → CLOTUREE directement
// avecAgent        = arg optionnel (default false) → section agents visible si true
//
// FLUX (100% config-driven — chaque prestataire configure ses étapes) :
//   CREE → [CONFIRMEE* : bilan/facture] → [étapes métier] → [ATTENTE_PAIEMENT*] → CLOTUREE
//   * CONFIRMEE   : retirable → pas de bilan, passe directement aux étapes métier
//   * ATTENTE_PAIEMENT : retirable → clôture directe après les étapes métier
//   * Contenu facture : dynamique (frais collecte + frais livraison si présents)
//   Le client paie côté suivi_commande_client_screen → CLOTUREE ou LITIGE
//
// COULEURS : AppColors.green (#27500A) pour le prestataire

import 'dart:convert';
import 'package:flutter/material.dart' hide Text;
import 'package:memoireserviprox/core/i18n/texte.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:memoireserviprox/core/widgets/contenu_declare.dart';
import 'package:memoireserviprox/features/commande/cloture_prestataire.dart';
import 'package:memoireserviprox/features/commande/frais_mission.dart';
import 'package:memoireserviprox/features/commande/livraison_client.dart';
import 'package:memoireserviprox/features/commande/mission_commande_widget.dart';
import 'package:memoireserviprox/features/commande/recu_paiement_carte.dart';
import 'package:memoireserviprox/features/fiches/fiche_garde.dart';
import 'package:memoireserviprox/features/fiches/fiche_modeles.dart';
import 'package:memoireserviprox/features/fiches/fiches_commande_carte.dart';
import 'package:memoireserviprox/features/prestataire/affecter_agent_sheet.dart';
import 'package:memoireserviprox/features/commande/bilan_dialog.dart';
import 'package:memoireserviprox/features/commande/bilan_constat_dialog.dart';
import 'package:memoireserviprox/features/commande/constat_quantite.dart';
import 'package:memoireserviprox/features/commande/date_heure_commande.dart';
import 'package:memoireserviprox/features/prestataire/appel_agent.dart';
import 'package:memoireserviprox/features/prestataire/prealable_bilan.dart';
import '../../core/constants/api_constants.dart';
import '../../core/constants/app_colors.dart';
import '../../core/services/auth_storage.dart';
//  Nouveaux fichiers extraits pour faciliter le rollback
import '../commande/commande_progress_bar.dart';
import 'bilan_dialog.dart';

class CommandeDetailScreen extends StatefulWidget {
  final Map<String, dynamic> commande;

  /// Couche 2 : étapes dynamiques de la config prestataire
  final List<String> etapesEffectives;

  /// Agents disponibles (non vide uniquement si avecAgent=true)
  final List<Map<String, dynamic>> agents;

  final int prestataireId;

  /// Vrai si le prestataire a activé l'option "avec agents"
  final bool avecAgent;

  const CommandeDetailScreen({
    super.key,
    required this.commande,
    required this.etapesEffectives,
    required this.agents,
    required this.prestataireId,
    this.avecAgent = false,
  });

  @override
  State<CommandeDetailScreen> createState() => _CommandeDetailScreenState();
}

class _CommandeDetailScreenState extends State<CommandeDetailScreen> {
  late Map<String, dynamic> _cmd;
  late List<String> _configEtapes;
  late List<Map<String, dynamic>> _agents;
  late bool _avecAgent;
  bool _loading = false;

  // Montant établi lors du bilan (confirmé avec la commande)
  double _montantTotal = 0.0;

  // Justification saisie au bilan (JSON → ?detailPrix= > visible par le client)
  String? _detailPrix;

  // Frais de collecte saisis dans le bilan (0 = gratuit)
  double _fraisCollecte = 0.0;

  // ── Étapes complètes (progress bar) ──────────────────────────────────────
  // Smart : gère l'ancienne archi (étapes métier seulement)
  // et la nouvelle archi (etapesEffectives inclut déjà CREE/CONFIRMEE/CLOTUREE)
  List<String> get _fullEtapes {
    // ⚠️ ATTENTE_PAIEMENT N'EST PAS auto-inséré : le prestataire
    // décide lui-même dans ses paramètres s'il veut ce statut.
    // Si absent → _prochainStep saute directement à CLOTUREE.
    if (_configEtapes.isEmpty) {
      return ['CREE', 'CONFIRMEE', 'CLOTUREE'];
    } else if (_configEtapes.contains('CREE')) {
      // Nouvelle architecture : etapesEffectives inclut déjà les étapes fixes
      return List<String>.from(_configEtapes);
    } else {
      // Ancienne architecture : etapesEffectives = étapes métier seulement
      return ['CREE', 'CONFIRMEE', ..._configEtapes, 'CLOTUREE'];
    }
  }

  @override
  void initState() {
    super.initState();
     
     

    _cmd = Map<String, dynamic>.from(widget.commande);
    
    debugPrint('=== COMMANDE KEYS: ${_cmd.keys.toList()}');
    debugPrint('=== COMMANDE JSON: ${jsonEncode(_cmd)}');

    _configEtapes = List<String>.from(widget.etapesEffectives);
    _agents = List<Map<String, dynamic>>.from(widget.agents);
    _avecAgent = widget.avecAgent || widget.agents.isNotEmpty;
    // Récupérer le montant déjà fixé (si re-chargement de la commande)
    _montantTotal =
        ((_cmd['montantTotal'] ?? _cmd['montant']) as num?)?.toDouble() ?? 0.0;
  }
   
    // Mission à terminer avant le bilan (ex. collecte à domicile) : le serveur décide.
  late final PrealableBilanControleur _prealable = PrealableBilanControleur((_cmd['id'] as num).toInt());

  @override
  void dispose() {
    _prealable.dispose();
    super.dispose();
  }

  // ── Index dans _fullEtapes ────────────────────────────────────────────────
  int get _etapeIndex {
  final statut = _cmd['statut'] as String? ?? 'CREE';
  if (statut == 'ANNULEE') return -1;
  if (statut == 'EN_COURS') {
    final ec = (_cmd['etapeCourante'] as String? ?? '').toUpperCase();
    if (ec.isNotEmpty) {
      final i = _fullEtapes.indexOf(ec);
      if (i >= 0) return i;
    }
  }
  return _fullEtapes.indexOf(statut).clamp(0, _fullEtapes.length - 1);
}
  // int get _etapeIndex {
  //   final statut = _cmd['statut'] as String? ?? 'CREE';
  //   final full = _fullEtapes;
  //   switch (statut) {
  //     case 'CREE':
  //       return full.indexOf('CREE').clamp(0, full.length - 1);
  //     case 'CONFIRMEE':
  //       return full.indexOf('CONFIRMEE').clamp(0, full.length - 1);
  //     case 'CLOTUREE':
  //       return full.indexOf('CLOTUREE').clamp(0, full.length - 1);
  //     case 'ATTENTE_PAIEMENT':
  //       final idx = full.indexOf('ATTENTE_PAIEMENT');
  //       return idx >= 0 ? idx : full.length - 2;
  //     case 'ANNULEE':
  //       return -1;
  //     case 'EN_COURS':
  //       final ec = (_cmd['etapeCourante'] as String? ?? '').toUpperCase(); // FIX
  //       // Étapes métier = tout sauf les étapes fixes
  //       final mid = full.where((e) =>
  //           e != 'CREE' && e != 'CONFIRMEE' &&
  //           e != 'ATTENTE_PAIEMENT' && e != 'CLOTUREE').toList();
  //       final idx = mid.indexOf(ec);
  //       final confirmIdx = full.indexOf('CONFIRMEE');
  //       return idx >= 0 ? confirmIdx + 1 + idx : confirmIdx + 1;
  //     default:
  //       return 0;
  //   }
  // }

  // ── Prochaine transition ───────────────────────────────────────────────────
  Map<String, String?>? get _prochainStep {
  final statut = _cmd['statut'] as String? ?? 'CREE';
  final ec = (_cmd['etapeCourante'] as String? ?? '').toUpperCase();
  if (statut == 'ANNULEE' || statut == 'CLOTUREE') return null;
  if (statut == 'ATTENTE_PAIEMENT') return null; // client paie → prestataire bloqué
  final full = _fullEtapes;
  final posActuelle = (statut == 'EN_COURS' && ec.isNotEmpty) ? ec : statut;
  final idx = full.indexOf(posActuelle);
  if (idx < 0 || idx >= full.length - 1) return null;
    // Livraison choisie par le client : c'est LUI qui clôture, en confirmant la réception.
  if (statut == 'EN_COURS' &&
      _cmd['livraisonDemandee'] == true &&
      full[idx + 1] == 'CLOTUREE') {
    return null;
  }
  return {'prochaine': full[idx + 1]};
}
  // Map<String, String?>? get _prochainStep {
  //   final statut = _cmd['statut'] as String? ?? 'CREE';
  //   final full = _fullEtapes;
  //   final mid = full.where((e) =>
  //       e != 'CREE' && e != 'CONFIRMEE' &&
  //       e != 'ATTENTE_PAIEMENT' && e != 'CLOTUREE').toList();

  //   switch (statut) {
  //     case 'CREE':
  //       // Si CONFIRMEE n'est pas configuré → sauter le bilan, aller directement
  //       if (!full.contains('CONFIRMEE')) {
  //         if (mid.isNotEmpty) return {'statut': 'EN_COURS', 'etapeCourante': mid.first};
  //         final hasAttente = full.contains('ATTENTE_PAIEMENT');
  //         return {'statut': hasAttente ? 'ATTENTE_PAIEMENT' : 'CLOTUREE', 'etapeCourante': null};
  //       }
  //       return {'statut': 'CONFIRMEE', 'etapeCourante': null};
  //     case 'CONFIRMEE':
  //       if (mid.isEmpty) {
  //         // Pas d'étapes métier → aller à ATTENTE_PAIEMENT si configuré, sinon CLOTUREE
  //         final hasAttente = full.contains('ATTENTE_PAIEMENT');
  //         return {'statut': hasAttente ? 'ATTENTE_PAIEMENT' : 'CLOTUREE', 'etapeCourante': null};
  //       }
  //       return {'statut': 'EN_COURS', 'etapeCourante': mid.first};
  //     case 'EN_COURS':
  //       final ec = (_cmd['etapeCourante'] as String? ?? '').toUpperCase();
  //       final idx = mid.indexOf(ec);
  //       if (idx < 0 || idx == mid.length - 1) {
  //         // Fin des étapes métier → ATTENTE_PAIEMENT si configuré, sinon CLOTUREE
  //         final hasAttente = full.contains('ATTENTE_PAIEMENT');
  //         return {'statut': hasAttente ? 'ATTENTE_PAIEMENT' : 'CLOTUREE', 'etapeCourante': null};
  //       }
  //       return {'statut': 'EN_COURS', 'etapeCourante': mid[idx + 1]};
  //     // ATTENTE_PAIEMENT : c'est le CLIENT qui paie → prestataire ne peut pas avancer
  //     case 'ATTENTE_PAIEMENT':
  //     case 'CLOTUREE':
  //     case 'ANNULEE':
  //       return null;
  //     default:
  //       return null;
  //   }
  // }

  // String get _labelBoutonAction {
  //   final statut = _cmd['statut'] as String? ?? 'CREE';
  //   final full = _fullEtapes;
  //   final mid = full.where((e) =>
  //       e != 'CREE' && e != 'CONFIRMEE' &&
  //       e != 'ATTENTE_PAIEMENT' && e != 'CLOTUREE').toList();

  //   switch (statut) {
  //     case 'CREE':
  //       if (!full.contains('CONFIRMEE')) {
  //         // Pas de bilan → démarrage direct
  //         if (mid.isNotEmpty) return 'Démarrer la prestation';
  //         final hasAttente = _fullEtapes.contains('ATTENTE_PAIEMENT');
  //         return hasAttente ? 'Envoyer en paiement' : 'Clôturer la prestation';
  //       }
  //       return 'Confirmer et établir le bilan';
  //     case 'CONFIRMEE':
  //       if (mid.isEmpty) {
  //         final hasAttente = _fullEtapes.contains('ATTENTE_PAIEMENT');
  //         return hasAttente ? 'Envoyer en paiement' : 'Clôturer la prestation';
  //       }
  //       return 'Démarrer la prestation';
  //     case 'EN_COURS':
  //       final ec = (_cmd['etapeCourante'] as String? ?? '').toUpperCase();
  //       final idx = mid.indexOf(ec);
  //       if (idx >= 0 && idx < mid.length - 1) {
  //         return 'Passer à : ${_cap(mid[idx + 1])}';
  //       }
  //       final hasAttente = _fullEtapes.contains('ATTENTE_PAIEMENT');
  //       return hasAttente ? 'Terminer — demander le paiement' : 'Clôturer la prestation';
  //     default:
  //       return '';
  //   }
  // }
  String get _labelBoutonAction {
  final statut = _cmd['statut'] as String? ?? 'CREE';
  final ec = (_cmd['etapeCourante'] as String? ?? '').toUpperCase();
  final full = _fullEtapes;
  if (_prochainStep == null) return '';

  switch (statut) {
    case 'CREE':
      return full.contains('CONFIRMEE')
          ? 'Confirmer et établir le bilan'
          : 'Démarrer la prestation';
    case 'CONFIRMEE':
      return 'Démarrer la prestation';
    case 'EN_COURS':
      final posActuelle = ec.isNotEmpty ? ec : statut;
      final idx = full.indexOf(posActuelle);
      if (idx >= 0 && idx < full.length - 1) {
        final prochaine = full[idx + 1];
        if (prochaine == 'ATTENTE_PAIEMENT') return 'Terminer — demander le paiement';
        if (prochaine == 'CLOTUREE') return 'Clôturer la prestation';
        return '${_cap(posActuelle.replaceAll('_', ' '))} effectuée';
      }
      return 'Clôturer la prestation';
    default:
      return '';
  }
}

  // ── Dialog bilan (montant total) ──────────────────────────────────────────
  //  Délègue à BilanDialog (bilan_dialog.dart) — rollback = retirer l'import
    Future<bool> _showBilanDialog() async {
    final bilan = await BilanConstatDialog.show(
      context,
      commande: _cmd,
      montantInitial: _montantTotal,
      // La collecte à domicile se facture dans le bilan : le serveur dit si cette commande en a une
      avecFraisCollecte: _prealable.etat.requis,
    );
    if (bilan == null) return false;
    // Le montant du bilan contient le frais de collecte saisi : les prestations seules = bilan − frais
    final fraisCollecte = bilan is BilanConstatResult ? bilan.fraisCollecte : 0.0;
    final prestations = bilan.montant - fraisCollecte;
    setState(() {
      _montantTotal = prestations > 0 ? prestations : 0.0;
      _fraisCollecte = fraisCollecte;
      _detailPrix = bilan.detailPrixJson; // null si rien à justifier
    });
    return true;
  }
  // ── PUT /api/commande/{id}/statut?statut=...&acteurId=...&etapeCourante=... ──
  
  Future<void> _avancerStatut() async {
    if (_loading) return;  // ← AJOUTER CETTE LIGNE
    // New add ou ajout 
    if (!await FicheGarde.autorise(context, _cmd['id'], couleur: AppColors.green)) return;

    // Mission à terminer avant le bilan ? (lecture fraîche du serveur)
    if ((_cmd['statut'] as String? ?? 'CREE') == 'CREE') {
      final obstacle = await _prealable.obstacle();
      if (obstacle != null) {
        _showSnack(obstacle, isError: true);
        return;
      }
    }

  final statut = _cmd['statut'] as String? ?? '';
  final id = _cmd['id'];
  final token = await AuthStorage.getToken();
  final headers = {'Authorization': 'Bearer $token'};

  // CREE → CONFIRMEE : bilan d'abord + fixer-prix
  if (statut == 'CREE') {
    final ok = await _showBilanDialog();
    if (!ok) return;
    setState(() => _loading = true);
    try {
            await http.put(
        Uri.parse('${ApiConstants.commandes}/$id/fixer-prix').replace(
          queryParameters: {
            'prixPrestations': _montantTotal.toStringAsFixed(0),
            if (_fraisCollecte > 0)
              'prixCollecte': _fraisCollecte.toStringAsFixed(0),
            'acteurId': '${widget.prestataireId}',
            if (_detailPrix != null) 'detailPrix': _detailPrix!,
          },
        ),
        headers: headers,
      );
    } catch (_) {}
    } else {
    // Terminer — demander le paiement : le prestataire propose d'abord le frais de livraison à domicile
    // (le client le voit avec sa question et choisit selon son budget)
    if (statut == 'EN_COURS' &&
        _prochainStep?['prochaine'] == 'ATTENTE_PAIEMENT') {
      if (!mounted) return;
      final pret = await FraisLivraisonDialog.proposer(context, commande: _cmd);
      if (!pret || !mounted) return;
    }
    setState(() => _loading = true);
  }


  // Appel unique /avancer — le backend navigue tout seul
  final url = '${ApiConstants.commandes}/$id/avancer'
      '?acteurId=${widget.prestataireId}';
  debugPrint('=== PUT URL: $url');

  try {
    final res = await http.put(Uri.parse(url), headers: headers);
    if (res.statusCode == 200) {
      final updated = jsonDecode(res.body) as Map<String, dynamic>;
      setState(() {
        _cmd = updated;
        _loading = false;
        _montantTotal =
            ((updated['montantTotal'] ?? updated['montant']) as num?)
                    ?.toDouble() ??
                _montantTotal;
      });
      _showSnack('Statut mis à jour ✓');
    } else {
      setState(() => _loading = false);
      _showSnack('Erreur ${res.statusCode}', isError: true);
    }
  } catch (_) {
    setState(() => _loading = false);
    _showSnack('Connexion impossible', isError: true);
  }
}
  // Future<void> _avancerStatut() async {
  //   final next = _prochainStep;
  //   if (next == null) return;

  //   // Si on confirme (CREE → CONFIRMEE) : afficher le bilan d'abord
  //   if (next['statut'] == 'CONFIRMEE') {
  //     final ok = await _showBilanDialog();
  //     if (!ok) return;
  //   }

  //   setState(() => _loading = true);
  //   final token = await AuthStorage.getToken();
  //   final id = _cmd['id'];

  //   var url = '${ApiConstants.commandes}/$id/statut'
  //       '?statut=${next['statut']}'
  //       '&acteurId=${widget.prestataireId}';

  //   if (next['etapeCourante'] != null) {
  //     url += '&etapeCourante=${next['etapeCourante']}';
  //   }
  //   // Inclure le montant lors de la confirmation
  //   if (next['statut'] == 'CONFIRMEE' && _montantTotal > 0) {
  //     url += '&montantTotal=${_montantTotal.toStringAsFixed(0)}';
  //   }

  //   try {
  //     debugPrint('=== PUT URL: $url');  // ← ajouter
  //     final res = await http.put(
  //       Uri.parse(url),
  //       headers: {'Authorization': 'Bearer $token'},
  //     );
  //     if (res.statusCode == 200) {
  //       final updated = jsonDecode(res.body) as Map<String, dynamic>;
  //       setState(() {
  //         _cmd = updated;
  //         _loading = false;
  //         _montantTotal =
  //             ((updated['montantTotal'] ?? updated['montant']) as num?)
  //                     ?.toDouble() ??
  //                 _montantTotal;
  //       });
  //       _showSnack('Statut mis à jour ✓');
  //     } else {
  //       setState(() => _loading = false);
  //       _showSnack('Erreur ${res.statusCode}', isError: true);
  //     }
  //   } catch (_) {
  //     setState(() => _loading = false);
  //     _showSnack('Connexion impossible', isError: true);
  //   }
  // }


    // Après un changement d'agent, le serveur a pu libérer l'ancien : on relit la liste (« Disponible » / « Occupé »).
  Future<void> _rafraichirAgents() async {
    try {
      final token = await AuthStorage.getToken();
      final res = await http.get(
        Uri.parse('${ApiConstants.baseUrl}/agent/prestataire/${widget.prestataireId}'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (res.statusCode != 200 || !mounted) return;
      final donnees = jsonDecode(utf8.decode(res.bodyBytes));
      if (donnees is! List) return;
      setState(() {
        _agents = donnees
            .whereType<Map>()
            .map((a) => Map<String, dynamic>.from(a))
            .toList();
      });
    } catch (_) {
      // La liste affichée reste celle qu'on avait : rien de grave.
    }
  }

  // ── Assigner un agent ─────────────────────────────────────────────────────
    Future<void> _assignerAgent(int agentId) async {
    var nomAgent = '';
    for (final a in _agents) {
      if (a['id'] == agentId) {
        nomAgent = '${a['prenom'] ?? ''} ${a['nom'] ?? ''}'.trim();
      }
    }
    final fait = await AffecterAgentSheet.ouvrir(
      context,
      commandeId: (_cmd['id'] as num).toInt(),
      agentId: agentId,
      nomAgent: nomAgent,
    );
    if (!fait || !mounted) return;
    setState(() {
      _cmd['agentId'] = agentId;
      for (final a in _agents) {
                if (a['id'] == agentId) {
          a['disponible'] = false;
          a['disponibilite'] = false;
        }
      }
    });
    _showSnack('Mission confiée ✓');
      _prealable.charger();
      _rafraichirAgents();
    
  }
  // Future<void> _assignerAgentAncien(int agentId) async {
  //   final token = await AuthStorage.getToken();
  //   final id = _cmd['id'];
  //   try {
  //     final res = await http.put(
  //       Uri.parse(
  //           '${ApiConstants.commandes}/$id/assigner-agent?agentId=$agentId'),
  //       headers: {'Authorization': 'Bearer $token'},
  //     );
  //     if (res.statusCode == 200) {
  //       setState(() => _cmd = jsonDecode(res.body) as Map<String, dynamic>);
  //       _showSnack('Agent assigné ✓');
  //     }
  //   } catch (e) {
  //     debugPrint('Assign agent error: $e');
  //   }
  // }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content:
          Text(msg, style: GoogleFonts.poppins(color: Colors.white)),
      backgroundColor: isError ? AppColors.red : AppColors.green,
      behavior: SnackBarBehavior.floating,
    ));
  }

  // ── Helpers ───────────────────────────────────────────────────────────────
  String _labelStatut(String s) {
    const map = {
      'CREE': 'Créée',
      'CONFIRMEE': 'Confirmée',
      'EN_COURS': 'En cours',
      'ATTENTE_PAIEMENT': 'Attente paiement',
      'CLOTUREE': 'Clôturée',
      'ANNULEE': 'Annulée',
      'LITIGE': 'Litige',
    };
    return map[s] ?? s;
  }

  Color _colorStatut(String s) {
    switch (s) {
      case 'CREE':              return AppColors.primary;
      case 'CONFIRMEE':         return AppColors.purple;
      case 'EN_COURS':          return AppColors.amber;
      case 'ATTENTE_PAIEMENT':  return AppColors.amber;
      case 'CLOTUREE':          return AppColors.green;
      case 'ANNULEE':           return AppColors.red;
      default:                  return AppColors.textSecond;
    }
  }

  // _labelEtapeProgress → déplacé dans CommandeProgressBar.labelEtape()

  String _cap(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).toLowerCase();

  String _fmt(double v) {
    final str = v.toStringAsFixed(0);
    final buf = StringBuffer();
    for (int i = 0; i < str.length; i++) {
      if (i > 0 && (str.length - i) % 3 == 0) buf.write(' ');
      buf.write(str[i]);
    }
    return '${buf.toString()} FCFA';
  }

  // ══════
  //  BUILD
  // ══════
  @override
  Widget build(BuildContext context) {
    final statut = _cmd['statut'] as String? ?? 'CREE';
    final ec = _cmd['etapeCourante'] as String?;
    final canAdvance = _prochainStep != null;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.green,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text('Commande #${_cmd['id']}',
            style: GoogleFonts.poppins(
                fontWeight: FontWeight.w600, fontSize: 18)),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Carte progression ─
            _buildProgressCard(statut, ec),
            const SizedBox(height: 16),

            // ── Montant (visible dès CONFIRMEE) ─
            if (statut != 'CREE' && statut != 'ANNULEE') ...[
              _buildMontantCard(statut),
              const SizedBox(height: 16),
            ],

            // ── Infos client / commande 
            _buildInfoCard(),
            const SizedBox(height: 16),
            //  AJOUTER ICI — Services demandés
            if (_getLignesCommande().isNotEmpty) ...[
              _buildServicesCard(),
              const SizedBox(height: 16),
            ],
            DetailConstatCard(commande: _cmd, bottomGap: 16),

            // ── Contenu déclaré par le client ─   / AJOUTE ICI
            ContenuDeclareCard(
              texte: _cmd['descriptionColis']?.toString(),
              accent: AppColors.green,
              accentLight: AppColors.greenLight,
              bottomGap: 16,
              note: 'À vérifier à la collecte / réception.',
            ),

            // ── Champs personnalisés 
            if (_getChampsCommande().isNotEmpty) ...[
              _buildChampsCard(),
              const SizedBox(height: 16),
            ],

            // ── Agents (si avecAgent) 
            if (_avecAgent) ...[
              _buildAgentsCard(),
              const SizedBox(height: 16),
            ],

            //New pour Mission L Agent
            MissionsCommandeCarte(
              commandeId: (_cmd['id'] as num).toInt(),
              couleur: AppColors.green,
              afficherRefus: true,
              espaceApres: 16,
            ),
            // Livraison à domicile : choix du client, puis suivi de la livraison
            LivraisonPrestataireCarte(
              commandeId: (_cmd['id'] as num).toInt(),
              espaceApres: 16,
              onChange: _recharger,
            ),
            // Livraison à domicile : le prestataire clôture la commande après la confirmation du client
            ClotureCommandeCarte(
              commandeId: (_cmd['id'] as num).toInt(),
              espaceApres: 16,
              onChange: _recharger,
            ),
            RecuPaiementCarte(
              commande: _cmd,
              espaceApres: 16,
              onChange: _recharger,
            ),
            FichesCommandeCarte(
              commandeId: (_cmd['id'] as num).toInt(),
              role: FicheActeur.prestataire,
              couleur: AppColors.green,
              prestataireId: widget.prestataireId,
              espaceApres: 16,
            ),

            // ── Message attente paiement 
            // ── Attente paiement : le CLIENT choisit (en ligne ou espèces) ──
            if (statut == 'ATTENTE_PAIEMENT') ...[
              _buildAttenteCard(),
              const SizedBox(height: 10),
              // Espèces : le prestataire confirme la réception (trace conservée).
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _loading ? null : _confirmerEspeces,
                  icon: const Icon(Icons.check_circle_outline, color: Colors.white),
                  label: const Text('✓ Espèces reçues',
                      style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white, fontSize: 14)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF27500A),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text('Si le client paie en ligne, la suite démarre automatiquement !!.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(fontSize: 10, color: AppColors.textMuted)),
            ],

            // ── Bouton action ───
              PrealableBilanBloc(
              controleur: _prealable,
              statutCree: statut == 'CREE',
              boutonHabituel: canAdvance ? _buildActionButton() : null,
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }


// Relit la commande sur le serveur (statut, étape, choix de livraison…) sans quitter l'écran.
  Future<void> _recharger() async {
    try {
      final token = await AuthStorage.getToken();
      final rc = await http.get(
        Uri.parse('${ApiConstants.commandes}/${_cmd['id']}'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (rc.statusCode == 200 && mounted) {
        final frais = jsonDecode(utf8.decode(rc.bodyBytes));
        if (frais is Map<String, dynamic>) {
          setState(() => _cmd = {..._cmd, ...frais});
        }
      }
    } catch (_) {
      // silencieux : l'écran garde ce qu'il affichait
    }
  }  

  Future<void> _confirmerEspeces() async {
    setState(() => _loading = true);
    final id = _cmd['id'];
    final token = await AuthStorage.getToken();
    try {
      // 1) Enregistrer le paiement espèces
      final r1 = await http.post(
        Uri.parse('${ApiConstants.baseUrl}/paiement/commande/$id'
            '?montant=${_montantTotal.toStringAsFixed(0)}'
            '&modePaiement=ESPECES'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (r1.statusCode != 200) {
        setState(() => _loading = false);
        _showSnack('Erreur ${r1.statusCode}', isError: true);
        return;
      }

      // 2) Confirmer la réception → la commande passe à CLOTUREE
      final paiementId = (jsonDecode(r1.body)['id'] as num).toInt();
      final r2 = await http.put(
        Uri.parse('${ApiConstants.baseUrl}/paiement/$paiementId/confirmer-prestataire'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (r2.statusCode != 200) {
        setState(() => _loading = false);
        _showSnack('Confirmation échouée (${r2.statusCode})', isError: true);
        return;
      }

       // Le serveur décide de la suite : commande clôturée (retrait) ou livraison à confier à un agent
      await _recharger();
      if (!mounted) return;
      setState(() => _loading = false);
      if (_cmd['statut'] == 'CLOTUREE') {
        _showSnack('Espèces confirmées ✓ Commande clôturée');
      } else {
        _showSnack('Espèces confirmées ✓ Confiez maintenant la livraison à un agent');
      }
    } catch (_) {
      setState(() => _loading = false);
      _showSnack('Connexion impossible', isError: true);
    }
}

  // ── Carte progression ─
  Widget _buildProgressCard(String statut, String? ec) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.06),
              blurRadius: 8,
              offset: const Offset(0, 2))
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: _colorStatut(statut).withOpacity(0.1),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                _labelStatut(statut),
                style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: _colorStatut(statut)),
              ),
            ),
            if (statut == 'EN_COURS' && ec != null) ...[
              const SizedBox(width: 8),
              Text('· ${_cap(ec)}',
                  style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: AppColors.amber,
                      fontWeight: FontWeight.w500)),
            ],
          ]),
          if (statut != 'ANNULEE') ...[
            const SizedBox(height: 20),
            _buildEtapesProgress(),
          ],
        ],
      ),
    );
  }

  //  Délègue à CommandeProgressBar (commande_progress_bar.dart)
  Widget _buildEtapesProgress() {
    return CommandeProgressBar(
      fullEtapes   : _fullEtapes,
      currentIndex : _etapeIndex,
      accentColor  : AppColors.amber,   // étape active : ambre
      doneColor    : AppColors.green,   // étapes passées : vert prestataire
    );
  }

  // ── Carte montant ──────────────────────────────────────────────────────────
  Widget _buildMontantCard(String statut) {
    final montant = _montantTotal > 0
        ? _montantTotal
        : ((_cmd['montantTotal'] ?? _cmd['montant']) as num?)?.toDouble() ?? 0.0;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [AppColors.green.withOpacity(0.08), AppColors.greenLight],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.green.withOpacity(0.2)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(children: [
        Icon(Icons.receipt_long_outlined, color: AppColors.green, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Montant de la commande',
                style: GoogleFonts.poppins(
                    fontSize: 11, color: AppColors.green)),
            Text(
              montant > 0 ? _fmt(montant) : 'En attente du bilan',
              style: GoogleFonts.poppins(
                  fontSize: 18, fontWeight: FontWeight.w700,
                  color: AppColors.green),
            ),
          ]),
        ),
        if (statut == 'ATTENTE_PAIEMENT')
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.amber.withOpacity(0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text('En attente',
                style: GoogleFonts.poppins(
                    fontSize: 11, fontWeight: FontWeight.w600,
                    color: AppColors.amber)),
          ),
      ]),
    );
  }

  // ── Carte attente paiement ─────────────────────────────────────────────────
  Widget _buildAttenteCard() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.amber.withOpacity(0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.amber.withOpacity(0.3)),
      ),
      padding: const EdgeInsets.all(14),
      child: Row(children: [
        Icon(Icons.hourglass_top_rounded, color: AppColors.amber, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'En attente du paiement client.\nLe client a été notifié.',
            style: GoogleFonts.poppins(
                fontSize: 12, color: AppColors.textPrimary, height: 1.5),
          ),
        ),
      ]),
    );
  }

  // ── Carte infos client ─────────────────────────────────────────────────────
  Widget _buildInfoCard() {
  return _card(
    title: 'Informations',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _infoRow(Icons.person_outline, 'Client',
            _cmd['nomClient'] as String? ?? '-'),          // ← était clientNom
        _infoRow(Icons.phone_outlined, 'Téléphone',
            _cmd['telephoneClient'] as String? ?? '-'),    // ← était clientTel
        _infoRow(Icons.location_on_outlined, 'Mode dépôt',
            _cmd['modeDepot'] as String? ?? '-'),          // ← remplace adresse
        if (_cmd['dateHeureCommande'] != null || _cmd['dateCommande'] != null)
          _infoRow(Icons.calendar_today_outlined, 'Date',
              DateHeureCommande.format(_cmd)), // « 11/12/2026 à 12h 11 mn »
      ],
    ),
  );
}

  Widget _infoRow(IconData icon, String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 16, color: AppColors.textSecond),
          const SizedBox(width: 8),
          Text('$label : ',
              style: GoogleFonts.poppins(
                  fontSize: 12, color: AppColors.textSecond)),
          Expanded(
            child: Text(value,
                style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w500)),
          ),
        ]),
      );

  String _formatDate(String d) {
    try {
      final dt = DateTime.parse(d);
      return '${dt.day.toString().padLeft(2, '0')}/'
          '${dt.month.toString().padLeft(2, '0')}/'
          '${dt.year}';
    } catch (_) {
      return d;
    }
  }

  // ── Champs personnalisés ───────────────────────────────────────────────────
  Map<String, dynamic> _getChampsCommande() {
    final json = _cmd['champsCommandeJson'] as String? ??
        (_cmd['champsCommande'] is String
            ? _cmd['champsCommande'] as String
            : null) ??
        '';
    if (json.isEmpty) return {};
    try {
      return jsonDecode(json) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  Widget _buildChampsCard() {
    final champs = _getChampsCommande();
    return _card(
      title: 'Détails de la prestation',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: champs.entries
            .map((e) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${_cap(e.key)} : ',
                            style: GoogleFonts.poppins(
                                fontSize: 12,
                                color: AppColors.textSecond)),
                        Expanded(
                          child: Text('${e.value}',
                              style: GoogleFonts.poppins(
                                  fontSize: 12,
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w500)),
                        ),
                      ]),
                ))
            .toList(),
      ),
    );
  }

  // ── Lignes de commande (services demandés) ─────────────────────────────────
    List<Map<String, dynamic>> _getLignesCommande() =>
      ConstatQuantite.lignesEffectives(_cmd);
  // List<Map<String, dynamic>> _getLignesCommande() {
  // final raw = _cmd['lignes'];  //  'lignesCommande' -> 'lignes'
  // if (raw == null) return [];
  // if (raw is List) return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  
  
  //   if (raw is String && raw.isNotEmpty) {
  //     try {
  //       return (jsonDecode(raw) as List)
  //           .map((e) => Map<String, dynamic>.from(e as Map))
  //           .toList();
  //     } catch (_) { return []; }
  //   }
  //   return [];
  // }

  Widget _buildServicesCard() {
    final lignes = _getLignesCommande();
    final double fraisCollecte  = ConstatQuantite.fraisCollecte(_cmd);
    final double fraisLivraison = ConstatQuantite.fraisLivraison(_cmd);
    double sousTotal = 0;

    return _card(
      title: 'Services demandés',
      icon: Icons.shopping_bag_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Lignes services ──
          ...lignes.map((l) {
            final nom  = l['typePrestation'] as String? ?? '-';
            final unite = l['unite']        as String? ?? '';
            final prix = (l['montantLigne']  as num?)?.toDouble() ?? 0;
            sousTotal  += prix;
            final label = unite.isNotEmpty
                ? '$nom × ${ConstatQuantite.quantiteAvecUnite(l)}'
                : nom;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(child: Text(label,
                    style: GoogleFonts.poppins(
                        fontSize: 13, color: AppColors.textPrimary))),
                Text(_fmt(prix),
                    style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary)),
              ]),
            );
          }),

          // ── Frais (si présents) ──
          if (fraisCollecte > 0)
            _feeRow('Frais collecte', fraisCollecte),
          if (fraisLivraison > 0)
            _feeRow('Frais livraison', fraisLivraison),

          // ── Total estimé ──
          const Divider(height: 20, color: Color(0xFFE5E7EB)),
          Row(children: [
            Expanded(child: Text('Total estimé',
                style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary))),
            Text(_fmt(sousTotal + fraisCollecte + fraisLivraison),
                style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: AppColors.green)),
          ]),

          // ── Note pour le prestataire (statut CREE) ──
          if ((_cmd['statut'] as String?) == 'CREE') ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.amber.withOpacity(0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.amber.withOpacity(0.3)),
              ),
              child: Text(
                '💡 ${ConstatQuantite.config(_cmd).rappelVerification}\n'
                'Vous pouvez ajuster le montant lors du bilan.',
                style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: AppColors.amber,
                    height: 1.4),
              ),
            ),
          ],
        ],
      ),
    );
  }
  

  Widget _feeRow(String label, double montant) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(children: [
      Expanded(child: Text(label,
          style: GoogleFonts.poppins(
              fontSize: 12, color: AppColors.textSecond))),
      Text(_fmt(montant),
          style: GoogleFonts.poppins(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppColors.amber)),
    ]),
  );

  // ── Section agents ─────────────────────────────────────────────────────────
  Widget _buildAgentsCard() {
    //final agentAssigneId = _cmd['agentId'] as int?;
    final assignes = <int>{
      for (final k in ['agentId', 'agentCollecteId', 'agentLivraisonId'])
        if (_cmd[k] is num) (_cmd[k] as num).toInt(),
    };
    return _card(
      title: 'Agents',
      icon: Icons.people_alt_outlined,
      iconColor: AppColors.red,
      child: _agents.isEmpty
          ? Text('Aucun agent configuré',
              style: GoogleFonts.poppins(
                  fontSize: 12, color: AppColors.textSecond))
          : Column(
              children: _agents.map((agent) {
                final id = agent['id'] as int?;
                return _buildAgentTile(agent, id != null && assignes.contains(id));
                //return _buildAgentTile(agent, id == agentAssigneId);
              }).toList()),
    );
  }

  Widget _buildAgentTile(Map<String, dynamic> agent, bool isAssigne) {
    final nom = agent['nom'] as String? ?? 'Agent';
    final prenom = agent['prenom'] as String? ?? '';
        final disponible =(agent['disponibilite'] ?? agent['disponible']) as bool? ?? true;
    final initiales = '${nom.isNotEmpty ? nom[0] : ''}'
        '${prenom.isNotEmpty ? prenom[0] : ''}';

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isAssigne
            ? AppColors.red.withOpacity(0.07)
            : AppColors.background,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
            color: isAssigne
                ? AppColors.red.withOpacity(0.3)
                : AppColors.border),
      ),
      child: Row(children: [
        CircleAvatar(
          radius: 18,
          backgroundColor: isAssigne
              ? AppColors.red.withOpacity(0.15)
              : AppColors.greenLight,
          child: Text(initiales,
              style: GoogleFonts.poppins(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isAssigne ? AppColors.red : AppColors.green)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$prenom $nom',
                    style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textPrimary)),
                Row(children: [
                  Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: disponible
                              ? AppColors.green
                              : AppColors.textSecond)),
                  const SizedBox(width: 4),
                  Text(disponible ? 'Disponible' : 'Occupé',
                      style: GoogleFonts.poppins(
                          fontSize: 11,
                          color: disponible
                              ? AppColors.green
                              : AppColors.textSecond)),
                ]),
              ]),
        ),
                BoutonAppelAgent(
            telephone: agent['telephone']?.toString(),
            nom: '$prenom $nom'.trim()),
        if (isAssigne)
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
                color: AppColors.red.withOpacity(0.1),
                borderRadius: BorderRadius.circular(10)),
            child: Text('Assigné',
                style: GoogleFonts.poppins(
                    fontSize: 10,
                    color: AppColors.red,
                    fontWeight: FontWeight.w600)),
          ),
        if (disponible)
          TextButton(
            onPressed: () => _assignerAgent(agent['id'] as int),
            style: TextButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4)),
            child: Text('Assigner',
                style: GoogleFonts.poppins(
                    fontSize: 12, color: AppColors.green)),
          ),
      ]),
    );
  }

  // ── Bouton action ──────────────────────────────────────────────────────────
  Widget _buildActionButton() => SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          onPressed: _loading ? null : _avancerStatut,
          icon: _loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      color: Colors.white, strokeWidth: 2))
              : const Icon(Icons.arrow_forward_rounded,
                  color: Colors.white),
          label: Text(_labelBoutonAction,
              style: GoogleFonts.poppins(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Colors.white)),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.green,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10)),
            padding: const EdgeInsets.symmetric(vertical: 14),
            elevation: 0,
          ),
        ),
      );

  // ── Conteneur carte réutilisable ───────────────────────────────────────────
  Widget _card({
    required String title,
    required Widget child,
    IconData? icon,
    Color? iconColor,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.06),
              blurRadius: 8,
              offset: const Offset(0, 2))
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: iconColor ?? AppColors.green),
              const SizedBox(width: 8),
            ],
            Text(title,
                style: GoogleFonts.poppins(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    color: AppColors.textPrimary)),
          ]),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}









