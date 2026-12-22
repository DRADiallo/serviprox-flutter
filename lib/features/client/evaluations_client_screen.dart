// lib/features/client/evaluations_client_screen.dart
//
// MENU CLIENT : " Mes evaluations "
//   onglet " A noter " : mes commandes cloturees qui n'ont pas encore reçu d'avis
//   onglet " Mes avis " : les avis que j'ai laisses
//
// Ce fichier contient aussi :
//   EvaluerCommandeSheet / ouvrirEvaluationCommande : la fenetre " Noter ce service " (etoiles + commentaire)
//   BoutonNoterCommande : la carte " Noter ce service " du detail d'une commande cloturee
//
// Routes du serveur :
//   GET  /api/commande/client/{id}     mes commandes
//   GET  /api/evaluation/client/{id}   mes avis (chaque avis porte le numero de sa commande)
//   POST /api/evaluation               {clientId, prestataireId, commandeId, note, commentaire}
//
// REGLE DE REFERENCE (Couche 1, la meme pour pressing, reparation, soins et tout futur service) :
// un seul avis par commande, et seulement une fois la commande cloturee.
// Le serveur la controle (EvaluationService.refus) ; RegleAvisClient.peutNoter applique la meme regle
// pour ne proposer a l'ecran que ce que le serveur acceptera. Aucun if(typeService).

import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:memoireserviprox/features/client/menu_client_outils.dart';
import 'package:memoireserviprox/core/i18n/texte.dart';

import '../../core/constants/api_constants.dart';
import '../../core/constants/app_colors.dart';

// Or des etoiles (la palette de l'appli n'a pas de jaune)
const Color _orEtoile = Color(0xFFF5A623);

// ===================================================================
// MODELES ET REGLE
// ===================================================================

/// Un avis laisse par le client.
class AvisClient {
  final int id;
  final int? commandeId;
  final String nomPrestataire;
  final int note;
  final String commentaire;
  final DateTime? date;

  const AvisClient({
    required this.id,
    required this.commandeId,
    required this.nomPrestataire,
    required this.note,
    required this.commentaire,
    required this.date,
  });

  factory AvisClient.fromJson(Map<String, dynamic> json) {
    final note = OutilsMenuClient.entier(json['note']) ?? 0;
    return AvisClient(
      id: OutilsMenuClient.entier(json['id']) ?? 0,
      commandeId: OutilsMenuClient.entier(json['commandeId']),
      nomPrestataire: (json['nomPrestataire'] ?? '').toString(),
      note: note < 0 ? 0 : (note > 5 ? 5 : note),
      commentaire: (json['commentaire'] ?? '').toString().trim(),
      date: OutilsMenuClient.lireDate(json['dateEvaluation']),
    );
  }
}

/// Une commande cloturee qui attend son avis.
class CommandeANoter {
  final int id;
  final int prestataireId;
  final String nomPrestataire;
  final num? montant;
  final DateTime? date;

  const CommandeANoter({
    required this.id,
    required this.prestataireId,
    required this.nomPrestataire,
    required this.montant,
    required this.date,
  });
}

class RegleAvisClient {
  RegleAvisClient._();

  /// Meme regle que le serveur : commande cloturee, avec un prestataire, sans avis.
  static bool peutNoter(Map<String, dynamic> commande, Set<int> dejaNotees) {
    final id = OutilsMenuClient.entier(commande['id']);
    final prestataire = OutilsMenuClient.entier(commande['prestataireId']);
    final statut = (commande['statut'] ?? '').toString();
    return statut == 'CLOTUREE' &&
        id != null &&
        prestataire != null &&
        !dejaNotees.contains(id);
  }

  /// Les commandes a noter, les plus recentes d'abord.
  static List<CommandeANoter> aNoter(List<dynamic> commandes, Set<int> dejaNotees) {
    final resultat = <CommandeANoter>[];
    for (final element in commandes) {
      if (element is! Map) {
        continue;
      }
      final commande = Map<String, dynamic>.from(element);
      if (!peutNoter(commande, dejaNotees)) {
        continue;
      }
      final montant = commande['montantTotal'];
      resultat.add(CommandeANoter(
        id: OutilsMenuClient.entier(commande['id']) ?? 0,
        prestataireId: OutilsMenuClient.entier(commande['prestataireId']) ?? 0,
        nomPrestataire: (commande['nomPrestataire'] ?? 'Prestataire').toString(),
        montant: montant is num ? montant : null,
        date: OutilsMenuClient.lireDate(commande['dateHeureCommande'] ?? commande['dateCommande']),
      ));
    }
    resultat.sort((a, b) => b.id.compareTo(a.id));
    return resultat;
  }

  /// Texte sous les etoiles.
  static String libelleNote(int note) {
    const textes = ['', 'Très mauvais', 'Mauvais', 'Correct', 'Bien', 'Excellent'];
    if (note < 1 || note > 5) {
      return 'Touchez une étoile';
    }
    return textes[note];
  }
}

// ===================================================================
// ETOILES (lecture seule)
// ===================================================================
class _Etoiles extends StatelessWidget {
  final int note;
  final double taille;

  const _Etoiles({required this.note, this.taille = 16});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (i) {
        final pleine = i < note;
        return Icon(
          pleine ? Icons.star : Icons.star_border,
          size: taille,
          color: pleine ? _orEtoile : AppColors.border,
        );
      }),
    );
  }
}

// ===================================================================
// FENETRE " NOTER CE SERVICE "
// ===================================================================

/// Ouvre la fenetre ; renvoie true si l'avis a ete enregistre.
Future<bool> ouvrirEvaluationCommande(
  BuildContext context, {
  required int commandeId,
  required int prestataireId,
  required String nomPrestataire,
}) async {
  final resultat = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => EvaluerCommandeSheet(
      commandeId: commandeId,
      prestataireId: prestataireId,
      nomPrestataire: nomPrestataire,
    ),
  );
  return resultat == true;
}

class EvaluerCommandeSheet extends StatefulWidget {
  final int commandeId;
  final int prestataireId;
  final String nomPrestataire;

  const EvaluerCommandeSheet({
    super.key,
    required this.commandeId,
    required this.prestataireId,
    required this.nomPrestataire,
  });

  @override
  State<EvaluerCommandeSheet> createState() => _EvaluerCommandeSheetState();
}

class _EvaluerCommandeSheetState extends State<EvaluerCommandeSheet> {
  // Le serveur garde le commentaire dans une colonne de 255 caracteres au maximum.
  static const int _commentaireMax = 250;

  final _commentaireCtrl = TextEditingController();
  int _note = 0;
  bool _envoi = false;
  String? _erreur;

  @override
  void dispose() {
    _commentaireCtrl.dispose();
    super.dispose();
  }

  Future<void> _envoyer() async {
    if (_note < 1 || _envoi) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _envoi = true;
      _erreur = null;
    });
    try {
      final session = await SessionMenuClient.lire();
      if (!mounted) {
        return;
      }
      if (session == null) {
        setState(() {
          _envoi = false;
          _erreur = 'Votre session a expiré. Reconnectez-vous.';
        });
        return;
      }
      final commentaire = _commentaireCtrl.text.trim();
      final corps = <String, dynamic>{
        'clientId': session.userId,
        'prestataireId': widget.prestataireId,
        'commandeId': widget.commandeId,
        'note': _note,
      };
      if (commentaire.isNotEmpty) {
        corps['commentaire'] = commentaire;
      }
      final r = await http
          .post(
            Uri.parse('${ApiConstants.baseUrl}/evaluation'),
            headers: session.entetesJson,
            body: jsonEncode(corps),
          )
          .timeout(const Duration(seconds: 20));
      if (!mounted) {
        return;
      }
      if (r.statusCode == 200) {
        Navigator.of(context).pop(true);
        return;
      }
      setState(() {
        _envoi = false;
        _erreur = r.statusCode == 403
            ? 'Vous ne pouvez pas noter ce service.'
            : OutilsMenuClient.messageErreur(r, 'Envoi impossible (code ${r.statusCode}).');
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _envoi = false;
        _erreur = 'Connexion impossible. Réessayez.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Noter ce service',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                    fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                '${widget.nomPrestataire} - commande #${widget.commandeId}',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(5, (i) {
                  final numero = i + 1;
                  return IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    tooltip: tr(context, '$numero sur 5'),
                    onPressed: _envoi ? null : () => setState(() => _note = numero),
                    icon: Icon(
                      numero <= _note ? Icons.star : Icons.star_border,
                      size: 38,
                      color: numero <= _note ? _orEtoile : AppColors.border,
                    ),
                  );
                }),
              ),
              Text(
                RegleAvisClient.libelleNote(_note),
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: _note == 0 ? AppColors.textMuted : AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _commentaireCtrl,
                enabled: !_envoi,
                maxLength: _commentaireMax,
                minLines: 2,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textPrimary),
                decoration: InputDecoration(
                  hintText: tr(context, 'Un commentaire ? (facultatif)'),
                  hintStyle: GoogleFonts.poppins(fontSize: 13, color: AppColors.textMuted),
                ),
              ),
              if (_erreur != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 4),
                  child: Text(
                    _erreur!,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(
                        fontSize: 12, fontWeight: FontWeight.w500, color: Colors.red),
                  ),
                ),
              const SizedBox(height: 10),
              ElevatedButton(
                onPressed: (_note >= 1 && !_envoi) ? _envoyer : null,
                child: _envoi
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : Text('Envoyer mon avis',
                        style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w500)),
              ),
              TextButton(
                onPressed: _envoi ? null : () => Navigator.of(context).pop(false),
                child: Text('Plus tard',
                    style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ===================================================================
// ECRAN " MES EVALUATIONS "
// ===================================================================
class EvaluationsClientScreen extends StatefulWidget {
  const EvaluationsClientScreen({super.key});

  @override
  State<EvaluationsClientScreen> createState() => _EvaluationsClientScreenState();
}

class _EvaluationsClientScreenState extends State<EvaluationsClientScreen> {
  bool _chargement = true;
  String? _erreur;
  List<CommandeANoter> _aNoter = [];
  List<AvisClient> _avis = [];

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger({bool silencieux = false}) async {
    if (!silencieux && mounted) {
      setState(() {
        _chargement = true;
        _erreur = null;
      });
    }
    try {
      final session = await SessionMenuClient.lire();
      if (!mounted) {
        return;
      }
      if (session == null) {
        setState(() {
          _chargement = false;
          _erreur = 'Votre session a expiré. Reconnectez-vous.';
        });
        return;
      }
      final reponses = await Future.wait([
        http
            .get(
              Uri.parse('${ApiConstants.commandes}/client/${session.userId}'),
              headers: session.entetes,
            )
            .timeout(const Duration(seconds: 20)),
        http
            .get(
              Uri.parse('${ApiConstants.baseUrl}/evaluation/client/${session.userId}'),
              headers: session.entetes,
            )
            .timeout(const Duration(seconds: 20)),
      ]);
      if (!mounted) {
        return;
      }
      final commandes = reponses[0];
      final evaluations = reponses[1];
      if (commandes.statusCode != 200) {
        setState(() {
          _chargement = false;
          _erreur = 'Impossible de charger vos commandes (code ${commandes.statusCode}).';
        });
        return;
      }
      if (evaluations.statusCode != 200) {
        setState(() {
          _chargement = false;
          _erreur = 'Impossible de charger vos avis (code ${evaluations.statusCode}). '
              'Vérifiez que le serveur est à jour.';
        });
        return;
      }

      final avis = <AvisClient>[];
      final brutAvis = OutilsMenuClient.lireJson(evaluations);
      if (brutAvis is List) {
        for (final element in brutAvis) {
          if (element is Map) {
            avis.add(AvisClient.fromJson(Map<String, dynamic>.from(element)));
          }
        }
      }
      final dejaNotees = <int>{};
      for (final a in avis) {
        final commandeId = a.commandeId;
        if (commandeId != null) {
          dejaNotees.add(commandeId);
        }
      }
      final brutCommandes = OutilsMenuClient.lireJson(commandes);
      final aNoter = RegleAvisClient.aNoter(
        brutCommandes is List ? brutCommandes : const [],
        dejaNotees,
      );
      setState(() {
        _avis = avis;
        _aNoter = aNoter;
        _chargement = false;
        _erreur = null;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _chargement = false;
        if (!silencieux || (_avis.isEmpty && _aNoter.isEmpty)) {
          _erreur = 'Connexion impossible. Vérifiez votre réseau puis réessayez.';
        }
      });
    }
  }

  Future<void> _noter(CommandeANoter commande) async {
    final enregistre = await ouvrirEvaluationCommande(
      context,
      commandeId: commande.id,
      prestataireId: commande.prestataireId,
      nomPrestataire: commande.nomPrestataire,
    );
    if (!mounted || !enregistre) {
      return;
    }
    OutilsMenuClient.afficher(context, 'Merci pour votre avis !');
    _charger(silencieux: true);
  }

  // -- Affichage ------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: Text(
            'Mes évaluations',
            style: GoogleFonts.poppins(
                color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
          ),
          bottom: TabBar(
            indicatorColor: Colors.white,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            labelStyle: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600),
            unselectedLabelStyle: GoogleFonts.poppins(fontSize: 13),
            tabs: [
              Tab(text: tr(context, 'À noter (${_aNoter.length})')),
              Tab(text: tr(context, 'Mes avis (${_avis.length})')),
            ],
          ),
        ),
        body: _corps(),
      ),
    );
  }

  Widget _corps() {
    if (_chargement && _aNoter.isEmpty && _avis.isEmpty) {
      return const Center(child: CircularProgressIndicator(color: AppColors.primary));
    }
    if (_erreur != null && _aNoter.isEmpty && _avis.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 48, color: AppColors.textMuted),
              const SizedBox(height: 12),
              Text(
                _erreur!,
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(minimumSize: const Size(160, 44)),
                onPressed: _charger,
                icon: const Icon(Icons.refresh, size: 18),
                label: Text('Réessayer', style: GoogleFonts.poppins(fontSize: 13)),
              ),
            ],
          ),
        ),
      );
    }
    return TabBarView(
      children: [
        _ongletANoter(),
        _ongletAvis(),
      ],
    );
  }

  Widget _vide(String titre, String detail) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        const SizedBox(height: 110),
        const Icon(Icons.star_border, size: 56, color: AppColors.textMuted),
        const SizedBox(height: 12),
        Text(
          titre,
          textAlign: TextAlign.center,
          style: GoogleFonts.poppins(
              fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Text(
            detail,
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond),
          ),
        ),
      ],
    );
  }

  Widget _ongletANoter() {
    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () => _charger(silencieux: true),
      child: _aNoter.isEmpty
          ? _vide(
              'Aucune commande à noter',
              'Dès qu\'une commande est clôturée, vous pouvez donner votre avis sur le service ici.',
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              itemCount: _aNoter.length,
              itemBuilder: (context, index) {
                final commande = _aNoter[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _CarteANoter(commande: commande, onNoter: () => _noter(commande)),
                );
              },
            ),
    );
  }

  Widget _ongletAvis() {
    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () => _charger(silencieux: true),
      child: _avis.isEmpty
          ? _vide(
              'Aucun avis pour le moment',
              'Les avis que vous laissez après vos commandes apparaîtront ici.',
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              itemCount: _avis.length,
              itemBuilder: (context, index) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _CarteAvis(avis: _avis[index]),
                );
              },
            ),
    );
  }
}

// ===================================================================
// CARTES
// ===================================================================
class _CarteANoter extends StatelessWidget {
  final CommandeANoter commande;
  final VoidCallback onNoter;

  const _CarteANoter({required this.commande, required this.onNoter});

  @override
  Widget build(BuildContext context) {
    final date = commande.date;
    final montant = commande.montant;
    final details = <String>[
      tr(context, 'Commande #${commande.id}'),
      if (date != null) OutilsMenuClient.dateCourte(date),
      if (montant != null) OutilsMenuClient.montant(montant),
    ].join(' - ');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.amberLight,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.star_border, color: _orEtoile, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  commande.nomPrestataire,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                      fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                ),
                Text(
                  details,
                  style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textSecond),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(0, 38),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            onPressed: onNoter,
            child: Text('Noter', style: GoogleFonts.poppins(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}

class _CarteAvis extends StatelessWidget {
  final AvisClient avis;

  const _CarteAvis({required this.avis});

  @override
  Widget build(BuildContext context) {
    final date = avis.date;
    final commandeId = avis.commandeId;
    final nom = avis.nomPrestataire.isEmpty ? 'Prestataire' : avis.nomPrestataire;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  nom,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                      fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                ),
              ),
              _Etoiles(note: avis.note),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            [
              if (commandeId != null) tr(context, 'Commande #$commandeId'),
              if (date != null) OutilsMenuClient.dateCourte(date),
            ].join(' - '),
            style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textSecond),
          ),
          if (avis.commentaire.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              avis.commentaire,
              style: GoogleFonts.poppins(fontSize: 12, height: 1.4, color: AppColors.textPrimary),
            ),
          ],
        ],
      ),
    );
  }
}

// ===================================================================
// CARTE DU DETAIL D'UNE COMMANDE CLOTUREE : " Noter ce service " / " Votre avis "
// ===================================================================
// Ne montre rien tant que la commande n'est pas cloturee (et ne fait alors aucune requete),
// ni quand le serveur ne repond pas : le detail de la commande ne depend jamais de cette carte.
class BoutonNoterCommande extends StatefulWidget {
  final Map<String, dynamic> commande;

  const BoutonNoterCommande({super.key, required this.commande});

  @override
  State<BoutonNoterCommande> createState() => _BoutonNoterCommandeState();
}

class _BoutonNoterCommandeState extends State<BoutonNoterCommande> {
  bool _pret = false; // true : on sait si cette commande a deja un avis
  AvisClient? _avis; // l'avis deja laisse pour cette commande, s'il existe

  static bool _estCloturee(Map<String, dynamic> commande) {
    return (commande['statut'] ?? '').toString() == 'CLOTUREE';
  }

  int? get _commandeId => OutilsMenuClient.entier(widget.commande['id']);

  @override
  void initState() {
    super.initState();
    if (_estCloturee(widget.commande)) {
      _lire();
    }
  }

  @override
  void didUpdateWidget(covariant BoutonNoterCommande ancien) {
    super.didUpdateWidget(ancien);
    // La commande vient de passer a " cloturee " (rafraichissement du detail).
    if (_estCloturee(widget.commande) && !_estCloturee(ancien.commande)) {
      _lire();
    }
  }

  Future<void> _lire() async {
    try {
      final session = await SessionMenuClient.lire();
      if (session == null || !mounted) {
        return;
      }
      final r = await http
          .get(
            Uri.parse('${ApiConstants.baseUrl}/evaluation/client/${session.userId}'),
            headers: session.entetes,
          )
          .timeout(const Duration(seconds: 15));
      if (!mounted || r.statusCode != 200) {
        return;
      }
      final brut = OutilsMenuClient.lireJson(r);
      AvisClient? trouve;
      if (brut is List) {
        for (final element in brut) {
          if (element is Map) {
            final avis = AvisClient.fromJson(Map<String, dynamic>.from(element));
            if (avis.commandeId != null && avis.commandeId == _commandeId) {
              trouve = avis;
              break;
            }
          }
        }
      }
      setState(() {
        _avis = trouve;
        _pret = true;
      });
    } catch (_) {
      // Pas de carte si le serveur ne repond pas.
    }
  }

  Future<void> _noter() async {
    final commandeId = _commandeId;
    final prestataireId = OutilsMenuClient.entier(widget.commande['prestataireId']);
    if (commandeId == null || prestataireId == null) {
      return;
    }
    final enregistre = await ouvrirEvaluationCommande(
      context,
      commandeId: commandeId,
      prestataireId: prestataireId,
      nomPrestataire: (widget.commande['nomPrestataire'] ?? 'Prestataire').toString(),
    );
    if (!mounted || !enregistre) {
      return;
    }
    OutilsMenuClient.afficher(context, 'Merci pour votre avis !');
    _lire();
  }

  @override
  Widget build(BuildContext context) {
    if (!_estCloturee(widget.commande) || !_pret) {
      return const SizedBox.shrink();
    }
    final avis = _avis;
    if (avis != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Votre avis',
                    style: GoogleFonts.poppins(
                        fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                  ),
                  const Spacer(),
                  _Etoiles(note: avis.note, taille: 18),
                ],
              ),
              if (avis.commentaire.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  avis.commentaire,
                  style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond),
                ),
              ],
            ],
          ),
        ),
      );
    }
    if (OutilsMenuClient.entier(widget.commande['prestataireId']) == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.amberLight,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            const Icon(Icons.star_border, color: _orEtoile, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Que pensez-vous du service ?',
                style: GoogleFonts.poppins(
                    fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(horizontal: 16),
              ),
              onPressed: _noter,
              child: Text('Noter', style: GoogleFonts.poppins(fontSize: 12)),
            ),
          ],
        ),
      ),
    );
  }
}