// lib/features/commande/frais_mission.dart
//
// FRAIS DE COLLECTE ET DE LIVRAISON — zéro if(typeService).
//
//  • Le frais de COLLECTE se saisit dans le bilan lui-même (bilan_constat_dialog.dart, à côté des quantités) :
//    il s'ajoute au montant que le client accepte.
//  • Le frais de LIVRAISON se fixe quand le prestataire demande le paiement (« Terminer — demander le paiement ») :
//      – FraisLivraisonDialog (prestataire) : un petit écran avec un champ « Frais de livraison à domicile » ;
//        il n'apparaît que si le serveur dit que la livraison à domicile existe pour cette commande
//        (LivraisonClient.possible) : rien pour la réparation, les soins ou un dépôt à l'atelier ;
//      – le client voit ce frais avec sa question (« Oui, livrez-moi (+500 FCFA) ») et choisit selon son budget :
//        oui = le frais s'ajoute au total ; non = il vient récupérer sa commande et paie seulement le bilan.
//  • FraisMissionRecap (client) : les lignes de frais du détail de sa commande.
//
// RÈGLE (la même que celle du serveur, FraisCommande) :
//   total = prestations + frais de collecte + frais de livraison SI le client choisit la livraison.
// Le montant à payer reste TOUJOURS le montantTotal du serveur : rien n'est recalculé ici.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:memoireserviprox/core/constants/api_constants.dart';
import 'package:memoireserviprox/core/constants/app_colors.dart';
import 'package:memoireserviprox/core/services/auth_storage.dart';
import 'package:memoireserviprox/features/commande/constat_quantite.dart';
import 'package:memoireserviprox/features/commande/livraison_client.dart';

double _nombre(dynamic v) {
  if (v is num) return v.toDouble();
  final texte = '${v ?? ''}'.replaceAll(' ', '').replaceAll(',', '.');
  return double.tryParse(texte) ?? 0.0;
}

/// Une ligne « libellé ……… montant » (même allure pour l'écran de saisie et pour le détail du client).
Widget _ligneMontant(
  String libelle,
  String valeur, {
  bool fort = false,
  bool discret = false,
}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      children: [
        Expanded(
          child: Text(
            libelle,
            style: GoogleFonts.poppins(
              fontSize: fort ? 13 : 12,
              fontWeight: fort ? FontWeight.w700 : FontWeight.w400,
              color: fort ? AppColors.textPrimary : AppColors.textSecond,
              fontStyle: discret ? FontStyle.italic : FontStyle.normal,
            ),
          ),
        ),
        Text(
          valeur,
          style: GoogleFonts.poppins(
            fontSize: fort ? 14 : 12,
            fontWeight: fort ? FontWeight.w800 : FontWeight.w600,
            color: fort
                ? AppColors.green
                : (discret ? AppColors.textSecond : AppColors.textPrimary),
          ),
        ),
      ],
    ),
  );
}

// ─────────────────────────────────────────────────────────────
// L'appel serveur : le prestataire fixe le frais de livraison
// ─────────────────────────────────────────────────────────────

class FraisLivraisonApi {
  FraisLivraisonApi._();

  static const Duration _delai = Duration(seconds: 15);

  /// PUT /api/livraison-client/commande/{id}/frais?montant=…  (0 = livraison gratuite).
  /// Ne lance jamais d'exception : ok = false et la phrase du serveur (ou « Connexion impossible »).
  static Future<ReponseLivraison> fixer(int commandeId, double montant) async {
    try {
      final token = await AuthStorage.getToken();
      final uri = Uri.parse(
          '${ApiConstants.baseUrl}/livraison-client/commande/$commandeId/frais'
          '?montant=${montant.round()}');
      final reponse = await http.put(uri, headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer ${token ?? ''}',
      }).timeout(_delai);
      if (reponse.statusCode == 200) return const ReponseLivraison(ok: true);
      return ReponseLivraison(ok: false, erreur: _erreurDe(reponse));
    } catch (_) {
      return const ReponseLivraison(
          ok: false, erreur: 'Connexion impossible. Réessayez dans un instant.');
    }
  }

  /// Le message du serveur ({"error": "…"}) ou, à défaut, un texte simple.
  static String _erreurDe(http.Response reponse) {
    try {
      final corps = jsonDecode(utf8.decode(reponse.bodyBytes));
      if (corps is Map) {
        final e = (corps['error'] ?? corps['message'])?.toString().trim();
        if (e != null && e.isNotEmpty) return e;
      }
    } catch (_) {
      // corps illisible : on tombe sur le texte simple ci-dessous
    }
    if (reponse.statusCode == 401 || reponse.statusCode == 403) {
      return 'Action non autorisée. Reconnectez-vous puis réessayez.';
    }
    return 'Erreur ${reponse.statusCode}';
  }
}

// ─────────────────────────────────────────────────────────────
// Le prestataire fixe le frais de livraison (au moment de demander le paiement)
// ─────────────────────────────────────────────────────────────

class FraisLivraisonDialog {
  FraisLivraisonDialog._();

  /// Propose le frais de livraison, juste avant « Terminer — demander le paiement ».
  ///  • true  : on peut demander le paiement (frais envoyé, ou rien à proposer pour cette commande :
  ///            aucun écran quand la livraison n'existe pas ou que le serveur ne répond pas) ;
  ///  • false : le prestataire revient en arrière : rien n'est envoyé, la commande ne bouge pas.
  static Future<bool> proposer(
    BuildContext context, {
    required Map<String, dynamic> commande,
  }) async {
    final id = (commande['id'] as num?)?.toInt();
    if (id == null) return true;
    final livraison = await LivraisonClientApi.lire(id);
    if (!context.mounted) return false;
    if (livraison == null || !livraison.possible) return true;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _FraisLivraisonContenu(
        commandeId: id,
        montantBilan:
            _nombre(commande['montantTotal'] ?? commande['montant']),
        fraisConnu: _nombre(commande['prixCourseLivraison']),
      ),
    );
    return ok == true;
  }
}

class _FraisLivraisonContenu extends StatefulWidget {
  const _FraisLivraisonContenu({
    required this.commandeId,
    required this.montantBilan,
    required this.fraisConnu,
  });

  final int commandeId;

  /// Le total de la commande sans la livraison (prestations + collecte).
  final double montantBilan;

  /// Frais déjà proposés (0 = aucun).
  final double fraisConnu;

  @override
  State<_FraisLivraisonContenu> createState() => _FraisLivraisonContenuState();
}

class _FraisLivraisonContenuState extends State<_FraisLivraisonContenu> {
  late final TextEditingController _ctrl;
  bool _envoi = false;
  String? _erreur;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
        text: widget.fraisConnu > 0 ? widget.fraisConnu.round().toString() : '');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  double get _frais => double.tryParse(_ctrl.text.trim()) ?? 0.0;

  Future<void> _envoyer() async {
    setState(() {
      _envoi = true;
      _erreur = null;
    });
    final reponse = await FraisLivraisonApi.fixer(widget.commandeId, _frais);
    if (!mounted) return;
    if (reponse.ok) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _envoi = false;
      _erreur = reponse.erreur ?? 'Impossible de fixer le frais de livraison';
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        'Livraison à domicile',
        style: GoogleFonts.poppins(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
        ),
      ),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "Le client choisira au moment du paiement : la livraison à "
                "domicile (le frais s'ajoute au total) ou le retrait (il paie "
                "seulement le montant du bilan).",
                style: GoogleFonts.poppins(
                    fontSize: 12, color: AppColors.textSecond, height: 1.4),
              ),
              const SizedBox(height: 12),
              _ligneMontant('Montant du bilan',
                  ConstatQuantite.formatMontant(widget.montantBilan)),
              const SizedBox(height: 4),
              TextField(
                controller: _ctrl,
                enabled: !_envoi,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(7),
                ],
                onChanged: (_) => setState(() => _erreur = null),
                style: GoogleFonts.poppins(fontSize: 14),
                decoration: InputDecoration(
                  labelText: 'Frais de livraison à domicile',
                  hintText: '0',
                  suffixText: 'FCFA',
                  isDense: true,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Laissez vide si la livraison est gratuite.',
                style: GoogleFonts.poppins(
                    fontSize: 11, color: AppColors.textMuted),
              ),
              if (_frais > 0) ...[
                const Divider(height: 20, color: Color(0xFFE5E7EB)),
                _ligneMontant(
                  'Total si le client choisit la livraison',
                  ConstatQuantite.formatMontant(widget.montantBilan + _frais),
                  fort: true,
                ),
              ],
              if (_erreur != null) ...[
                const SizedBox(height: 8),
                Text(
                  _erreur!,
                  style:
                      GoogleFonts.poppins(fontSize: 12, color: AppColors.red),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _envoi ? null : () => Navigator.pop(context, false),
          child: Text('Retour',
              style: GoogleFonts.poppins(
                  fontSize: 13, color: AppColors.textSecond)),
        ),
        ElevatedButton(
          onPressed: _envoi ? null : _envoyer,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.green,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          child: _envoi
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white),
                )
              : Text('✓ Demander le paiement',
                  style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.white)),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────
// Le client lit les frais dans le détail de sa commande
// ─────────────────────────────────────────────────────────────

/// Les lignes de frais d'une commande. Ne montre rien quand il n'y a aucun frais à montrer.
///  • frais de collecte : toujours (ils sont dans le total) ;
///  • frais de livraison : dans le total si le client a choisi la livraison ; sinon, tant qu'il peut encore
///    choisir, une ligne « en option » (non comptée).
class FraisMissionRecap extends StatelessWidget {
  const FraisMissionRecap({super.key, required this.commande});

  final Map<String, dynamic> commande;

  @override
  Widget build(BuildContext context) {
    final collecte = _nombre(commande['prixCourseCollecte']);
    final livraison = _nombre(commande['prixCourseLivraison']);
    final choix = commande['livraisonDemandee'];
    final statut = (commande['statut'] ?? '').toString();
    final livraisonComptee = livraison > 0 && choix == true;
    final livraisonEnOption = livraison > 0 &&
        choix == null &&
        statut != 'CLOTUREE' &&
        statut != 'ANNULEE';
    if (collecte <= 0 && !livraisonComptee && !livraisonEnOption) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (collecte > 0)
            _ligneMontant(
                'Frais de collecte', ConstatQuantite.formatMontant(collecte)),
          if (livraisonComptee)
            _ligneMontant(
                'Frais de livraison', ConstatQuantite.formatMontant(livraison)),
          if (livraisonEnOption) ...[
            _ligneMontant(
              'Livraison à domicile (en option)',
              '+ ${ConstatQuantite.formatMontant(livraison)}',
              discret: true,
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                "Vous choisirez au moment du paiement : ce montant n'est "
                "compté que si vous demandez la livraison.",
                style: GoogleFonts.poppins(
                    fontSize: 11, color: AppColors.textMuted, height: 1.4),
              ),
            ),
          ],
        ],
      ),
    );
  }
}