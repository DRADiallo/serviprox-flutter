// ═══════════════════════════════════════════════════════════════════
// Fiches d'étape (réparation, soins…) : les modèles côté application
// ═══════════════════════════════════════════════════════════════════
//
// Ces classes ne connaissent AUCUN service en particulier. La définition d'une fiche (ses
// champs, leurs libellés, leurs bornes) vient de la configuration du service — Couche 2 —
// et les valeurs saisies de la Couche 1. Ajouter une fiche ou un champ à un service se fait
// donc dans la configuration, sans modifier ce code.
//
// La lecture du JSON est tolérante : un champ absent ou d'un type inattendu donne une valeur
// par défaut, jamais une erreur.

String? _texteOuNull(dynamic brut) {
  if (brut == null) return null;
  final t = brut.toString().trim();
  return t.isEmpty ? null : t;
}

int? _entierOuNull(dynamic brut) {
  if (brut is num) return brut.toInt();
  if (brut == null) return null;
  return int.tryParse(brut.toString().trim());
}

double? _nombreOuNull(dynamic brut) {
  if (brut is num) return brut.toDouble();
  if (brut == null) return null;
  return double.tryParse(brut.toString().trim().replaceAll(',', '.'));
}

bool _booleen(dynamic brut) {
  if (brut is bool) return brut;
  if (brut == null) return false;
  final t = brut.toString().trim().toLowerCase();
  return t == 'true' || t == '1' || t == 'oui';
}

List<String> _listeDeTextes(dynamic brut) {
  if (brut is! List) return const [];
  final r = <String>[];
  for (final e in brut) {
    final t = _texteOuNull(e);
    if (t != null) r.add(t);
  }
  return r;
}

Map<String, dynamic> _table(dynamic brut) {
  if (brut is Map) return Map<String, dynamic>.from(brut);
  return <String, dynamic>{};
}

/// Les types de champ connus (identiques à ceux du serveur).
class FicheType {
  FicheType._();
  static const texte = 'TEXT';
  static const nombre = 'NUMBER';
  static const liste = 'LIST';
  static const booleen = 'BOOL';
  static const date = 'DATE';
  static const heure = 'TIME';
  static const duree = 'DUREE';
  static const note = 'NOTE';
}

/// Les rôles qui remplissent une fiche.
class FicheActeur {
  FicheActeur._();
  static const client = 'CLIENT';
  static const prestataire = 'PRESTATAIRE';
  static const agent = 'AGENT';

  /// « le client », « le prestataire », « l'agent » : pour les phrases.
  static String libelle(String? acteur) {
    switch (acteur) {
      case client:
        return 'le client';
      case prestataire:
        return 'le prestataire';
      case agent:
        return "l'agent";
      default:
        return "l'administrateur";
    }
  }
}

/// Un champ d'une fiche, tel que la configuration le définit.
class FicheChamp {
  final String code;
  final String label;
  final String type;
  final bool requis;

  /// LIST : les choix proposés.
  final List<String> valeurs;

  /// NUMBER : l'unité affichée (FCFA, jours…) et les bornes.
  final String? unite;
  final double? min;
  final double? max;
  final bool entier;

  /// TEXT : hauteur de la zone de saisie (en lignes).
  final int lignes;
  final String? aide;

  /// LIST : les choix qui obligent à indiquer une adresse (intervention chez le client).
  final List<String> adresseSi;

  /// DATE : pas de date passée.
  final bool futur;

  /// DUREE : pas du sélecteur, en minutes.
  final int pas;

  const FicheChamp({
    required this.code,
    required this.label,
    required this.type,
    this.requis = false,
    this.valeurs = const [],
    this.unite,
    this.min,
    this.max,
    this.entier = false,
    this.lignes = 1,
    this.aide,
    this.adresseSi = const [],
    this.futur = false,
    this.pas = 0,
  });

  factory FicheChamp.depuisJson(Map<String, dynamic> j) {
    final code = _texteOuNull(j['code']) ?? '';
    return FicheChamp(
      code: code,
      label: _texteOuNull(j['label']) ?? code,
      type: (_texteOuNull(j['type']) ?? FicheType.texte).toUpperCase(),
      requis: _booleen(j['requis']),
      valeurs: _listeDeTextes(j['valeurs']),
      unite: _texteOuNull(j['unite']),
      min: _nombreOuNull(j['min']),
      max: _nombreOuNull(j['max']),
      entier: _booleen(j['entier']),
      lignes: (_entierOuNull(j['lignes']) ?? 1) < 1
          ? 1
          : (_entierOuNull(j['lignes']) ?? 1),
      aide: _texteOuNull(j['aide']),
      adresseSi: _listeDeTextes(j['adresseSi']),
      futur: _booleen(j['futur']),
      pas: _entierOuNull(j['pas']) ?? 0,
    );
  }

  /// Ce choix de la liste oblige-t-il à donner une adresse ?
  bool exigeAdresse(dynamic valeur) {
    if (valeur == null || adresseSi.isEmpty) return false;
    final v = valeur.toString().trim().toLowerCase();
    for (final a in adresseSi) {
      if (a.trim().toLowerCase() == v) return true;
    }
    return false;
  }
}

/// Une fiche d'une commande : sa définition, ce qui a été saisi et ce que l'appelant peut en faire.
class FicheEtape {
  final int? commandeId;
  final String code;
  final String etape;
  final String titre;
  final String? description;
  final String? icone;
  final String? couleur;

  /// Qui doit la remplir : CLIENT, PRESTATAIRE ou AGENT.
  final String acteur;

  /// Doit être remplie avant de quitter l'étape.
  final bool bloquante;

  /// Type de la photo associée (AVANT_INTERVENTION…) ou null.
  final String? preuve;
  final bool preuveObligatoire;
  final bool preuveFournie;

  final List<FicheChamp> champs;
  final Map<String, dynamic> valeurs;

  /// Valeurs proposées d'avance (reprises d'une autre fiche), jamais enregistrées d'office.
  final Map<String, dynamic> valeursInitiales;

  final bool remplie;
  final bool atteinte;
  final bool passee;
  final bool modifiable;
  final bool bloqueMaintenant;
  final String? auteurRole;
  final DateTime? dateMiseAJour;

  const FicheEtape({
    this.commandeId,
    required this.code,
    this.etape = '',
    required this.titre,
    this.description,
    this.icone,
    this.couleur,
    this.acteur = FicheActeur.client,
    this.bloquante = false,
    this.preuve,
    this.preuveObligatoire = false,
    this.preuveFournie = false,
    this.champs = const [],
    this.valeurs = const {},
    this.valeursInitiales = const {},
    this.remplie = false,
    this.atteinte = false,
    this.passee = false,
    this.modifiable = false,
    this.bloqueMaintenant = false,
    this.auteurRole,
    this.dateMiseAJour,
  });

  factory FicheEtape.depuisJson(Map<String, dynamic> j) {
    final champs = <FicheChamp>[];
    final brutChamps = j['champs'];
    if (brutChamps is List) {
      for (final c in brutChamps) {
        if (c is Map) {
          final champ = FicheChamp.depuisJson(Map<String, dynamic>.from(c));
          if (champ.code.isNotEmpty) champs.add(champ);
        }
      }
    }
    final code = _texteOuNull(j['code']) ?? '';
    return FicheEtape(
      commandeId: _entierOuNull(j['commandeId']),
      code: code,
      etape: _texteOuNull(j['etape']) ?? '',
      titre: _texteOuNull(j['titre']) ?? code,
      description: _texteOuNull(j['description']),
      icone: _texteOuNull(j['icone']),
      couleur: _texteOuNull(j['couleur']),
      acteur: (_texteOuNull(j['acteur']) ?? FicheActeur.client).toUpperCase(),
      bloquante: _booleen(j['bloquante']),
      preuve: _texteOuNull(j['preuve']),
      preuveObligatoire: _booleen(j['preuveObligatoire']),
      preuveFournie: _booleen(j['preuveFournie']),
      champs: champs,
      valeurs: _table(j['valeurs']),
      valeursInitiales: _table(j['valeursInitiales']),
      remplie: _booleen(j['remplie']),
      atteinte: _booleen(j['atteinte']),
      passee: _booleen(j['passee']),
      modifiable: _booleen(j['modifiable']),
      bloqueMaintenant: _booleen(j['bloqueMaintenant']),
      auteurRole: _texteOuNull(j['auteurRole']),
      dateMiseAJour: _dateOuNull(j['dateMiseAJour']),
    );
  }

  /// Les valeurs avec lesquelles le formulaire démarre : la saisie existante, sinon les valeurs proposées.
  Map<String, dynamic> get valeursDeDepart => remplie ? valeurs : valeursInitiales;

  /// Le serveur a-t-il encore besoin d'une photo pour cette fiche ?
  bool get photoManquante =>
      preuve != null && preuveObligatoire && !preuveFournie;

  FicheChamp? champ(String code) {
    for (final c in champs) {
      if (c.code == code) return c;
    }
    return null;
  }

  /// Une copie de la fiche avec une autre valeur de « photo fournie ».
  FicheEtape avecPhoto(bool fournie) => FicheEtape(
        commandeId: commandeId,
        code: code,
        etape: etape,
        titre: titre,
        description: description,
        icone: icone,
        couleur: couleur,
        acteur: acteur,
        bloquante: bloquante,
        preuve: preuve,
        preuveObligatoire: preuveObligatoire,
        preuveFournie: fournie,
        champs: champs,
        valeurs: valeurs,
        valeursInitiales: valeursInitiales,
        remplie: remplie,
        atteinte: atteinte,
        passee: passee,
        modifiable: modifiable,
        bloqueMaintenant: bloqueMaintenant,
        auteurRole: auteurRole,
        dateMiseAJour: dateMiseAJour,
      );
}

DateTime? _dateOuNull(dynamic brut) {
  if (brut == null) return null;
  if (brut is List && brut.length >= 3) {
    // Jackson peut écrire une date sous forme de tableau [2026, 12, 14, 16, 30, 0].
    final n = brut.map((e) => _entierOuNull(e) ?? 0).toList();
    return DateTime(n[0], n[1], n[2], n.length > 3 ? n[3] : 0,
        n.length > 4 ? n[4] : 0, n.length > 5 ? n[5] : 0);
  }
  return DateTime.tryParse(brut.toString());
}

/// Une fiche qui empêche de quitter l'étape.
class FicheRef {
  final String code;
  final String titre;
  final String acteur;
  const FicheRef({required this.code, required this.titre, required this.acteur});

  factory FicheRef.depuisJson(Map<String, dynamic> j) => FicheRef(
        code: _texteOuNull(j['code']) ?? '',
        titre: _texteOuNull(j['titre']) ?? '',
        acteur: (_texteOuNull(j['acteur']) ?? '').toUpperCase(),
      );
}

/// Peut-on quitter l'étape en cours ? « dur » : la personne doit remplir la fiche elle-même.
class FicheBlocage {
  final bool bloque;
  final bool dur;
  final String message;
  final List<FicheRef> fiches;

  const FicheBlocage({
    this.bloque = false,
    this.dur = false,
    this.message = '',
    this.fiches = const [],
  });

  static const aucun = FicheBlocage();

  factory FicheBlocage.depuisJson(Map<String, dynamic> j) {
    final fiches = <FicheRef>[];
    final brut = j['fiches'];
    if (brut is List) {
      for (final f in brut) {
        if (f is Map) fiches.add(FicheRef.depuisJson(Map<String, dynamic>.from(f)));
      }
    }
    return FicheBlocage(
      bloque: _booleen(j['bloque']),
      dur: _booleen(j['dur']),
      message: _texteOuNull(j['message']) ?? '',
      fiches: fiches,
    );
  }
}

/// Un créneau de l'agenda du prestataire : confirmé par lui, ou simple demande d'un client.
class RendezVousAgenda {
  final int? commandeId;
  final String ficheCode;
  final String titre;

  /// CONFIRME ou DEMANDE.
  final String statut;
  final DateTime date;
  final String debut;
  final String fin;
  final int dureeMinutes;
  final String? client;
  final String? statutCommande;

  const RendezVousAgenda({
    this.commandeId,
    required this.ficheCode,
    required this.titre,
    required this.statut,
    required this.date,
    required this.debut,
    required this.fin,
    required this.dureeMinutes,
    this.client,
    this.statutCommande,
  });

  bool get confirme => statut == 'CONFIRME';

  /// Un créneau sans date lisible est ignoré par l'appelant (null).
  static RendezVousAgenda? depuisJson(Map<String, dynamic> j) {
    final date = DateTime.tryParse(_texteOuNull(j['date']) ?? '');
    if (date == null) return null;
    return RendezVousAgenda(
      commandeId: _entierOuNull(j['commandeId']),
      ficheCode: _texteOuNull(j['ficheCode']) ?? '',
      titre: _texteOuNull(j['titre']) ?? 'Rendez-vous',
      statut: (_texteOuNull(j['statut']) ?? 'DEMANDE').toUpperCase(),
      date: DateTime(date.year, date.month, date.day),
      debut: _texteOuNull(j['debut']) ?? '',
      fin: _texteOuNull(j['fin']) ?? '',
      dureeMinutes: _entierOuNull(j['dureeMinutes']) ?? 0,
      client: _texteOuNull(j['client']),
      statutCommande: _texteOuNull(j['statutCommande']),
    );
  }
}

/// Mise en forme des valeurs pour la lecture (sans logique de service).
class FicheFormat {
  FicheFormat._();

  static String _deux(int n) => n < 10 ? '0$n' : '$n';

  /// « 2026-12-20 » → « 20/12/2026 »
  static String date(String? iso) {
    if (iso == null) return '';
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    return '${_deux(d.day)}/${_deux(d.month)}/${d.year}';
  }

  static String dateDe(DateTime d) =>
      '${_deux(d.day)}/${_deux(d.month)}/${d.year}';

  /// « 2026-12-20 » (pour le serveur)
  static String iso(DateTime d) => '${d.year}-${_deux(d.month)}-${_deux(d.day)}';

  /// 90 → « 1 h 30 », 45 → « 45 min », 120 → « 2 h »
  static String duree(num? minutes) {
    if (minutes == null) return '';
    final m = minutes.round();
    if (m < 60) return '$m min';
    final h = m ~/ 60;
    final r = m % 60;
    return r == 0 ? '$h h' : '$h h ${_deux(r)}';
  }

  /// 1500.0 → « 1 500 » ; 12.5 → « 12,5 »
  static String nombre(dynamic v) {
    final n = _nombreOuNull(v);
    if (n == null) return v?.toString() ?? '';
    if (n.isNaN || n.isInfinite) return v.toString();
    String brut;
    if (n == n.truncateToDouble()) {
      brut = n.toInt().toString();
    } else {
      brut = n.toString().replaceAll('.', ',');
      return brut;
    }
    final negatif = brut.startsWith('-');
    final chiffres = negatif ? brut.substring(1) : brut;
    final sb = StringBuffer();
    for (var i = 0; i < chiffres.length; i++) {
      if (i > 0 && (chiffres.length - i) % 3 == 0) sb.write(' ');
      sb.write(chiffres[i]);
    }
    return negatif ? '-$sb' : sb.toString();
  }

  /// La valeur d'un champ telle qu'on la lit : « Oui », « 20/12/2026 », « 1 h 30 », « 4/5 », « 15 000 FCFA »…
  static String valeur(FicheChamp champ, dynamic v) {
    if (v == null) return '';
    switch (champ.type) {
      case FicheType.booleen:
        return _booleen(v) ? 'Oui' : 'Non';
      case FicheType.date:
        return date(v.toString());
      case FicheType.duree:
        return duree(_nombreOuNull(v));
      case FicheType.note:
        return '${nombre(v)}/5';
      case FicheType.nombre:
        final n = nombre(v);
        return champ.unite == null ? n : '$n ${champ.unite}';
      default:
        return v.toString();
    }
  }
}