// ============================================================
// PrestataireHomeScreen.dart
//
// RÔLE : Tableau de bord principal du prestataire
//        (Accueil, Commandes, Agents, Profil)
//
// Navigation depuis :
//   - SplashScreen  → const PrestataireHomeScreen()
//   - OtpScreen     → const PrestataireHomeScreen()
//
// Données chargées depuis AuthStorage + API backend
// SÉCURITÉ : JWT Bearer token sur TOUS les appels HTTP
// ============================================================

import 'package:flutter/material.dart' hide Text;
import 'package:memoireserviprox/core/i18n/texte.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:memoireserviprox/features/prestataire/profil_prestataire_screen.dart';
//import 'package:memoireserviprox/core/i18n/texte.dart' hide Text;
import 'dart:convert';

import '../../core/constants/app_colors.dart';
import '../../core/constants/api_constants.dart';
import '../../core/services/auth_storage.dart';
import 'prestataire_commandes_screen.dart';
import 'prestataire_agents_screen.dart';
import 'prestataire_statistiques_screen.dart';
import 'parametres_screen.dart';
import 'ConfigurerServiceScreen.dart';
import 'vitrine_service_screen.dart';
import 'deconnexion_prestataire.dart';

class PrestataireHomeScreen extends StatefulWidget {
  const PrestataireHomeScreen({super.key});

  @override
  State<PrestataireHomeScreen> createState() =>
      _PrestataireHomeScreenState();
}

class _PrestataireHomeScreenState
    extends State<PrestataireHomeScreen> {

  // ── Onglet actif ===================
  int _selectedIndex = 0;

  // ── Données utilisateur ===========
  String _prenom      = '';
  String _nom         = '';
  String _email       = '';
  String _adresse     = 'Dakar, Sénégal';
  String _typeService = '';
  int    _userId      = 0;

  // ── Config prestataire ────────────────────────────
  bool   _avecAgent   = false;
  bool   _disponible  = true;

  // ── Statistiques commandes ────────────────────────
  int    _totalCommandes    = 0;
  int    _enCours           = 0;
  int    _terminees         = 0;
  int    _nouvelles         = 0;

  // ── Chargement =====================
  bool   _isLoading   = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  // ============================================================
  // CHARGEMENT PRINCIPAL
  // ============================================================
  Future<void> _loadData() async {
    setState(() => _isLoading = true);

    // 1. Lire les infos locales (sans réseau)
    final prenom      = await AuthStorage.getPrenom();
    final nom         = await AuthStorage.getNom();
    final email       = await AuthStorage.getEmail();
    final adresse     = await AuthStorage.getAdresse();
    final typeService = await AuthStorage.getTypeService();
    final userId      = await AuthStorage.getUserId();

    if (!mounted) return;
    setState(() {
      _prenom      = prenom;
      _nom         = nom;
      _email       = email;
      _adresse     = adresse.isEmpty ? 'Dakar, Sénégal' : adresse;
      _typeService = typeService;
      _userId      = userId ?? 0;
    });

    // 2. Charger depuis le backend (en parallèle)
    final token = await AuthStorage.getToken();
    if (token == null || token.isEmpty) {
      setState(() => _isLoading = false);
      return;
    }

    await Future.wait([
      _loadConfig(token),
      _loadCommandes(token),
    ]);

    if (mounted) setState(() => _isLoading = false);
  }

  // ============================================================
  // CONFIG PRESTATAIRE  —  GET /api/prestataire/config/{id}
  //============================================================
  Future<void> _loadConfig(String token) async {
    if (_userId == 0) return;
    try {
      final uri = Uri.parse(
        '${ApiConstants.prestataireConfig}/$_userId',
      );
      final response = await http.get(uri, headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      }).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final typeFromConfig = data['typeService'] as String? ?? '';
        if (mounted) {
          setState(() {
            _avecAgent  = data['avecAgent']  as bool? ?? false;
            _disponible = data['disponible'] as bool? ?? true;
            if (typeFromConfig.isNotEmpty && _typeService.isEmpty) {
              _typeService = typeFromConfig;
            }
          });
          // Mettre à jour le type service local si nécessaire
          if (typeFromConfig.isNotEmpty) {
            await AuthStorage.saveTypeService(typeFromConfig);
          }
        }
      }
    } catch (_) {
      // Config pas encore créée → normal pour un nouveau prestataire
    }
  }

  // ============================================================
  // COMMANDES  —  GET /api/commande/prestataire/{id}
  // ============================================================
  Future<void> _loadCommandes(String token) async {
    if (_userId == 0) return;
    try {
      final uri = Uri.parse(
        '${ApiConstants.commandes}/prestataire/$_userId',
      );
      final response = await http.get(uri, headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      }).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final List<dynamic> commandes = json.decode(response.body);
        final total     = commandes.length;
        final nouvelles = commandes.where((c) =>
            c['statut'] == 'CREE').length;
        final enCours   = commandes.where((c) =>
            ['CONFIRMEE','EN_VERIFICATION','EN_TRAITEMENT',
             'TRAITEMENT_TERMINE','EN_LIVRAISON']
                .contains(c['statut'])).length;
        final terminees = commandes.where((c) =>
            ['TERMINEE','CLOTUREE','PAIEMENT_RECU']
                .contains(c['statut'])).length;

        if (mounted) {
          setState(() {
            _totalCommandes = total;
            _nouvelles      = nouvelles;
            _enCours        = enCours;
            _terminees      = terminees;
          });
        }
      }
    } catch (_) {}
  }

  // ============================================================
  // TOGGLE DISPONIBILITÉ
  // PUT /api/prestataire/config/{id}/disponibilite
  // ============================================================
  Future<void> _toggleDisponibilite(bool value) async {
    final token = await AuthStorage.getToken();
    if (token == null) return;
    try {
      final uri = Uri.parse(
        '${ApiConstants.prestataireConfig}/$_userId/disponibilite?disponible=$value',
      );
      final response = await http.put(uri, headers: {
        'Authorization': 'Bearer $token',
      }).timeout(const Duration(seconds: 8));
      if (response.statusCode == 200 && mounted) {
        setState(() => _disponible = value);
        _showSnack(value
            ? '✅ Disponible pour de nouvelles commandes'
            : '⏸️ Vous êtes marqué indisponible');
      }
    } catch (_) {
      _showSnack('❌ Connexion impossible');
    }
  }

  // ─────────────────────────────────────────────────
  // DÉCONNEXION
  // ─────────────────────────────────────────────────
  Future<void> _logout() async {
    await AuthStorage.logout();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil(
      '/',
      (route) => false,
    );
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg,
            style: GoogleFonts.poppins(fontSize: 13)),
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.green,
      ),
    );
  }

  // ============================================================
  // INITIALES (pour l'avatar)
  // ============================================================
  String get _initiales {
    final p = _prenom.isNotEmpty ? _prenom[0].toUpperCase() : '';
    final n = _nom.isNotEmpty    ? _nom[0].toUpperCase()    : '';
    return '$p$n'.isEmpty ? '?' : '$p$n';
  }

  // ============================================================
  // LABEL TYPE SERVICE
  // ─────────────────────────────────────────────────
  String get _labelTypeService {
    switch (_typeService.toLowerCase()) {
      case 'pressing':    return ' Pressing';
      case 'nettoyage':   return '🧹 Nettoyage';
      case 'laverie':     return '👕 Laverie';
      case 'plomberie':   return '🔧 Plomberie';
      case 'electricite': return '⚡ Électricité';
      case 'maconnerie':  return '🏗️ Maçonnerie';
      case 'peinture':    return ' Peinture';
      default:
        return _typeService.isEmpty ? '⚙️ Service' : _typeService;
    }
  }

  // ============================================================
  // ÉCRANS DE NAVIGATION
  // ─────────────────────────────────────────────────
  // List<Widget> get _screens => [
  //   _buildAccueil(),
  //   const PrestataireCommandesScreen(),
  //   if (_avecAgent) const PrestataireAgentsScreen(),
  //   const PrestataireStatistiquesScreen(),
  // ];

  // ─────────────────────────────────────────────────
  // BUILD PRINCIPAL
  // ─────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: _buildAppBar(),
      drawer: _buildDrawer(),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(
                color: AppColors.green,
              ),
            )
          : RefreshIndicator(
              color: AppColors.green,
              onRefresh: _loadData,
              child: IndexedStack(
                  index: _avecAgent
                      ? _selectedIndex
                      : const [0, 1, 3][_selectedIndex.clamp(0, 2)],
                  children: [
                      _buildAccueil(),
                      const PrestataireCommandesScreen(),
                      const PrestataireAgentsScreen(),   // ← TOUJOURS là, jamais retiré
                      const PrestataireStatistiquesScreen(),
                  ],
              ),
            ),
      bottomNavigationBar: _buildBottomNav(),
    );
  }

  // ─────────────────────────────────────────────────
  // APP BAR
  // ─────────────────────────────────────────────────
  PreferredSizeWidget _buildAppBar() {
    return PreferredSize(
      preferredSize: const Size.fromHeight(kToolbarHeight),
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [AppColors.green, Color(0xFF3A7A1A)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          iconTheme: const IconThemeData(color: Colors.white),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Bienvenue, $_prenom $_nom',
                style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
              Row(
                children: [
                  const Icon(Icons.location_on,
                      color: Color(0xFFFF6B6B), size: 12),
                  const SizedBox(width: 3),
                  Text(
                    _adresse,
                    style: GoogleFonts.poppins(
                      color: Colors.white70,
                      fontSize: 11,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ],
          ),
          actions: [
            // Badge disponibilité
            GestureDetector(
              onTap: () => _toggleDisponibilite(!_disponible),
              child: Container(
                margin: const EdgeInsets.only(right: 12),
                padding: const EdgeInsets.symmetric(
                    horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: _disponible
                      ? Colors.white.withOpacity(0.2)
                      : Colors.red.withOpacity(0.3),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.white.withOpacity(0.4),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: _disponible
                            ? const Color(0xFF7ED56F)
                            : Colors.red[200],
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      _disponible ? 'Disponible' : 'Indisponible',
                      style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // DRAWER
  // ============================================================
  Widget _buildDrawer() {
    return Drawer(
      backgroundColor: Colors.white,
      child: Column(
        children: [
          // Header gradient vert
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 50, 20, 24),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [AppColors.green, Color(0xFF3A7A1A)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Avatar initiales
                CircleAvatar(
                  radius: 30,
                  backgroundColor: Colors.white.withOpacity(0.25),
                  child: Text(
                    _initiales,
                    style: GoogleFonts.poppins(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '$_prenom $_nom',
                  style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  _email,
                  style: GoogleFonts.poppins(
                    color: Colors.white70,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 8),
                // Badge type service
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                        color: Colors.white.withOpacity(0.4)),
                  ),
                  child: Text(
                    _labelTypeService,
                    style: GoogleFonts.poppins(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Menu items
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                _drawerItem(
                  icon: Icons.home_rounded,
                  label: 'Tableau de bord',
                  selected: _selectedIndex == 0,
                  onTap: () {
                    Navigator.pop(context);
                    setState(() => _selectedIndex = 0);
                  },
                ),
                _drawerItem(
                  icon: Icons.shopping_bag_rounded,
                  label: 'Mes commandes',
                  badge: _nouvelles > 0 ? '$_nouvelles' : null,
                  selected: _selectedIndex == 1,
                  onTap: () {
                    Navigator.pop(context);
                    setState(() => _selectedIndex = 1);
                  },
                ),
                if (_avecAgent)
                  _drawerItem(
                    icon: Icons.people_rounded,
                    label: 'Mes agents',
                    selected: _selectedIndex == 2,
                    onTap: () {
                      Navigator.pop(context);
                      setState(() => _selectedIndex = 2);
                    },
                  ),
                _drawerItem(
                  icon: Icons.bar_chart_rounded,
                  label: 'Statistiques',
                  selected: _selectedIndex == (_avecAgent ? 3 : 2),
                  onTap: () {
                    Navigator.pop(context);
                    setState(() =>
                        _selectedIndex = _avecAgent ? 3 : 2);
                  },
                ),

                const Divider(height: 1, color: AppColors.border),
                const SizedBox(height: 4),

                _drawerItem(
                  icon: Icons.settings_rounded,
                  label: 'Configurer mon service',
                  onTap: () async {
                    Navigator.pop(context);
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) =>
                              const ConfigurerServiceScreenV2()),
                    );
                    // Recharger après retour config
                    _loadData();
                  },
                ),
                _drawerItem(
                  icon: Icons.storefront_rounded,
                  label: 'Présentation de mon service ',
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const VitrineServiceScreen()),
                    );
                  },
                ),
                
                _drawerItem(
                  icon: Icons.person_rounded,
                  label: 'Mon profil',
                  onTap: () async {
                    Navigator.pop(context);
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const ProfilPrestataireScreen()),
                    );
                    // Le nom a pu changer : on recharge l'en-tete du menu
                    if (!mounted) {
                      return;
                    }
                    _loadData();
                  },
                ),
                _drawerItem(
                  icon: Icons.tune_rounded,
                  label: 'Paramètres',
                  onTap: () {
                    Navigator.pop(context);
                    ouvrirParametresPrestataire(context);
                  },
                ),
              ],
            ),
          ),

          // Déconnexion
          Padding(
            padding: const EdgeInsets.all(16),
            child: ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              tileColor: AppColors.redLight,
              leading: const Icon(Icons.logout_rounded,
                  color: AppColors.red),
              title: Text(
                'Déconnexion',
                style: GoogleFonts.poppins(
                  color: AppColors.red,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onTap: () => confirmerDeconnexionPrestataire(context),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  Widget _drawerItem({
    required IconData icon,
    required String label,
    bool selected = false,
    String? badge,
    required VoidCallback onTap,
  }) {
    return ListTile(
      selected: selected,
      selectedTileColor: AppColors.greenLight,
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
      leading: Icon(
        icon,
        color: selected ? AppColors.green : AppColors.textSecond,
        size: 22,
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: GoogleFonts.poppins(
                fontSize: 14,
                fontWeight: selected
                    ? FontWeight.w600
                    : FontWeight.w400,
                color: selected
                    ? AppColors.green
                    : AppColors.textPrimary,
              ),
            ),
          ),
          if (badge != null)
            Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFFFF6B6B),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                badge,
                style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
        ],
      ),
      onTap: onTap,
    );
  }

  // ─────────────────────────────────────────────────
  // BOTTOM NAVIGATION
  // ─────────────────────────────────────────────────
  Widget _buildBottomNav() {
    final destinations = <NavigationDestination>[
      NavigationDestination(
        icon: const Icon(Icons.home_outlined),
        selectedIcon: const Icon(Icons.home_rounded),
        label: 'Accueil',
      ),
      NavigationDestination(
        icon: Badge(
          isLabelVisible: _nouvelles > 0,
          label: Text('$_nouvelles'),
          child: const Icon(Icons.shopping_bag_outlined),
        ),
        selectedIcon: Badge(
          isLabelVisible: _nouvelles > 0,
          label: Text('$_nouvelles'),
          child: const Icon(Icons.shopping_bag_rounded),
        ),
        label: 'Commandes',
      ),
      if (_avecAgent)
        const NavigationDestination(
          icon: Icon(Icons.people_outline_rounded),
          selectedIcon: Icon(Icons.people_rounded),
          label: 'Agents',
        ),
      const NavigationDestination(
        icon: Icon(Icons.bar_chart_outlined),
        selectedIcon: Icon(Icons.bar_chart_rounded),
        label: 'Statistiques',
      ),
    ];

    return NavigationBar(
      selectedIndex: _selectedIndex,
      onDestinationSelected: (i) =>
          setState(() => _selectedIndex = i),
      backgroundColor: Colors.white,
      indicatorColor: AppColors.greenLight,
            destinations: [
        for (final d in destinations)
          NavigationDestination(
            icon: d.icon,
            selectedIcon: d.selectedIcon,
            label: tr(context, d.label),
          ),
      ],
    );
  }

  // ─────────────────────────────────────────────────
  // ÉCRAN ACCUEIL
  // ─────────────────────────────────────────────────
  Widget _buildAccueil() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Cartes stats
        _buildStatsRow(),
        const SizedBox(height: 20),

        // Actions rapides
        Text(
          'Actions rapides',
          style: GoogleFonts.poppins(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        _buildActionsRapides(),
        const SizedBox(height: 20),

        // Alerte si pas de config
        if (_typeService.isEmpty) _buildAlertConfig(),

        // Nouvelles commandes
        if (_nouvelles > 0) ...[
          Text(
            'Nouvelles commandes ($_nouvelles)',
            style: GoogleFonts.poppins(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          _buildNouvelles(),
        ],
      ],
    );
  }

  Widget _buildStatsRow() {
    return Row(
      children: [
        Expanded(
            child: _statCard('Total', '$_totalCommandes',
                Icons.receipt_long_rounded, AppColors.primary)),
        const SizedBox(width: 10),
        Expanded(
            child: _statCard('Nouvelles', '$_nouvelles',
                Icons.fiber_new_rounded, const Color(0xFFFF6B6B))),
        const SizedBox(width: 10),
        Expanded(
            child: _statCard('En cours', '$_enCours',
                Icons.autorenew_rounded, AppColors.amber)),
        const SizedBox(width: 10),
        Expanded(
            child: _statCard('Terminées', '$_terminees',
                Icons.check_circle_rounded, AppColors.green)),
      ],
    );
  }

  Widget _statCard(
      String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 4),
          Text(
            value,
            style: GoogleFonts.poppins(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          Text(
            label,
            style: GoogleFonts.poppins(
              fontSize: 10,
              color: AppColors.textMuted,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildActionsRapides() {
    return Row(
      children: [
        Expanded(
          child: _actionCard(
            icon: Icons.settings_rounded,
            label: 'Configurer',
            color: AppColors.green,
            onTap: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) =>
                        const ConfigurerServiceScreenV2()),
              );
              _loadData();
            },
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _actionCard(
            icon: Icons.shopping_bag_rounded,
            label: 'Commandes',
            color: AppColors.primary,
            onTap: () => setState(() => _selectedIndex = 1),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _actionCard(
            icon: Icons.bar_chart_rounded,
            label: 'Stats',
            color: AppColors.amber,
            onTap: () => setState(
                () => _selectedIndex = _avecAgent ? 3 : 2),
          ),
        ),
      ],
    );
  }

  Widget _actionCard({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.06),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAlertConfig() {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.amberLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.amber.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded,
              color: AppColors.amber, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Service non configuré',
                  style: GoogleFonts.poppins(
                    color: AppColors.amber,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                Text(
                  'Configurez votre service pour recevoir des commandes',
                  style: GoogleFonts.poppins(
                    color: AppColors.amber,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) =>
                        const ConfigurerServiceScreenV2()),
              );
              _loadData();
            },
            child: Text(
              'Configurer',
              style: GoogleFonts.poppins(
                color: AppColors.amber,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNouvelles() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFF6B6B).withOpacity(0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.fiber_new_rounded,
                color: Color(0xFFFF6B6B), size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$_nouvelles nouvelle${_nouvelles > 1 ? 's' : ''} commande${_nouvelles > 1 ? 's' : ''}',
                  style: GoogleFonts.poppins(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    color: AppColors.textPrimary,
                  ),
                ),
                Text(
                  'En attente de confirmation',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => setState(() => _selectedIndex = 1),
            child: Text(
              'Voir',
              style: GoogleFonts.poppins(
                color: AppColors.green,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}


