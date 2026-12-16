// lib/features/commande/constat_config.dart
//
// COUCHE 2 — LES RÈGLES DU CONSTAT DE QUANTITÉ, TELLES QUE L'APPLICATION LES LIT
// ─────────────────────────────────────────────────────────────────────────────
// Le constat de quantité (la quantité annoncée par le client est remplacée par celle
// que le prestataire constate réellement) existe pour TOUS les services : c'est le
// modèle de référence (Couche 1). Ce qui change d'un service à l'autre est une donnée,
// pas du code :
//
//   pressing   : on PÈSE (kg, 2 décimales) ou on COMPTE (pièces entières) ; le contenu
//                déclaré par le client est rapproché des pièces comptées
//   réparation : on constate après DIAGNOSTIC un temps de travail (heures) ou des pièces
//   soins      : on constate la DURÉE réellement effectuée
//
// Cette description (ConfigurationService.constatQuantite, JSON) est copiée sur chaque
// commande à sa création (Commande.constatQuantite) et arrive ici dans `commande`
// sous la clé 'constatQuantite' :
//
//   {
//     "actif": true,
//     "vocabulaire": {
//       "prefixeNote": "Après pesée",            // début de la note, des titres et du total
//       "aideSaisie": "Pesez ou comptez, …",     // phrase d'aide au-dessus des quantités
//       "exempleMotif": "Ex : Après pesée, …",   // exemple dans la zone de justification
//       "rappelVerification": "À vérifier à la remise : …"
//     },
//     "regles": {
//       "motifObligatoire": true,                // justification exigée si quelque chose change
//       "controleContenuDeclare": true           // rapprocher contenu déclaré et pièces comptées
//     },
//     "unites": [
//       { "code": "kg", "libelle": "kg", "pluriel": "kg", "mode": "MESURE", "decimales": 2,
//         "libelleChamp": "POIDS CONSTATÉ APRÈS PESÉE" },
//       { "code": "pièce", "libelle": "pièce", "pluriel": "pièces", "mode": "COMPTAGE",
//         "prefixeNote": "Après comptage" },
//       { "code": "forfait", "libelle": "forfait", "pluriel": "forfaits", "mode": "FORFAIT" }
//     ]
//   }
//
//   mode MESURE   : quantité mesurée (kg, heure…), `decimales` chiffres après la virgule
//   mode COMPTAGE : quantité entière (pièce, séance…) ; sert au rapprochement avec le contenu déclaré
//   mode FORFAIT  : jamais constaté, la quantité annoncée reste telle quelle
//
// SANS configuration (ancienne commande, service créé sans constat), l'application
// retombe sur des règles NEUTRES : constat actif, quantité libre avec 2 décimales,
// mots génériques (« Après constat », « Quantité constatée »), aucune liste d'unités,
// aucun contrôle de contenu. Rien dans ce fichier ne teste le type de service.
//
// Aucune dépendance : on peut l'ajouter seul.

import 'dart:convert';

/// Nature d'une unité de quantité.
enum NatureUnite { mesure, comptage, forfait }

/// Une unité proposée par le service.
class UniteConstat {
  final String code;
  final String libelle;
  final String pluriel;
  final NatureUnite nature;

  /// Chiffres après la virgule admis (toujours 0 pour un comptage ou un forfait).
  final int decimales;

  /// Libellé du champ de saisie pour cette unité (null → libellé du service).
  final String? libelleChamp;

  /// Début de note propre à cette unité (null → celui du service).
  final String? prefixeNote;

  /// Tous les noms sous lesquels l'unité est reconnue (code, libellé, pluriel), normalisés.
  final List<String> noms;

  const UniteConstat({
    required this.code,
    required this.libelle,
    required this.pluriel,
    required this.nature,
    required this.decimales,
    required this.noms,
    this.libelleChamp,
    this.prefixeNote,
  });

  static UniteConstat? depuisJson(dynamic e) {
    if (e is! Map) return null;
    final code = _texte(e['code']);
    if (code.isEmpty) return null;
    final libelle = _texte(e['libelle']).isEmpty ? code : _texte(e['libelle']);
    final pluriel = _texte(e['pluriel']).isEmpty ? libelle : _texte(e['pluriel']);

    final NatureUnite nature;
    switch (_texte(e['mode']).toUpperCase()) {
      case 'COMPTAGE':
        nature = NatureUnite.comptage;
        break;
      case 'FORFAIT':
        nature = NatureUnite.forfait;
        break;
      default:
        nature = NatureUnite.mesure;
    }

    var decimales = 0;
    if (nature == NatureUnite.mesure) {
      decimales = ConstatConfig.decimalesNeutres;
      final d = _entier(e['decimales']);
      if (d != null && d >= 0 && d <= 6) decimales = d;
    }

    final noms = <String>[];
    for (final n in <String>[code, libelle, pluriel]) {
      final k = _normaliser(n);
      if (k.isNotEmpty && !noms.contains(k)) noms.add(k);
    }

    final champ = _texte(e['libelleChamp']);
    final prefixe = _texte(e['prefixeNote']);
    return UniteConstat(
      code: code,
      libelle: libelle,
      pluriel: pluriel,
      nature: nature,
      decimales: decimales,
      noms: noms,
      libelleChamp: champ.isEmpty ? null : champ,
      prefixeNote: prefixe.isEmpty ? null : prefixe,
    );
  }
}

/// Les règles du constat de quantité d'une commande.
class ConstatConfig {
  /// Décimales d'une quantité dont l'unité n'est pas dans la configuration.
  static const int decimalesNeutres = 2;

  static const String _prefixeNeutre = 'Après constat';
  static const String _aideNeutre =
      'Saisissez la quantité constatée pour chaque service : le montant se recalcule.';
  static const String _exempleNeutre =
      'Ex : Quantité constatée différente de celle annoncée';
  static const String _rappelNeutre = 'À vérifier : quantités et état.';
  static const String _champNeutre = 'QUANTITÉ CONSTATÉE';

  /// Le service fait-il un constat de quantité ?
  final bool actif;

  // ── Vocabulaire (change selon le service) ──
  final String prefixeNote;
  final String aideSaisie;
  final String exempleMotif;
  final String rappelVerification;

  // ── Règles (changent selon le service) ──
  final bool motifObligatoire;
  final bool controleContenuDeclare;

  /// Unités proposées au prestataire (vide : saisie d'une quantité sans unité).
  final List<UniteConstat> unites;

  const ConstatConfig({
    this.actif = true,
    this.prefixeNote = _prefixeNeutre,
    this.aideSaisie = _aideNeutre,
    this.exempleMotif = _exempleNeutre,
    this.rappelVerification = _rappelNeutre,
    this.motifObligatoire = true,
    this.controleContenuDeclare = false,
    this.unites = const <UniteConstat>[],
  });

  /// Règles neutres : valables pour n'importe quel service.
  static const ConstatConfig neutre = ConstatConfig();

  /// La configuration portée par la commande (clé 'constatQuantite'), ou les règles neutres.
  factory ConstatConfig.depuisCommande(Map<String, dynamic> commande) =>
      ConstatConfig.depuisJson(commande['constatQuantite']);

  /// `brut` : le texte JSON du serveur (ou déjà une Map). Ne lève jamais d'erreur.
  factory ConstatConfig.depuisJson(dynamic brut) {
    Map<String, dynamic>? m;
    if (brut is Map) {
      m = Map<String, dynamic>.from(brut);
    } else if (brut is String && brut.trim().isNotEmpty) {
      try {
        final d = jsonDecode(brut);
        if (d is Map) m = Map<String, dynamic>.from(d);
      } catch (_) {}
    }
    if (m == null) return neutre;

    final voc = _carte(m['vocabulaire']);
    final regles = _carte(m['regles']);

    final unites = <UniteConstat>[];
    final liste = m['unites'];
    if (liste is List) {
      for (final e in liste) {
        final u = UniteConstat.depuisJson(e);
        // un code ne peut figurer qu'une fois (il sert de valeur à la liste déroulante)
        if (u != null && !unites.any((x) => x.code == u.code)) unites.add(u);
      }
    }

    return ConstatConfig(
      actif: _booleen(m['actif'], true),
      prefixeNote: _ou(voc['prefixeNote'], _prefixeNeutre),
      aideSaisie: _ou(voc['aideSaisie'], _aideNeutre),
      exempleMotif: _ou(voc['exempleMotif'], _exempleNeutre),
      rappelVerification: _ou(voc['rappelVerification'], _rappelNeutre),
      motifObligatoire: _booleen(regles['motifObligatoire'], true),
      controleContenuDeclare: _booleen(regles['controleContenuDeclare'], false),
      unites: unites,
    );
  }

  // ── Unités ─────────────────────────────────────────────────

  /// L'unité de la configuration qui porte ce nom (code, libellé ou pluriel ; sans accent ni casse).
  UniteConstat? unite(String? nom) {
    final k = _normaliser(nom ?? '');
    if (k.isEmpty) return null;
    for (final u in unites) {
      if (u.noms.contains(k)) return u;
    }
    return null;
  }

  /// Faux seulement pour une unité de nature FORFAIT.
  bool constatable(String? nom) {
    final u = unite(nom);
    return u == null || u.nature != NatureUnite.forfait;
  }

  /// Vrai pour une unité de nature COMPTAGE (pièce, séance…).
  bool estComptage(String? nom) => unite(nom)?.nature == NatureUnite.comptage;

  /// Chiffres après la virgule admis pour cette unité.
  int decimales(String? nom) => unite(nom)?.decimales ?? decimalesNeutres;

  /// Arrondit la quantité aux décimales de l'unité (moitié vers le haut).
  double arrondir(String? nom, double quantite) {
    if (!quantite.isFinite || quantite.abs() > 1e12) return quantite;
    double f = 1;
    for (var i = 0; i < decimales(nom); i++) {
      f *= 10;
    }
    return (quantite * f).round() / f;
  }

  /// Unité prête à afficher : « pièce » / « pièces » selon la quantité ; une unité
  /// inconnue de la configuration est affichée telle quelle, en minuscules.
  String libelleUnite(String? nom, double quantite) {
    final t = (nom ?? '').trim();
    if (t.isEmpty) return '';
    final u = unite(t);
    if (u == null) return t.toLowerCase();
    return quantite >= 2 ? u.pluriel : u.libelle;
  }

  // ── Vocabulaire dérivé ─────────────────────────────────────

  /// « Après pesée » : celui de l'unité si elle en a un, sinon celui du service.
  String prefixe(String? nom) => unite(nom)?.prefixeNote ?? prefixeNote;

  /// « Montant ajusté après pesée »
  String titreAjustement(String? nom) =>
      'Montant ajusté ${_minuscule(prefixe(nom))}';

  /// « Total après pesée »
  String libelleTotal(String? nom) => 'Total ${_minuscule(prefixe(nom))}';

  /// « POIDS CONSTATÉ APRÈS PESÉE » / « QUANTITÉ CONSTATÉE »
  String libelleChamp(String? nom) => unite(nom)?.libelleChamp ?? _champNeutre;

  static String _minuscule(String s) =>
      s.isEmpty ? s : s[0].toLowerCase() + s.substring(1);
}

// ═══════════════════════════════════════════════════════════════
// Outils de lecture
// ═══════════════════════════════════════════════════════════════

String _texte(dynamic v) => v == null ? '' : v.toString().trim();

String _ou(dynamic v, String defaut) {
  final t = _texte(v);
  return t.isEmpty ? defaut : t;
}

bool _booleen(dynamic v, bool defaut) {
  if (v is bool) return v;
  if (v is String) {
    final t = v.trim().toLowerCase();
    if (t == 'true') return true;
    if (t == 'false') return false;
  }
  return defaut;
}

int? _entier(dynamic v) {
  if (v is int) return v;
  if (v is double && v == v.roundToDouble()) return v.round();
  return null;
}

Map<String, dynamic> _carte(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

const Map<String, String> _accents = <String, String>{
  'à': 'a',
  'â': 'a',
  'ä': 'a',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'î': 'i',
  'ï': 'i',
  'ô': 'o',
  'ö': 'o',
  'ù': 'u',
  'û': 'u',
  'ü': 'u',
  'ç': 'c',
};

/// « Pièces » / « PIECE » / « pièce » → « piece » : sans accent, sans casse, espaces réduits.
String _normaliser(String s) {
  final b = StringBuffer();
  for (final c in s.trim().toLowerCase().split('')) {
    b.write(_accents[c] ?? c);
  }
  return b.toString().replaceAll(RegExp(r'\s+'), ' ');
}