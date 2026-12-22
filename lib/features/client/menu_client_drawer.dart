// lib/features/client/menu_client_drawer.dart
//
// MENU BURGER DU CLIENT (remplace _buildDrawer de home_screen.dart, qui reste en place sans etre utilise).
//
//   Accueil / Mes commandes / Notifications (avec le nombre de non lues) / Mon profil : changent d'onglet
//   Mes evaluations / Parametres                                                      : ouvrent leur ecran
//   Deconnexion                                                                       : avec confirmation
//
// home_screen.dart donne l'onglet actif et la facon de changer d'onglet :
//   drawer: MenuClientDrawer(ongletActif: _currentIndex, onOnglet: (i) => setState(() => _currentIndex = i)),
//
// Aucune regle metier ici et aucun if(typeService).

import 'package:flutter/material.dart' hide Text;
import 'package:google_fonts/google_fonts.dart';
import 'package:memoireserviprox/core/i18n/texte.dart';
import 'package:memoireserviprox/features/client/evaluations_client_screen.dart';
import 'package:memoireserviprox/features/client/menu_client_outils.dart';
import 'package:memoireserviprox/features/client/notifications_client_screen.dart';
import 'package:memoireserviprox/features/client/parametres_client_screen.dart';

import '../../core/constants/app_colors.dart';
import '../../core/services/auth_storage.dart';

class MenuClientDrawer extends StatefulWidget {
  /// Numero de l'onglet affiche par l'accueil (0 accueil, 1 commandes, 2 notifications, 3 profil).
  final int ongletActif;

  /// Demande a l'accueil d'afficher cet onglet.
  final void Function(int) onOnglet;

  const MenuClientDrawer({super.key, required this.ongletActif, required this.onOnglet});

  @override
  State<MenuClientDrawer> createState() => _MenuClientDrawerState();
}

class _MenuClientDrawerState extends State<MenuClientDrawer> {
  String _nom = '';
  String _email = '';
  String _initiales = '';

  @override
  void initState() {
    super.initState();
    _lireIdentite();
    NotificationsNonLues.rafraichir();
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
      _initiales = OutilsMenuClient.initiales(prenom, nom);
    });
  }

  // Ferme le menu puis change d'onglet.
  void _onglet(int index) {
    Navigator.of(context).pop();
    widget.onOnglet(index);
  }

  // Ferme le menu puis ouvre un ecran par-dessus l'accueil.
  void _ouvrir(Widget ecran) {
    final navigateur = Navigator.of(context);
    navigateur.pop();
    navigateur.push(MaterialPageRoute(builder: (_) => ecran));
  }

  @override
  Widget build(BuildContext context) {
    return Drawer(
      backgroundColor: AppColors.surface,
      child: Column(
        children: [
          _entete(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                _EntreeMenu(
                  icone: Icons.home_outlined,
                  libelle: 'Accueil',
                  actif: widget.ongletActif == 0,
                  onTap: () => _onglet(0),
                ),
                _EntreeMenu(
                  icone: Icons.receipt_long_outlined,
                  libelle: 'Mes commandes',
                  actif: widget.ongletActif == 1,
                  onTap: () => _onglet(1),
                ),
                ValueListenableBuilder<int>(
                  valueListenable: NotificationsNonLues.compteur,
                  builder: (context, nonLues, _) => _EntreeMenu(
                    icone: Icons.notifications_outlined,
                    libelle: 'Notifications',
                    actif: widget.ongletActif == 2,
                    pastille: nonLues,
                    onTap: () => _onglet(2),
                  ),
                ),
                _EntreeMenu(
                  icone: Icons.star_outline,
                  libelle: 'Mes évaluations',
                  onTap: () => _ouvrir(const EvaluationsClientScreen()),
                ),
                const _SeparateurMenu(),
                _EntreeMenu(
                  icone: Icons.person_outline,
                  libelle: 'Mon profil',
                  actif: widget.ongletActif == 3,
                  onTap: () => _onglet(3),
                ),
                _EntreeMenu(
                  icone: Icons.settings_outlined,
                  libelle: 'Paramètres',
                  onTap: () => _ouvrir(const ParametresClientScreen()),
                ),
                const _SeparateurMenu(),
                _EntreeMenu(
                  icone: Icons.logout,
                  libelle: 'Déconnexion',
                  rouge: true,
                  onTap: () => deconnecterClient(context),
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Text(
                'ServiProx - version 1.0.0',
                style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textMuted),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _entete() {
    return InkWell(
      onTap: () => _onglet(3),
      child: Container(
        width: double.infinity,
        color: AppColors.primary,
        padding: EdgeInsets.fromLTRB(20, MediaQuery.of(context).padding.top + 24, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 30,
              backgroundColor: Colors.white,
              child: Text(
                _initiales.isEmpty ? '?' : _initiales,
                style: GoogleFonts.poppins(
                    fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.primary),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _nom.isEmpty ? 'Mon compte' : _nom,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(
                  fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white),
            ),
            if (_email.isNotEmpty)
              Text(
                _email,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(fontSize: 12, color: Colors.white70),
              ),
          ],
        ),
      ),
    );
  }
}

class _SeparateurMenu extends StatelessWidget {
  const _SeparateurMenu();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 6, horizontal: 16),
      child: Divider(height: 1, thickness: 1, color: AppColors.border),
    );
  }
}

class _EntreeMenu extends StatelessWidget {
  final IconData icone;
  final String libelle;
  final bool actif;
  final bool rouge;
  final int pastille;
  final VoidCallback onTap;

  const _EntreeMenu({
    required this.icone,
    required this.libelle,
    required this.onTap,
    this.actif = false,
    this.rouge = false,
    this.pastille = 0,
  });

  @override
  Widget build(BuildContext context) {
    final Color couleurTexte =
        rouge ? AppColors.red : (actif ? AppColors.primary : AppColors.textPrimary);
    final Color couleurIcone =
        rouge ? AppColors.red : (actif ? AppColors.primary : AppColors.textSecond);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Material(
        color: actif ? AppColors.primaryLight : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                Icon(icone, size: 22, color: couleurIcone),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    libelle,
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: actif ? FontWeight.w600 : FontWeight.w500,
                      color: couleurTexte,
                    ),
                  ),
                ),
                if (pastille > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.red,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      pastille > 99 ? '99+' : '$pastille',
                      style: GoogleFonts.poppins(
                          fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}