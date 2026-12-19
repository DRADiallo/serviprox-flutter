// ═══════════════════════════════════════════════════════════════
// Clôture par le prestataire : « Clôturer la commande », après la confirmation du client
// ═══════════════════════════════════════════════════════════════
//
// Quand le client a choisi la livraison à domicile, la commande se termine en deux temps :
//   1. le client vérifie sa commande et confirme qu'il l'a bien reçue (« Tout est conforme ») ;
//   2. le prestataire, dont le paiement est reçu, clôture la commande avec le bouton de ce fichier.
// Tant que le client n'a pas confirmé, ou tant que le paiement n'est pas reçu, le bouton n'apparaît pas.
//
// C'est le SERVEUR qui décide (la règle est la même pour tous les services qui proposent la livraison) :
//   GET /api/livraison-client/commande/{id}         → { …, peutCloturer }
//   PUT /api/livraison-client/commande/{id}/cloture → clôture la commande et prévient le client
//                                                     (403 : pas votre commande ; 400 {"error": "…"} : refusée)
// Cette carte n'apparaît que quand le serveur dit « peutCloturer: true » : réparation, soins, commande
// pas encore payée, réception pas encore confirmée, commande déjà clôturée… l'écran reste exactement
// comme avant.
//
// Pièces de ce fichier :
//   EtatCloture          ce que le serveur a répondu
//   ClotureApi           les deux appels (ne lèvent jamais d'exception)
//   ClotureCommandeCarte la carte du PRESTATAIRE : bouton + confirmation

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:memoireserviprox/core/constants/api_constants.dart';
import 'package:memoireserviprox/core/constants/app_colors.dart';
import 'package:memoireserviprox/core/services/auth_storage.dart';
import 'package:memoireserviprox/core/services/commande_notifier.dart';

// ─────────────────────────────────────────────────────────────
// Ce que le serveur dit de la clôture
// ─────────────────────────────────────────────────────────────
class EtatCloture {
  const EtatCloture({required this.peutCloturer});

  /// Le prestataire peut clôturer maintenant : le client a confirmé la réception et le paiement est reçu.
  final bool peutCloturer;

  static const EtatCloture non = EtatCloture(peutCloturer: false);

  bool differeDe(EtatCloture autre) => peutCloturer != autre.peutCloturer;
}

// ─────────────────────────────────────────────────────────────
// Les appels serveur
// ─────────────────────────────────────────────────────────────
class ClotureApi {
  ClotureApi._();

  static const Duration _delai = Duration(seconds: 15);

  static String _base(int commandeId) =>
      '${ApiConstants.baseUrl}/livraison-client/commande/$commandeId';

  static Future<Map<String, String>> _entetes() async {
    final token = await AuthStorage.getToken();
    return {
      'Accept': 'application/json',
      'Authorization': 'Bearer ${token ?? ''}',
    };
  }

  static dynamic _json(http.Response reponse) {
    try {
      return jsonDecode(utf8.decode(reponse.bodyBytes));
    } catch (_) {
      return null;
    }
  }

  /// L'état envoyé par le serveur.
  /// • null : le serveur n'a pas pu répondre (réseau, erreur 5xx) → on garde ce qu'on savait ;
  /// • EtatCloture.non : pas de clôture possible (ou serveur plus ancien : la carte reste cachée).
  static Future<EtatCloture?> lire(int commandeId) async {
    try {
      final reponse = await http
          .get(Uri.parse(_base(commandeId)), headers: await _entetes())
          .timeout(_delai);
      if (reponse.statusCode == 200) {
        final corps = _json(reponse);
        if (corps is! Map) return EtatCloture.non;
        return EtatCloture(peutCloturer: corps['peutCloturer'] == true);
      }
      if (reponse.statusCode == 401 ||
          reponse.statusCode == 403 ||
          reponse.statusCode == 404) {
        return EtatCloture.non;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Le prestataire clôture la commande. Renvoie null si c'est fait, sinon la phrase à montrer.
  static Future<String?> cloturer(int commandeId) async {
    try {
      final reponse = await http
          .put(Uri.parse('${_base(commandeId)}/cloture'), headers: await _entetes())
          .timeout(_delai);
      if (reponse.statusCode == 200) return null;
      return _erreurDe(reponse);
    } catch (_) {
      return 'Connexion impossible. Réessayez dans un instant.';
    }
  }

  /// Le message du serveur ({"error": "…"}) ou, à défaut, un texte simple.
  static String _erreurDe(http.Response reponse) {
    final corps = _json(reponse);
    if (corps is Map) {
      final e = (corps['error'] ?? corps['message'])?.toString().trim();
      if (e != null && e.isNotEmpty) return e;
    }
    if (reponse.statusCode == 401 || reponse.statusCode == 403) {
      return 'Action non autorisée. Reconnectez-vous puis réessayez.';
    }
    return 'Erreur ${reponse.statusCode}';
  }
}

void _snack(BuildContext context, String texte, {bool erreur = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(texte, style: GoogleFonts.poppins(color: Colors.white)),
    backgroundColor: erreur ? AppColors.red : AppColors.green,
    behavior: SnackBarBehavior.floating,
  ));
}

// ─────────────────────────────────────────────────────────────
// PRESTATAIRE : le bouton « Clôturer la commande »
// ─────────────────────────────────────────────────────────────
class ClotureCommandeCarte extends StatefulWidget {
  const ClotureCommandeCarte({
    super.key,
    required this.commandeId,
    this.espaceApres = 0,
    this.onChange,
  });

  final int commandeId;

  /// Espace laissé sous la carte, SEULEMENT quand elle s'affiche.
  final double espaceApres;

  /// Demande à l'écran de relire la commande (elle vient d'être clôturée).
  final VoidCallback? onChange;

  @override
  State<ClotureCommandeCarte> createState() => _ClotureCommandeCarteState();
}

class _ClotureCommandeCarteState extends State<ClotureCommandeCarte> {
  EtatCloture? _etat;
  Timer? _minuteur;
  bool _enLecture = false;
  bool _envoi = false;

  @override
  void initState() {
    super.initState();
    commandeRefreshTrigger.addListener(_surNotification);
    _minuteur = Timer.periodic(const Duration(seconds: 20), (_) => unawaited(_charger()));
    unawaited(_charger());
  }

  @override
  void dispose() {
    _minuteur?.cancel();
    commandeRefreshTrigger.removeListener(_surNotification);
    super.dispose();
  }

  void _surNotification() => unawaited(_charger());

  Future<void> _charger() async {
    if (!mounted || _enLecture) return;
    _enLecture = true;
    final recu = await ClotureApi.lire(widget.commandeId);
    _enLecture = false;
    if (!mounted) return;
    final nouveau = recu ?? _etat ?? EtatCloture.non;
    final avant = _etat;
    if (avant == null || nouveau.differeDe(avant)) {
      setState(() => _etat = nouveau);
    }
  }

  Future<void> _confirmer() async {
    final etat = _etat;
    if (etat == null || !etat.peutCloturer || _envoi) return;
    final oui = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Clôturer la commande ?',
            style: GoogleFonts.poppins(fontWeight: FontWeight.w700, fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                'Le client a confirmé avoir bien reçu sa commande et votre paiement est reçu. '
                'La commande sera clôturée et le client en sera informé.',
                style: GoogleFonts.poppins(
                    fontSize: 12, height: 1.4, color: AppColors.textPrimary)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Retour', style: GoogleFonts.poppins(color: AppColors.textMuted)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.green,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: Text('✓ Clôturer',
                style: GoogleFonts.poppins(fontWeight: FontWeight.w700, color: Colors.white)),
          ),
        ],
      ),
    );
    if (oui != true || !mounted) return;

    setState(() => _envoi = true);
    final erreur = await ClotureApi.cloturer(widget.commandeId);
    if (!mounted) return;
    setState(() => _envoi = false);
    if (erreur != null) {
      _snack(context, erreur, erreur: true);
      unawaited(_charger());
      return;
    }
    _snack(context, 'Commande clôturée. Le client est prévenu.');
    widget.onChange?.call();
    unawaited(_charger());
  }

  @override
  Widget build(BuildContext context) {
    final etat = _etat;
    if (etat == null || !etat.peutCloturer) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: EdgeInsets.only(bottom: widget.espaceApres),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.greenLight,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.green, width: 0.8),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.task_alt_rounded, color: AppColors.green, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Clôturer la commande',
                    style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary)),
              ),
            ]),
            const SizedBox(height: 8),
            Text(
                'Le client a confirmé avoir bien reçu et vérifié sa commande, et votre paiement '
                'est reçu : vous pouvez clôturer la commande.',
                style: GoogleFonts.poppins(
                    fontSize: 12, color: AppColors.textPrimary, height: 1.4)),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _envoi ? null : _confirmer,
                icon: _envoi
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.check_circle_outline, color: Colors.white),
                label: Text('Clôturer la commande',
                    style: GoogleFonts.poppins(
                        fontWeight: FontWeight.w700, color: Colors.white, fontSize: 14)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.green,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}