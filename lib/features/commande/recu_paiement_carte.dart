// lib/features/commande/recu_paiement_carte.dart
//
// RECU DE PAIEMENT - cote prestataire
// ------------------------------------
// La meme carte que celle que voit le client sur sa commande cloturee :
//   Mode, Montant paye, Reference (paiement en ligne), Date, Confirmation.
//
// Quand s'affiche-t-elle ?
//   - des que le paiement est EFFECTUE, meme avant la cloture (par exemple quand le client
//     a deja paye et que l'agent est encore en train de livrer) ;
//   - et bien sur une fois la commande cloturee.
//   Tant que le paiement n'est pas effectue (en attente, echec, remboursement), elle reste cachee.
//
// D'ou viennent les informations ?
//   - de la commande deja chargee par l'ecran (operateurPaiement, transactionId, montantPaye,
//     datePaiement), exactement comme chez le client ;
//   - pour savoir si le paiement est bien EFFECTUE, la carte lit GET /api/paiement/commande/{id}
//     (le prestataire y a deja acces), et SEULEMENT quand la commande porte deja un paiement.
//
// Ce fichier est autonome : il ne depend d'aucun autre ecran. Rien a changer cote serveur.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:memoireserviprox/core/constants/api_constants.dart';
import 'package:memoireserviprox/core/constants/app_colors.dart';
import 'package:memoireserviprox/core/services/auth_storage.dart';
import 'package:memoireserviprox/core/services/commande_notifier.dart';

// ------------------------------------------------------------------
// Lecture du statut du paiement sur le serveur
// ------------------------------------------------------------------
class _PaiementApi {
  _PaiementApi._();

  static const Duration _delai = Duration(seconds: 15);

  /// - true : le paiement est EFFECTUE ;
  /// - false : pas (ou plus) effectue : en attente, echoue, rembourse, introuvable ;
  /// - null : le serveur n'a pas pu repondre (reseau, erreur 5xx) : on garde ce qu'on savait.
  static Future<bool?> estEffectue(int commandeId) async {
    try {
      final token = await AuthStorage.getToken();
      final reponse = await http
          .get(
            Uri.parse('${ApiConstants.baseUrl}/paiement/commande/$commandeId'),
            headers: {
              'Accept': 'application/json',
              'Authorization': 'Bearer ${token ?? ''}',
            },
          )
          .timeout(_delai);

      if (reponse.statusCode == 200) {
        final corps = jsonDecode(utf8.decode(reponse.bodyBytes));
        if (corps is! Map) return false;
        return corps['statut']?.toString() == 'EFFECTUE';
      }
      if (reponse.statusCode == 400 ||
          reponse.statusCode == 401 ||
          reponse.statusCode == 403 ||
          reponse.statusCode == 404) {
        return false;
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}

// ------------------------------------------------------------------
// La carte
// ------------------------------------------------------------------
class RecuPaiementCarte extends StatefulWidget {
  const RecuPaiementCarte({
    super.key,
    required this.commande,
    this.espaceApres = 0,
    this.onChange,
  });

  /// La commande telle que l'ecran la connait.
  final Map<String, dynamic> commande;

  /// Espace laisse sous la carte, SEULEMENT quand elle s'affiche.
  final double espaceApres;

  /// Demande a l'ecran de relire la commande : une notification arrive alors que la commande
  /// ne porte pas encore de paiement (le client vient peut-etre de payer).
  final VoidCallback? onChange;

  @override
  State<RecuPaiementCarte> createState() => _RecuPaiementCarteState();
}

class _RecuPaiementCarteState extends State<RecuPaiementCarte> {
  static const Map<String, String> _libellesMode = {
    'ESPECES': 'Espèces',
    'WAVE': 'Wave',
    'ORANGE_MONEY': 'Orange Money',
    'YAS': 'Yas',
  };

  /// Tant que la commande est dans l'un de ces etats, aucun paiement n'est possible.
  static const Set<String> _statutsSansPaiement = {'CREE', 'CONFIRMEE', 'ANNULEE'};

  bool _effectue = false;
  String _signature = '';
  bool _enLecture = false;
  bool _relireApres = false;

  Map<String, dynamic> get _cmd => widget.commande;

  int? get _id {
    final v = _cmd['id'];
    return v is num ? v.toInt() : int.tryParse(v?.toString() ?? '');
  }

  /// La commande porte deja un paiement (quel que soit son statut).
  bool get _paiementConnu => _cmd['operateurPaiement'] != null;

  /// Commande cloturee et payee : le recu s'affiche tout de suite, sans appel reseau.
  bool get _clotureePayee =>
      _cmd['statut']?.toString() == 'CLOTUREE' && _paiementConnu;

  bool get _affiche => _clotureePayee || (_paiementConnu && _effectue);

  /// Ce qui, dans la commande, decide de relire le statut du paiement.
  String _signatureDe(Map<String, dynamic> c) =>
      '${c['id']}|${c['statut']}|${c['operateurPaiement']}|${c['transactionId']}'
      '|${c['montantPaye']}|${c['datePaiement']}';

  @override
  void initState() {
    super.initState();
    _signature = _signatureDe(_cmd);
    commandeRefreshTrigger.addListener(_surNotification);
    unawaited(_charger());
  }

  @override
  void didUpdateWidget(covariant RecuPaiementCarte ancien) {
    super.didUpdateWidget(ancien);
    final nouvelle = _signatureDe(_cmd);
    if (nouvelle != _signature) {
      _signature = nouvelle;
      unawaited(_charger());
    }
  }

  @override
  void dispose() {
    commandeRefreshTrigger.removeListener(_surNotification);
    super.dispose();
  }

  void _surNotification() {
    if (_affiche) return;
    if (_paiementConnu) {
      // un paiement existe mais n'est pas encore effectue : on relit son statut
      unawaited(_charger());
    } else if (!_statutsSansPaiement.contains(_cmd['statut']?.toString())) {
      // pas encore de paiement dans la commande : l'ecran la relit (le client vient peut-etre de payer)
      widget.onChange?.call();
    }
  }

  Future<void> _charger() async {
    if (!mounted) return;
    if (_enLecture) {
      // une lecture est deja en cours : on la rejouera juste apres, avec l'etat le plus recent
      _relireApres = true;
      return;
    }
    final id = _id;
    if (id == null || !_paiementConnu || _clotureePayee) return;

    _enLecture = true;
    final effectue = await _PaiementApi.estEffectue(id);
    _enLecture = false;
    if (!mounted) return;

    if (effectue != null && effectue != _effectue) {
      setState(() => _effectue = effectue);
    }
    if (_relireApres) {
      _relireApres = false;
      unawaited(_charger());
    }
  }

  // -- Petits outils (memes regles que chez le client) ------------

  String _libelleEtape(String s) => s
      .replaceAll('_', ' ')
      .toLowerCase()
      .split(' ')
      .map((w) => w.isNotEmpty ? '${w[0].toUpperCase()}${w.substring(1)}' : '')
      .join(' ');

  String _fmt(int n) {
    final s = n.abs().toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
      b.write(s[i]);
    }
    return '${n < 0 ? '-' : ''}${b.toString()}';
  }

  /// 2026-12-18T12:07:41.123 -> 18/12/2026 à 12:07 (vide si illisible)
  String _formatDate(dynamic brut) {
    final d = DateTime.tryParse(brut?.toString().trim() ?? '');
    if (d == null) return '';
    String deux(int n) => n.toString().padLeft(2, '0');
    return '${deux(d.day)}/${deux(d.month)}/${d.year} à ${deux(d.hour)}:${deux(d.minute)}';
  }

  Widget _ligne(String label, String valeur) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 110,
              child: Text(label,
                  style: GoogleFonts.poppins(
                      fontSize: 11, color: AppColors.textMuted)),
            ),
            Expanded(
              child: Text(valeur,
                  style: GoogleFonts.poppins(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary)),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (!_affiche) return const SizedBox.shrink();

    final mode = _cmd['operateurPaiement']?.toString() ?? '';
    final reference = _cmd['transactionId']?.toString() ?? '';
    final montantBrut = _cmd['montantPaye'] ?? _cmd['montantTotal'];
    final montant = montantBrut is num
        ? montantBrut.toInt()
        : (int.tryParse(montantBrut?.toString() ?? '') ?? 0);
    final date = _formatDate(_cmd['datePaiement']);
    final especes = mode == 'ESPECES';

    return Padding(
      padding: EdgeInsets.only(bottom: widget.espaceApres),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.receipt_long_rounded,
                  size: 16, color: AppColors.green),
              const SizedBox(width: 6),
              Text('Reçu de paiement',
                  style: GoogleFonts.poppins(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary)),
            ]),
            const Divider(height: 16),
            _ligne('Mode', _libellesMode[mode] ?? _libelleEtape(mode)),
            _ligne('Montant payé', '${_fmt(montant)} FCFA'),
            if (!especes && reference.isNotEmpty) _ligne('Référence', reference),
            if (date.isNotEmpty) _ligne('Date', date),
            _ligne('Confirmation',
                especes ? 'Par le prestataire' : "Par l'opérateur"),
          ],
        ),
      ),
    );
  }
}