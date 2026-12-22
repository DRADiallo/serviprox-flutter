// lib/features/client/profil_client_screen.dart
//
// MENU CLIENT : " Mon profil "
//
// Routes du serveur :
//   GET /api/client/{id}   lire mon profil
//   PUT /api/client/{id}   modifier mon profil (prenom, nom, telephone, adresse)
//
// L'adresse e-mail ne se modifie pas ici (elle sert a se connecter). Le serveur ignore un champ vide ;
// l'ecran, lui, refuse deja un prenom, un nom ou un telephone vide.
//
// Apres un enregistrement reussi, le prenom, le nom et l'adresse gardes sur le telephone sont mis a jour :
// l'en-tete du menu et le " Bonjour ... " de l'accueil montrent le nouveau nom.
//
// COUCHE 1 : un client est un client, quel que soit le service qu'il utilise. Aucun if(typeService).

import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:memoireserviprox/features/client/menu_client_outils.dart';
import 'package:memoireserviprox/core/i18n/texte.dart';

import '../../core/constants/api_constants.dart';
import '../../core/constants/app_colors.dart';
import '../../core/services/auth_storage.dart';

/// Regles de saisie du profil (fonctions pures, sans ecran).
class ValidationProfilClient {
  ValidationProfilClient._();

  static String? obligatoire(String? valeur) {
    if ((valeur ?? '').trim().isEmpty) {
      return 'Obligatoire';
    }
    return null;
  }

  /// Entre 8 et 15 chiffres ; espaces, points, tirets et " + " sont acceptes ("+221 77 123 45 67").
  static String? telephone(String? valeur) {
    final texte = (valeur ?? '').trim();
    if (texte.isEmpty) {
      return 'Obligatoire';
    }
    if (RegExp(r'[^0-9+\s.\-]').hasMatch(texte)) {
      return 'Chiffres uniquement';
    }
    final chiffres = texte.replaceAll(RegExp(r'[^0-9]'), '');
    if (chiffres.length < 8) {
      return 'Numéro trop court';
    }
    if (chiffres.length > 15) {
      return 'Numéro trop long';
    }
    return null;
  }
}

class ProfilClientScreen extends StatefulWidget {
  const ProfilClientScreen({super.key});

  @override
  State<ProfilClientScreen> createState() => _ProfilClientScreenState();
}

class _ProfilClientScreenState extends State<ProfilClientScreen> {
  final _formKey = GlobalKey<FormState>();
  final _prenomCtrl = TextEditingController();
  final _nomCtrl = TextEditingController();
  final _telCtrl = TextEditingController();
  final _adresseCtrl = TextEditingController();

  bool _chargement = true;
  bool _enregistrement = false;
  String? _erreur;

  String _email = '';
  String _statut = '';

  // Valeurs lues sur le serveur : servent a savoir si quelque chose a change.
  String _prenom0 = '';
  String _nom0 = '';
  String _tel0 = '';
  String _adresse0 = '';

  @override
  void initState() {
    super.initState();
    _charger();
  }

  @override
  void dispose() {
    _prenomCtrl.dispose();
    _nomCtrl.dispose();
    _telCtrl.dispose();
    _adresseCtrl.dispose();
    super.dispose();
  }

  bool get _modifie =>
      _prenomCtrl.text.trim() != _prenom0 ||
      _nomCtrl.text.trim() != _nom0 ||
      _telCtrl.text.trim() != _tel0 ||
      _adresseCtrl.text.trim() != _adresse0;

  // -- Lecture du profil ----------------------------------------------
  Future<void> _charger() async {
    setState(() {
      _chargement = true;
      _erreur = null;
    });
    try {
      final session = await SessionMenuClient.lire();
      if (!mounted) {
        return;
      }
      if (session == null) {
        setState(() {
          _chargement = false;
          _erreur = 'Votre session a expiré. Reconnectez-vous.';
        });
        return;
      }
      final r = await http
          .get(
            Uri.parse('${ApiConstants.baseUrl}/client/${session.userId}'),
            headers: session.entetes,
          )
          .timeout(const Duration(seconds: 20));
      if (!mounted) {
        return;
      }
      if (r.statusCode == 200) {
        final brut = OutilsMenuClient.lireJson(r);
        if (brut is Map) {
          final m = Map<String, dynamic>.from(brut);
          _prenom0 = (m['prenom'] ?? '').toString().trim();
          _nom0 = (m['nom'] ?? '').toString().trim();
          _tel0 = (m['telephone'] ?? '').toString().trim();
          _adresse0 = (m['adresse'] ?? '').toString().trim();
          _prenomCtrl.text = _prenom0;
          _nomCtrl.text = _nom0;
          _telCtrl.text = _tel0;
          _adresseCtrl.text = _adresse0;
          setState(() {
            _email = (m['email'] ?? '').toString();
            _statut = (m['statut'] ?? '').toString().toUpperCase();
            _chargement = false;
          });
          return;
        }
      }
      setState(() {
        _chargement = false;
        _erreur = r.statusCode == 403
            ? 'Accès refusé à ce profil.'
            : 'Impossible de charger votre profil (code ${r.statusCode}).';
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _chargement = false;
        _erreur = 'Connexion impossible. Vérifiez votre réseau puis réessayez.';
      });
    }
  }

  // -- Enregistrement -------------------------------------------------
  Future<void> _enregistrer() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final prenom = _prenomCtrl.text.trim();
    final nom = _nomCtrl.text.trim();
    final telephone = _telCtrl.text.trim();
    final adresse = _adresseCtrl.text.trim();

    setState(() => _enregistrement = true);
    try {
      final session = await SessionMenuClient.lire();
      if (!mounted) {
        return;
      }
      if (session == null) {
        setState(() => _enregistrement = false);
        OutilsMenuClient.afficher(context, 'Votre session a expiré. Reconnectez-vous.',
            erreur: true);
        return;
      }
      final r = await http
          .put(
            Uri.parse('${ApiConstants.baseUrl}/client/${session.userId}'),
            headers: session.entetesJson,
            body: jsonEncode({
              'prenom': prenom,
              'nom': nom,
              'telephone': telephone,
              'adresse': adresse,
            }),
          )
          .timeout(const Duration(seconds: 20));
      if (!mounted) {
        return;
      }
      if (r.statusCode == 200) {
        // Garde le nouveau nom sur le telephone : en-tete du menu et accueil.
        final role = await AuthStorage.getRole();
        await AuthStorage.saveUserData(
          token: session.token,
          userId: session.userId,
          nom: nom,
          prenom: prenom,
          email: _email,
          role: role,
        );
        await AuthStorage.saveAdresse(adresse);
        if (!mounted) {
          return;
        }
        setState(() {
          _enregistrement = false;
          _prenom0 = prenom;
          _nom0 = nom;
          _tel0 = telephone;
          _adresse0 = adresse;
        });
        OutilsMenuClient.afficher(context, 'Profil mis à jour.');
      } else {
        setState(() => _enregistrement = false);
        OutilsMenuClient.afficher(
          context,
          OutilsMenuClient.messageErreur(r, 'Enregistrement impossible (code ${r.statusCode}).'),
          erreur: true,
        );
      }
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() => _enregistrement = false);
      OutilsMenuClient.afficher(context, 'Connexion impossible. Réessayez.', erreur: true);
    }
  }

  // -- Affichage ------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          'Mon profil',
          style: GoogleFonts.poppins(
              color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      body: _corps(),
    );
  }

  Widget _corps() {
    if (_chargement) {
      return const Center(child: CircularProgressIndicator(color: AppColors.primary));
    }
    if (_erreur != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 48, color: AppColors.textMuted),
              const SizedBox(height: 12),
              Text(
                _erreur!,
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(minimumSize: const Size(160, 44)),
                onPressed: _charger,
                icon: const Icon(Icons.refresh, size: 18),
                label: Text('Réessayer', style: GoogleFonts.poppins(fontSize: 13)),
              ),
            ],
          ),
        ),
      );
    }

    final actif = _statut == 'ACTIF' || _statut.isEmpty;
    final peutEnregistrer = _modifie && !_enregistrement;

    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // -- En-tete : initiales, nom, e-mail, etat du compte --
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 30,
                    backgroundColor: AppColors.primary,
                    child: Text(
                      OutilsMenuClient.initiales(_prenom0, _nom0),
                      style: GoogleFonts.poppins(
                          color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$_prenom0 $_nom0'.trim(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary),
                        ),
                        if (_email.isNotEmpty)
                          Text(
                            _email,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond),
                          ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(
                            color: actif ? AppColors.greenLight : AppColors.redLight,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            actif ? 'Compte actif' : 'Compte désactivé',
                            style: GoogleFonts.poppins(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: actif ? AppColors.green : AppColors.red,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            Text(
              'INFORMATIONS PERSONNELLES',
              style: GoogleFonts.poppins(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.6,
                  color: AppColors.textSecond),
            ),
            const SizedBox(height: 8),
            _champ(
              controleur: _prenomCtrl,
              libelle: 'Prénom',
              icone: Icons.person_outline,
              validateur: ValidationProfilClient.obligatoire,
              capitalisation: TextCapitalization.words,
            ),
            const SizedBox(height: 12),
            _champ(
              controleur: _nomCtrl,
              libelle: 'Nom',
              icone: Icons.badge_outlined,
              validateur: ValidationProfilClient.obligatoire,
              capitalisation: TextCapitalization.words,
            ),
            const SizedBox(height: 12),
            _champ(
              controleur: _telCtrl,
              libelle: 'Téléphone',
              icone: Icons.phone_outlined,
              validateur: ValidationProfilClient.telephone,
              clavier: TextInputType.phone,
            ),
            const SizedBox(height: 12),
            _champ(
              controleur: _adresseCtrl,
              libelle: 'Adresse principale',
              icone: Icons.location_on_outlined,
              aide: 'Utilisée pour vos collectes et livraisons',
              capitalisation: TextCapitalization.sentences,
              lignes: 2,
            ),
            const SizedBox(height: 12),

            // -- E-mail : lecture seule --
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  const Icon(Icons.email_outlined, size: 20, color: AppColors.textMuted),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('E-mail',
                            style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textMuted)),
                        Text(
                          _email.isEmpty ? '-' : _email,
                          style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.lock_outline, size: 16, color: AppColors.textMuted),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(
                'L\'e-mail sert à vous connecter : il ne peut pas être modifié ici.',
                style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textMuted),
              ),
            ),
            const SizedBox(height: 24),

            ElevatedButton(
              onPressed: peutEnregistrer ? _enregistrer : null,
              child: _enregistrement
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : Text(
                      'Enregistrer les modifications',
                      style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w500),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _champ({
    required TextEditingController controleur,
    required String libelle,
    required IconData icone,
    String? Function(String?)? validateur,
    TextInputType? clavier,
    TextCapitalization capitalisation = TextCapitalization.none,
    String? aide,
    int lignes = 1,
  }) {
    return TextFormField(
      controller: controleur,
      validator: validateur == null
          ? null
          : (valeur) {
              final erreur = validateur(valeur);
              return erreur == null ? null : tr(context, erreur);
            },
      keyboardType: clavier,
      textCapitalization: capitalisation,
      minLines: lignes,
      maxLines: lignes,
      enabled: !_enregistrement,
      onChanged: (_) => setState(() {}),
      style: GoogleFonts.poppins(fontSize: 14, color: AppColors.textPrimary),
      decoration: InputDecoration(
        labelText: tr(context, libelle),
        helperText: aide == null ? null : tr(context, aide),
        helperStyle: GoogleFonts.poppins(fontSize: 11, color: AppColors.textMuted),
        labelStyle: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
        prefixIcon: Icon(icone, size: 20, color: AppColors.textSecond),
      ),
    );
  }
}