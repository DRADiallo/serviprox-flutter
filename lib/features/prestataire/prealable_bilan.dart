// ═══════════════════════════════════════════════════════════════
// Une mission à terminer AVANT le bilan (ex. la collecte à domicile)
// ═══════════════════════════════════════════════════════════════
//
// C'est le SERVEUR qui décide, en lisant la configuration du service (missionsAgent) :
//   GET /api/mission-agent/commande/{id}/prealable
//   → { requis, code, libelle, statut, nomAgent, bloque, message,
//       telephoneAgent, depuisMinutes, delaiMinutes, reassignable }
// L'application ne connaît aucun service : elle affiche la phrase du serveur et grise le bilan
// tant que « bloque » est vrai. Même règle pour le pressing, la réparation ou un service futur.
//
// Agent qui ne répond pas : tant que la mission est « En attente », la carte indique depuis combien
// de temps l'agent a été prévenu et propose de l'appeler. Passé le délai fixé par le serveur
// (« reassignable »), le prestataire peut confier la mission à un autre agent disponible
// (même bouton « Assigner » de la liste des agents) : le serveur retire alors la mission au premier.
//
// Pièces de ce fichier :
//   PrealableBilan            ce que le serveur a répondu
//   PrealableBilanApi         l'appel (ne lève jamais d'exception)
//   PrealableBilanControleur  garde l'état, le rafraîchit toutes les 15 s tant que le bilan attend
//   PrealableBilanBloc        la carte d'état + le bouton du bilan (grisé ou habituel)

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:memoireserviprox/core/constants/api_constants.dart';
import 'package:memoireserviprox/core/constants/app_colors.dart';
import 'package:memoireserviprox/core/services/auth_storage.dart';
import 'package:memoireserviprox/features/agent/mission/mission_actions.dart';

// ─────────────────────────────────────────────────────────────
// Le modèle
// ─────────────────────────────────────────────────────────────
class PrealableBilan {
  final bool requis;
  final String? code;
  final String? libelle;

  /// AUCUNE | EN_ATTENTE | CONFIRMEE | EN_COURS | TERMINEE | REFUSEE
  final String statut;
  final String? nomAgent;
  final bool bloque;
  final String? message;

  /// Téléphone de l'agent à qui la mission est confiée (pour l'appeler) ; null si inconnu.
  final String? telephoneAgent;

  /// Tant que l'agent n'a pas répondu : minutes écoulées depuis l'envoi de la mission…
  final int? depuisMinutes;

  /// …attente (en minutes) fixée par le serveur avant de pouvoir changer d'agent…
  final int? delaiMinutes;

  /// …et vrai quand cette attente est écoulée : le prestataire peut confier la mission à un autre agent.
  final bool reassignable;

  const PrealableBilan({
    this.requis = false,
    this.code,
    this.libelle,
    this.statut = 'AUCUNE',
    this.nomAgent,
    this.bloque = false,
    this.message,
    this.telephoneAgent,
    this.depuisMinutes,
    this.delaiMinutes,
    this.reassignable = false,
  });

  /// Rien n'est exigé : le bilan est libre.
  static const PrealableBilan libre = PrealableBilan();

  static PrealableBilan depuisJson(dynamic json) {
    if (json is! Map) return libre;
    String? texte(dynamic v) {
      final s = v?.toString().trim();
      return (s == null || s.isEmpty) ? null : s;
    }

    int? entier(dynamic v) {
      if (v is num) return v.toInt();
      if (v is String) return int.tryParse(v.trim());
      return null;
    }

    return PrealableBilan(
      requis: json['requis'] == true,
      code: texte(json['code']),
      libelle: texte(json['libelle']),
      statut: (texte(json['statut']) ?? 'AUCUNE').toUpperCase(),
      nomAgent: texte(json['nomAgent']),
      bloque: json['bloque'] == true,
      message: texte(json['message']),
      telephoneAgent: texte(json['telephoneAgent']),
      depuisMinutes: entier(json['depuisMinutes']),
      delaiMinutes: entier(json['delaiMinutes']),
      reassignable: json['reassignable'] == true,
    );
  }

  bool get terminee => statut == 'TERMINEE';
  bool get enAttente => statut == 'EN_ATTENTE';
  String get _agent => nomAgent ?? "l'agent";

  /// Le prénom pour le bouton « Appeler Moussa » (« l'agent » si on ne connaît pas le nom).
  String get prenomAgent {
    final n = nomAgent?.trim() ?? '';
    return n.isEmpty ? "l'agent" : n.split(RegExp(r'\s+')).first;
  }

  /// Vrai si on a un numéro pour appeler l'agent.
  bool get peutAppeler {
    final t = telephoneAgent;
    return t != null && RegExp(r'[0-9]').hasMatch(t);
  }

  /// 7 → « 7 min » · 65 → « 1 h 05 » · 120 → « 2 h » · 1440 → « 1 jour »
  static String duree(int minutes) {
    if (minutes < 60) return '$minutes min';
    if (minutes < 1440) {
      final reste = minutes % 60;
      final heures = minutes ~/ 60;
      return reste == 0 ? '$heures h' : '$heures h ${reste.toString().padLeft(2, '0')}';
    }
    final jours = minutes ~/ 1440;
    return jours == 1 ? '1 jour' : '$jours jours';
  }

  /// « Sans réponse depuis 7 min » tant que l'agent n'a pas répondu (null sinon).
  String? get depuisTexte {
    final m = depuisMinutes;
    if (!enAttente || m == null) return null;
    if (m < 1) return "Mission envoyée à l'instant";
    return 'Sans réponse depuis ${duree(m)}';
  }

  /// Ce que le prestataire peut faire pendant que l'agent ne répond pas (null si l'agent a répondu).
  String? get conseilAttente {
    if (!enAttente) return null;
    if (reassignable) {
      final type = libelle == null ? '' : ", puis choisissez le type « $libelle »";
      return "Vous pouvez l'appeler, ou confier la mission à un autre agent disponible : "
          "touchez « Assigner » sur l'un d'eux dans la liste « Agents » ci-dessus$type.";
    }
    final delai = delaiMinutes;
    final depuis = depuisMinutes;
    if (delai != null && depuis != null && delai > depuis) {
      return 'Vous pourrez la confier à un autre agent dans ${delai - depuis} min. '
          'En attendant, vous pouvez l\'appeler.';
    }
    return "En attendant sa réponse, vous pouvez l'appeler.";
  }

  /// Court état affiché dans la pastille de la carte.
  String get etiquette {
    switch (statut) {
      case 'EN_ATTENTE':
        return 'En attente';
      case 'CONFIRMEE':
        return 'Acceptée';
      case 'EN_COURS':
        return 'En cours';
      case 'TERMINEE':
        return 'Terminée';
      case 'REFUSEE':
        return 'Refusée';
      default:
        return 'Pas d\'agent';
    }
  }

  /// Texte du bouton grisé tant que le bilan ne peut pas être établi.
  String get libelleBouton {
    switch (statut) {
      case 'EN_ATTENTE':
        return 'En attente de la réponse de $_agent';
      case 'CONFIRMEE':
        return 'Mission acceptée · $_agent';
      case 'EN_COURS':
        return 'Mission en cours · $_agent';
      case 'REFUSEE':
        return 'Mission refusée · choisissez un autre agent';
      default:
        return "Confiez d'abord la mission à un agent";
    }
  }

  /// Vrai quand il reste à choisir un agent (aucun, ou le précédent a refusé).
  bool get agentAChoisir => statut == 'AUCUNE' || statut == 'REFUSEE';
}

// ─────────────────────────────────────────────────────────────
// L'appel serveur
// ─────────────────────────────────────────────────────────────
class PrealableBilanApi {
  PrealableBilanApi._();

  static const Duration _delai = Duration(seconds: 15);

  /// L'état envoyé par le serveur.
  /// • null : le serveur n'a pas pu répondre (réseau, erreur 5xx) → on garde ce qu'on savait ;
  /// • PrealableBilan.libre : pas de règle pour cette commande (ou serveur plus ancien).
  /// Le serveur reste de toute façon le gardien : il refuse (409) un bilan trop tôt.
  static Future<PrealableBilan?> lire(int commandeId) async {
    try {
      final token = await AuthStorage.getToken();
      final reponse = await http.get(
        Uri.parse('${ApiConstants.baseUrl}/mission-agent/commande/$commandeId/prealable'),
        headers: {
          'Accept': 'application/json',
          'Authorization': 'Bearer ${token ?? ''}',
        },
      ).timeout(_delai);
      if (reponse.statusCode == 200) {
        return PrealableBilan.depuisJson(jsonDecode(utf8.decode(reponse.bodyBytes)));
      }
      if (reponse.statusCode == 401 ||
          reponse.statusCode == 403 ||
          reponse.statusCode == 404) {
        return PrealableBilan.libre;
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}

// ─────────────────────────────────────────────────────────────
// Le contrôleur : garde l'état et le rafraîchit
// ─────────────────────────────────────────────────────────────
class PrealableBilanControleur extends ChangeNotifier {
  PrealableBilanControleur(this.commandeId) {
    unawaited(charger());
  }

  final int commandeId;
  PrealableBilan etat = PrealableBilan.libre;
  bool enChargement = false;

  bool _ferme = false;
  bool _relire = false;
  Timer? _minuteur;

  /// Relit l'état sur le serveur. Une demande reçue pendant une lecture en provoque une seconde juste après.
  Future<void> charger() async {
    if (_ferme) return;
    if (enChargement) {
      _relire = true;
      return;
    }
    enChargement = true;
    notifyListeners();
    final recu = await PrealableBilanApi.lire(commandeId);
    enChargement = false;
    if (_ferme) return;
    if (recu != null) etat = recu;
    notifyListeners();
    if (_relire) {
      _relire = false;
      unawaited(charger());
      return;
    }
    _planifier();
  }

  /// Lecture fraîche juste avant le bilan : null si on peut y aller, sinon la phrase à montrer.
  Future<String?> obstacle() async {
    final recu = await PrealableBilanApi.lire(commandeId);
    if (_ferme) return null;
    if (recu != null) {
      etat = recu;
      notifyListeners();
      _planifier();
    }
    if (recu != null && recu.bloque) {
      return recu.message ?? "Le bilan n'est pas encore possible.";
    }
    return null;
  }

  // Tant que le bilan attend, on revient lire l'état : l'agent avance sur son propre téléphone.
  void _planifier() {
    _minuteur?.cancel();
    if (_ferme || !etat.bloque) return;
    _minuteur = Timer(const Duration(seconds: 15), () {
      unawaited(charger());
    });
  }

  @override
  void dispose() {
    _ferme = true;
    _minuteur?.cancel();
    super.dispose();
  }
}

// ─────────────────────────────────────────────────────────────
// L'affichage : carte d'état + bouton du bilan
// ─────────────────────────────────────────────────────────────
class PrealableBilanBloc extends StatelessWidget {
  const PrealableBilanBloc({
    super.key,
    required this.controleur,
    required this.statutCree,
    this.boutonHabituel,
  });

  final PrealableBilanControleur controleur;

  /// Vrai quand la commande attend son bilan (statut CREE) : sinon rien ne change à l'écran.
  final bool statutCree;

  /// Le bouton que l'écran affichait déjà (null s'il n'y a rien à faire).
  final Widget? boutonHabituel;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controleur,
      builder: (context, _) {
        final etat = controleur.etat;
        if (!statutCree || !etat.requis) {
          return boutonHabituel ?? const SizedBox.shrink();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _CarteMission(controleur: controleur),
            const SizedBox(height: 12),
            if (etat.bloque)
              _BoutonGrise(texte: etat.libelleBouton)
            else if (boutonHabituel != null)
              boutonHabituel!,
          ],
        );
      },
    );
  }
}

class _CarteMission extends StatelessWidget {
  const _CarteMission({required this.controleur});

  final PrealableBilanControleur controleur;

  Color _couleur(String statut) {
    switch (statut) {
      case 'TERMINEE':
        return AppColors.green;
      case 'CONFIRMEE':
      case 'EN_COURS':
        return AppColors.primary;
      case 'REFUSEE':
        return AppColors.red;
      default:
        return AppColors.amber;
    }
  }

  Color _fond(String statut) {
    switch (statut) {
      case 'TERMINEE':
        return AppColors.greenLight;
      case 'CONFIRMEE':
      case 'EN_COURS':
        return AppColors.primaryLight;
      case 'REFUSEE':
        return AppColors.redLight;
      default:
        return AppColors.amberLight;
    }
  }

  IconData _icone(String statut) {
    switch (statut) {
      case 'TERMINEE':
        return Icons.check_circle_outline;
      case 'CONFIRMEE':
      case 'EN_COURS':
        return Icons.directions_run;
      case 'REFUSEE':
        return Icons.person_off_outlined;
      case 'EN_ATTENTE':
        return Icons.hourglass_top_rounded;
      default:
        return Icons.person_add_alt_1_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = controleur.etat;
    final couleur = _couleur(e.statut);
    final depuis = e.depuisTexte;
    final conseil = e.conseilAttente;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _fond(e.statut),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: couleur, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_icone(e.statut), color: couleur, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  e.libelle ?? 'Mission avant le bilan',
                  style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: couleur, width: 0.8),
                ),
                child: Text(e.etiquette,
                    style: GoogleFonts.poppins(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: couleur)),
              ),
            ],
          ),
          if (e.message != null) ...[
            const SizedBox(height: 8),
            Text(e.message!,
                style: GoogleFonts.poppins(
                    fontSize: 12, color: AppColors.textPrimary, height: 1.4)),
          ],
          // L'agent n'a pas encore répondu : depuis quand, que faire, et un bouton pour l'appeler.
          if (depuis != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(Icons.schedule, size: 14, color: couleur),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(depuis,
                      style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: couleur)),
                ),
              ],
            ),
          ],
          if (conseil != null) ...[
            const SizedBox(height: 6),
            Text(conseil,
                style: GoogleFonts.poppins(
                    fontSize: 11, color: AppColors.textSecond, height: 1.4)),
          ],
          if (e.enAttente && e.peutAppeler) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => MissionActions.appeler(context, e.telephoneAgent),
              icon: const Icon(Icons.call, size: 18),
              label: Text('Appeler ${e.prenomAgent}',
                  style: GoogleFonts.poppins(
                      fontSize: 12, fontWeight: FontWeight.w600)),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.green,
                side: const BorderSide(color: AppColors.green),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
          if (e.agentAChoisir) ...[
            const SizedBox(height: 6),
            Text(
              "Choisissez un agent dans la liste « Agents » ci-dessus, puis le type "
              "« ${e.libelle ?? 'de mission'} » dans la fenêtre qui s'ouvre.",
              style: GoogleFonts.poppins(
                  fontSize: 11, color: AppColors.textSecond, height: 1.4),
            ),
          ],
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: controleur.enChargement ? null : controleur.charger,
              icon: controleur.enChargement
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.refresh, size: 16),
              label: Text('Actualiser',
                  style: GoogleFonts.poppins(fontSize: 12)),
            ),
          ),
        ],
      ),
    );
  }
}

class _BoutonGrise extends StatelessWidget {
  const _BoutonGrise({required this.texte});

  final String texte;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFEDEDED),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.lock_outline, size: 18, color: AppColors.textSecond),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              texte,
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecond),
            ),
          ),
        ],
      ),
    );
  }
}