// lib/core/theme/enveloppe_app.dart
//
// REGLAGES D'AFFICHAGE APPLIQUES A TOUTE L'APPLICATION :
//   * mode sombre   : un filtre de couleurs inverse la luminosite de tous les ecrans (fonds clairs -> fonds sombres,
//                     textes sombres -> textes clairs, les teintes sont conservees). Aucun ecran n'a besoin d'etre modifie.
//   * taille du texte : petit / normal / grand / tres grand (multiplie la taille choisie dans le telephone)
//   * arabe         : le sens de lecture de droite a gauche vient de MaterialApp (locale + delegates), pas d'ici.
//
// Utilisation (main.dart) :
//   builder: (context, child) => EnveloppeApp(modeTheme: reglages.themeMode, child: child ?? const SizedBox.shrink()),
//
// Pour qu'une photo ou un logo garde ses vraies couleurs en mode sombre, on l'entoure de PhotoProtegee(child: ...).
// Pour une couleur precise qui ne doit pas changer : ModeSombre.proteger(context, couleur).
//
// Aucune regle metier ici et aucun if(typeService).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:memoireserviprox/core/i18n/texte.dart' show LangueApp;
import 'package:shared_preferences/shared_preferences.dart';

// ===================================================================
// FILTRE DU MODE SOMBRE
// ===================================================================
class ModeSombre {
  ModeSombre._();

  // Couleur affichee = 251.5 + 0.9 x (inversion de la luminosite, teintes conservees)
  // Blanc -> gris tres sombre (#161616), noir -> presque blanc, bleu fonce -> bleu clair.
  static const List<double> matrice = <double>[
    0.5166, -1.2870, -0.1296, 0.0, 251.5,
    -0.3834, -0.3870, -0.1296, 0.0, 251.5,
    -0.3834, -1.2870, 0.7704, 0.0, 251.5,
    0.0, 0.0, 0.0, 1.0, 0.0,
  ];

  // Filtre inverse : applique avant matrice, il redonne la couleur d'origine (photos, logos).
  static const List<double> matriceInverse = <double>[
    0.6378, -1.5889, -0.1600, 0.0, 279.4444,
    -0.4733, -0.4778, -0.1600, 0.0, 279.4444,
    -0.4733, -1.5889, 0.9511, 0.0, 279.4444,
    0.0, 0.0, 0.0, 1.0, 0.0,
  ];

  /// Vrai si l'ecran de ce contexte est affiche en mode sombre.
  static bool actif(BuildContext context) {
    final portee = context.dependOnInheritedWidgetOfExactType<_PorteeSombre>();
    return portee?.sombre ?? false;
  }

  /// La couleur a peindre pour qu'elle s'affiche telle quelle malgre le filtre (inchangee en mode clair).
  static Color proteger(BuildContext context, Color couleur) {
    if (!actif(context)) {
      return couleur;
    }
    final valeur = couleur.toARGB32();
    final alpha = (valeur >> 24) & 0xFF;
    final rouge = (valeur >> 16) & 0xFF;
    final vert = (valeur >> 8) & 0xFF;
    final bleu = valeur & 0xFF;
    int canal(int ligne) {
      final debut = ligne * 5;
      final x = matriceInverse[debut] * rouge +
          matriceInverse[debut + 1] * vert +
          matriceInverse[debut + 2] * bleu +
          matriceInverse[debut + 4];
      return x.round().clamp(0, 255).toInt();
    }

    return Color.fromARGB(alpha, canal(0), canal(1), canal(2));
  }
}

class _PorteeSombre extends InheritedWidget {
  final bool sombre;

  const _PorteeSombre({required this.sombre, required super.child});

  @override
  bool updateShouldNotify(_PorteeSombre ancien) => ancien.sombre != sombre;
}

/// Garde les vraies couleurs d'une photo, d'un logo ou d'une carte en mode sombre.
class PhotoProtegee extends StatelessWidget {
  final Widget child;

  const PhotoProtegee({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!ModeSombre.actif(context)) {
      return child;
    }
    return ColorFiltered(
      colorFilter: ColorFilter.matrix(ModeSombre.matriceInverse),
      child: child,
    );
  }
}

// ===================================================================
// TAILLE DU TEXTE
// ===================================================================
class PreferencesAffichage extends ChangeNotifier {
  PreferencesAffichage._();

  static final PreferencesAffichage instance = PreferencesAffichage._();

  static const String _cle = 'pref_echelle_texte';

  /// Petit, normal, grand, tres grand.
  static const List<double> echelles = <double>[0.9, 1.0, 1.15, 1.3];

  double _echelle = 1.0;
  bool _charge = false;

  double get echelleTexte => _echelle;

  /// Lit le choix enregistre (une seule fois par lancement).
  Future<void> charger() async {
    if (_charge) {
      return;
    }
    _charge = true;
    try {
      final p = await SharedPreferences.getInstance();
      final valeur = p.getDouble(_cle);
      if (valeur != null && valeur >= 0.8 && valeur <= 1.5 && valeur != _echelle) {
        _echelle = valeur;
        notifyListeners();
      }
    } catch (_) {
      // Pas de preference lisible : on garde la taille normale.
    }
  }

  Future<void> definirEchelle(double valeur) async {
    _echelle = valeur;
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setDouble(_cle, valeur);
    } catch (_) {
      // Le choix reste actif jusqu'a la fermeture de l'appli.
    }
  }
}

// ===================================================================
// ENVELOPPE DE L'APPLICATION
// ===================================================================
class EnveloppeApp extends StatefulWidget {
  /// 'light', 'dark' ou 'system' (celui de SettingsProvider.themeMode).
  final String modeTheme;
  final Widget child;

  const EnveloppeApp({super.key, required this.modeTheme, required this.child});

  @override
  State<EnveloppeApp> createState() => _EnveloppeAppState();
}

class _EnveloppeAppState extends State<EnveloppeApp> {
  @override
  void initState() {
    super.initState();
    PreferencesAffichage.instance.charger();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PreferencesAffichage.instance,
      builder: (contexte, _) => _construire(contexte),
    );
  }

  Widget _construire(BuildContext context) {
    final locale = Localizations.maybeLocaleOf(context);
    if (locale != null) {
      LangueApp.code = locale.languageCode;
    }

    final plateformeSombre = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    final sombre =
        widget.modeTheme == 'dark' || (widget.modeTheme != 'light' && plateformeSombre);

    Widget contenu = widget.child;

    // Taille du texte : on multiplie le reglage du telephone, on ne le remplace pas.
    final echelle = PreferencesAffichage.instance.echelleTexte;
    if ((echelle - 1.0).abs() > 0.001) {
      final donnees = MediaQuery.of(context);
      final reglageTelephone = donnees.textScaler.scale(14.0) / 14.0;
      contenu = MediaQuery(
        data: donnees.copyWith(textScaler: TextScaler.linear(reglageTelephone * echelle)),
        child: contenu,
      );
    }

    if (sombre) {
      // Barre d'etat : les barres d'application sont bleu clair en mode sombre, donc icones foncees.
      final theme = Theme.of(context);
      contenu = Theme(
        data: theme.copyWith(
          appBarTheme: theme.appBarTheme.copyWith(systemOverlayStyle: SystemUiOverlayStyle.dark),
        ),
        child: contenu,
      );
      contenu = ColorFiltered(
        colorFilter: ColorFilter.matrix(ModeSombre.matrice),
        child: contenu,
      );
    }

    return _PorteeSombre(sombre: sombre, child: contenu);
  }
}