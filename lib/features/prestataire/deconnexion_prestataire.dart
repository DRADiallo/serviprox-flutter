// lib/features/prestataire/deconnexion_prestataire.dart
//
// DECONNEXION DU PRESTATAIRE : confirmation, puis retour direct a la page de connexion.
//
// Avant : le menu du prestataire deconnectait tout de suite (une touche par erreur suffisait) et renvoyait vers
// la route '/', c'est-a-dire l'ecran de demarrage. Maintenant, comme pour le client et l'agent :
//   1. une fenetre " Se deconnecter ? " (Annuler / Me deconnecter) ;
//   2. si le prestataire confirme : la session est effacee (AuthStorage.logout) ;
//   3. l'application ouvre LoginScreen (e-mail, mot de passe, telephone) et vide la pile des ecrans :
//      le bouton " retour " du telephone ne ramene pas dans l'espace du prestataire.
//
// Utilisation (un seul appel, valable depuis le menu ET depuis les Parametres) :
//   onTap: () => confirmerDeconnexionPrestataire(context),
//
// Les textes passent par le Text de texte.dart : ils s'affichent en francais, anglais ou arabe selon la langue choisie.
// Aucune regle metier ici et aucun if(typeService) : c'est de la gestion de session.

import 'package:flutter/material.dart' hide Text;
import 'package:google_fonts/google_fonts.dart';
import 'package:memoireserviprox/core/constants/app_colors.dart';
import 'package:memoireserviprox/core/i18n/texte.dart';
import 'package:memoireserviprox/core/services/auth_storage.dart';
import 'package:memoireserviprox/features/auth/login_screen.dart';

Future<void> confirmerDeconnexionPrestataire(BuildContext context) async {
  final confirme = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        'Se déconnecter ?',
        style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
      ),
      content: Text(
        'Vous devrez saisir à nouveau votre e-mail, votre mot de passe et '
        'votre numéro de téléphone pour retrouver votre espace prestataire.',
        style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogCtx, false),
          child: Text(
            'Annuler',
            style: GoogleFonts.poppins(color: AppColors.textSecond),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialogCtx, true),
          child: Text(
            'Me déconnecter',
            style: GoogleFonts.poppins(
              color: AppColors.red,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );

  // Fenetre fermee sans choisir (toucher a cote) ou " Annuler " : on ne fait rien.
  if (confirme != true) return;

  await AuthStorage.logout();

  // Toujours verifier apres un await : l'ecran existe-t-il encore ?
  if (!context.mounted) return;

  Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const LoginScreen()),
    (route) => false,
  );
}