// ═══════════════════════════════════════════════════════════════════
// Les fiches à remplir EN COMMANDANT (la demande de réparation, la demande de soin…)
// ═══════════════════════════════════════════════════════════════════
//
// Dans l'écran « Nouvelle commande », deux appels suffisent :
//
//   // 1) juste avant d'envoyer la commande
//   final fiches = await FicheCreation.demander(context, prestataireId, couleur: AppColors.primary);
//   if (fiches == null) return;                       // la personne a renoncé
//
//   // 2) juste après la création réussie de la commande
//   await fiches.enregistrerApresCreation(context, res.body);
//
// Si le prestataire n'a aucune fiche à la commande (le pressing), demander() rend tout de suite un
// résultat vide : rien ne s'affiche. Si le serveur des fiches ne répond pas, la commande n'est pas
// bloquée : la fiche pourra être remplie ensuite depuis le détail de la commande.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:memoireserviprox/features/agent/mission/enregistrer_lieu_commande.dart';

import '../../core/constants/app_colors.dart';
import 'fiche_api.dart';
import 'fiche_champs.dart';
import 'fiche_modeles.dart';
import 'fiche_style.dart';

/// Ce que la personne a rempli avant d'envoyer la commande.
class FicheCreationResultat {
  /// code de la fiche → valeurs saisies
  final Map<String, Map<String, dynamic>> fiches;
  final Map<String, String> titres;

  /// Adresse de l'intervention, si un choix l'exigeait (chez le client).
  final String adresse;
  final String repere;

  const FicheCreationResultat({
    required this.fiches,
    required this.titres,
    this.adresse = '',
    this.repere = '',
  });

  static const FicheCreationResultat vide =
      FicheCreationResultat(fiches: {}, titres: {});

  bool get estVide => fiches.isEmpty && adresse.isEmpty;

  /// À appeler juste après la création de la commande. Ne lève JAMAIS d'erreur : la commande existe
  /// déjà, un échec ici ne doit pas l'empêcher d'aboutir. Au pire, un message invite à ouvrir la
  /// commande pour remplir la fiche.
  Future<void> enregistrerApresCreation(
      BuildContext context, String reponseCommande) async {
    if (estVide) return;
    int? commandeId;
    try {
      final json = jsonDecode(reponseCommande);
      if (json is Map) {
        final brut = json['id'];
        commandeId = brut is num ? brut.toInt() : int.tryParse('$brut');
      }
    } catch (_) {
      commandeId = null;
    }
    if (commandeId == null) return;

    final echecs = <String>[];
    for (final entree in fiches.entries) {
      try {
        await FicheApi.enregistrer(commandeId, entree.key, entree.value);
      } catch (_) {
        echecs.add(titres[entree.key] ?? entree.key);
      }
    }
    if (adresse.trim().isNotEmpty) {
      await enregistrerLieuApresCreation(
        reponseCommande: reponseCommande,
        adresse: adresse.trim(),
        repere: repere.trim().isEmpty ? null : repere.trim(),
      );
    }
    if (echecs.isNotEmpty && context.mounted) {
      final liste = echecs.join(' », « ');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          "Commande envoyée, mais « $liste » n'a pas pu être enregistrée. "
          'Ouvrez la commande pour la remplir.',
          style: GoogleFonts.poppins(color: Colors.white),
        ),
        backgroundColor: AppColors.amber,
        duration: const Duration(seconds: 6),
      ));
    }
  }
}

class FicheCreation {
  FicheCreation._();

  /// Affiche les fiches de création du prestataire. Rend null si la personne renonce à commander.
  static Future<FicheCreationResultat?> demander(
    BuildContext context,
    int prestataireId, {
    Color couleur = AppColors.primary,
  }) async {
    if (prestataireId <= 0) return FicheCreationResultat.vide;

    final navigateur = Navigator.of(context, rootNavigator: true);
    // PopScope : sans lui, le bouton « retour » d'Android fermerait ce petit chargement, et le
    // navigateur.pop() plus bas fermerait alors l'écran de commande à sa place.
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: Center(child: CircularProgressIndicator()),
      ),
    );
    List<FicheEtape> fiches;
    try {
      fiches = await FicheApi.deCreation(prestataireId);
    } catch (_) {
      fiches = const <FicheEtape>[]; // un souci ici ne doit jamais empêcher de commander
    }
    navigateur.pop();

    if (fiches.isEmpty) return FicheCreationResultat.vide;
    if (!context.mounted) return null;
    return showModalBottomSheet<FicheCreationResultat>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _FeuilleCreation(
        fiches: fiches,
        prestataireId: prestataireId,
        couleur: couleur,
      ),
    );
  }
}

class _FeuilleCreation extends StatefulWidget {
  final List<FicheEtape> fiches;
  final int prestataireId;
  final Color couleur;

  const _FeuilleCreation({
    required this.fiches,
    required this.prestataireId,
    required this.couleur,
  });

  @override
  State<_FeuilleCreation> createState() => _FeuilleCreationEtat();
}

class _FeuilleCreationEtat extends State<_FeuilleCreation> {
  late final List<FicheFormulaireControleur> _controleurs;
  bool _envoi = false;
  String? _erreur;

  @override
  void initState() {
    super.initState();
    _controleurs = [
      for (final f in widget.fiches) FicheFormulaireControleur(f),
    ];
  }

  @override
  void dispose() {
    for (final c in _controleurs) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _valider() async {
    if (_envoi) return;
    for (var i = 0; i < widget.fiches.length; i++) {
      final probleme = _controleurs[i].premiereErreur(avecAdresse: true);
      if (probleme != null) {
        for (final c in _controleurs) {
          c.montrerErreurs();
        }
        setState(() => _erreur = widget.fiches.length > 1
            ? '${widget.fiches[i].titre} : $probleme'
            : probleme);
        return;
      }
    }

    final saisies = <String, Map<String, dynamic>>{};
    final titres = <String, String>{};
    var adresse = '';
    var repere = '';
    for (var i = 0; i < widget.fiches.length; i++) {
      final fiche = widget.fiches[i];
      final valeurs = _controleurs[i].valeurs;
      // Une fiche facultative laissée vide n'est pas envoyée ; une fiche obligatoire l'est toujours.
      if (valeurs.isNotEmpty || fiche.bloquante) {
        saisies[fiche.code] = valeurs;
        titres[fiche.code] = fiche.titre;
      }
      if (adresse.isEmpty &&
          _controleurs[i].adresseExigee &&
          _controleurs[i].adresse.trim().isNotEmpty) {
        adresse = _controleurs[i].adresse.trim();
        repere = _controleurs[i].repere.trim();
      }
    }

    setState(() {
      _envoi = true;
      _erreur = null;
    });
    try {
      await FicheApi.verifierCreation(widget.prestataireId, saisies);
    } on FicheApiException catch (e) {
      final statut = e.statut;
      if (statut != null && statut >= 400 && statut < 500) {
        if (!mounted) return;
        setState(() {
          _envoi = false;
          _erreur = e.message;
        });
        return;
      }
      // Réseau ou serveur : on laisse commander, la fiche pourra être remplie ensuite.
    }
    if (!mounted) return;
    Navigator.of(context).pop(FicheCreationResultat(
      fiches: saisies,
      titres: titres,
      adresse: adresse,
      repere: repere,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _entete(),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < widget.fiches.length; i++)
                        _carteFiche(widget.fiches[i], _controleurs[i]),
                      if (_erreur != null) _bandeauErreur(_erreur!),
                    ],
                  ),
                ),
              ),
              _pied(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _entete() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
      child: Column(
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
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text("Avant d'envoyer votre commande",
                    style: GoogleFonts.poppins(
                        fontSize: 16, fontWeight: FontWeight.w700)),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: _envoi ? null : () => Navigator.of(context).pop(),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Text(
              'Ces informations aident le prestataire à préparer son intervention.',
              style: GoogleFonts.poppins(
                  fontSize: 12, color: AppColors.textSecond),
            ),
          ),
        ],
      ),
    );
  }

  Widget _carteFiche(FicheEtape fiche, FicheFormulaireControleur controleur) {
    final teinte = FicheStyle.couleur(fiche.couleur, parDefaut: widget.couleur);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
                        fontSize: 15, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          if (fiche.description != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(fiche.description!,
                  style: GoogleFonts.poppins(
                      fontSize: 12, color: AppColors.textSecond)),
            ),
          const SizedBox(height: 14),
          FicheFormulaire(
            fiche: fiche,
            controleur: controleur,
            couleur: teinte,
            avecAdresse: true,
          ),
        ],
      ),
    );
  }

  Widget _bandeauErreur(String message) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.redLight,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline, size: 18, color: AppColors.red),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message,
                style: GoogleFonts.poppins(fontSize: 12, color: AppColors.red)),
          ),
        ],
      ),
    );
  }

  Widget _pied() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          onPressed: _envoi ? null : _valider,
          style: ElevatedButton.styleFrom(
            backgroundColor: widget.couleur,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12)),
          ),
          child: _envoi
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white),
                )
              : Text('Continuer et envoyer la commande',
                  style: GoogleFonts.poppins(
                      fontSize: 14, fontWeight: FontWeight.w700)),
        ),
      ),
    );
  }
}