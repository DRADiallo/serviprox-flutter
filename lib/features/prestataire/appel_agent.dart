// ═══════════════════════════════════════════════════════════════
// Bouton « Appeler » d'un agent (liste « Agents » de la commande)
// ═══════════════════════════════════════════════════════════════
//
// Quand un agent tarde à répondre à une mission, le prestataire peut l'appeler depuis la liste
// « Agents » de la commande. Le bouton ouvre l'application Téléphone avec le numéro de l'agent :
// il réutilise MissionActions.appeler, déjà utilisé côté agent. Rien n'est composé sans que
// le prestataire valide l'appel. Pas de numéro connu → pas de bouton.

import 'package:flutter/material.dart' hide Text;
import 'package:memoireserviprox/core/i18n/texte.dart';
import 'package:memoireserviprox/core/constants/app_colors.dart';
import 'package:memoireserviprox/features/agent/mission/mission_actions.dart';

class AppelAgent {
  AppelAgent._();

  /// Vrai si le texte contient au moins un chiffre (un numéro exploitable).
  static bool numeroUtilisable(String? telephone) =>
      telephone != null && RegExp(r'[0-9]').hasMatch(telephone);
}

/// Petite pastille verte avec un combiné, à placer dans la ligne d'un agent.
class BoutonAppelAgent extends StatelessWidget {
  const BoutonAppelAgent({super.key, required this.telephone, this.nom = ''});

  final String? telephone;

  /// Le nom, seulement pour l'info-bulle (« Appeler Moussa Diop »).
  final String nom;

  @override
  Widget build(BuildContext context) {
    if (!AppelAgent.numeroUtilisable(telephone)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Tooltip(
        message: nom.isEmpty ? 'Appeler' : 'Appeler $nom',
        child: Material(
          color: AppColors.greenLight,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => MissionActions.appeler(context, telephone),
            child: const Padding(
              padding: EdgeInsets.all(8),
              child: Icon(Icons.call, size: 18, color: AppColors.green),
            ),
          ),
        ),
      ),
    );
  }
}