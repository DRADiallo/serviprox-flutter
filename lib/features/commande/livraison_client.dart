// ═══════════════════════════════════════════════════════════════
// Livraison à domicile : le client choisit AVANT de payer, puis confirme la réception
// ═══════════════════════════════════════════════════════════════
//
// Le parcours (le même pour tous les services qui proposent la livraison) :
//   1. la prestation est terminée → le client choisit : « livraison à domicile » ou « retrait » ;
//   2. il paie (en ligne, ou en espèces confirmées par le prestataire) ;
//   3. livraison choisie → le prestataire confie la livraison à un agent ; l'agent livre et
//      prend sa preuve (photo). Retrait → la commande est clôturée, comme avant ;
//   4. le client vérifie sa commande : « Tout est conforme » clôture la commande,
//      « Signaler un problème » ouvre un litige.
//
// C'est le SERVEUR qui décide, en lisant la configuration du service (Couche 2, missionsAgent) :
//   GET /api/livraison-client/commande/{id}
//   → { possible, livraisonDemandee, choixRequis, peutChoisir, question, reponseOui, reponseNon,
//       codeMission, etapeLivraison, enLivraison, statutMission, nomAgent, peutConfirmer, message }
// L'application ne connaît aucun service : elle affiche les phrases du serveur et active les
// boutons selon ses indicateurs. Quand « possible » est faux (réparation, soins, serveur plus
// ancien…), les trois cartes ci-dessous ne s'affichent pas : l'écran reste exactement comme avant.
//
// Pièces de ce fichier :
//   LivraisonClient           ce que le serveur a répondu
//   LivraisonClientApi        les appels (ne lèvent jamais d'exception)
//   LivraisonClientSuivi      garde l'état et le relit toutes les 20 s et à chaque notification
//   LivraisonAvantPaiement    écran du CLIENT, au paiement : carte « livraison ou retrait » + boutons de paiement
//   LivraisonReceptionCarte   écran du CLIENT, pendant la livraison : confirmer la réception ou signaler un problème
//   LivraisonPrestataireCarte écran du PRESTATAIRE : où en est le choix / la livraison (information)

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:memoireserviprox/core/constants/api_constants.dart';
import 'package:memoireserviprox/core/constants/app_colors.dart';
import 'package:memoireserviprox/core/services/auth_storage.dart';
import 'package:memoireserviprox/core/services/commande_notifier.dart';

// ───────────────
// Le modèle
// ────────────────
class LivraisonClient {
  /// La livraison à domicile existe pour cette commande (le service la propose).
  final bool possible;

  /// true = livraison à domicile, false = le client récupère lui-même, null = pas encore choisi.
  final bool? livraisonDemandee;

  /// Le client doit choisir avant de pouvoir payer en ligne.
  final bool choixRequis;

  /// Le client peut encore faire ou changer son choix (aucun paiement enregistré).
  final bool peutChoisir;

  // Les phrases viennent de la configuration du service.
  final String question;
  final String reponseOui;
  final String reponseNon;

  /// La commande est payée et en cours de livraison.
  final bool enLivraison;

  /// AUCUNE | EN_ATTENTE | CONFIRMEE | EN_COURS | TERMINEE | REFUSEE
  final String statutMission;
  final String? nomAgent;

  /// L'agent a terminé : le client peut confirmer la réception ou signaler un problème.
  final bool peutConfirmer;

  /// Phrase prête à afficher, adaptée à celui qui la lit (null s'il n'y a rien à dire).
  final String? message;

  const LivraisonClient({
    this.possible = false,
    this.livraisonDemandee,
    this.choixRequis = false,
    this.peutChoisir = false,
    this.question = 'Souhaitez-vous être livré à domicile ?',
    this.reponseOui = 'Oui, livrez-moi',
    this.reponseNon = 'Non, je viendrai récupérer ma commande',
    this.enLivraison = false,
    this.statutMission = 'AUCUNE',
    this.nomAgent,
    this.peutConfirmer = false,
    this.message,
  });

  /// Rien à montrer : la commande n'a pas de livraison à domicile.
  static const LivraisonClient aucune = LivraisonClient();

  static LivraisonClient depuisJson(dynamic json) {
    if (json is! Map) return aucune;

    String? texte(dynamic v) {
      final s = v?.toString().trim();
      return (s == null || s.isEmpty) ? null : s;
    }

    final demandee = json['livraisonDemandee'];
    return LivraisonClient(
      possible: json['possible'] == true,
      livraisonDemandee: demandee is bool ? demandee : null,
      choixRequis: json['choixRequis'] == true,
      peutChoisir: json['peutChoisir'] == true,
      question: texte(json['question']) ?? 'Souhaitez-vous être livré à domicile ?',
      reponseOui: texte(json['reponseOui']) ?? 'Oui, livrez-moi',
      reponseNon: texte(json['reponseNon']) ?? 'Non, je viendrai récupérer ma commande',
      enLivraison: json['enLivraison'] == true,
      statutMission: (texte(json['statutMission']) ?? 'AUCUNE').toUpperCase(),
      nomAgent: texte(json['nomAgent']),
      peutConfirmer: json['peutConfirmer'] == true,
      message: texte(json['message']),
    );
  }

  /// Ce qui est affiché a-t-il changé depuis la lecture précédente ?
  bool differeDe(LivraisonClient autre) =>
      livraisonDemandee != autre.livraisonDemandee ||
      choixRequis != autre.choixRequis ||
      enLivraison != autre.enLivraison ||
      statutMission != autre.statutMission ||
      peutConfirmer != autre.peutConfirmer ||
      message != autre.message;

  /// Court état de la mission de livraison, pour la pastille.
  String get etiquetteMission {
    switch (statutMission) {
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
        return "Pas d'agent";
    }
  }

  /// Court état du choix du client, pour la pastille du prestataire (avant le paiement).
  String get etiquetteChoix {
    if (livraisonDemandee == true) return 'Livraison';
    if (livraisonDemandee == false) return 'Retrait';
    return 'À choisir';
  }
}

/// Réponse à une action du client (choisir, confirmer la réception, signaler un problème).
class ReponseLivraison {
  const ReponseLivraison({required this.ok, this.erreur, this.etat});

  final bool ok;

  /// La phrase du serveur (ou « Connexion impossible ») quand l'action a échoué.
  final String? erreur;

  /// L'état de la livraison après l'action (null pour le litige ou si la réponse était illisible).
  final LivraisonClient? etat;
}

// ─────────────────────────────────────────────────────────────
// Les appels serveur
// ─────────────────────────────────────────────────────────────
class LivraisonClientApi {
  LivraisonClientApi._();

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
  /// • LivraisonClient.aucune : pas de livraison pour cette commande (ou serveur plus ancien).
  static Future<LivraisonClient?> lire(int commandeId) async {
    try {
      final reponse = await http
          .get(Uri.parse(_base(commandeId)), headers: await _entetes())
          .timeout(_delai);
      if (reponse.statusCode == 200) {
        return LivraisonClient.depuisJson(_json(reponse));
      }
      if (reponse.statusCode == 401 ||
          reponse.statusCode == 403 ||
          reponse.statusCode == 404) {
        return LivraisonClient.aucune;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Le client choisit : true = livraison à domicile, false = il récupère sa commande.
  static Future<ReponseLivraison> choisir(int commandeId, bool livraison) =>
      _envoyer('PUT', '${_base(commandeId)}/choix?livraison=$livraison');

  /// Le client confirme avoir reçu sa commande : le serveur la clôture.
  static Future<ReponseLivraison> confirmerReception(int commandeId) =>
      _envoyer('PUT', '${_base(commandeId)}/reception');

  /// Le client signale un problème à la réception : le serveur ouvre un litige et prévient le prestataire.
  static Future<ReponseLivraison> signalerProbleme(int commandeId, String motif) async {
    final clientId = await AuthStorage.getUserId();
    if (clientId == null) {
      return const ReponseLivraison(
          ok: false, erreur: 'Reconnectez-vous pour signaler un problème.');
    }
    return _envoyer(
      'POST',
      '${ApiConstants.baseUrl}/litige/$commandeId/signaler'
      '?motif=${Uri.encodeQueryComponent(motif)}&clientId=$clientId',
      litige: true,
    );
  }

  static Future<ReponseLivraison> _envoyer(String methode, String url,
      {bool litige = false}) async {
    try {
      final entetes = await _entetes();
      final uri = Uri.parse(url);
      final http.Response reponse = methode == 'POST'
          ? await http.post(uri, headers: entetes).timeout(_delai)
          : await http.put(uri, headers: entetes).timeout(_delai);
      if (reponse.statusCode == 200) {
        final corps = _json(reponse);
        return ReponseLivraison(
          ok: true,
          etat: (!litige && corps is Map) ? LivraisonClient.depuisJson(corps) : null,
        );
      }
      return ReponseLivraison(ok: false, erreur: _erreurDe(reponse));
    } catch (_) {
      return const ReponseLivraison(
          ok: false, erreur: 'Connexion impossible. Réessayez dans un instant.');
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

// ─────────────────────────────────────────────────────────────
// Le suivi : garde l'état et le relit
// ─────────────────────────────────────────────────────────────
class LivraisonClientSuivi extends ChangeNotifier {
  LivraisonClientSuivi(this.commandeId, {this.surChangement}) {
    commandeRefreshTrigger.addListener(_surNotification);
    _minuteur = Timer.periodic(const Duration(seconds: 20), (_) => unawaited(charger()));
    unawaited(charger());
  }

  final int commandeId;

  /// Appelé quand ce que dit le serveur a changé depuis la lecture précédente (jamais à la première).
  final VoidCallback? surChangement;

  /// null tant que la première lecture n'est pas revenue.
  LivraisonClient? etat;

  bool _ferme = false;
  bool _enLecture = false;
  Timer? _minuteur;

  Future<void> charger() async {
    if (_ferme || _enLecture) return;
    _enLecture = true;
    final recu = await LivraisonClientApi.lire(commandeId);
    _enLecture = false;
    if (_ferme) return;
    final avant = etat;
    if (recu != null) {
      etat = recu;
    } else {
      // Réseau coupé à la première lecture : l'écran reste comme avant (le serveur garde la main).
      etat ??= LivraisonClient.aucune;
    }
    notifyListeners();
    if (recu != null && avant != null && recu.differeDe(avant)) {
      surChangement?.call();
    }
  }

  /// Prend l'état que le serveur vient de renvoyer après une action.
  void remplacer(LivraisonClient nouveau) {
    if (_ferme) return;
    etat = nouveau;
    notifyListeners();
  }

  void _surNotification() => unawaited(charger());

  @override
  void dispose() {
    _ferme = true;
    _minuteur?.cancel();
    commandeRefreshTrigger.removeListener(_surNotification);
    super.dispose();
  }
}

// ─────────────────────────────────────────────────────────────
// Couleurs et petits éléments communs
// ─────────────────────────────────────────────────────────────
class _Teinte {
  const _Teinte(this.couleur, this.fond, this.icone);

  final Color couleur;
  final Color fond;
  final IconData icone;

  /// Selon l'avancement de la mission de livraison.
  static _Teinte mission(String statutMission) {
    switch (statutMission) {
      case 'TERMINEE':
        return const _Teinte(AppColors.green, AppColors.greenLight, Icons.inventory_2_outlined);
      case 'REFUSEE':
        return const _Teinte(AppColors.red, AppColors.redLight, Icons.person_off_outlined);
      case 'CONFIRMEE':
      case 'EN_COURS':
        return const _Teinte(AppColors.primary, AppColors.primaryLight, Icons.local_shipping_outlined);
      default:
        return const _Teinte(AppColors.amber, AppColors.amberLight, Icons.hourglass_top_rounded);
    }
  }

  /// Selon le choix du client, avant le paiement.
  static _Teinte choix(bool? livraisonDemandee) {
    if (livraisonDemandee == true) {
      return const _Teinte(AppColors.primary, AppColors.primaryLight, Icons.local_shipping_outlined);
    }
    if (livraisonDemandee == false) {
      return const _Teinte(AppColors.green, AppColors.greenLight, Icons.storefront_outlined);
    }
    return const _Teinte(AppColors.amber, AppColors.amberLight, Icons.hourglass_top_rounded);
  }
}

class _Pastille extends StatelessWidget {
  const _Pastille({required this.texte, required this.couleur});

  final String texte;
  final Color couleur;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: couleur, width: 0.8),
      ),
      child: Text(texte,
          style: GoogleFonts.poppins(
              fontSize: 11, fontWeight: FontWeight.w600, color: couleur)),
    );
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
// CLIENT, au paiement : « livraison ou retrait ? » puis les boutons de paiement
// ─────────────────────────────────────────────────────────────
class LivraisonAvantPaiement extends StatefulWidget {
  const LivraisonAvantPaiement({
    super.key,
    required this.commandeId,
    required this.child,
    this.onChange,
  });

  final int commandeId;

  /// Les boutons de paiement que l'écran affichait déjà (ils sont grisés tant que le client n'a pas choisi).
  final Widget child;

  /// Demande à l'écran de relire la commande (après un choix, ou quand le prestataire a confirmé le paiement).
  final VoidCallback? onChange;

  @override
  State<LivraisonAvantPaiement> createState() => _LivraisonAvantPaiementState();
}

class _LivraisonAvantPaiementState extends State<LivraisonAvantPaiement> {
  late final LivraisonClientSuivi _suivi;
  bool _envoi = false;
  String? _erreur;

  @override
  void initState() {
    super.initState();
    _suivi = LivraisonClientSuivi(
      widget.commandeId,
      surChangement: () => widget.onChange?.call(),
    );
  }

  @override
  void dispose() {
    _suivi.dispose();
    super.dispose();
  }

  Future<void> _choisir(bool livraison) async {
    if (_envoi) return;
    setState(() {
      _envoi = true;
      _erreur = null;
    });
    final reponse = await LivraisonClientApi.choisir(widget.commandeId, livraison);
    if (!mounted) return;
    setState(() {
      _envoi = false;
      if (!reponse.ok) _erreur = reponse.erreur;
    });
    if (!reponse.ok) return;
    final etat = reponse.etat;
    if (etat != null) {
      _suivi.remplacer(etat);
    } else {
      unawaited(_suivi.charger());
    }
    widget.onChange?.call();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _suivi,
      builder: (context, _) {
        final etat = _suivi.etat;
        if (etat == null) {
          // Première lecture en cours : on ne laisse pas payer avant de savoir si un choix est demandé.
          return Opacity(opacity: 0.5, child: IgnorePointer(child: widget.child));
        }
        if (!etat.possible) return widget.child;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _CarteChoix(
              etat: etat,
              envoi: _envoi,
              erreur: _erreur,
              onChoisir: _choisir,
            ),
            const SizedBox(height: 12),
            if (etat.choixRequis)
              Opacity(opacity: 0.45, child: IgnorePointer(child: widget.child))
            else
              widget.child,
          ],
        );
      },
    );
  }
}

class _CarteChoix extends StatelessWidget {
  const _CarteChoix({
    required this.etat,
    required this.envoi,
    required this.erreur,
    required this.onChoisir,
  });

  final LivraisonClient etat;
  final bool envoi;
  final String? erreur;
  final void Function(bool livraison) onChoisir;

  @override
  Widget build(BuildContext context) {
    final actif = etat.peutChoisir && !envoi;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: etat.choixRequis ? AppColors.amber : AppColors.border,
          width: etat.choixRequis ? 1.2 : 1,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.local_shipping_outlined,
                size: 20, color: AppColors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(etat.question,
                  style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary)),
            ),
          ]),
          const SizedBox(height: 10),
          _Choix(
            texte: etat.reponseOui,
            icone: Icons.home_outlined,
            choisi: etat.livraisonDemandee == true,
            actif: actif,
            onTap: () => onChoisir(true),
          ),
          const SizedBox(height: 8),
          _Choix(
            texte: etat.reponseNon,
            icone: Icons.storefront_outlined,
            choisi: etat.livraisonDemandee == false,
            actif: actif,
            onTap: () => onChoisir(false),
          ),
          if (envoi)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          if (etat.message != null) ...[
            const SizedBox(height: 10),
            Text(etat.message!,
                style: GoogleFonts.poppins(
                    fontSize: 12, color: AppColors.textSecond, height: 1.4)),
          ],
          if (erreur != null) ...[
            const SizedBox(height: 8),
            Text(erreur!,
                style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.red,
                    height: 1.4)),
          ],
        ],
      ),
    );
  }
}

class _Choix extends StatelessWidget {
  const _Choix({
    required this.texte,
    required this.icone,
    required this.choisi,
    required this.actif,
    required this.onTap,
  });

  final String texte;
  final IconData icone;
  final bool choisi;
  final bool actif;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final couleur = choisi ? AppColors.primary : AppColors.textSecond;
    return InkWell(
      onTap: actif ? onTap : null,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: choisi ? AppColors.primaryLight : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: choisi ? AppColors.primary : AppColors.border,
            width: choisi ? 1.5 : 1,
          ),
        ),
        child: Row(children: [
          Icon(icone, size: 20, color: couleur),
          const SizedBox(width: 10),
          Expanded(
            child: Text(texte,
                style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: choisi ? FontWeight.w700 : FontWeight.w500,
                    color: AppColors.textPrimary)),
          ),
          Icon(
            choisi ? Icons.radio_button_checked : Icons.radio_button_unchecked,
            size: 20,
            color: couleur,
          ),
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// CLIENT, pendant la livraison : confirmer la réception ou signaler un problème
// ─────────────────────────────────────────────────────────────
class LivraisonReceptionCarte extends StatefulWidget {
  const LivraisonReceptionCarte({
    super.key,
    required this.commandeId,
    this.espaceAvant = 0,
    this.onChange,
  });

  final int commandeId;

  /// Espace laissé au-dessus de la carte, SEULEMENT quand elle s'affiche.
  final double espaceAvant;

  /// Demande à l'écran de relire la commande (elle vient d'être clôturée ou mise en litige).
  final VoidCallback? onChange;

  @override
  State<LivraisonReceptionCarte> createState() => _LivraisonReceptionCarteState();
}

class _LivraisonReceptionCarteState extends State<LivraisonReceptionCarte> {
  late final LivraisonClientSuivi _suivi;
  bool _envoi = false;
  String? _erreur;

  @override
  void initState() {
    super.initState();
    _suivi = LivraisonClientSuivi(widget.commandeId);
  }

  @override
  void dispose() {
    _suivi.dispose();
    super.dispose();
  }

  Future<void> _confirmer() async {
    final oui = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Confirmer la réception ?',
            style: GoogleFonts.poppins(fontWeight: FontWeight.w700, fontSize: 16)),
        content: Text(
          'Vous confirmez avoir reçu votre commande, complète et en bon état. '
          'Le prestataire en sera prévenu et pourra alors la clôturer.',
          style: GoogleFonts.poppins(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Pas encore',
                style: GoogleFonts.poppins(color: AppColors.textSecond)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.green),
            child: Text('Oui, tout est conforme',
                style: GoogleFonts.poppins(
                    color: Colors.white, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
    if (oui != true || !mounted) return;

    setState(() {
      _envoi = true;
      _erreur = null;
    });
    final reponse = await LivraisonClientApi.confirmerReception(widget.commandeId);
    if (!mounted) return;
    setState(() {
      _envoi = false;
      if (!reponse.ok) _erreur = reponse.erreur;
    });
    if (!reponse.ok) return;
    final etat = reponse.etat;
    if (etat != null) {
      _suivi.remplacer(etat);
    } else {
      unawaited(_suivi.charger());
    }
    _snack(context, 'Réception confirmée. Le prestataire est prévenu.');
    widget.onChange?.call();
  }

  Future<void> _signaler() async {
    final motif = await showDialog<String>(
      context: context,
      builder: (_) => const _DialogueMotif(),
    );
    if (motif == null || !mounted) return;

    setState(() {
      _envoi = true;
      _erreur = null;
    });
    final reponse = await LivraisonClientApi.signalerProbleme(widget.commandeId, motif);
    if (!mounted) return;
    setState(() {
      _envoi = false;
      if (!reponse.ok) _erreur = reponse.erreur;
    });
    if (!reponse.ok) return;
    _snack(context, 'Problème signalé : le prestataire a été prévenu.');
    unawaited(_suivi.charger());
    widget.onChange?.call();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _suivi,
      builder: (context, _) {
        final e = _suivi.etat;
        if (e == null || !e.enLivraison) return const SizedBox.shrink();
        final t = _Teinte.mission(e.statutMission);
        return Padding(
          padding: EdgeInsets.only(top: widget.espaceAvant),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: t.fond,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: t.couleur, width: 0.8),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(t.icone, color: t.couleur, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Livraison à domicile',
                        style: GoogleFonts.poppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary)),
                  ),
                  _Pastille(texte: e.etiquetteMission, couleur: t.couleur),
                ]),
                if (e.message != null) ...[
                  const SizedBox(height: 8),
                  Text(e.message!,
                      style: GoogleFonts.poppins(
                          fontSize: 12,
                          color: AppColors.textPrimary,
                          height: 1.4)),
                ],
                if (e.peutConfirmer) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _envoi ? null : _confirmer,
                      icon: const Icon(Icons.check_circle_outline,
                          color: Colors.white, size: 18),
                      label: Text('Tout est conforme',
                          style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Colors.white)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.green,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _envoi ? null : _signaler,
                      icon: const Icon(Icons.report_problem_outlined, size: 18),
                      label: Text('Signaler un problème',
                          style: GoogleFonts.poppins(
                              fontSize: 13, fontWeight: FontWeight.w600)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.red,
                        side: const BorderSide(color: AppColors.red),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                ],
                if (_envoi)
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: LinearProgressIndicator(minHeight: 2),
                  ),
                if (_erreur != null) ...[
                  const SizedBox(height: 8),
                  Text(_erreur!,
                      style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.red,
                          height: 1.4)),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// La fenêtre « Signaler un problème » : le client décrit en quelques mots ce qui ne va pas.
class _DialogueMotif extends StatefulWidget {
  const _DialogueMotif();

  @override
  State<_DialogueMotif> createState() => _DialogueMotifState();
}

class _DialogueMotifState extends State<_DialogueMotif> {
  final TextEditingController _texte = TextEditingController();
  String? _erreur;

  @override
  void dispose() {
    _texte.dispose();
    super.dispose();
  }

  void _valider() {
    final motif = _texte.text.trim();
    if (motif.length < 5) {
      setState(() => _erreur = 'Décrivez le problème en quelques mots.');
      return;
    }
    Navigator.pop(context, motif);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text('Signaler un problème',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w700, fontSize: 16)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Que s'est-il passé à la réception ? (commande incomplète, abîmée, autre problème…)",
            style: GoogleFonts.poppins(
                fontSize: 12, color: AppColors.textSecond, height: 1.4),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _texte,
            maxLines: 3,
            maxLength: 200,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: 'Décrivez le problème',
              errorText: _erreur,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onChanged: (_) {
              if (_erreur != null) setState(() => _erreur = null);
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Annuler',
              style: GoogleFonts.poppins(color: AppColors.textSecond)),
        ),
        ElevatedButton(
          onPressed: _valider,
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.red),
          child: Text('Envoyer',
              style: GoogleFonts.poppins(
                  color: Colors.white, fontWeight: FontWeight.w600)),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────
// PRESTATAIRE : où en est le choix du client, puis la livraison (information seulement)
// ─────────────────────────────────────────────────────────────
class LivraisonPrestataireCarte extends StatefulWidget {
  const LivraisonPrestataireCarte({
    super.key,
    required this.commandeId,
    this.espaceApres = 0,
    this.onChange,
  });

  final int commandeId;

  /// Espace laissé sous la carte, SEULEMENT quand elle s'affiche.
  final double espaceApres;

  /// Demande à l'écran de relire la commande (le client a choisi, payé, confirmé la réception…).
  final VoidCallback? onChange;

  @override
  State<LivraisonPrestataireCarte> createState() => _LivraisonPrestataireCarteState();
}

class _LivraisonPrestataireCarteState extends State<LivraisonPrestataireCarte> {
  late final LivraisonClientSuivi _suivi;

  @override
  void initState() {
    super.initState();
    _suivi = LivraisonClientSuivi(
      widget.commandeId,
      surChangement: () => widget.onChange?.call(),
    );
  }

  @override
  void dispose() {
    _suivi.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _suivi,
      builder: (context, _) {
        final e = _suivi.etat;
        if (e == null || !e.possible || e.message == null) {
          return const SizedBox.shrink();
        }
        final t = e.enLivraison ? _Teinte.mission(e.statutMission) : _Teinte.choix(e.livraisonDemandee);
        final pastille = e.enLivraison ? e.etiquetteMission : e.etiquetteChoix;
        return Padding(
          padding: EdgeInsets.only(bottom: widget.espaceApres),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: t.fond,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: t.couleur, width: 0.8),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(t.icone, color: t.couleur, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                        e.enLivraison ? 'Livraison à domicile' : 'Livraison ou retrait',
                        style: GoogleFonts.poppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary)),
                  ),
                  _Pastille(texte: pastille, couleur: t.couleur),
                ]),
                const SizedBox(height: 8),
                Text(e.message!,
                    style: GoogleFonts.poppins(
                        fontSize: 12, color: AppColors.textPrimary, height: 1.4)),
              ],
            ),
          ),
        );
      },
    );
  }
}