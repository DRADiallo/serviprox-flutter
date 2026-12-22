// lib/features/home/recemment_utilises.dart
//
// SECTION "RECEMMENT UTILISES" DE L'ACCUEIL DU CLIENT
// ----------------------------------------------------
// Elle remplace les 2 cartes d'exemple ecrites en dur dans home_screen.dart
// ("Pressing Medina Express" et "Tech Repair Plateau", les memes pour tous les clients).
//
// Ce que la section montre : les prestataires chez qui le client a commande en dernier.
//   * une carte par prestataire, avec SA commande la plus recente ; les plus recentes d'abord ; 3 au plus ;
//   * les commandes annulees ne comptent pas (le prestataire n'a pas ete utilise) ;
//   * chaque carte donne : nom, service, quand, note moyenne, statut de cette commande.
//
// Toucher une carte :
//   * commande terminee (Cloturee) -> la fiche du prestataire, pour commander a nouveau ;
//   * toute autre commande -> le detail de la commande, pour la suivre.
// "Voir tout" -> onglet Commandes (la fonction onVoirTout est branchee par l'accueil).
//
// La regle de choix (choisirRecents) est la couche 1 du modele : elle ne regarde jamais le type de service.
// Le type de service ne sert qu'a l'AFFICHAGE (libelle et couleur) et vient du serveur.
//
// Donnees : GET /commande/client/{id} (commandes du client) et GET /vitrine/prestataires (note, service, fiche).
// Si la vitrine ne repond pas, les cartes s'affichent quand meme, sans note ni service.
//
// Langues : comme tous les ecrans, les textes sont ecrits en FRANCAIS et traduits par le dictionnaire central
// de lib/core/i18n (traductions_en.dart, et traductions_ar.dart s'il existe). Le widget Text de texte.dart traduit
// a l'affichage ; tr(context, '...') sert pour un texte compose dans le code (service, date). Un texte absent du
// dictionnaire reste en francais : rien ne plante. Pour traduire un nouveau texte : une ligne dans le dictionnaire.

import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:memoireserviprox/core/i18n/texte.dart';
import 'package:memoireserviprox/features/client/Fiche_prestataire_screen.dart';
import 'package:memoireserviprox/features/client/client_detail_commande_screen.dart';
import 'package:memoireserviprox/features/commande/date_heure_commande.dart';

import '../../core/constants/api_constants.dart';
import '../../core/constants/app_colors.dart';
import '../../core/services/auth_storage.dart';

/// "EN_REPASSAGE" -> "En repassage" : le statut libre d'un service est affiche tel quel, en plus lisible.
String _lisible(String brut) {
  final s = brut.trim().replaceAll('_', ' ').toLowerCase();
  if (s.isEmpty) {
    return '';
  }
  return s[0].toUpperCase() + s.substring(1);
}

String _deux(int n) => n.toString().padLeft(2, '0');

/// "Pressing Medina Express" -> "PM" ; un seul mot -> ses 2 premieres lettres.
String _initiales(String nom) {
  final mots = nom
      .trim()
      .split(RegExp(r'\s+'))
      .where((m) => m.isNotEmpty)
      .toList();
  if (mots.isEmpty) {
    return '?';
  }
  if (mots.length >= 2) {
    return (String.fromCharCode(mots[0].runes.first) +
            String.fromCharCode(mots[1].runes.first))
        .toUpperCase();
  }
  return String.fromCharCodes(mots[0].runes.take(2)).toUpperCase();
}

// ---------------------------------------------------------------------------
// Couleurs du badge de statut (les memes que la liste "Commandes")
// ---------------------------------------------------------------------------
class _Statut {
  const _Statut(this.couleur, this.fond);

  final Color couleur;
  final Color fond;
}

_Statut _statutDe(String statut) {
  switch (statut) {
    case 'CONFIRMEE':
    case 'CLOTUREE':
      return const _Statut(AppColors.green, AppColors.greenLight);
    case 'EN_COURS':
      return const _Statut(AppColors.amber, AppColors.amberLight);
    case 'LITIGE':
      return const _Statut(Colors.orange, Color(0xFFFFF3E0));
    case 'CREE':
    case 'EN_COLLECTE':
    case 'ATTENTE_PAIEMENT':
    case 'EN_LIVRAISON':
      return const _Statut(AppColors.primary, AppColors.primaryLight);
    default:
      return const _Statut(Colors.grey, AppColors.background);
  }
}

/// Libelle francais d'un statut de commande : le Text le traduit avec le dictionnaire (les memes textes que la
/// liste "Commandes"). Un statut libre d'un service ("EN_REPASSAGE") est affiche tel quel, en plus lisible.
String _libelleStatut(String statut) {
  switch (statut) {
    case 'CREE':
      return 'En attente';
    case 'CONFIRMEE':
      return 'Confirmée';
    case 'EN_COLLECTE':
      return 'Collecte';
    case 'EN_COURS':
      return 'En cours';
    case 'ATTENTE_PAIEMENT':
      return 'À payer';
    case 'EN_LIVRAISON':
      return 'Livraison';
    case 'CLOTUREE':
      return 'Clôturée';
    case 'LITIGE':
      return 'Litige';
    default:
      return _lisible(statut);
  }
}

// ---------------------------------------------------------------------------
// REGLE (couche 1) : une carte par prestataire = sa commande la plus recente ;
// les plus recentes d'abord ; [max] cartes au plus. Aucune condition sur le type de service.
// ---------------------------------------------------------------------------
List<Map<String, dynamic>> choisirRecents(List<dynamic> commandes,
    {int max = 3}) {
  final candidates = <Map<String, dynamic>>[];
  for (final c in commandes) {
    if (c is! Map) {
      continue;
    }
    final m = Map<String, dynamic>.from(c);
    if (m['prestataireId'] == null) {
      continue;
    }
    if ('${m['statut']}' == 'ANNULEE') {
      continue;
    }
    candidates.add(m);
  }

  DateTime quand(Map<String, dynamic> m) =>
      DateHeureCommande.lire(m['dateHeureCommande']) ??
      DateHeureCommande.lire(m['dateCommande']) ??
      DateTime.fromMillisecondsSinceEpoch(0);
  num numero(Map<String, dynamic> m) => m['id'] is num ? m['id'] as num : 0;

  candidates.sort((a, b) {
    final d = quand(b).compareTo(quand(a));
    return d != 0 ? d : numero(b).compareTo(numero(a));
  });

  final vus = <String>{};
  final choisies = <Map<String, dynamic>>[];
  for (final m in candidates) {
    if (vus.add('${m['prestataireId']}')) {
      choisies.add(m);
      if (choisies.length >= max) {
        break;
      }
    }
  }
  return choisies;
}

// ---------------------------------------------------------------------------
// La section (titre, "Voir tout" et les cartes)
// ---------------------------------------------------------------------------
class RecemmentUtilises extends StatefulWidget {
  const RecemmentUtilises({
    super.key,
    required this.onVoirTout,
    this.services = const <Map<String, dynamic>>[],
    this.couleurService,
  });

  /// Appelee par le bouton "Voir tout" (l'accueil ouvre l'onglet Commandes).
  final VoidCallback onVoirTout;

  /// Les services actifs de l'accueil : {typeService, labelAffiche}. Sert au libelle du service.
  final List<Map<String, dynamic>> services;

  /// Couleur de l'avatar selon le type de service (la meme que la carte du service sur l'accueil).
  final Color Function(String typeService)? couleurService;

  @override
  State<RecemmentUtilises> createState() => _RecemmentUtilisesState();
}

class _RecemmentUtilisesState extends State<RecemmentUtilises> {
  bool _chargement = true;
  bool _erreur = false;
  List<Map<String, dynamic>> _cartes = <Map<String, dynamic>>[];
  Map<String, Map<String, dynamic>> _vitrine = <String, Map<String, dynamic>>{};

  @override
  void initState() {
    super.initState();
    _charger();
  }

  /// La vitrine donne la note moyenne, le type de service et la fiche. Elle ne leve jamais d'erreur :
  /// si elle ne repond pas, on renvoie une liste vide et les cartes s'affichent sans ces details.
  Future<Map<String, Map<String, dynamic>>> _lireVitrine(
      Map<String, String> entetes) async {
    final sortie = <String, Map<String, dynamic>>{};
    try {
      final r = await http
          .get(Uri.parse('${ApiConstants.baseUrl}/vitrine/prestataires'),
              headers: entetes)
          .timeout(const Duration(seconds: 12));
      if (r.statusCode == 200) {
        final data = jsonDecode(utf8.decode(r.bodyBytes));
        if (data is List) {
          for (final p in data) {
            if (p is Map && p['id'] != null) {
              sortie['${p['id']}'] = Map<String, dynamic>.from(p);
            }
          }
        }
      }
    } catch (_) {
      // sans la vitrine : pas de note ni de service, mais les cartes restent
    }
    return sortie;
  }

  Future<void> _charger({bool silencieux = false}) async {
    if (!silencieux && mounted) {
      setState(() {
        _chargement = true;
        _erreur = false;
      });
    }
    try {
      final token = await AuthStorage.getToken();
      final userId = await AuthStorage.getUserId();
      if (token == null || userId == null) {
        if (mounted) {
          setState(() {
            _cartes = <Map<String, dynamic>>[];
            _chargement = false;
          });
        }
        return;
      }
      final entetes = <String, String>{'Authorization': 'Bearer $token'};
      final vitrineEnCours = _lireVitrine(entetes);
      final r = await http
          .get(Uri.parse('${ApiConstants.commandes}/client/$userId'),
              headers: entetes)
          .timeout(const Duration(seconds: 12));
      final vitrine = await vitrineEnCours;
      if (!mounted) {
        return;
      }
      if (r.statusCode != 200) {
        if (!silencieux) {
          setState(() {
            _erreur = true;
            _chargement = false;
          });
        }
        return;
      }
      final data = jsonDecode(utf8.decode(r.bodyBytes));
      setState(() {
        _cartes = choisirRecents(data is List ? data : <dynamic>[]);
        _vitrine = vitrine;
        _erreur = false;
        _chargement = false;
      });
    } catch (_) {
      if (mounted && !silencieux) {
        setState(() {
          _erreur = true;
          _chargement = false;
        });
      }
    }
  }

  // ---- libelles ------------------------------------------------------------

  /// Libelle du service : celui que le serveur donne a l'accueil (labelAffiche), en francais ; tr() le traduit.
  String _libelleService(String typeService) {
    final t = typeService.toLowerCase();
    var libelle = '';
    for (final s in widget.services) {
      if ('${s['typeService'] ?? ''}'.toLowerCase() == t) {
        libelle = '${s['labelAffiche'] ?? ''}'.trim();
        break;
      }
    }
    if (libelle.isEmpty) {
      libelle = _lisible(typeService);
    }
    return libelle;
  }

  /// "14h32" en francais, "14:32" dans les autres langues.
  String _heure(BuildContext context, DateTime dt) => langueDe(context) == 'fr'
      ? '${_deux(dt.hour)}h${_deux(dt.minute)}'
      : '${_deux(dt.hour)}:${_deux(dt.minute)}';

  /// "Hier 14h32", "Il y a 3 jours", "11/12/2026"... (deja traduit avec le dictionnaire).
  String _quand(BuildContext context, Map<String, dynamic> c) {
    final dt = DateHeureCommande.lire(c['dateHeureCommande']) ??
        DateHeureCommande.lire(c['dateCommande']);
    if (dt == null) {
      return '';
    }
    final aHeure =
        RegExp(r'\d{1,2}:\d{2}').hasMatch('${c['dateHeureCommande'] ?? ''}');
    final heure = aHeure ? ' ${_heure(context, dt)}' : '';
    final auj = DateTime.now();
    final jours = DateTime.utc(auj.year, auj.month, auj.day)
        .difference(DateTime.utc(dt.year, dt.month, dt.day))
        .inDays;
    if (jours <= 1) {
      final mot = jours <= 0 ? tr(context, "Aujourd'hui") : tr(context, 'Hier');
      return '$mot$heure';
    }
    if (jours == 2) {
      return tr(context, 'Il y a 2 jours');
    }
    if (jours < 7) {
      return tr(context, 'Il y a $jours jours');
    }
    return '${_deux(dt.day)}/${_deux(dt.month)}/${dt.year}';
  }

  /// "4.8" ; null si le prestataire n'a pas encore de note (on n'affiche alors pas d'etoile).
  String? _note(Map<String, dynamic>? fiche) {
    final brut = fiche?['noteMoyenne'];
    final n = brut is num ? brut : num.tryParse('${brut ?? ''}');
    if (n == null || n <= 0) {
      return null;
    }
    return n.toStringAsFixed(1);
  }

  // ---- navigation ----------------------------------------------------------

  /// La fiche du prestataire attend les memes champs que depuis la liste de la vitrine.
  Map<String, dynamic> _pourFiche(Map<String, dynamic> p) {
    final disponible = p['disponible'] as bool? ?? true;
    final ouvert = (p['ouvert'] ?? p['disponible']) as bool? ?? true;
    final libelle = (p['horaireLibelle'] ?? '').toString().trim();
    final String pastille = !disponible
        ? 'Indisponible actuellement'
        : '${ouvert ? 'Ouvert' : 'Ferm\u00e9'}${libelle.isEmpty ? '' : ' \u00b7 $libelle'}';
    return <String, dynamic>{
      ...p,
      'moyenneNotes': p['noteMoyenne'] ?? p['moyenneNotes'] ?? 0,
      'pastille': pastille,
    };
  }

  void _ouvrir(Map<String, dynamic> c, Map<String, dynamic>? fiche) {
    final termine = '${c['statut'] ?? ''}' == 'CLOTUREE';
    final id = c['id'] is num ? (c['id'] as num).toInt() : null;
    final Widget? page = (termine && fiche != null)
        ? FichePrestataireScreen(prestataire: _pourFiche(fiche))
        : (id != null ? ClientDetailCommandeScreen(commandeId: id) : null);
    if (page == null) {
      return;
    }
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page))
        .then((_) {
      if (mounted) {
        _charger(silencieux: true);
      }
    });
  }

  // ---- affichage -----------------------------------------------------------

  Widget _boite({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border, width: 0.5),
      ),
      child: child,
    );
  }

  Widget _carte(BuildContext context, Map<String, dynamic> c) {
    final fiche = _vitrine['${c['prestataireId']}'];

    var nom = '${c['nomPrestataire'] ?? ''}'.trim();
    if (nom.isEmpty) {
      nom = '${fiche?['nomCommercial'] ?? ''}'.trim();
    }
    if (nom.isEmpty) {
      nom = 'Prestataire';
    }

    final typeService = '${fiche?['typeService'] ?? ''}'.trim();
    final service =
        typeService.isEmpty ? '' : tr(context, _libelleService(typeService));
    final sousTitre = <String>[service, _quand(context, c)]
        .where((s) => s.isNotEmpty)
        .join(' \u00b7 ');

    var couleur = AppColors.primary;
    if (typeService.isNotEmpty && widget.couleurService != null) {
      couleur = widget.couleurService!(typeService);
    }

    final statut = '${c['statut'] ?? ''}';
    final st = _statutDe(statut);
    final etiquette = _libelleStatut(statut);
    final note = _note(fiche);

    return GestureDetector(
      onTap: () => _ouvrir(c, fiche),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border, width: 0.5),
        ),
        child: Row(
          children: [
            // Avatar avec les initiales du prestataire
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: couleur,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: Text(
                  _initiales(nom),
                  style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),

            // Nom + service et date
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    nom,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  if (sousTitre.isNotEmpty)
                    // service et date sont deja traduits : Text.rich ne les retraduit pas
                    Text.rich(
                      TextSpan(text: sousTitre),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        color: AppColors.textSecond,
                      ),
                    ),
                ],
              ),
            ),

            // Note + statut de la commande
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (note != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.star_rounded,
                          color: Colors.amber, size: 14),
                      Text(
                        note,
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                if (note != null) const SizedBox(height: 4),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: st.fond,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    etiquette,
                    maxLines: 1,
                    style: GoogleFonts.poppins(
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                      color: st.couleur,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 6),
            const Icon(Icons.arrow_forward_ios,
                size: 12, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }

  List<Widget> _corps(BuildContext context) {
    if (_chargement) {
      return const <Widget>[
        Padding(
          padding: EdgeInsets.symmetric(vertical: 18),
          child: Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
      ];
    }
    if (_erreur) {
      return <Widget>[
        _boite(
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Impossible de charger vos commandes récentes.',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: AppColors.textSecond,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => _charger(),
                child: Text(
                  'Réessayer',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ];
    }
    if (_cartes.isEmpty) {
      return <Widget>[
        _boite(
          child: Row(
            children: [
              const Icon(Icons.receipt_long_outlined,
                  size: 20, color: AppColors.textMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Vos commandes récentes apparaîtront ici.',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: AppColors.textSecond,
                  ),
                ),
              ),
            ],
          ),
        ),
      ];
    }
    final cartes = <Widget>[];
    for (var i = 0; i < _cartes.length; i++) {
      if (i > 0) {
        cartes.add(const SizedBox(height: 8));
      }
      cartes.add(_carte(context, _cartes[i]));
    }
    return cartes;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Récemment utilisés',
                style: GoogleFonts.poppins(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            TextButton(
              onPressed: widget.onVoirTout,
              child: Text(
                'Voir tout',
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  color: AppColors.primary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ..._corps(context),
      ],
    );
  }
}