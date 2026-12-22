// lib/core/i18n/texte.dart
//
// LANGUES : francais (langue des sources), anglais, arabe.
//
// Comment ca marche, en deux mots :
//   * Les ecrans sont ecrits en francais, comme avant.
//   * Ce fichier definit un widget Text qui a la meme forme que celui de Flutter.
//     Quand la langue choisie n'est pas le francais, il cherche le texte dans le dictionnaire
//     (traductions_en.dart / traductions_ar.dart) et affiche la traduction ; s'il ne la trouve pas,
//     il affiche le texte francais tel quel. Rien ne plante jamais.
//   * Pour qu'un fichier utilise ce Text, il suffit de remplacer son import
//         import 'package:flutter/material.dart';
//     par
//         import 'package:flutter/material.dart' hide Text;
//         import 'package:memoireserviprox/core/i18n/texte.dart';
//   * Pour un texte qui n'est pas un widget Text (indication d'un champ, info-bulle, onglet...),
//     on ecrit tr(context, 'texte en francais').
//
// Les textes avec une valeur variable ("Commande #12") sont ecrits dans le dictionnaire avec {} a la place
// de la valeur ("Commande #{}" -> "Order #{}") ; l'ordre peut changer avec {1}, {2}.
//
// Ce fichier ne connait ni les services (pressing, reparation, soins) ni aucune regle metier.

import 'package:flutter/widgets.dart' hide Text;
import 'package:flutter/widgets.dart' as w show Text;

import 'traductions_ar.dart';
import 'traductions_en.dart';

// PhotoProtegee (photos et logos qui gardent leurs couleurs en mode sombre) est disponible partout ou ce fichier
// est importe : voir lib/core/theme/enveloppe_app.dart.
export 'package:memoireserviprox/core/theme/enveloppe_app.dart' show PhotoProtegee;

/// Langue courante, utilisee seulement quand le contexte ne la donne pas.
class LangueApp {
  LangueApp._();

  static String code = 'fr';

  static bool estArabe(BuildContext context) => langueDe(context) == 'ar';
}

/// Code de langue ("fr", "en" ou "ar") des widgets sous ce contexte.
String langueDe(BuildContext context) {
  final locale = Localizations.maybeLocaleOf(context);
  return locale?.languageCode ?? LangueApp.code;
}

/// Traduit un texte francais dans la langue de l'ecran.
String tr(BuildContext context, String francais) {
  return Traducteur.traduire(francais, langueDe(context));
}

/// Remet un texte sous une forme comparable : espaces, emoji et apostrophes typographiques n'ont plus d'effet.
String normaliserTexte(String source) {
  final b = StringBuffer();
  for (final r in source.runes) {
    if (_estSymbole(r)) {
      b.write(' ');
    } else if (r == 0x00A0 || r == 0x202F || r == 0x2009) {
      b.write(' ');
    } else if (r == 0x2019 || r == 0x2018) {
      b.write("'");
    } else if (r == 0x201C || r == 0x201D) {
      b.write('"');
    } else if (r == 0x2026) {
      b.write('...');
    } else if (r == 0x2013 || r == 0x2014) {
      b.write('-');
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

bool _estSymbole(int r) {
  return (r >= 0x1F000 && r <= 0x1FAFF) ||
      (r >= 0x2600 && r <= 0x27BF) ||
      (r >= 0x2B00 && r <= 0x2BFF) ||
      (r >= 0xFE00 && r <= 0xFE0F) ||
      r == 0x200D ||
      r == 0x20E3;
}

class _Modele {
  final RegExp expression;
  final String valeur;
  final int longueurFixe;

  const _Modele(this.expression, this.valeur, this.longueurFixe);
}

class Traducteur {
  Traducteur._();

  static final Map<String, String> _memoire = <String, String>{};
  static final Map<String, List<_Modele>> _modeles = <String, List<_Modele>>{};

  static Map<String, String> _dictionnaire(String langue) {
    if (langue == 'en') {
      return traductionsEn;
    }
    if (langue == 'ar') {
      return traductionsAr;
    }
    return const <String, String>{};
  }

  /// Traduit [source] (francais) vers [langue] ; renvoie [source] si la langue est le francais
  /// ou si aucune traduction n'existe.
  static String traduire(String source, String langue) {
    if (source.isEmpty || (langue != 'en' && langue != 'ar')) {
      return source;
    }
    final cle = '$langue|$source';
    final connu = _memoire[cle];
    if (connu != null) {
      return connu;
    }
    final resultat = _calculer(source, langue);
    if (_memoire.length > 4000) {
      _memoire.clear();
    }
    _memoire[cle] = resultat;
    return resultat;
  }

  static String _calculer(String source, String langue, [int profondeur = 0]) {
    final dictionnaire = _dictionnaire(langue);
    final normalise = normaliserTexte(source);
    final direct = dictionnaire[normalise];
    if (direct != null) {
      return direct;
    }
    for (final modele in _modelesDe(langue)) {
      final trouve = modele.expression.firstMatch(normalise);
      if (trouve == null) {
        continue;
      }
      final groupes = <String>[];
      for (var i = 1; i <= trouve.groupCount; i++) {
        groupes.add(_traduireMorceau(trouve.group(i) ?? '', langue, profondeur));
      }
      return _remplir(modele.valeur, groupes);
    }
    return source;
  }

  /// Une valeur variable a l'interieur d'un texte ("le client", "2 pieces"...) : dictionnaire,
  /// puis modeles (deux niveaux au plus). Une valeur inconnue (nom, nombre) reste telle quelle.
  static String _traduireMorceau(String morceau, String langue, int profondeur) {
    final normalise = normaliserTexte(morceau);
    if (normalise.isEmpty) {
      return morceau;
    }
    final direct = _dictionnaire(langue)[normalise];
    if (direct != null) {
      return direct;
    }
    if (profondeur >= 2) {
      return morceau;
    }
    return _calculer(morceau, langue, profondeur + 1);
  }

  static List<_Modele> _modelesDe(String langue) {
    final deja = _modeles[langue];
    if (deja != null) {
      return deja;
    }
    final liste = <_Modele>[];
    _dictionnaire(langue).forEach((cle, valeur) {
      if (!cle.contains('{}')) {
        return;
      }
      final morceaux = cle.split('{}');
      final motif = '^${morceaux.map(RegExp.escape).join('(.*?)')}\$';
      var fixe = 0;
      for (final m in morceaux) {
        fixe += m.length;
      }
      liste.add(_Modele(RegExp(motif, dotAll: true), valeur, fixe));
    });
    liste.sort((a, b) => b.longueurFixe.compareTo(a.longueurFixe));
    _modeles[langue] = liste;
    return liste;
  }

  static String _remplir(String modele, List<String> groupes) {
    var suivant = 0;
    return modele.replaceAllMapped(RegExp(r'\{(\d*)\}'), (m) {
      final numero = m.group(1) ?? '';
      final index = numero.isEmpty ? suivant++ : int.parse(numero) - 1;
      if (index < 0 || index >= groupes.length) {
        return '';
      }
      return groupes[index];
    });
  }
}

/// Le widget Text de Flutter, avec la traduction en plus. Memes parametres.
class Text extends StatelessWidget {
  const Text(
    String this.data, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  }) : textSpan = null;

  /// Texte riche : transmis tel quel, sans traduction.
  const Text.rich(
    InlineSpan this.textSpan, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  }) : data = null;

  final String? data;
  final InlineSpan? textSpan;
  final TextStyle? style;
  final StrutStyle? strutStyle;
  final TextAlign? textAlign;
  final TextDirection? textDirection;
  final Locale? locale;
  final bool? softWrap;
  final TextOverflow? overflow;
  final TextScaler? textScaler;
  final int? maxLines;
  final String? semanticsLabel;
  final TextWidthBasis? textWidthBasis;
  final TextHeightBehavior? textHeightBehavior;
  final Color? selectionColor;

  @override
  Widget build(BuildContext context) {
    final texte = data;
    if (texte == null) {
      return w.Text.rich(
        textSpan!,
        style: style,
        strutStyle: strutStyle,
        textAlign: textAlign,
        textDirection: textDirection,
        locale: locale,
        softWrap: softWrap,
        overflow: overflow,
        textScaler: textScaler,
        maxLines: maxLines,
        semanticsLabel: semanticsLabel,
        textWidthBasis: textWidthBasis,
        textHeightBehavior: textHeightBehavior,
        selectionColor: selectionColor,
      );
    }
    return w.Text(
      Traducteur.traduire(texte, langueDe(context)),
      style: style,
      strutStyle: strutStyle,
      textAlign: textAlign,
      textDirection: textDirection,
      locale: locale,
      softWrap: softWrap,
      overflow: overflow,
      textScaler: textScaler,
      maxLines: maxLines,
      semanticsLabel: semanticsLabel,
      textWidthBasis: textWidthBasis,
      textHeightBehavior: textHeightBehavior,
      selectionColor: selectionColor,
    );
  }
}