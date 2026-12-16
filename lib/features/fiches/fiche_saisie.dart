// ═══════════════════════════════════════════════════════════════════
// Remplir ou corriger une fiche d'une commande (feuille qui s'ouvre par le bas)
// ═══════════════════════════════════════════════════════════════════
//
//   final enregistree = await FicheSaisie.ouvrir(context, fiche, couleur: AppColors.green);
//
// Renvoie la fiche telle que le serveur l'a enregistrée, ou null si la personne ferme sans
// enregistrer. Si le serveur répond « créneau déjà pris » (rendez-vous qui en chevauche un autre),
// la personne choisit : changer d'horaire, ou garder ce créneau malgré tout.

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/constants/app_colors.dart';
import '../agent/photo_preuve_screen.dart';
import 'fiche_api.dart';
import 'fiche_champs.dart';
import 'fiche_modeles.dart';
import 'fiche_style.dart';

class FicheSaisie {
  FicheSaisie._();

  static Future<FicheEtape?> ouvrir(
    BuildContext context,
    FicheEtape fiche, {
    Color couleur = AppColors.primary,
  }) {
    return showModalBottomSheet<FicheEtape>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _FicheSaisieFeuille(fiche: fiche, couleur: couleur),
    );
  }
}

class _FicheSaisieFeuille extends StatefulWidget {
  final FicheEtape fiche;
  final Color couleur;

  const _FicheSaisieFeuille({required this.fiche, required this.couleur});

  @override
  State<_FicheSaisieFeuille> createState() => _FicheSaisieFeuilleEtat();
}

class _FicheSaisieFeuilleEtat extends State<_FicheSaisieFeuille> {
  late final FicheFormulaireControleur _ctl;
  late FicheEtape _fiche;
  bool _envoi = false;
  String? _erreur;

  @override
  void initState() {
    super.initState();
    _fiche = widget.fiche;
    _ctl = FicheFormulaireControleur(_fiche);
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Color get _teinte =>
      FicheStyle.couleur(_fiche.couleur, parDefaut: widget.couleur);

  Future<void> _enregistrer({bool forcer = false}) async {
    if (_envoi) return;
    final id = _fiche.commandeId;
    if (id == null) {
      setState(() => _erreur = 'Commande introuvable. Fermez et rouvrez la fiche.');
      return;
    }
    final local = _ctl.premiereErreur();
    if (local != null) {
      _ctl.montrerErreurs();
      setState(() => _erreur = local);
      return;
    }
    setState(() {
      _envoi = true;
      _erreur = null;
    });
    try {
      final enregistree =
          await FicheApi.enregistrer(id, _fiche.code, _ctl.valeurs, forcer: forcer);
      if (!mounted) return;
      Navigator.of(context).pop(enregistree);
    } on FicheApiException catch (e) {
      if (!mounted) return;
      setState(() => _envoi = false);
      if (e.conflit) {
        await _proposerDeForcer(e.message);
      } else {
        setState(() => _erreur = e.message);
      }
    }
  }

  Future<void> _proposerDeForcer(String message) async {
    final garder = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.event_busy, color: AppColors.amber),
            const SizedBox(width: 8),
            Expanded(
              child: Text('Créneau déjà occupé',
                  style: GoogleFonts.poppins(
                      fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
        content: Text(message,
            style: GoogleFonts.poppins(
                fontSize: 13, color: AppColors.textPrimary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Changer d\'horaire',
                style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.amber,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            child: Text('Garder ce créneau',
                style: GoogleFonts.poppins(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (garder == true && mounted) {
      await _enregistrer(forcer: true);
    }
  }

  Future<void> _ajouterPhoto() async {
    final id = _fiche.commandeId;
    final type = _fiche.preuve;
    if (id == null || type == null) return;
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => PhotoPreuveScreen(
          commandeId: id,
          typePreuve: type,
          titre: _fiche.titre,
        ),
      ),
    );
    if (ok == true && mounted) {
      setState(() => _fiche = _fiche.avecPhoto(true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final teinte = _teinte;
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
              _entete(teinte),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FicheFormulaire(
                        fiche: _fiche,
                        controleur: _ctl,
                        couleur: teinte,
                      ),
                      if (_fiche.preuve != null) _blocPhoto(teinte),
                      if (_erreur != null) _bandeauErreur(_erreur!),
                    ],
                  ),
                ),
              ),
              _pied(teinte),
            ],
          ),
        ),
      ),
    );
  }

  Widget _entete(Color teinte) {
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
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: teinte.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(FicheStyle.icone(_fiche.icone),
                    size: 20, color: teinte),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(_fiche.titre,
                    style: GoogleFonts.poppins(
                        fontSize: 16, fontWeight: FontWeight.w700)),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: _envoi ? null : () => Navigator.of(context).pop(),
              ),
            ],
          ),
          if (_fiche.description != null)
            Padding(
              padding: const EdgeInsets.only(top: 6, right: 12),
              child: Text(_fiche.description!,
                  style: GoogleFonts.poppins(
                      fontSize: 12, color: AppColors.textSecond)),
            ),
          if (_fiche.bloquante)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Obligatoire pour passer à l\'étape suivante',
                  style: GoogleFonts.poppins(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: teinte)),
            ),
        ],
      ),
    );
  }

  Widget _blocPhoto(Color teinte) {
    final fournie = _fiche.preuveFournie;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Icon(
            fournie ? Icons.check_circle : Icons.photo_camera_outlined,
            color: fournie ? AppColors.green : teinte,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fournie
                      ? 'Photo ajoutée'
                      : (_fiche.preuveObligatoire
                          ? 'Photo obligatoire'
                          : 'Photo (facultative)'),
                  style: GoogleFonts.poppins(
                      fontSize: 12, fontWeight: FontWeight.w600),
                ),
                if (!fournie && _fiche.preuveObligatoire)
                  Text('Elle est demandée pour valider cette étape.',
                      style: GoogleFonts.poppins(
                          fontSize: 11, color: AppColors.textSecond)),
              ],
            ),
          ),
          TextButton(
            onPressed: _envoi ? null : _ajouterPhoto,
            child: Text(fournie ? 'Ajouter une autre' : 'Ajouter',
                style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: teinte)),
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

  Widget _pied(Color teinte) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          onPressed: _envoi ? null : () => _enregistrer(),
          style: ElevatedButton.styleFrom(
            backgroundColor: teinte,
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
              : Text(_fiche.remplie ? 'Enregistrer les modifications' : 'Enregistrer',
                  style: GoogleFonts.poppins(
                      fontSize: 14, fontWeight: FontWeight.w700)),
        ),
      ),
    );
  }
}