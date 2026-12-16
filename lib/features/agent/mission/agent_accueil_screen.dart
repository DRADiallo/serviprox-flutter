// ═══════════════════════════════════════════════════════════════════
// Accueil de l'agent : disponibilité, position, prochaine mission, tournée, profil
// ═══════════════════════════════════════════════════════════════════
//
// Cet écran remplace AgentHomeScreen (que vous gardez, inchangé, comme filet de sécurité).
// Il ne connaît aucun service en particulier : un agent de collecte/livraison (pressing),
// de réparation ou de soins y voit ses missions de la même façon ; seuls les libellés,
// les icônes et les étapes changent, parce qu'ils viennent de la configuration du service.

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/auth_storage.dart';
import '../../../core/services/geo_service.dart';
import '../../auth/login_screen.dart';
import 'agent_missions_liste.dart';
import 'mission_agent_api.dart';
import 'mission_detail_screen.dart';
import 'mission_style.dart';
import 'mission_widgets.dart';
import 'missions_controller.dart';
import 'suivi_position_agent.dart';
import 'tournee_screen.dart';

class AgentAccueilScreen extends StatefulWidget {
  const AgentAccueilScreen({super.key});

  @override
  State<AgentAccueilScreen> createState() => _AgentAccueilScreenState();
}

class _AgentAccueilScreenState extends State<AgentAccueilScreen>
    with WidgetsBindingObserver {
  MissionsController? _c;
  int? _agentId;
  String _prenom = '';
  String _nom = '';
  String _contact = '';

  bool _disponible = true;
  bool _changementDispo = false;
  int _ouvertesAvant = 0;

  int _onglet = 0;
  final Set<int> _visites = <int>{0};
  int _ongletMissionsInitial = 1;
  int _cleMissions = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initialiser();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _c?.removeListener(_surMissions);
    _c?.dispose();
    SuiviPositionAgent.instance.arreter();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _c?.charger(silencieux: true);
      if (SuiviPositionAgent.instance.actif) {
        SuiviPositionAgent.instance.releverEtEnvoyer();
      }
    }
  }

  // ═══ Démarrage ═══

  Future<void> _initialiser() async {
    final id = await AuthStorage.getUserId();
    final prenom = await AuthStorage.getPrenom();
    final nom = await AuthStorage.getNom();
    final contact = await AuthStorage.getEmail();
    if (!mounted) return;
    if (id == null) {
      await _deconnecter();
      return;
    }
    final c = MissionsController(id);
    c.addListener(_surMissions);
    setState(() {
      _agentId = id;
      _prenom = prenom;
      _nom = nom;
      _contact = contact;
      _c = c;
    });
    c.demarrer();
    _lireDisponibilite();
  }

  Future<void> _lireDisponibilite() async {
    final id = _agentId;
    if (id == null) return;
    try {
      final v = await MissionAgentApi.disponibilite(id);
      if (!mounted) return;
      setState(() => _disponible = v);
    } on MissionApiException {
      // On garde la valeur affichée : le prochain rafraîchissement réessaiera.
    }
    _synchroniserSuivi();
  }

  int get _ouvertes => _c == null ? 0 : _c!.missions.where((m) => m.ouverte).length;

  void _surMissions() {
    if (!mounted) return;
    final ouvertes = _ouvertes;
    final avant = _ouvertesAvant;
    _ouvertesAvant = ouvertes;
    if (avant > 0 && ouvertes == 0) {
      // Plus de mission : le serveur a remis l'agent « disponible ».
      _lireDisponibilite();
    } else {
      _synchroniserSuivi();
    }
    setState(() {});
  }

  /// La position n'est suivie que si l'agent est disponible ou en mission.
  void _synchroniserSuivi() {
    final id = _agentId;
    if (id == null) return;
    if (_disponible || _ouvertes > 0) {
      SuiviPositionAgent.instance.demarrer(id);
    } else {
      SuiviPositionAgent.instance.arreter();
    }
    if (mounted) setState(() {});
  }

  // ═══ Actions ═══

  void _message(String texte, {bool erreur = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(texte, style: GoogleFonts.poppins(fontSize: 12)),
        backgroundColor: erreur ? AppColors.red : AppColors.green,
        behavior: SnackBarBehavior.floating,
      ));
  }

  Future<void> _basculer(bool voulu) async {
    final id = _agentId;
    if (id == null || _changementDispo) return;
    setState(() => _changementDispo = true);
    try {
      final v = await MissionAgentApi.changerDisponibilite(id, voulu);
      if (!mounted) return;
      setState(() => _disponible = v);
      _synchroniserSuivi();
      _message(v ? 'Vous êtes disponible' : 'Vous êtes hors service');
    } on MissionApiException catch (e) {
      _message(e.message, erreur: true);
    } finally {
      if (mounted) setState(() => _changementDispo = false);
    }
  }

  Future<void> _confirmerDeconnexion() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Se déconnecter ?',
            style: GoogleFonts.poppins(fontWeight: FontWeight.w700)),
        content: Text(
            'Votre position ne sera plus partagée et vous ne recevrez plus de notifications de mission.',
            style: GoogleFonts.poppins(fontSize: 13)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Annuler')),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Me déconnecter',
                  style: TextStyle(color: AppColors.red))),
        ],
      ),
    );
    if (ok == true) await _deconnecter();
  }

  Future<void> _deconnecter() async {
    SuiviPositionAgent.instance.arreter();
    await AuthStorage.logout();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  void _aller(int onglet, {int? ongletMissions}) {
    setState(() {
      if (ongletMissions != null) {
        _ongletMissionsInitial = ongletMissions;
        _cleMissions++;
      }
      _onglet = onglet;
      _visites.add(onglet);
    });
  }

  String get _initiales {
    final lettres = '$_prenom $_nom'
        .trim()
        .split(' ')
        .where((m) => m.isNotEmpty)
        .take(2)
        .map((m) => m[0].toUpperCase())
        .join();
    return lettres.isEmpty ? 'A' : lettres;
  }

  // ═══ Affichage ═══

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final aAccepter = c.aAccepter.length;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: IndexedStack(
        index: _onglet,
        children: [
          _page(0, () => _ongletAccueil(c)),
          _page(
              1,
              () => AgentMissionsListe(
                    key: ValueKey('missions-$_cleMissions'),
                    controleur: c,
                    ongletInitial: _ongletMissionsInitial,
                  )),
          _page(2, () => TourneeScreen(controleur: c)),
          _page(3, _ongletProfil),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _onglet,
        onDestinationSelected: (i) => _aller(i),
        backgroundColor: Colors.white,
        indicatorColor: AppColors.greenLight,
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home, color: AppColors.green),
            label: 'Accueil',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: aAccepter > 0,
              label: Text('$aAccepter'),
              child: const Icon(Icons.assignment_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: aAccepter > 0,
              label: Text('$aAccepter'),
              child: const Icon(Icons.assignment, color: AppColors.green),
            ),
            label: 'Missions',
          ),
          const NavigationDestination(
            icon: Icon(Icons.route_outlined),
            selectedIcon: Icon(Icons.route, color: AppColors.green),
            label: 'Tournée',
          ),
          const NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person, color: AppColors.green),
            label: 'Profil',
          ),
        ],
      ),
    );
  }

  /// Un onglet n'est construit qu'à sa première visite (la carte de la tournée, en
  /// particulier, ne doit pas interroger le serveur de routage avant d'être ouverte).
  Widget _page(int index, Widget Function() construire) {
    return _visites.contains(index) ? construire() : const SizedBox.shrink();
  }

  // ── Onglet Accueil ──

  Widget _ongletAccueil(MissionsController c) {
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final prochaine = c.prochaine;
        final aAccepter = c.aAccepter;
        return RefreshIndicator(
          onRefresh: () async {
            await c.charger(silencieux: true);
            await _lireDisponibilite();
            if (SuiviPositionAgent.instance.actif) {
              await SuiviPositionAgent.instance.releverEtEnvoyer();
            }
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            children: [
              _entete(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (c.erreur != null) ...[
                      BandeauInfo(
                        icone: Icons.cloud_off_outlined,
                        texte: c.erreur!,
                        couleur: AppColors.red,
                        fond: AppColors.redLight,
                        action: TextButton(
                          onPressed: () => c.charger(),
                          child: const Text('Réessayer'),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    _carteDisponibilite(),
                    const SizedBox(height: 12),
                    _cartePosition(),
                    const SizedBox(height: 16),
                    _statistiques(c),
                    const SizedBox(height: 16),
                    if (aAccepter.isNotEmpty) ...[
                      BandeauInfo(
                        icone: Icons.notifications_active_outlined,
                        texte: aAccepter.length == 1
                            ? '1 mission attend votre réponse.'
                            : '${aAccepter.length} missions attendent votre réponse.',
                        couleur: AppColors.amber,
                        fond: AppColors.amberLight,
                        action: TextButton(
                          onPressed: () => _aller(1, ongletMissions: 0),
                          child: const Text('Répondre'),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    Text('Prochaine mission',
                        style: GoogleFonts.poppins(
                            fontSize: 14, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 10),
                    if (prochaine != null)
                      ValueListenableBuilder<PositionGps?>(
                        valueListenable: SuiviPositionAgent.instance.position,
                        builder: (context, moi, _) => CarteMissionTuile(
                          mission: prochaine,
                          distanceKm:
                              distanceEntre(moi, prochaine.pointCourant?.position),
                          onOuvrir: () =>
                              ouvrirMission(context, prochaine, controleur: c),
                        ),
                      )
                    else
                      _carteVide(c),
                    if (c.actives.length > 1) ...[
                      const SizedBox(height: 10),
                      Center(
                        child: TextButton(
                          onPressed: () => _aller(2),
                          child: Text(
                              'Voir ma tournée (${c.actives.length} missions)',
                              style: GoogleFonts.poppins(fontSize: 12)),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _entete() {
    return Container(
      color: AppColors.green,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
          child: Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: Colors.white.withValues(alpha: 0.2),
                child: Text(_initiales,
                    style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Bonjour,',
                        style: GoogleFonts.poppins(
                            color: Colors.white70, fontSize: 12)),
                    Text(
                      _prenom.isNotEmpty ? _prenom : (_nom.isNotEmpty ? _nom : 'Agent'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Actualiser',
                onPressed: () {
                  _c?.charger();
                  _lireDisponibilite();
                },
                icon: const Icon(Icons.refresh, color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _carteBlanche({required Widget enfant, Color? bordure}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: bordure ?? AppColors.border, width: 0.8),
      ),
      child: enfant,
    );
  }

  Widget _carteDisponibilite() {
    final ouvertes = _ouvertes;
    if (ouvertes > 0) {
      return _carteBlanche(
        bordure: AppColors.primary.withValues(alpha: 0.4),
        enfant: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.directions_run, color: AppColors.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('En mission',
                      style: GoogleFonts.poppins(
                          fontSize: 14, fontWeight: FontWeight.w700)),
                  Text(
                    ouvertes == 1
                        ? 'Vous avez 1 mission à traiter.'
                        : 'Vous avez $ouvertes missions à traiter.',
                    style: GoogleFonts.poppins(
                        fontSize: 12, color: AppColors.textSecond),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return _carteBlanche(
      enfant: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: _disponible ? AppColors.greenLight : const Color(0xFFEEEEEE),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              _disponible ? Icons.check_circle_outline : Icons.pause_circle_outline,
              color: _disponible ? AppColors.green : AppColors.textSecond,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_disponible ? 'Disponible' : 'Hors service',
                    style: GoogleFonts.poppins(
                        fontSize: 14, fontWeight: FontWeight.w700)),
                Text(
                  _disponible
                      ? 'Les prestataires peuvent vous confier des missions.'
                      : 'Vous ne recevrez pas de nouvelle mission.',
                  style: GoogleFonts.poppins(
                      fontSize: 12, color: AppColors.textSecond),
                ),
              ],
            ),
          ),
          if (_changementDispo)
            const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2))
          else
            Switch(
              value: _disponible,
              onChanged: _basculer,
              activeTrackColor: AppColors.green,
            ),
        ],
      ),
    );
  }

  Widget _cartePosition() {
    final suivi = SuiviPositionAgent.instance;
    return AnimatedBuilder(
      animation:
          Listenable.merge([suivi.position, suivi.dernierEnvoi, suivi.probleme]),
      builder: (context, _) {
        IconData icone;
        Color couleur;
        String titre;
        String detail;
        Widget? action;

        if (!suivi.actif) {
          icone = Icons.location_off_outlined;
          couleur = AppColors.textSecond;
          titre = 'Position non partagée';
          detail = 'Elle est partagée quand vous êtes disponible ou en mission.';
        } else if (suivi.probleme.value != null) {
          icone = Icons.location_disabled;
          couleur = AppColors.amber;
          titre = 'Localisation indisponible';
          detail = suivi.probleme.value!;
          action = TextButton(
            onPressed: () => suivi.releverEtEnvoyer(),
            child: const Text('Réessayer'),
          );
        } else if (suivi.position.value == null) {
          icone = Icons.my_location;
          couleur = AppColors.primary;
          titre = 'Localisation en cours…';
          detail = 'Autorisez la localisation si votre téléphone la demande.';
        } else {
          icone = Icons.my_location;
          couleur = AppColors.green;
          titre = 'Position partagée';
          final envoi = suivi.dernierEnvoi.value;
          detail = envoi == null
              ? 'Envoi au serveur en attente.'
              : 'Dernier envoi à ${MissionStyle.heure(envoi)}. Les prestataires et clients suivent votre approche.';
        }

        return _carteBlanche(
          enfant: Row(
            children: [
              Icon(icone, color: couleur),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titre,
                        style: GoogleFonts.poppins(
                            fontSize: 13, fontWeight: FontWeight.w600)),
                    Text(detail,
                        style: GoogleFonts.poppins(
                            fontSize: 11, color: AppColors.textSecond)),
                  ],
                ),
              ),
              if (action != null) action,
            ],
          ),
        );
      },
    );
  }

  Widget _statistiques(MissionsController c) {
    Widget tuile(IconData icone, int valeur, String libelle, Color couleur,
        Color fond, VoidCallback onTap) {
      return Expanded(
        child: Material(
          color: fond,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
              child: Column(
                children: [
                  Icon(icone, color: couleur, size: 20),
                  const SizedBox(height: 4),
                  Text('$valeur',
                      style: GoogleFonts.poppins(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: couleur)),
                  Text(libelle,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.poppins(
                          fontSize: 10, color: AppColors.textSecond)),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        tuile(Icons.notifications_none, c.aAccepter.length, 'À accepter',
            AppColors.amber, AppColors.amberLight,
            () => _aller(1, ongletMissions: 0)),
        const SizedBox(width: 10),
        tuile(Icons.route_outlined, c.actives.length, 'En cours',
            AppColors.green, AppColors.greenLight,
            () => _aller(1, ongletMissions: 1)),
        const SizedBox(width: 10),
        tuile(Icons.task_alt, c.termineesAujourdhui, "Terminées\naujourd'hui",
            AppColors.primary, AppColors.primaryLight,
            () => _aller(1, ongletMissions: 2)),
      ],
    );
  }

  Widget _carteVide(MissionsController c) {
    final chargement = !c.premierChargementFait && c.chargement;
    return _carteBlanche(
      enfant: Column(
        children: [
          const SizedBox(height: 6),
          if (chargement)
            const CircularProgressIndicator()
          else ...[
            const Icon(Icons.inbox_outlined,
                size: 40, color: AppColors.textMuted),
            const SizedBox(height: 8),
            Text('Aucune mission pour le moment',
                style: GoogleFonts.poppins(
                    fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(
              _disponible
                  ? "Restez disponible : vous serez prévenu dès qu'une mission vous est confiée."
                  : 'Passez « Disponible » pour recevoir des missions.',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                  fontSize: 11, color: AppColors.textSecond),
            ),
          ],
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  // ── Onglet Profil ──

  Widget _ongletProfil() {
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Container(
          color: AppColors.green,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 26),
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 36,
                    backgroundColor: Colors.white.withValues(alpha: 0.2),
                    child: Text(_initiales,
                        style: GoogleFonts.poppins(
                            color: Colors.white,
                            fontSize: 26,
                            fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(height: 10),
                  Text('$_prenom $_nom'.trim().isEmpty ? 'Agent' : '$_prenom $_nom'.trim(),
                      style: GoogleFonts.poppins(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w700)),
                  Text('Agent',
                      style: GoogleFonts.poppins(
                          color: Colors.white70, fontSize: 12)),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              _carteBlanche(
                enfant: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ligneProfil(Icons.badge_outlined, 'Identifiant de connexion',
                        _contact.isEmpty ? 'Non renseigné' : _contact),
                    const Divider(height: 24),
                    _ligneProfil(
                        Icons.stars_outlined,
                        'Missions terminées aujourd\'hui',
                        '${_c?.termineesAujourdhui ?? 0}'),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _carteBlanche(
                enfant: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.shield_outlined,
                        color: AppColors.primary, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Votre position est partagée seulement quand l\'application est ouverte '
                        'et que vous êtes disponible ou en mission. Elle n\'est jamais suivie '
                        'quand vous êtes hors service.',
                        style: GoogleFonts.poppins(
                            fontSize: 12,
                            height: 1.4,
                            color: AppColors.textSecond),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _confirmerDeconnexion,
                  icon: const Icon(Icons.logout),
                  label: Text('Se déconnecter',
                      style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.red,
                    side: const BorderSide(color: AppColors.red),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _ligneProfil(IconData icone, String etiquette, String valeur) {
    return Row(
      children: [
        Icon(icone, size: 20, color: AppColors.textSecond),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(etiquette,
                  style: GoogleFonts.poppins(
                      fontSize: 11, color: AppColors.textSecond)),
              Text(valeur,
                  style: GoogleFonts.poppins(
                      fontSize: 13, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ],
    );
  }
}