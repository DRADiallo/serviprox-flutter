// lib/features/compte/changer_mot_de_passe_screen.dart
//
// MON COMPTE : " Modifier mon mot de passe ".
//
// Un seul ecran pour tous les roles (client, prestataire, agent) : il appelle
//   POST /api/compte/mot-de-passe   (ancien mot de passe + nouveau)
// Le serveur verifie l'ancien mot de passe et applique les regles de l'inscription
// (8 caracteres, 1 majuscule, 1 chiffre). Les memes regles sont verifiees ici avant l'envoi
// (ValidationCompte), pour montrer l'erreur sous le champ sans attendre le serveur.
//
// Le changement ne deconnecte pas les autres appareils : les jetons deja emis restent valables
// jusqu'a leur expiration.
//
// Aucune regle metier propre a un service : un compte est un compte (Couche 1).

import 'package:flutter/material.dart' hide Text;
import 'package:google_fonts/google_fonts.dart';
import 'package:memoireserviprox/core/i18n/texte.dart';
import 'package:memoireserviprox/features/client/menu_client_outils.dart';
import 'package:memoireserviprox/features/compte/service_compte.dart';
import 'package:memoireserviprox/features/compte/validation_compte.dart';

import '../../core/constants/app_colors.dart';

class ChangerMotDePasseScreen extends StatefulWidget {
  const ChangerMotDePasseScreen({super.key});

  @override
  State<ChangerMotDePasseScreen> createState() => _ChangerMotDePasseScreenState();
}

class _ChangerMotDePasseScreenState extends State<ChangerMotDePasseScreen> {
  final _formKey = GlobalKey<FormState>();
  final _actuelCtrl = TextEditingController();
  final _nouveauCtrl = TextEditingController();
  final _confirmationCtrl = TextEditingController();

  bool _voirActuel = false;
  bool _voirNouveau = false;
  bool _voirConfirmation = false;
  bool _envoi = false;

  @override
  void dispose() {
    _actuelCtrl.dispose();
    _nouveauCtrl.dispose();
    _confirmationCtrl.dispose();
    super.dispose();
  }

  // -- Regles de saisie ----------------------------------------------
  String? _validerActuel(String? valeur) {
    if ((valeur ?? '').isEmpty) {
      return tr(context, 'Obligatoire');
    }
    return null;
  }

  String? _validerNouveau(String? valeur) {
    final erreur = ValidationCompte.nouveauMotDePasse(valeur);
    if (erreur != null) {
      return tr(context, erreur);
    }
    if (valeur == _actuelCtrl.text) {
      return tr(context, "Le nouveau mot de passe doit être différent de l'ancien.");
    }
    return null;
  }

  String? _validerConfirmation(String? valeur) {
    if ((valeur ?? '').isEmpty) {
      return tr(context, 'Confirmation requise');
    }
    if (valeur != _nouveauCtrl.text) {
      return tr(context, 'Les mots de passe ne correspondent pas');
    }
    return null;
  }

  // -- Envoi ----------------------------------------------------------
  Future<void> _envoyer() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    setState(() => _envoi = true);
    final r = await ServiceCompte.changerMotDePasse(
      ancien: _actuelCtrl.text,
      nouveau: _nouveauCtrl.text,
    );
    if (!mounted) {
      return;
    }
    setState(() => _envoi = false);
    if (r.ok) {
      OutilsMenuClient.afficher(context, 'Mot de passe modifié.');
      Navigator.pop(context);
    } else {
      OutilsMenuClient.afficher(context, r.message, erreur: true);
    }
  }

  // -- Affichage ------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final nouveau = _nouveauCtrl.text;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          'Modifier mon mot de passe',
          style: GoogleFonts.poppins(
              color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      body: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Entrez votre mot de passe actuel, puis choisissez-en un nouveau.',
                style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
              ),
              const SizedBox(height: 20),
              _champ(
                controleur: _actuelCtrl,
                libelle: 'Mot de passe actuel',
                visible: _voirActuel,
                basculer: () => setState(() => _voirActuel = !_voirActuel),
                validateur: _validerActuel,
              ),
              const SizedBox(height: 16),
              _champ(
                controleur: _nouveauCtrl,
                libelle: 'Nouveau mot de passe',
                visible: _voirNouveau,
                basculer: () => setState(() => _voirNouveau = !_voirNouveau),
                validateur: _validerNouveau,
                surChangement: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              _regle('Au moins 8 caractères', ValidationCompte.aHuitCaracteres(nouveau)),
              _regle('Au moins 1 majuscule', ValidationCompte.aUneMajuscule(nouveau)),
              _regle('Au moins 1 chiffre', ValidationCompte.aUnChiffre(nouveau)),
              const SizedBox(height: 16),
              _champ(
                controleur: _confirmationCtrl,
                libelle: 'Confirmer le nouveau mot de passe',
                visible: _voirConfirmation,
                basculer: () => setState(() => _voirConfirmation = !_voirConfirmation),
                validateur: _validerConfirmation,
                action: TextInputAction.done,
                surValidation: _envoyer,
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: _envoi ? null : _envoyer,
                child: _envoi
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : Text(
                        'Modifier le mot de passe',
                        style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w500),
                      ),
              ),
              const SizedBox(height: 16),
              Text(
                'Vous restez connecté sur cet appareil.',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Un champ mot de passe avec son oeil (voir / cacher).
  Widget _champ({
    required TextEditingController controleur,
    required String libelle,
    required bool visible,
    required VoidCallback basculer,
    required String? Function(String?) validateur,
    TextInputAction action = TextInputAction.next,
    ValueChanged<String>? surChangement,
    VoidCallback? surValidation,
  }) {
    return TextFormField(
      controller: controleur,
      obscureText: !visible,
      enabled: !_envoi,
      textInputAction: action,
      validator: validateur,
      onChanged: surChangement,
      onFieldSubmitted: surValidation == null ? null : (_) => surValidation(),
      maxLength: 64,
      enableSuggestions: false,
      autocorrect: false,
      style: GoogleFonts.poppins(fontSize: 14, color: AppColors.textPrimary),
      decoration: InputDecoration(
        labelText: tr(context, libelle),
        labelStyle: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
        counterText: '',
        prefixIcon: const Icon(Icons.lock_outline, size: 20, color: AppColors.textSecond),
        suffixIcon: IconButton(
          icon: Icon(
            visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            size: 20,
            color: AppColors.textMuted,
          ),
          onPressed: basculer,
        ),
      ),
    );
  }

  // Une regle du mot de passe : coche verte quand elle est respectee.
  Widget _regle(String libelle, bool respectee) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Icon(
            respectee ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
            size: 16,
            color: respectee ? AppColors.green : AppColors.textMuted,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              libelle,
              style: GoogleFonts.poppins(
                fontSize: 12,
                color: respectee ? AppColors.green : AppColors.textSecond,
              ),
            ),
          ),
        ],
      ),
    );
  }
}