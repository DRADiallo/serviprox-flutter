// ═══════════════════════════════════════════════════════════════════
// Les missions de l'agent connecté : une seule liste, partagée par tous les onglets
// ═══════════════════════════════════════════════════════════════════
//
// Charge au démarrage, puis se rafraîchit :
//   • toutes les 20 secondes (silencieusement, sans clignotement) ;
//   • dès qu'une notification push de commande arrive (commandeRefreshTrigger).
// Les écrans écoutent ce contrôleur ; ils ne parlent jamais au serveur pour la liste.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/services/commande_notifier.dart';
import 'mission_agent_api.dart';
import 'mission_modeles.dart';

class MissionsController extends ChangeNotifier {
  final int agentId;

  MissionsController(this.agentId);

  List<MissionAgent> _missions = const [];
  bool _chargement = false;
  bool _premierChargementFait = false;
  String? _erreur;
  DateTime? _derniereMiseAJour;
  Timer? _minuteur;
  bool _arrete = false;

  /// Période du rafraîchissement automatique.
  static const Duration periode = Duration(seconds: 20);

  List<MissionAgent> get missions => _missions;
  bool get chargement => _chargement;
  bool get premierChargementFait => _premierChargementFait;
  String? get erreur => _erreur;
  DateTime? get derniereMiseAJour => _derniereMiseAJour;

  // ── Vues sur la liste ──

  List<MissionAgent> get aAccepter =>
      _missions.where((m) => m.enAttente).toList();

  /// Missions acceptées ou commencées : celles qu'il faut faire maintenant,
  /// la mission déjà en cours d'abord, puis l'ordre de passage, puis la plus ancienne.
  List<MissionAgent> get actives {
    final liste = _missions.where((m) => m.active).toList();
    liste.sort((a, b) {
      if (a.enCours != b.enCours) return a.enCours ? -1 : 1;
      final oa = a.ordrePassage ?? 1 << 30;
      final ob = b.ordrePassage ?? 1 << 30;
      if (oa != ob) return oa.compareTo(ob);
      final da = a.dateAffectation;
      final db = b.dateAffectation;
      if (da != null && db != null) return da.compareTo(db);
      return a.affectationId.compareTo(b.affectationId);
    });
    return liste;
  }

  List<MissionAgent> get terminees =>
      _missions.where((m) => m.terminee || m.refusee).toList();

  /// La mission à faire en premier (null s'il n'y en a pas).
  MissionAgent? get prochaine {
    final a = actives;
    return a.isEmpty ? null : a.first;
  }

  /// Missions terminées aujourd'hui (selon la date de fin).
  int get termineesAujourdhui {
    final maintenant = DateTime.now();
    return _missions.where((m) {
      final fin = m.finMission;
      return m.terminee &&
          fin != null &&
          fin.year == maintenant.year &&
          fin.month == maintenant.month &&
          fin.day == maintenant.day;
    }).length;
  }

  MissionAgent? parId(int affectationId) {
    for (final m in _missions) {
      if (m.affectationId == affectationId) return m;
    }
    return null;
  }

  // ── Cycle de vie ──

  void demarrer() {
    _arrete = false;
    commandeRefreshTrigger.addListener(_surNotification);
    _minuteur?.cancel();
    _minuteur = Timer.periodic(periode, (_) => charger(silencieux: true));
    charger();
  }

  void _surNotification() => charger(silencieux: true);

  Future<void> charger({bool silencieux = false}) async {
    if (_chargement || _arrete) return;
    _chargement = true;
    if (!silencieux) {
      _erreur = null;
      notifyListeners();
    }
    try {
      final liste = await MissionAgentApi.missionsDeLAgent(agentId);
      if (_arrete) return;
      _missions = liste;
      _erreur = null;
      _derniereMiseAJour = DateTime.now();
    } on MissionApiException catch (e) {
      // Un échec silencieux ne remplace pas une liste déjà affichée.
      if (!silencieux || !_premierChargementFait) _erreur = e.message;
    } catch (_) {
      if (!silencieux || !_premierChargementFait) {
        _erreur = 'Impossible de charger les missions.';
      }
    } finally {
      _chargement = false;
      _premierChargementFait = true;
      if (!_arrete) notifyListeners();
    }
  }

  /// Remplace une mission par sa version à jour (après une action de l'agent).
  void remplacer(MissionAgent mise) {
    final copie = List<MissionAgent>.of(_missions);
    final i = copie.indexWhere((m) => m.affectationId == mise.affectationId);
    if (i >= 0) {
      copie[i] = mise;
    } else {
      copie.insert(0, mise);
    }
    _missions = copie;
    notifyListeners();
  }

  @override
  void dispose() {
    _arrete = true;
    _minuteur?.cancel();
    commandeRefreshTrigger.removeListener(_surNotification);
    super.dispose();
  }
}