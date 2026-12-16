// ═══════════════════════════════════════════════════════════════════
// Partage de la position de l'agent (application ouverte)
// ═══════════════════════════════════════════════════════════════════
//
// Tant que l'application est ouverte et que l'agent est « en service », sa position est
// relevée toutes les quelques secondes, gardée ici (pour la carte) et envoyée au serveur
// (pour que le prestataire et le client puissent suivre l'approche).
//
// Limite assumée : pas de suivi quand l'application est fermée ou en arrière-plan.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/services/geo_service.dart';
import 'mission_agent_api.dart';

class SuiviPositionAgent {
  SuiviPositionAgent._();

  static final SuiviPositionAgent instance = SuiviPositionAgent._();

  /// Dernière position relevée (null tant qu'aucune n'est connue).
  final ValueNotifier<PositionGps?> position = ValueNotifier<PositionGps?>(null);

  /// Heure du dernier envoi réussi au serveur.
  final ValueNotifier<DateTime?> dernierEnvoi = ValueNotifier<DateTime?>(null);

  /// Message à montrer si la localisation ne fonctionne pas (null = tout va bien).
  final ValueNotifier<String?> probleme = ValueNotifier<String?>(null);

  /// Période entre deux relevés.
  static const Duration periode = Duration(seconds: 12);

  Timer? _minuteur;
  int? _agentId;
  bool _enCours = false;

  bool get actif => _minuteur != null;

  /// Démarre le suivi pour cet agent (sans effet s'il tourne déjà pour lui).
  Future<void> demarrer(int agentId) async {
    if (_minuteur != null && _agentId == agentId) return;
    arreter();
    _agentId = agentId;
    _minuteur = Timer.periodic(periode, (_) => releverEtEnvoyer());
    await releverEtEnvoyer();
  }

  void arreter() {
    _minuteur?.cancel();
    _minuteur = null;
    _agentId = null;
  }

  /// Relève la position maintenant et l'envoie ; renvoie la position ou null.
  Future<PositionGps?> releverEtEnvoyer() async {
    if (_enCours) return position.value;
    _enCours = true;
    try {
      final p = await GeoService.positionActuelle();
      position.value = p;
      probleme.value = null;
      final id = _agentId;
      if (id != null) {
        try {
          await MissionAgentApi.envoyerPosition(id, p.latitude, p.longitude);
          dernierEnvoi.value = DateTime.now();
        } on MissionApiException {
          // Réseau ou serveur indisponible : on réessaie au prochain relevé.
        }
      }
      return p;
    } on GeoException catch (e) {
      probleme.value = e.message;
      return null;
    } catch (_) {
      probleme.value = "Impossible d'obtenir votre position";
      return null;
    } finally {
      _enCours = false;
    }
  }
}