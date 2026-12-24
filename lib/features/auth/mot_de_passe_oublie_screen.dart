// lib/features/auth/mot_de_passe_oublie_screen.dart
//
// MOT DE PASSE OUBLIE : ecran ouvert depuis le lien " Mot de passe oublie ? " de la connexion.
// Pour tous les roles qui se connectent avec e-mail + mot de passe (client, prestataire).
//
// Deux etapes sur le meme ecran :
//   1. E-MAIL + TELEPHONE du compte    -> le serveur envoie un code a 6 chiffres par SMS
//                                         (en developpement : lisible dans le journal du serveur)
//   2. CODE + NOUVEAU MOT DE PASSE     -> le serveur enregistre le nouveau mot de passe
//
// Le serveur repond la meme chose que le compte existe ou non : l'ecran dit toujours
// " si ces informations correspondent a un compte, un code vient d'etre envoye ".
// Le code est valable 10 minutes, 5 essais, une seule utilisation. On peut en redemander un
// apres 60 secondes.
//
// A la fin, l'ecran se ferme et renvoie l'e-mail a l'ecran de connexion, qui le pre-remplit.
// Les regles du mot de passe sont celles de l'inscription (ValidationCompte, comme le serveur).
//
// Aucune regle metier propre a un service : un compte est un compte (Couche 1).

import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:memoireserviprox/core/i18n/texte.dart';
import 'package:memoireserviprox/features/auth/service_reinitialisation.dart';
import 'package:memoireserviprox/features/client/menu_client_outils.dart';
import 'package:memoireserviprox/features/compte/validation_compte.dart';

import '../../core/constants/app_colors.dart';

class MotDePasseOublieScreen extends StatefulWidget {
  /// E-mail et telephone deja tapes sur l'ecran de connexion : ils pre-remplissent les champs.
  final String emailInitial;
  final String telephoneInitial;

  const MotDePasseOublieScreen({
    super.key,
    this.emailInitial = '',
    this.telephoneInitial = '',
  });

  @override
  State<MotDePasseOublieScreen> createState() => _MotDePasseOublieScreenState();
}

class _MotDePasseOublieScreenState extends State<MotDePasseOublieScreen> {
  // Attente avant de pouvoir redemander un code (le serveur applique la meme).
  static const int _attenteSecondes = 60;

  final _formDemande = GlobalKey<FormState>();
  final _formReinit = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _telCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _nouveauCtrl = TextEditingController();
  final _confirmationCtrl = TextEditingController();

  // 1 = e-mail + telephone ; 2 = code + nouveau mot de passe
  int _etape = 1;
  bool _envoi = false;
  bool _voirNouveau = false;
  bool _voirConfirmation = false;

  // Secondes restantes avant de pouvoir redemander un code
  int _attente = 0;
  Timer? _minuteur;

  // Ce qui a ete envoye a l'etape 1 : repris tel quel a l'etape 2 et pour renvoyer le code.
  String _emailEnvoye = '';
  String _telephoneEnvoye = '';

  @override
  void initState() {
    super.initState();
    _emailCtrl.text = widget.emailInitial;
    _telCtrl.text = widget.telephoneInitial;
  }

  @override
  void dispose() {
    _minuteur?.cancel();
    _emailCtrl.dispose();
    _telCtrl.dispose();
    _codeCtrl.dispose();
    _nouveauCtrl.dispose();
    _confirmationCtrl.dispose();
    super.dispose();
  }

  // -- Regles de saisie ----------------------------------------------
  String? _validerEmail(String? valeur) {
    final texte = ValidationCompte.nettoyer(valeur);
    if (texte.isEmpty) {
      return tr(context, 'Email requis');
    }
    // Meme regle que le serveur : un seul @, ni au debut ni a la fin, pas d'espace.
    if (!RegExp(r'^[^@\s]+@[^@\s]+$').hasMatch(texte)) {
      return tr(context, 'Email invalide (ex: nom@email.com)');
    }
    return null;
  }

  String? _validerTelephone(String? valeur) {
    final erreur = ValidationCompte.telephone(valeur);
    return erreur == null ? null : tr(context, erreur);
  }

  String? _validerCode(String? valeur) {
    final texte = (valeur ?? '').trim();
    if (texte.isEmpty) {
      return tr(context, 'Obligatoire');
    }
    if (!RegExp(r'^[0-9]{6}$').hasMatch(texte)) {
      return tr(context, 'Saisissez les 6 chiffres du code.');
    }
    return null;
  }

  String? _validerNouveau(String? valeur) {
    final erreur = ValidationCompte.nouveauMotDePasse(valeur);
    return erreur == null ? null : tr(context, erreur);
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

  // -- Attente avant un nouvel envoi ----------------------------------
  void _demarrerAttente() {
    _minuteur?.cancel();
    setState(() => _attente = _attenteSecondes);
    _minuteur = Timer.periodic(const Duration(seconds: 1), (minuteur) {
      if (!mounted) {
        minuteur.cancel();
        return;
      }
      if (_attente <= 1) {
        minuteur.cancel();
        setState(() => _attente = 0);
        return;
      }
      setState(() => _attente -= 1);
    });
  }

  // -- Etape 1 : demander le code -------------------------------------
  // [renvoi] : on est deja a l'etape 2, on redemande avec les memes e-mail et telephone.
  Future<void> _demander({bool renvoi = false}) async {
    FocusScope.of(context).unfocus();
    if (!renvoi && !(_formDemande.currentState?.validate() ?? false)) {
      return;
    }
    final email = renvoi ? _emailEnvoye : ValidationCompte.nettoyer(_emailCtrl.text);
    final telephone = renvoi ? _telephoneEnvoye : _telCtrl.text.trim();

    setState(() => _envoi = true);
    final r = await ServiceReinitialisation.demanderCode(email: email, telephone: telephone);
    if (!mounted) {
      return;
    }
    setState(() => _envoi = false);
    if (!r.ok) {
      OutilsMenuClient.afficher(context, r.message, erreur: true);
      return;
    }
    _emailEnvoye = email;
    _telephoneEnvoye = telephone;
    _codeCtrl.clear();
    setState(() => _etape = 2);
    _demarrerAttente();
    if (renvoi) {
      OutilsMenuClient.afficher(context, "Un nouveau code vient d'être demandé.");
    }
  }

  // -- Etape 2 : code + nouveau mot de passe --------------------------
  Future<void> _reinitialiser() async {
    FocusScope.of(context).unfocus();
    if (!(_formReinit.currentState?.validate() ?? false)) {
      return;
    }
    setState(() => _envoi = true);
    final r = await ServiceReinitialisation.reinitialiser(
      email: _emailEnvoye,
      telephone: _telephoneEnvoye,
      code: _codeCtrl.text.trim(),
      nouveauMotDePasse: _nouveauCtrl.text,
    );
    if (!mounted) {
      return;
    }
    setState(() => _envoi = false);
    if (r.ok) {
      OutilsMenuClient.afficher(
          context, 'Mot de passe modifié. Connectez-vous avec votre nouveau mot de passe.');
      // L'ecran de connexion recoit l'e-mail et le pre-remplit.
      Navigator.pop(context, _emailEnvoye);
    } else {
      OutilsMenuClient.afficher(context, r.message, erreur: true);
    }
  }

  void _modifierCoordonnees() {
    _minuteur?.cancel();
    setState(() {
      _etape = 1;
      _attente = 0;
      _nouveauCtrl.clear();
      _confirmationCtrl.clear();
    });
  }

  // -- Affichage ------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    // A l'etape 2, " retour " revient a l'etape 1 (sans quitter l'ecran).
    return PopScope(
      canPop: _etape == 1,
      onPopInvokedWithResult: (retire, resultat) {
        if (!retire) {
          _modifierCoordonnees();
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: Text(
            'Mot de passe oublié ?',
            style: GoogleFonts.poppins(
                color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
            child: _etape == 1 ? _vueDemande() : _vueReinitialisation(),
          ),
        ),
      ),
    );
  }

  // Etape 1
  Widget _vueDemande() {
    return Form(
      key: _formDemande,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _entete(
            Icons.lock_reset_rounded,
            'Mot de passe oublié ?',
            "Entrez l'adresse e-mail et le numéro de téléphone de votre compte. "
                'Nous vous envoyons un code à 6 chiffres par SMS.',
          ),
          const SizedBox(height: 24),
          TextFormField(
            controller: _emailCtrl,
            enabled: !_envoi,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: const [AutofillHints.email],
            validator: _validerEmail,
            style: GoogleFonts.poppins(fontSize: 14, color: AppColors.textPrimary),
            decoration: InputDecoration(
              labelText: tr(context, 'Adresse email'),
              labelStyle: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
              hintText: 'nom@email.com',
              prefixIcon: const Icon(Icons.email_outlined, size: 20, color: AppColors.textSecond),
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _telCtrl,
            enabled: !_envoi,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.done,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+\s.\-]'))],
            autofillHints: const [AutofillHints.telephoneNumber],
            validator: _validerTelephone,
            onFieldSubmitted: (_) => _demander(),
            maxLength: 20,
            style: GoogleFonts.poppins(fontSize: 14, color: AppColors.textPrimary),
            decoration: InputDecoration(
              labelText: tr(context, 'Téléphone'),
              labelStyle: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
              hintText: '+221 77 000 00 00',
              counterText: '',
              prefixIcon: const Icon(Icons.phone_outlined, size: 20, color: AppColors.textSecond),
            ),
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: _envoi ? null : () => _demander(),
            child: _envoi ? _roue() : _libelleBouton('Envoyer le code'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _envoi ? null : () => Navigator.pop(context),
            child: Text(
              'Retour à la connexion',
              style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
            ),
          ),
        ],
      ),
    );
  }

  // Etape 2
  Widget _vueReinitialisation() {
    final nouveau = _nouveauCtrl.text;
    return Form(
      key: _formReinit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _entete(
            Icons.sms_outlined,
            'Saisissez le code reçu',
            "Si ces informations correspondent à un compte, un code vient d'être envoyé par SMS.",
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.phone_outlined, size: 16, color: AppColors.textSecond),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  _telephoneEnvoye,
                  textDirection: TextDirection.ltr,
                  style: GoogleFonts.poppins(
                      fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          TextFormField(
            controller: _codeCtrl,
            enabled: !_envoi,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            textAlign: TextAlign.center,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            autofillHints: const [AutofillHints.oneTimeCode],
            validator: _validerCode,
            maxLength: 6,
            style: GoogleFonts.poppins(
                fontSize: 22,
                fontWeight: FontWeight.w600,
                letterSpacing: 8,
                color: AppColors.textPrimary),
            decoration: InputDecoration(
              labelText: tr(context, 'Code à 6 chiffres'),
              labelStyle: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
              counterText: '',
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Le code est valable 10 minutes, avec 5 essais au maximum.',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textMuted),
          ),
          const SizedBox(height: 20),
          _champMotDePasse(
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
          _champMotDePasse(
            controleur: _confirmationCtrl,
            libelle: 'Confirmer le nouveau mot de passe',
            visible: _voirConfirmation,
            basculer: () => setState(() => _voirConfirmation = !_voirConfirmation),
            validateur: _validerConfirmation,
            action: TextInputAction.done,
            surValidation: _reinitialiser,
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: _envoi ? null : _reinitialiser,
            child: _envoi ? _roue() : _libelleBouton('Réinitialiser le mot de passe'),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  "Vous n'avez rien reçu ?",
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond),
                ),
              ),
              TextButton(
                onPressed: (_envoi || _attente > 0) ? null : () => _demander(renvoi: true),
                child: Text(
                  'Renvoyer le code',
                  style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
              if (_attente > 0)
                Text(
                  '$_attente s',
                  textDirection: TextDirection.ltr,
                  style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textMuted),
                ),
            ],
          ),
          TextButton(
            onPressed: _envoi ? null : _modifierCoordonnees,
            child: Text(
              "Modifier l'e-mail ou le téléphone",
              style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
            ),
          ),
        ],
      ),
    );
  }

  // -- Petits morceaux d'ecran ----------------------------------------

  // Une pastille avec son icone, un titre et un texte d'explication.
  Widget _entete(IconData icone, String titre, String explication) {
    return Column(
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: const BoxDecoration(color: AppColors.primaryLight, shape: BoxShape.circle),
          child: Icon(icone, size: 30, color: AppColors.primary),
        ),
        const SizedBox(height: 14),
        Text(
          titre,
          textAlign: TextAlign.center,
          style: GoogleFonts.poppins(
              fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
        ),
        const SizedBox(height: 6),
        Text(
          explication,
          textAlign: TextAlign.center,
          style: GoogleFonts.poppins(fontSize: 13, height: 1.5, color: AppColors.textSecond),
        ),
      ],
    );
  }

  Widget _libelleBouton(String libelle) {
    return Text(
      libelle,
      style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w500),
    );
  }

  Widget _roue() {
    return const SizedBox(
      width: 20,
      height: 20,
      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
    );
  }

  // Un champ mot de passe avec son oeil (voir / cacher).
  Widget _champMotDePasse({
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