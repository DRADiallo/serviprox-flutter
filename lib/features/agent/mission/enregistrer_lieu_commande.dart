// ═══════════════════════════════════════════════════════════════════
// Après la création d'une commande : dire à l'agent OÙ aller
// ═══════════════════════════════════════════════════════════════════
//
// L'écran « Nouvelle commande » envoie déjà l'adresse écrite (et, avec la carte, la
// position de l'épingle), mais le serveur ne les enregistrait pas sur la commande.
// Cette fonction les enregistre juste après la création, dans la table des lieux de
// commande (Couche 1), d'où l'agent les relira pour son itinéraire.
//
// Elle ne lève JAMAIS d'erreur : la commande est déjà créée, un échec ici ne doit pas
// l'empêcher d'aboutir. Au pire, l'agent verra l'adresse du compte du client, ou
// cherchera le lieu sur la carte.

import 'dart:convert';

import 'package:memoireserviprox/features/agent/mission/mission_agent_api.dart';


/// [reponseCommande] : le corps de la réponse du serveur à la création (JSON de la commande).
Future<void> enregistrerLieuApresCreation({
  required String reponseCommande,
  String? adresse,
  double? latitude,
  double? longitude,
  String? repere,
}) async {
  try {
    final json = jsonDecode(reponseCommande);
    if (json is! Map) return;
    final brut = json['id'];
    final commandeId = brut is num ? brut.toInt() : int.tryParse('$brut');
    if (commandeId == null) return;

    final texte = adresse?.trim();
    final aAdresse = texte != null && texte.isNotEmpty;
    final aPosition = latitude != null && longitude != null;
    if (!aAdresse && !aPosition) return;

    await MissionAgentApi.enregistrerLieu(
      commandeId,
      adresse: aAdresse ? texte : null,
      latitude: aPosition ? latitude : null,
      longitude: aPosition ? longitude : null,
      repere: repere,
    );
  } catch (_) {
    // Volontairement silencieux (voir l'en-tête du fichier).
  }
}