// lib/features/prestataire/filtres_commandes.dart
//
// Boutons de filtre de "Mes commandes" (prestataire), comme chez le client :
//   - "Toutes" + UN bouton par etat present dans la liste ;
//   - un bouton disparait quand il n'y a plus aucune commande dans cet etat ;
//   - le clic est immediat : l'ecran appelle setState tout de suite.
//
// Couche 1 : etats universels, dans un ordre fixe.
// Couche 2 : un etat que le systeme ne connait pas recoit un bouton dont le texte est forme
//            automatiquement (aucun nom de service n'est ecrit ici).

import 'package:flutter/material.dart' hide Text;
import 'package:memoireserviprox/core/i18n/texte.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:memoireserviprox/core/constants/app_colors.dart';

/// Un bouton de filtre : [cle] sert a filtrer, [libelle] est le texte affiche.
class FiltreCommande {
  final String cle;
  final String libelle;

  const FiltreCommande(this.cle, this.libelle);
}

/// Regles pures (sans widget) : quels boutons, quelles commandes sous chaque bouton.
class FiltresCommandes {
  FiltresCommandes._();

  /// Etats universels (Couche 1), dans l'ordre d'affichage.
  static const List<String> _ordre = [
    'CREE',
    'CONFIRMEE',
    'EN_COURS',
    'ATTENTE_PAIEMENT',
    'CLOTUREE',
    'ANNULEE',
    'LITIGE',
  ];

  /// Pour chaque etat universel : le texte du bouton, qui est aussi la cle du filtre.
  static const Map<String, String> _libelles = {
    'CREE': 'Créées',
    'CONFIRMEE': 'Confirmées',
    'EN_COURS': 'En cours',
    'ATTENTE_PAIEMENT': 'Paiement',
    'CLOTUREE': 'Clôturées',
    'ANNULEE': 'Annulées',
    'LITIGE': 'Litiges',
  };

  static String _statut(Map<String, dynamic> commande) =>
      commande['statut']?.toString() ?? '';

  /// Les boutons a afficher : "Toutes" puis un bouton par etat present dans [commandes].
  static List<FiltreCommande> disponibles(List<Map<String, dynamic>> commandes) {
    final presents = <String>{};
    for (final c in commandes) {
      final s = _statut(c);
      if (s.isNotEmpty) presents.add(s);
    }
    final filtres = <FiltreCommande>[const FiltreCommande('Toutes', 'Toutes')];
    for (final s in _ordre) {
      if (presents.contains(s)) {
        final texte = _libelles[s] ?? s;
        filtres.add(FiltreCommande(texte, texte));
      }
    }
    // Couche 2 : etat inconnu du systeme -> bouton dont le texte est forme automatiquement.
    for (final s in presents) {
      if (!_ordre.contains(s)) {
        filtres.add(FiltreCommande(s, _formater(s)));
      }
    }
    return filtres;
  }

  /// Vrai si une commande de ce [statut] doit apparaitre sous le filtre [cle].
  static bool correspond(String cle, String statut) {
    if (cle == 'Toutes') return true;
    // Le compteur du haut "En attente" regroupe Creees et Confirmees.
    if (cle == 'En attente') return statut == 'CREE' || statut == 'CONFIRMEE';
    // Etats universels : la cle est le texte du bouton.
    for (final e in _libelles.entries) {
      if (e.value == cle) return statut == e.key;
    }
    // Couche 2 : la cle est le statut lui-meme.
    return statut == cle;
  }

  /// Les commandes a afficher sous le filtre [cle].
  static List<Map<String, dynamic>> filtrer(
      List<Map<String, dynamic>> commandes, String cle) {
    if (cle == 'Toutes') return commandes;
    return commandes.where((c) => correspond(cle, _statut(c))).toList();
  }

  /// Un filtre qui n'a plus aucune commande n'a plus de bouton : on revient a "Toutes".
  static String valide(String cle, List<Map<String, dynamic>> commandes) {
    if (cle == 'Toutes') return cle;
    return commandes.any((c) => correspond(cle, _statut(c))) ? cle : 'Toutes';
  }

  /// "EN_DEPOSE_ATELIER" -> "En Depose Atelier".
  static String _formater(String s) {
    return s
        .replaceAll('_', ' ')
        .split(' ')
        .map((m) => m.isEmpty ? '' : m[0].toUpperCase() + m.substring(1).toLowerCase())
        .join(' ');
  }
}

/// La rangee de boutons ronds (meme aspect que chez le client).
class BarreFiltresCommandes extends StatelessWidget {
  final List<FiltreCommande> filtres;
  final String actif;
  final ValueChanged<String> onChoisir;

  const BarreFiltresCommandes({
    super.key,
    required this.filtres,
    required this.actif,
    required this.onChoisir,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      height: 46,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        itemCount: filtres.length,
        itemBuilder: (_, i) {
          final f = filtres[i];
          final sel = f.cle == actif;
          return GestureDetector(
            onTap: () => onChoisir(f.cle),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: BoxDecoration(
                color: sel ? AppColors.green : AppColors.background,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: sel ? AppColors.green : AppColors.border),
              ),
              child: Text(
                f.libelle,
                style: GoogleFonts.poppins(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: sel ? Colors.white : AppColors.textSecond,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}