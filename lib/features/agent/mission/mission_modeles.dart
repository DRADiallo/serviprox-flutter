// ═══════════════════════════════════════════════════════════════════
// Modèles du module « mission » — le travail de terrain d'un agent
// ═══════════════════════════════════════════════════════════════════
//
// COUCHE 1 : ces classes ne parlent JAMAIS de pressing, de réparation ou de soins.
// Tout le vocabulaire (libellés, étapes, icônes, couleurs, preuves) arrive déjà
// écrit par le serveur, qui l'a lu dans la Couche 2 (ConfigurationService.missionsAgent).
// L'application affiche ce qu'on lui donne ; ajouter un service ne change aucune
// ligne de ce fichier.
//
// Lecture tolérante : un champ absent ou mal typé donne une valeur neutre, jamais une
// exception (un serveur plus récent peut ajouter des champs sans casser l'application).

import '../../../core/services/geo_service.dart';

// ── Lecture tolérante du JSON ──────────────────────────────────────

String? _texte(dynamic v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

double? _nombre(dynamic v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim().replaceAll(',', '.'));
  return null;
}

int? _entier(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v.trim());
  return null;
}

bool _booleen(dynamic v) => v == true || v == 'true';

DateTime? _date(dynamic v) {
  if (v == null) return null;
  if (v is List && v.length >= 3 && v.every((e) => e is num)) {
    // Spring peut sérialiser une date en tableau [année, mois, jour, heure, minute, seconde]
    int n(int i) => i < v.length ? (v[i] as num).toInt() : 0;
    return DateTime(n(0), n(1), n(2), n(3), n(4), n(5));
  }
  return DateTime.tryParse(v.toString());
}

Map<String, dynamic>? _objet(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : null;

// ── Un lieu ────────────────────────────────────────────────────────

/// Un lieu où l'agent doit se rendre (chez le client, à l'atelier du prestataire).
///
/// « precision » dit ce que l'on sait :
///   EXACTE  coordonnées précises (épingle posée sur la carte)
///   COMPTE  coordonnées enregistrées sur le compte
///   ADRESSE texte seulement (la carte peut le chercher)
///   AUCUNE  rien de connu
class LieuMission {
  final String? nom;
  final String? telephone;
  final String? adresse;
  final String? repere;
  final double? latitude;
  final double? longitude;
  final String precision;
  final String? origine;

  const LieuMission({
    this.nom,
    this.telephone,
    this.adresse,
    this.repere,
    this.latitude,
    this.longitude,
    this.precision = 'AUCUNE',
    this.origine,
  });

  static const LieuMission vide = LieuMission();

  factory LieuMission.depuisJson(dynamic json) {
    final j = _objet(json);
    if (j == null) return vide;
    final lat = _nombre(j['latitude']);
    final lng = _nombre(j['longitude']);
    final complet = lat != null && lng != null;
    return LieuMission(
      nom: _texte(j['nom']),
      telephone: _texte(j['telephone']),
      adresse: _texte(j['adresse']),
      repere: _texte(j['repere']),
      latitude: complet ? lat : null,
      longitude: complet ? lng : null,
      precision: _texte(j['precision']) ?? 'AUCUNE',
      origine: _texte(j['origine']),
    );
  }

  bool get aPosition => latitude != null && longitude != null;

  PositionGps? get position =>
      aPosition ? PositionGps(latitude!, longitude!) : null;

  bool get aAdresse => adresse != null;

  /// Ni adresse ni coordonnées : il faut appeler pour savoir où aller.
  bool get inconnu => !aPosition && !aAdresse;

  String get libelleAdresse => adresse ?? 'Adresse non renseignée';

  /// Même lieu, avec une position choisie sur la carte (avant relecture du serveur).
  LieuMission avecPosition(PositionGps p) => LieuMission(
        nom: nom,
        telephone: telephone,
        adresse: adresse,
        repere: repere,
        latitude: p.latitude,
        longitude: p.longitude,
        precision: 'EXACTE',
        origine: origine,
      );
}

class ContactMission {
  final int? id;
  final String nom;
  final String? telephone;

  const ContactMission({this.id, this.nom = '', this.telephone});

  static ContactMission? depuisJson(dynamic json) {
    final j = _objet(json);
    if (j == null) return null;
    return ContactMission(
      id: _entier(j['id']),
      nom: _texte(j['nom']) ?? '',
      telephone: _texte(j['telephone']),
    );
  }
}

/// L'agent et sa dernière position connue du serveur.
class AgentMission {
  final int? id;
  final String nom;
  final String? telephone;
  final double? latitude;
  final double? longitude;

  const AgentMission(
      {this.id, this.nom = '', this.telephone, this.latitude, this.longitude});

  static AgentMission? depuisJson(dynamic json) {
    final j = _objet(json);
    if (j == null) return null;
    final lat = _nombre(j['latitude']);
    final lng = _nombre(j['longitude']);
    final complet = lat != null && lng != null;
    return AgentMission(
      id: _entier(j['id']),
      nom: _texte(j['nom']) ?? '',
      telephone: _texte(j['telephone']),
      latitude: complet ? lat : null,
      longitude: complet ? lng : null,
    );
  }

  PositionGps? get position => (latitude != null && longitude != null)
      ? PositionGps(latitude!, longitude!)
      : null;
}

// ── Une étape ──────────────────────────────────────────────────────

class EtapeMission {
  final String code;
  final String libelle;

  /// CLIENT, PRESTATAIRE ou null : vers où va l'agent pour valider cette étape.
  final String? cible;

  /// Étape « je suis arrivé » : l'application suggère de la valider près du but.
  final bool arrivee;

  /// Type de preuve photo associé (nom d'un TypePreuve du serveur), ou null.
  final String? preuve;
  final bool preuveObligatoire;

  /// La durée jusqu'à l'étape suivante est mesurée.
  final bool chrono;
  final bool fait;
  final DateTime? faitLe;

  const EtapeMission({
    required this.code,
    required this.libelle,
    this.cible,
    this.arrivee = false,
    this.preuve,
    this.preuveObligatoire = false,
    this.chrono = false,
    this.fait = false,
    this.faitLe,
  });

  static EtapeMission? depuisJson(dynamic json) {
    final j = _objet(json);
    if (j == null) return null;
    final code = _texte(j['code']);
    if (code == null) return null;
    return EtapeMission(
      code: code,
      libelle: _texte(j['libelle']) ?? code,
      cible: _texte(j['cible']),
      arrivee: _booleen(j['arrivee']),
      preuve: _texte(j['preuve']),
      preuveObligatoire: _booleen(j['preuveObligatoire']),
      chrono: _booleen(j['chrono']),
      fait: _booleen(j['fait']),
      faitLe: _date(j['faitLe']),
    );
  }
}

// ── Une mission ────────────────────────────────────────────────────

class MissionAgent {
  final int affectationId;
  final int commandeId;
  final String typeMission;
  final String libelle;
  final String? icone;
  final String? couleur;
  final String? consignes;
  final String? etapeCommande;
  final String? libelleService;

  /// EN_ATTENTE (à accepter), CONFIRMEE, EN_COURS, TERMINEE, REFUSEE.
  final String statut;
  final String? etapeCourante;
  final int indexEtape;
  final String? prochaineEtape;
  final String? cibleCourante;
  final List<EtapeMission> etapes;
  final DateTime? dateAffectation;
  final DateTime? debutMission;
  final DateTime? finMission;
  final int? ordrePassage;
  final String? zoneGeographique;

  final LieuMission lieuClient;
  final LieuMission lieuPrestataire;

  /// Le lieu de la cible courante ; null si la mission est terminée ou refusée.
  final LieuMission? pointCourant;
  final ContactMission? client;
  final ContactMission? prestataire;
  final AgentMission? agent;

  final String? statutCommande;
  final String? etapeCommandeCourante;
  final String? contenu;
  final String? modeDepot;
  final double? montantTotal;

  const MissionAgent({
    required this.affectationId,
    required this.commandeId,
    required this.typeMission,
    required this.libelle,
    this.icone,
    this.couleur,
    this.consignes,
    this.etapeCommande,
    this.libelleService,
    required this.statut,
    this.etapeCourante,
    this.indexEtape = -1,
    this.prochaineEtape,
    this.cibleCourante,
    this.etapes = const [],
    this.dateAffectation,
    this.debutMission,
    this.finMission,
    this.ordrePassage,
    this.zoneGeographique,
    this.lieuClient = LieuMission.vide,
    this.lieuPrestataire = LieuMission.vide,
    this.pointCourant,
    this.client,
    this.prestataire,
    this.agent,
    this.statutCommande,
    this.etapeCommandeCourante,
    this.contenu,
    this.modeDepot,
    this.montantTotal,
  });

  factory MissionAgent.depuisJson(Map<String, dynamic> j) {
    final etapes = <EtapeMission>[];
    final brutes = j['etapes'];
    if (brutes is List) {
      for (final e in brutes) {
        final etape = EtapeMission.depuisJson(e);
        if (etape != null) etapes.add(etape);
      }
    }
    final point = _objet(j['pointCourant']);
    return MissionAgent(
      affectationId: _entier(j['affectationId']) ?? 0,
      commandeId: _entier(j['commandeId']) ?? 0,
      typeMission: _texte(j['typeMission']) ?? '',
      libelle: _texte(j['libelle']) ?? 'Mission',
      icone: _texte(j['icone']),
      couleur: _texte(j['couleur']),
      consignes: _texte(j['consignes']),
      etapeCommande: _texte(j['etapeCommande']),
      libelleService: _texte(j['libelleService']),
      statut: _texte(j['statut']) ?? 'EN_ATTENTE',
      etapeCourante: _texte(j['etapeCourante']),
      indexEtape: _entier(j['indexEtape']) ?? -1,
      prochaineEtape: _texte(j['prochaineEtape']),
      cibleCourante: _texte(j['cibleCourante']),
      etapes: etapes,
      dateAffectation: _date(j['dateAffectation']),
      debutMission: _date(j['debutMission']),
      finMission: _date(j['finMission']),
      ordrePassage: _entier(j['ordrePassage']),
      zoneGeographique: _texte(j['zoneGeographique']),
      lieuClient: LieuMission.depuisJson(j['lieuClient']),
      lieuPrestataire: LieuMission.depuisJson(j['lieuPrestataire']),
      pointCourant: point == null ? null : LieuMission.depuisJson(point),
      client: ContactMission.depuisJson(j['client']),
      prestataire: ContactMission.depuisJson(j['prestataire']),
      agent: AgentMission.depuisJson(j['agent']),
      statutCommande: _texte(j['statutCommande']),
      etapeCommandeCourante: _texte(j['etapeCommandeCourante']),
      contenu: _texte(j['contenu']),
      modeDepot: _texte(j['modeDepot']),
      montantTotal: _nombre(j['montantTotal']),
    );
  }

  // ── États ──
  bool get enAttente => statut == 'EN_ATTENTE';
  bool get active => statut == 'CONFIRMEE' || statut == 'EN_COURS';
  bool get enCours => statut == 'EN_COURS';
  bool get terminee => statut == 'TERMINEE';
  bool get refusee => statut == 'REFUSEE';

  /// À traiter : à accepter ou en cours (pas terminée, pas refusée).
  bool get ouverte => enAttente || active;

  // ── Étapes ──
  EtapeMission? get etapeSuivante {
    final code = prochaineEtape;
    if (code == null) return null;
    for (final e in etapes) {
      if (e.code == code) return e;
    }
    return null;
  }

  int get etapesFaites => etapes.where((e) => e.fait).length;

  /// Avancement de 0.0 à 1.0.
  double get progression =>
      etapes.isEmpty ? 0.0 : etapesFaites / etapes.length;

  /// Dernière étape validée (null si aucune).
  EtapeMission? get derniereEtapeFaite {
    EtapeMission? derniere;
    for (final e in etapes) {
      if (e.fait) derniere = e;
    }
    return derniere;
  }

  /// Une durée est en train d'être mesurée : la dernière étape faite a « chrono »
  /// et la mission n'est pas terminée. Renvoie l'heure de départ du chronomètre.
  DateTime? get debutChrono {
    if (!ouverte) return null;
    final e = derniereEtapeFaite;
    return (e != null && e.chrono) ? e.faitLe : null;
  }

  // ── Personnes et lieux ──
  /// Le contact de la cible courante (celui chez qui on va), à défaut le client.
  ContactMission? get contactCible {
    if (cibleCourante == 'PRESTATAIRE') return prestataire ?? client;
    return client ?? prestataire;
  }

  /// Le téléphone du lieu visé en ce moment.
  String? get telephoneCible =>
      pointCourant?.telephone ?? contactCible?.telephone;

  String get nomCible {
    final p = pointCourant;
    if (p != null && p.nom != null) return p.nom!;
    final c = contactCible;
    return (c != null && c.nom.isNotEmpty) ? c.nom : 'Destination';
  }
}

// ── Les types de mission proposés au prestataire ────────────────────

class TypeMissionPropose {
  final String code;
  final String libelle;
  final String? icone;
  final String? couleur;
  final String? etapeCommande;
  final int nombreEtapes;
  final bool dejaAssignee;
  /// Faux si la mission ne peut plus être confiée (commande clôturée, étape dépassée).
  final bool assignable;
  /// Pourquoi, prêt à afficher ; null si la mission peut être confiée.
  final String? raisonRefus;

  final String? statutAffectation;
  final String? nomAgent;

  const TypeMissionPropose({
    required this.code,
    required this.libelle,
    this.icone,
    this.couleur,
    this.etapeCommande,
    this.nombreEtapes = 0,
    this.dejaAssignee = false,
    this.assignable = true,
    this.raisonRefus,
    this.statutAffectation,
    this.nomAgent,
  });

  static TypeMissionPropose? depuisJson(dynamic json) {
    final j = _objet(json);
    if (j == null) return null;
    final code = _texte(j['code']);
    if (code == null) return null;
    return TypeMissionPropose(
      code: code,
      libelle: _texte(j['libelle']) ?? code,
      icone: _texte(j['icone']),
      couleur: _texte(j['couleur']),
      etapeCommande: _texte(j['etapeCommande']),
      nombreEtapes: _entier(j['nombreEtapes']) ?? 0,
      dejaAssignee: _booleen(j['dejaAssignee']),
      assignable: j['assignable'] != false && j['assignable'] != 'false',
      raisonRefus: _texte(j['raisonRefus']),
      statutAffectation: _texte(j['statutAffectation']),
      nomAgent: _texte(j['nomAgent']),
    );
  }
}

/// Le lieu où le client est servi, tel que le serveur le garde pour une commande.
class LieuCommande {
  final String? adresse;
  final double? latitude;
  final double? longitude;
  final String? repere;
  final String? origine;

  const LieuCommande(
      {this.adresse, this.latitude, this.longitude, this.repere, this.origine});

  static LieuCommande? depuisJson(dynamic json) {
    final j = _objet(json);
    if (j == null) return null;
    final lat = _nombre(j['latitude']);
    final lng = _nombre(j['longitude']);
    final complet = lat != null && lng != null;
    return LieuCommande(
      adresse: _texte(j['adresse']),
      latitude: complet ? lat : null,
      longitude: complet ? lng : null,
      repere: _texte(j['repere']),
      origine: _texte(j['origine']),
    );
  }
}