// lib/features/client/parametres_client_screen.dart
//
// MENU CLIENT : " Parametres "
//
//   APPARENCE      theme clair / sombre / automatique, taille du texte
//   LANGUE         francais, anglais, arabe (l'arabe s'affiche de droite a gauche)
//   NOTIFICATIONS  notifications push de ce telephone (la liste des notifications reste toujours disponible)
//   LOCALISATION   etat de l'autorisation de position (utile pour la carte et l'itineraire)
//   COMPTE         profil, avis, notifications, deconnexion
//   AIDE           quelques questions frequentes
//   A PROPOS       version et projet
//
// Les choix sont memorises par SettingsProvider (theme, langue, notifications) et par PreferencesAffichage
// (taille du texte) ; main.dart les applique a toute l'application (voir enveloppe_app.dart).
// Aucune regle metier ici et aucun if(typeService) : ce sont des reglages d'affichage.
//
// Ce fichier contient aussi deconnecterClient(), utilisee par le menu burger et par cet ecran.

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:memoireserviprox/core/controllers/SettingsProvider.dart';
import 'package:memoireserviprox/core/i18n/texte.dart';
import 'package:memoireserviprox/core/services/notification_service.dart';
import 'package:memoireserviprox/core/theme/enveloppe_app.dart';
import 'package:memoireserviprox/features/auth/login_screen.dart';
import 'package:memoireserviprox/features/client/evaluations_client_screen.dart';
import 'package:memoireserviprox/features/client/menu_client_outils.dart';
import 'package:memoireserviprox/features/client/notifications_client_screen.dart';
import 'package:memoireserviprox/features/client/profil_client_screen.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/services/auth_storage.dart';

// Texte de la version affichee dans " A propos " (la meme que pubspec.yaml)
const String _versionApp = '1.0.0';

// ===================================================================
// DECONNEXION (avec confirmation)
// ===================================================================

/// Demande confirmation, efface la session (les reglages d'affichage sont conserves) et revient a la connexion.
Future<void> deconnecterClient(BuildContext context) async {
  final confirme = await showDialog<bool>(
    context: context,
    builder: (dialogue) => AlertDialog(
      title: Text(
        'Se déconnecter ?',
        style: GoogleFonts.poppins(
            fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
      ),
      content: Text(
        'Vous devrez saisir à nouveau vos identifiants pour retrouver vos commandes.',
        style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogue).pop(false),
          child: Text('Annuler',
              style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond)),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogue).pop(true),
          child: Text('Déconnexion',
              style: GoogleFonts.poppins(
                  fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.red)),
        ),
      ],
    ),
  );
  if (confirme != true || !context.mounted) {
    return;
  }
  NotificationsNonLues.definir(0);
  await AuthStorage.logout();
  if (!context.mounted) {
    return;
  }
  Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const LoginScreen()),
    (route) => false,
  );
}

// ===================================================================
// ETAT DE LA LOCALISATION
// ===================================================================
enum EtatLocalisation { verification, active, refusee, bloquee, serviceCoupe }

class RegleLocalisation {
  RegleLocalisation._();

  /// Etat a afficher d'apres l'autorisation et le service de position du telephone.
  static EtatLocalisation etat(LocationPermission permission, bool serviceActif) {
    if (!serviceActif) {
      return EtatLocalisation.serviceCoupe;
    }
    if (permission == LocationPermission.deniedForever) {
      return EtatLocalisation.bloquee;
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.unableToDetermine) {
      return EtatLocalisation.refusee;
    }
    return EtatLocalisation.active;
  }
}

// ===================================================================
// ECRAN
// ===================================================================
class ParametresClientScreen extends StatefulWidget {
  const ParametresClientScreen({super.key});

  @override
  State<ParametresClientScreen> createState() => _ParametresClientScreenState();
}

class _ParametresClientScreenState extends State<ParametresClientScreen>
    with WidgetsBindingObserver {
  String _nom = '';
  String _email = '';
  EtatLocalisation _localisation = EtatLocalisation.verification;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lireIdentite();
    _verifierLocalisation();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Au retour des reglages du telephone, on relit l'etat de la position.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _verifierLocalisation();
    }
  }

  Future<void> _lireIdentite() async {
    final prenom = await AuthStorage.getPrenom();
    final nom = await AuthStorage.getNom();
    final email = await AuthStorage.getEmail();
    if (!mounted) {
      return;
    }
    setState(() {
      _nom = '$prenom $nom'.trim();
      _email = email;
    });
  }

  Future<void> _verifierLocalisation() async {
    try {
      final serviceActif = await Geolocator.isLocationServiceEnabled();
      final permission = await Geolocator.checkPermission();
      if (!mounted) {
        return;
      }
      setState(() => _localisation = RegleLocalisation.etat(permission, serviceActif));
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() => _localisation = EtatLocalisation.refusee);
    }
  }

  Future<void> _agirSurLocalisation() async {
    try {
      switch (_localisation) {
        case EtatLocalisation.refusee:
          await Geolocator.requestPermission();
          break;
        case EtatLocalisation.serviceCoupe:
          await Geolocator.openLocationSettings();
          break;
        case EtatLocalisation.bloquee:
        case EtatLocalisation.active:
        case EtatLocalisation.verification:
          await Geolocator.openAppSettings();
          break;
      }
    } catch (_) {
      if (mounted) {
        OutilsMenuClient.afficher(
            context, "Impossible d'ouvrir les réglages du téléphone.",
            erreur: true);
      }
    }
    await _verifierLocalisation();
  }

  Future<void> _changerNotifications(SettingsProvider reglages, bool actif) async {
    await reglages.setNotif(actif);
    try {
      if (actif) {
        await FirebaseMessaging.instance.requestPermission();
        await NotificationService.saveFcmTokenAfterLogin();
      } else {
        await FirebaseMessaging.instance.deleteToken();
      }
      if (mounted) {
        OutilsMenuClient.afficher(
          context,
          actif
              ? 'Notifications push activées sur ce téléphone.'
              : 'Notifications push coupées sur ce téléphone. Vous les retrouvez toujours dans l\'écran Notifications.',
        );
      }
    } catch (_) {
      if (mounted) {
        OutilsMenuClient.afficher(
          context,
          'Votre choix est enregistré, mais le téléphone n\'a pas répondu. Il sera pris en compte au prochain démarrage.',
          erreur: true,
        );
      }
    }
  }

  Future<void> _retablirReglages(SettingsProvider reglages) async {
    final confirme = await showDialog<bool>(
      context: context,
      builder: (dialogue) => AlertDialog(
        title: Text(
          'Rétablir les réglages ?',
          style: GoogleFonts.poppins(
              fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
        ),
        content: Text(
          'Thème, langue, taille du texte et notifications reviennent à leur valeur d\'origine. Votre compte et vos commandes ne changent pas.',
          style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogue).pop(false),
            child: Text('Annuler',
                style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogue).pop(true),
            child: Text('Rétablir',
                style: GoogleFonts.poppins(
                    fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primary)),
          ),
        ],
      ),
    );
    if (confirme != true || !mounted) {
      return;
    }
    final notificationsCoupees = !reglages.notifEnabled;
    await reglages.setTheme('system');
    await reglages.setLocale('fr');
    await PreferencesAffichage.instance.definirEchelle(1.0);
    if (notificationsCoupees) {
      await _changerNotifications(reglages, true);
    }
  }

  void _ouvrir(Widget ecran) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ecran));
  }

  // -- Affichage ------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final reglages = context.watch<SettingsProvider>();
    final affichage = PreferencesAffichage.instance;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          'Paramètres',
          style: GoogleFonts.poppins(
              color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          _carteIdentite(),
          const SizedBox(height: 20),
          _titreSection('APPARENCE'),
          _carte([
            _blocTheme(reglages),
            const _Separateur(),
            _blocTailleTexte(affichage),
          ]),
          const SizedBox(height: 20),
          _titreSection('LANGUE'),
          _carte([
            _ligneLangue(reglages, 'fr', 'Français'),
            const _Separateur(),
            _ligneLangue(reglages, 'en', 'English'),
            const _Separateur(),
            _ligneLangue(reglages, 'ar', '\u0627\u0644\u0639\u0631\u0628\u064a\u0629'),
          ]),
          const SizedBox(height: 20),
          _titreSection('NOTIFICATIONS'),
          _carte([
            _LigneReglage(
              icone: Icons.notifications_active_outlined,
              titre: 'Notifications push',
              sousTitre: 'Être prévenu sur ce téléphone quand une commande change d\'étape',
              fin: Switch(
                value: reglages.notifEnabled,
                onChanged: (valeur) => _changerNotifications(reglages, valeur),
              ),
              onTap: () => _changerNotifications(reglages, !reglages.notifEnabled),
            ),
            const _Separateur(),
            _LigneReglage(
              icone: Icons.inbox_outlined,
              titre: 'Mes notifications',
              sousTitre: 'Toutes les notifications reçues',
              fin: const Icon(Icons.chevron_right, color: AppColors.textMuted),
              onTap: () => _ouvrir(const NotificationsClientScreen()),
            ),
          ]),
          const SizedBox(height: 20),
          _titreSection('LOCALISATION'),
          _carte([_ligneLocalisation()]),
          const SizedBox(height: 20),
          _titreSection('COMPTE'),
          _carte([
            _LigneReglage(
              icone: Icons.person_outline,
              titre: 'Modifier mon profil',
              sousTitre: 'Nom, téléphone et adresse',
              fin: const Icon(Icons.chevron_right, color: AppColors.textMuted),
              onTap: () => _ouvrir(const ProfilClientScreen()),
            ),
            const _Separateur(),
            _LigneReglage(
              icone: Icons.star_outline,
              titre: 'Mes évaluations',
              sousTitre: 'Les avis que vous avez laissés',
              fin: const Icon(Icons.chevron_right, color: AppColors.textMuted),
              onTap: () => _ouvrir(const EvaluationsClientScreen()),
            ),
            const _Separateur(),
            _LigneReglage(
              icone: Icons.logout,
              couleur: AppColors.red,
              titre: 'Se déconnecter',
              titreRouge: true,
              onTap: () => deconnecterClient(context),
            ),
          ]),
          const SizedBox(height: 20),
          _titreSection('AIDE'),
          _carte(const [
            _Question(
              question: 'Comment passer une commande ?',
              reponse:
                  "Sur l'accueil, choisissez un service puis un prestataire, décrivez votre commande et indiquez où elle sera déposée ou collectée.",
            ),
            _Separateur(),
            _Question(
              question: 'Comment suivre ma commande ?',
              reponse:
                  "Ouvrez l'onglet Commandes pour voir l'étape en cours. Vous êtes aussi prévenu par une notification à chaque changement.",
            ),
            _Separateur(),
            _Question(
              question: 'Comment payer ?',
              reponse:
                  "Quand le prestataire a confirmé le prix, le bouton de paiement apparaît dans le détail de la commande. Le reçu y reste disponible.",
            ),
            _Separateur(),
            _Question(
              question: 'Comment donner mon avis ?',
              reponse:
                  'Quand une commande est clôturée, touchez "Noter" dans son détail, ou ouvrez "Mes évaluations" dans le menu.',
            ),
          ]),
          const SizedBox(height: 20),
          _carte([
            _LigneReglage(
              icone: Icons.restart_alt,
              titre: 'Rétablir les réglages par défaut',
              sousTitre: 'Thème, langue, taille du texte, notifications',
              onTap: () => _retablirReglages(reglages),
            ),
          ]),
          const SizedBox(height: 20),
          _titreSection('À PROPOS'),
          _carte([
            _LigneReglage(
              icone: Icons.info_outline,
              titre: 'ServiProx',
              sousTitre: 'Application de services de proximité : pressing, réparation, soins',
              fin: Text('Version $_versionApp',
                  style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond)),
            ),
            const _Separateur(),
            const _LigneReglage(
              icone: Icons.school_outlined,
              titre: 'Projet de mémoire',
              sousTitre: 'Master 2 Génie Logiciel - 2026',
            ),
          ]),
        ],
      ),
    );
  }

  // -- Morceaux de l'ecran --------------------------------------------
  Widget _titreSection(String titre) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 4, bottom: 8),
      child: Text(
        titre,
        style: GoogleFonts.poppins(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.8,
          color: AppColors.textSecond,
        ),
      ),
    );
  }

  Widget _carte(List<Widget> enfants) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: enfants),
    );
  }

  Widget _carteIdentite() {
    final parties = _nom.split(' ');
    final initiales = _nom.isEmpty
        ? '?'
        : OutilsMenuClient.initiales(parties.first, parties.length > 1 ? parties.last : '');
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _ouvrir(const ProfilClientScreen()),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 26,
              backgroundColor: AppColors.primaryLight,
              child: Text(
                initiales,
                style: GoogleFonts.poppins(
                    fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.primary),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _nom.isEmpty ? 'Mon compte' : _nom,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                        fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                  ),
                  if (_email.isNotEmpty)
                    Text(
                      _email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond),
                    ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }

  Widget _blocTheme(SettingsProvider reglages) {
    final choix = reglages.themeMode;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Thème',
            style: GoogleFonts.poppins(
                fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _TuileChoix(
                  icone: Icons.light_mode_outlined,
                  libelle: 'Clair',
                  choisi: choix == 'light',
                  onTap: () => reglages.setTheme('light'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _TuileChoix(
                  icone: Icons.dark_mode_outlined,
                  libelle: 'Sombre',
                  choisi: choix == 'dark',
                  onTap: () => reglages.setTheme('dark'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _TuileChoix(
                  icone: Icons.brightness_auto_outlined,
                  libelle: 'Automatique',
                  choisi: choix != 'light' && choix != 'dark',
                  onTap: () => reglages.setTheme('system'),
                ),
              ),
            ],
          ),
          if (choix != 'light' && choix != 'dark')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                "Le thème suit celui de votre téléphone.",
                style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textSecond),
              ),
            ),
        ],
      ),
    );
  }

  Widget _blocTailleTexte(PreferencesAffichage affichage) {
    return ListenableBuilder(
      listenable: affichage,
      builder: (context, _) {
        final echelles = PreferencesAffichage.echelles;
        var index = 1;
        for (var i = 0; i < echelles.length; i++) {
          if ((echelles[i] - affichage.echelleTexte).abs() < 0.01) {
            index = i;
          }
        }
        const noms = ['Petit', 'Normal', 'Grand', 'Très grand'];
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Taille du texte',
                      style: GoogleFonts.poppins(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary),
                    ),
                  ),
                  Text(
                    noms[index],
                    style: GoogleFonts.poppins(
                        fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.primary),
                  ),
                ],
              ),
              Row(
                children: [
                  Text('A',
                      style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond)),
                  Expanded(
                    child: Slider(
                      value: index.toDouble(),
                      min: 0,
                      max: (echelles.length - 1).toDouble(),
                      divisions: echelles.length - 1,
                      activeColor: AppColors.primary,
                      onChanged: (valeur) =>
                          affichage.definirEchelle(echelles[valeur.round()]),
                    ),
                  ),
                  Text('A',
                      style: GoogleFonts.poppins(fontSize: 20, color: AppColors.textSecond)),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _ligneLangue(SettingsProvider reglages, String code, String nom) {
    final choisie = reglages.locale == code;
    return _LigneReglage(
      icone: Icons.language,
      titre: nom,
      fin: Icon(
        choisie ? Icons.check_circle : Icons.radio_button_unchecked,
        color: choisie ? AppColors.primary : AppColors.border,
      ),
      onTap: () => reglages.setLocale(code),
    );
  }

  Widget _ligneLocalisation() {
    String sousTitre;
    String? action;
    switch (_localisation) {
      case EtatLocalisation.active:
        sousTitre = 'Activée : la carte et l\'itinéraire fonctionnent.';
        action = 'Réglages';
        break;
      case EtatLocalisation.refusee:
        sousTitre = 'Refusée : touchez pour autoriser la position.';
        action = 'Autoriser';
        break;
      case EtatLocalisation.bloquee:
        sousTitre = 'Bloquée : autorisez-la dans les réglages du téléphone.';
        action = 'Réglages';
        break;
      case EtatLocalisation.serviceCoupe:
        sousTitre = 'La localisation du téléphone est désactivée.';
        action = 'Activer';
        break;
      case EtatLocalisation.verification:
        sousTitre = 'Vérification...';
        action = null;
        break;
    }
    return _LigneReglage(
      icone: Icons.my_location,
      titre: 'Position de l\'appareil',
      sousTitre: sousTitre,
      fin: action == null
          ? null
          : Text(action,
              style: GoogleFonts.poppins(
                  fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary)),
      onTap: _localisation == EtatLocalisation.verification ? null : _agirSurLocalisation,
    );
  }
}

// ===================================================================
// PETITS WIDGETS
// ===================================================================
class _Separateur extends StatelessWidget {
  const _Separateur();

  @override
  Widget build(BuildContext context) {
    return const Divider(height: 1, thickness: 1, color: AppColors.border);
  }
}

class _LigneReglage extends StatelessWidget {
  final IconData icone;
  final Color couleur;
  final String titre;
  final bool titreRouge;
  final String? sousTitre;
  final Widget? fin;
  final VoidCallback? onTap;

  const _LigneReglage({
    required this.icone,
    required this.titre,
    this.couleur = AppColors.primary,
    this.titreRouge = false,
    this.sousTitre,
    this.fin,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final detail = sousTitre;
    final suite = fin;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: titreRouge ? AppColors.redLight : AppColors.primaryLight,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icone, size: 20, color: couleur),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titre,
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: titreRouge ? AppColors.red : AppColors.textPrimary,
                    ),
                  ),
                  if (detail != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        detail,
                        style: GoogleFonts.poppins(
                            fontSize: 11, height: 1.35, color: AppColors.textSecond),
                      ),
                    ),
                ],
              ),
            ),
            if (suite != null) ...[
              const SizedBox(width: 8),
              suite,
            ],
          ],
        ),
      ),
    );
  }
}

class _TuileChoix extends StatelessWidget {
  final IconData icone;
  final String libelle;
  final bool choisi;
  final VoidCallback onTap;

  const _TuileChoix({
    required this.icone,
    required this.libelle,
    required this.choisi,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        decoration: BoxDecoration(
          color: choisi ? AppColors.primaryLight : AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: choisi ? AppColors.primary : AppColors.border,
            width: choisi ? 1.5 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icone, size: 24, color: choisi ? AppColors.primary : AppColors.textSecond),
            const SizedBox(height: 6),
            Text(
              libelle,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: choisi ? FontWeight.w600 : FontWeight.w500,
                color: choisi ? AppColors.primary : AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Question extends StatelessWidget {
  final String question;
  final String reponse;

  const _Question({required this.question, required this.reponse});

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: const EdgeInsets.symmetric(horizontal: 14),
      childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      title: Text(
        question,
        style: GoogleFonts.poppins(
            fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
      ),
      children: [
        Text(
          reponse,
          style: GoogleFonts.poppins(fontSize: 12, height: 1.45, color: AppColors.textSecond),
        ),
      ],
    );
  }
}