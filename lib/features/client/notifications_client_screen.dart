// lib/features/client/notifications_client_screen.dart
//
// MENU CLIENT : " Notifications "
//
// Routes du serveur (deja en place) :
//   GET    /api/notification/destinataire/{id}   historique complet de l'utilisateur
//   GET    /api/notification/non-lues/{id}       pastille rouge
//   PUT    /api/notification/{id}/lire           une notification lue
//   PUT    /api/notification/toutes-lues/{id}    tout marquer comme lu
//   DELETE /api/notification/{id}                supprimer une notification
//
// COUCHE 1 : une notification n'est liee a aucun service. Le TYPE (PAIEMENT_CONFIRME, PRIX_CONFIRME...)
// ne sert qu'a choisir l'icone et le titre ; un type inconnu garde l'icone neutre.
// Aucun if(typeService).
//
// Ce fichier contient aussi :
//   NotificationsNonLues : le nombre de notifications non lues, partage par le menu et la cloche de l'accueil
//   ouvrirNotificationsDepuisCloche / synchroniserPastilleCloche : la cloche de l'accueil

import 'package:flutter/material.dart' hide Text;
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:memoireserviprox/features/client/client_detail_commande_screen.dart';
import 'package:memoireserviprox/features/client/menu_client_outils.dart';
import 'package:memoireserviprox/core/i18n/texte.dart';

import '../../core/constants/api_constants.dart';
import '../../core/constants/app_colors.dart';
import '../../core/services/commande_notifier.dart';

// ===================================================================
// MODELE
// ===================================================================
class NotificationClient {
  final int id;
  final String type;
  final String message;
  final bool lue;
  final DateTime? date;

  const NotificationClient({
    required this.id,
    required this.type,
    required this.message,
    required this.lue,
    this.date,
  });

  factory NotificationClient.fromJson(Map<String, dynamic> json) {
    return NotificationClient(
      id: OutilsMenuClient.entier(json['id']) ?? 0,
      type: (json['type'] ?? '').toString(),
      message: (json['message'] ?? '').toString(),
      lue: (json['statut'] ?? '').toString().toUpperCase() == 'LU',
      date: OutilsMenuClient.lireDate(json['dateEnvoi']),
    );
  }

  NotificationClient marqueeLue() {
    return NotificationClient(
      id: id,
      type: type,
      message: message,
      lue: true,
      date: date,
    );
  }

  /// Numero de commande cite dans le texte ("... commande #39 ..."), sinon null.
  int? get commandeCitee {
    final trouve = RegExp(r'#\s*(\d+)').firstMatch(message);
    if (trouve == null) {
      return null;
    }
    return int.tryParse(trouve.group(1) ?? '');
  }

  /// Les plus recentes d'abord ; sans date, a la fin ; a date egale, le numero le plus grand d'abord.
  static int plusRecentesEnPremier(NotificationClient a, NotificationClient b) {
    final da = a.date;
    final db = b.date;
    if (da != null && db != null) {
      final comparaison = db.compareTo(da);
      if (comparaison != 0) {
        return comparaison;
      }
    } else if (da != null) {
      return -1;
    } else if (db != null) {
      return 1;
    }
    return b.id.compareTo(a.id);
  }
}

// ===================================================================
// APPARENCE D'UNE NOTIFICATION (selon son type, jamais selon le service)
// ===================================================================
class StyleNotification {
  final IconData icone;
  final Color couleur;
  final Color fond;
  final String? titre;

  const StyleNotification(this.icone, this.couleur, this.fond, this.titre);

  static const Map<String, String> _titres = {
    'COMMANDE_CONFIRMEE': 'Commande confirmée',
    'COMMANDE_CLOTUREE': 'Commande clôturée',
    'PRIX_CONFIRME': 'Prix à confirmer',
    'PAIEMENT_CONFIRME': 'Paiement confirmé',
    'REMBOURSEMENT': 'Remboursement',
    'REMBOURSE': 'Remboursement',
    'AGENT_EN_ROUTE': 'Agent en route',
    'LITIGE_OUVERT': 'Litige ouvert',
    'LITIGE_RESOLU': 'Litige résolu',
    'ECART_DETECTE': 'Écart détecté',
    'COLLECTE_TERMINEE': 'Collecte terminée',
    'MISSION_TERMINEE': 'Mission terminée',
    'LIVRAISON_CONFORME': 'Livraison conforme',
    'RECEPTION_CONFIRMEE': 'Réception confirmée',
    'INTERVENTION_TERMINEE': 'Intervention terminée',
    'DEVIS_RECU': 'Devis reçu',
    'DEVIS_VALIDE': 'Devis validé',
    'DEVIS_REFUSE': 'Devis refusé',
    'CHOIX_LIVRAISON': 'Choix de livraison',
    'BON_GENERE': 'Bon généré',
  };

  static StyleNotification de(String type) {
    final t = type.toUpperCase();
    final titre = _titres[t];

    bool contientUn(List<String> mots) => mots.any((m) => t.contains(m));

    if (contientUn(['LITIGE', 'ECART', 'INCIDENT', 'REFUS'])) {
      return StyleNotification(
          Icons.report_problem_outlined, AppColors.amber, AppColors.amberLight, titre);
    }
    if (contientUn(['REMBOURS'])) {
      return StyleNotification(Icons.undo, AppColors.green, AppColors.greenLight, titre);
    }
    if (contientUn(['PAIEMENT'])) {
      return StyleNotification(
          Icons.payments_outlined, AppColors.green, AppColors.greenLight, titre);
    }
    if (contientUn(['PRIX', 'DEVIS'])) {
      return StyleNotification(
          Icons.sell_outlined, AppColors.primary, AppColors.primaryLight, titre);
    }
    if (contientUn(['EVALUATION'])) {
      return StyleNotification(
          Icons.star_outline, AppColors.amber, AppColors.amberLight, titre);
    }
    if (contientUn(['MISSION', 'AGENT', 'LIVRAISON', 'COLLECTE', 'ROUTE', 'INTERVENTION'])) {
      return StyleNotification(
          Icons.local_shipping_outlined, AppColors.primary, AppColors.primaryLight, titre);
    }
    if (contientUn(['COMPTE'])) {
      return StyleNotification(
          Icons.person_outline, AppColors.purple, AppColors.purpleLight, titre);
    }
    if (contientUn(['COMMANDE', 'RECEPTION', 'CLOTURE', 'CONFIRM', 'BON'])) {
      return StyleNotification(
          Icons.receipt_long_outlined, AppColors.primary, AppColors.primaryLight, titre);
    }
    return StyleNotification(
        Icons.notifications_none, AppColors.textSecond, AppColors.background, titre);
  }
}

// ===================================================================
// NOMBRE DE NON LUES (menu burger, cloche de l'accueil)
// ===================================================================
class NotificationsNonLues {
  NotificationsNonLues._();

  static final ValueNotifier<int> compteur = ValueNotifier<int>(0);

  static void definir(int nombre) {
    compteur.value = nombre < 0 ? 0 : nombre;
  }

  /// Demande au serveur combien de notifications ne sont pas lues. Silencieux en cas d'erreur.
  static Future<void> rafraichir() async {
    try {
      final session = await SessionMenuClient.lire();
      if (session == null) {
        return;
      }
      final r = await http
          .get(
            Uri.parse('${ApiConstants.baseUrl}/notification/non-lues/${session.userId}'),
            headers: session.entetes,
          )
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) {
        return;
      }
      final brut = OutilsMenuClient.lireJson(r);
      if (brut is List) {
        definir(brut.length);
      }
    } catch (_) {
      // La pastille n'affiche pas d'erreur : on garde la valeur precedente.
    }
  }
}

/// Cloche de l'accueil : ouvre les notifications, puis remet la pastille rouge a jour.
Future<void> ouvrirNotificationsDepuisCloche(
    BuildContext context, void Function(bool) pastille) async {
  await Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => const NotificationsClientScreen()),
  );
  pastille(NotificationsNonLues.compteur.value > 0);
}

/// Cloche de l'accueil : a l'ouverture, pastille rouge seulement s'il y a des notifications non lues.
Future<void> synchroniserPastilleCloche(void Function(bool) pastille) async {
  await NotificationsNonLues.rafraichir();
  pastille(NotificationsNonLues.compteur.value > 0);
}

// ===================================================================
// ECRAN
// ===================================================================
class NotificationsClientScreen extends StatefulWidget {
  const NotificationsClientScreen({super.key});

  @override
  State<NotificationsClientScreen> createState() => _NotificationsClientScreenState();
}

class _NotificationsClientScreenState extends State<NotificationsClientScreen> {
  bool _chargement = true;
  String? _erreur;
  List<NotificationClient> _liste = [];
  VoidCallback? _ecouteFcm;

  @override
  void initState() {
    super.initState();
    _charger();
    // Une notification poussee (commande, prix...) rafraichit la liste sans que le client fasse rien.
    _ecouteFcm = () => _charger(silencieux: true);
    commandeRefreshTrigger.addListener(_ecouteFcm!);
  }

  @override
  void dispose() {
    final ecoute = _ecouteFcm;
    if (ecoute != null) {
      commandeRefreshTrigger.removeListener(ecoute);
    }
    super.dispose();
  }

  int get _nonLues => _liste.where((n) => !n.lue).length;

  // -- Chargement -----------------------------------------------------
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
      final r = await http
          .get(
            Uri.parse('${ApiConstants.baseUrl}/notification/destinataire/${session.userId}'),
            headers: session.entetes,
          )
          .timeout(const Duration(seconds: 20));
      if (!mounted) {
        return;
      }
      if (r.statusCode == 200) {
        final brut = OutilsMenuClient.lireJson(r);
        final liste = <NotificationClient>[];
        if (brut is List) {
          for (final element in brut) {
            if (element is Map) {
              liste.add(NotificationClient.fromJson(Map<String, dynamic>.from(element)));
            }
          }
        }
        liste.sort(NotificationClient.plusRecentesEnPremier);
        setState(() {
          _liste = liste;
          _chargement = false;
          _erreur = null;
        });
        NotificationsNonLues.definir(liste.where((n) => !n.lue).length);
      } else {
        setState(() {
          _chargement = false;
          if (!silencieux || _liste.isEmpty) {
            _erreur = 'Impossible de charger les notifications (code ${r.statusCode}).';
          }
        });
      }
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _chargement = false;
        if (!silencieux || _liste.isEmpty) {
          _erreur = 'Connexion impossible. Vérifiez votre réseau puis réessayez.';
        }
      });
    }
  }

  // -- Actions --------------------------------------------------------
  Future<void> _marquerLue(NotificationClient n) async {
    if (n.lue) {
      return;
    }
    setState(() {
      _liste = _liste.map((x) => x.id == n.id ? x.marqueeLue() : x).toList();
    });
    NotificationsNonLues.definir(_nonLues);
    try {
      final session = await SessionMenuClient.lire();
      if (session == null) {
        return;
      }
      await http
          .put(
            Uri.parse('${ApiConstants.baseUrl}/notification/${n.id}/lire'),
            headers: session.entetes,
          )
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      // Le serveur rattrapera au prochain chargement.
    }
  }

  Future<void> _toutMarquerLu() async {
    setState(() {
      _liste = _liste.map((x) => x.lue ? x : x.marqueeLue()).toList();
    });
    NotificationsNonLues.definir(0);
    try {
      final session = await SessionMenuClient.lire();
      if (session == null) {
        return;
      }
      final r = await http
          .put(
            Uri.parse('${ApiConstants.baseUrl}/notification/toutes-lues/${session.userId}'),
            headers: session.entetes,
          )
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200 && mounted) {
        OutilsMenuClient.afficher(context, 'Le serveur n\'a pas pu tout marquer comme lu.',
            erreur: true);
        _charger(silencieux: true);
      }
    } catch (_) {
      if (mounted) {
        OutilsMenuClient.afficher(context, 'Connexion impossible. Réessayez.', erreur: true);
        _charger(silencieux: true);
      }
    }
  }

  Future<bool> _supprimerSurLeServeur(NotificationClient n) async {
    try {
      final session = await SessionMenuClient.lire();
      if (session == null) {
        return false;
      }
      final r = await http
          .delete(
            Uri.parse('${ApiConstants.baseUrl}/notification/${n.id}'),
            headers: session.entetes,
          )
          .timeout(const Duration(seconds: 15));
      if (r.statusCode == 200 || r.statusCode == 204) {
        return true;
      }
      // Deja supprimee ailleurs, ou erreur : on recharge pour montrer l'etat reel.
      _charger(silencieux: true);
      return false;
    } catch (_) {
      return false;
    }
  }

  void _ouvrir(NotificationClient n) {
    _marquerLue(n);
    final commande = n.commandeCitee;
    if (commande != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ClientDetailCommandeScreen(commandeId: commande),
        ),
      );
    }
  }

  // -- Construction de la liste : en-tetes de jour + notifications ----
  List<Object> _lignes() {
    final lignes = <Object>[];
    final maintenant = DateTime.now();
    String? dernierJour;
    for (final n in _liste) {
      final date = n.date;
      final jour = date == null ? 'Date inconnue' : OutilsMenuClient.libelleJour(date, maintenant);
      if (jour != dernierJour) {
        lignes.add(jour);
        dernierJour = jour;
      }
      lignes.add(n);
    }
    return lignes;
  }

  // -- Affichage ------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          'Notifications',
          style: GoogleFonts.poppins(
              color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
        ),
        actions: [
          if (_nonLues > 0)
            IconButton(
              tooltip: tr(context, 'Tout marquer comme lu'),
              icon: const Icon(Icons.done_all, color: Colors.white),
              onPressed: _toutMarquerLu,
            ),
        ],
      ),
      body: _corps(),
    );
  }

  Widget _corps() {
    if (_chargement && _liste.isEmpty) {
      return const Center(child: CircularProgressIndicator(color: AppColors.primary));
    }
    if (_erreur != null && _liste.isEmpty) {
      return _vueErreur(_erreur!);
    }
    if (_liste.isEmpty) {
      return RefreshIndicator(
        color: AppColors.primary,
        onRefresh: () => _charger(silencieux: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 120),
            const Icon(Icons.notifications_none, size: 56, color: AppColors.textMuted),
            const SizedBox(height: 12),
            Text(
              'Aucune notification pour le moment',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                  fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                'Vous serez prévenu ici dès qu\'une commande avance : prix à confirmer, paiement, livraison...',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond),
              ),
            ),
          ],
        ),
      );
    }

    final lignes = _lignes();
    final nonLues = _nonLues;
    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () => _charger(silencieux: true),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        itemCount: lignes.length + (nonLues > 0 ? 1 : 0),
        itemBuilder: (context, index) {
          if (nonLues > 0) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  nonLues == 1 ? '1 notification non lue' : '$nonLues notifications non lues',
                  style: GoogleFonts.poppins(
                      fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary),
                ),
              );
            }
            index -= 1;
          }
          final ligne = lignes[index];
          if (ligne is String) {
            return Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 8),
              child: Text(
                ligne,
                style: GoogleFonts.poppins(
                    fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSecond),
              ),
            );
          }
          final notif = ligne as NotificationClient;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Dismissible(
              key: ValueKey('notif_${notif.id}'),
              direction: DismissDirection.endToStart,
              background: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 20),
                decoration: BoxDecoration(
                  color: AppColors.redLight,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.delete_outline, color: AppColors.red),
              ),
              confirmDismiss: (direction) async {
                final reussi = await _supprimerSurLeServeur(notif);
                if (!reussi && mounted) {
                  OutilsMenuClient.afficher(context, 'Suppression impossible. Réessayez.',
                      erreur: true);
                }
                return reussi;
              },
              onDismissed: (direction) {
                setState(() {
                  _liste = _liste.where((x) => x.id != notif.id).toList();
                });
                NotificationsNonLues.definir(_nonLues);
              },
              child: _CarteNotification(notif: notif, onTap: () => _ouvrir(notif)),
            ),
          );
        },
      ),
    );
  }

  Widget _vueErreur(String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off, size: 48, color: AppColors.textMuted),
            const SizedBox(height: 12),
            Text(
              message,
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
}

// ===================================================================
// UNE NOTIFICATION
// ===================================================================
class _CarteNotification extends StatelessWidget {
  final NotificationClient notif;
  final VoidCallback onTap;

  const _CarteNotification({required this.notif, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final style = StyleNotification.de(notif.type);
    final commande = notif.commandeCitee;
    final date = notif.date;
    final heure = date == null ? '' : OutilsMenuClient.heure(date);

    return Material(
      color: notif.lue ? AppColors.surface : AppColors.primaryLight,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: notif.lue ? AppColors.border : AppColors.primary.withValues(alpha: 0.25),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: style.fond,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(style.icone, color: style.couleur, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (style.titre != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          style.titre!,
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            fontWeight: notif.lue ? FontWeight.w500 : FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    Text(
                      notif.message,
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        height: 1.35,
                        color: notif.lue ? AppColors.textSecond : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        if (heure.isNotEmpty)
                          Text(
                            heure,
                            style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textMuted),
                          ),
                        if (commande != null) ...[
                          if (heure.isNotEmpty) const SizedBox(width: 10),
                          Text(
                            'Voir la commande #$commande',
                            style: GoogleFonts.poppins(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                          const Icon(Icons.chevron_right, size: 16, color: AppColors.primary),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (!notif.lue)
                Container(
                  margin: const EdgeInsets.only(top: 4, left: 8),
                  width: 9,
                  height: 9,
                  decoration: const BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}