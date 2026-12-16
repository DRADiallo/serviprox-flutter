// lib/features/carte/geocodage_adresse.dart
//
// Trouver sur la carte une ADRESSE écrite librement par le client
// (« Villa 23, Almadies, près du rond-point ») avec Nominatim.
//
// Les adresses du quotidien (numéro de villa, « près de la mosquée »…) ne sont presque
// jamais connues d'OpenStreetMap telles quelles. On nettoie donc la saisie (on retire les
// numéros de villa / lot / porte, les « près de… », « en face de… », « chez… » et le mot
// « Sénégal »), puis on cherche l'adresse nettoyée et, si besoin, des versions de plus en
// plus courtes (on retire le premier morceau, le plus précis) :
//
//   « Rue 10 x 11, Médina, Dakar »  →  « Rue 10 x 11, Médina, Dakar »
//                                   →  « Médina, Dakar »
//                                   →  « Dakar »
//
// Trois requêtes au maximum, et on s'arrête à la première qui donne un résultat. Le service
// GeocodageService s'impose déjà un délai minimal entre deux requêtes et garde les réponses
// en mémoire ; rien n'est envoyé tant que la personne n'a pas validé (bouton « Localiser »).
//
// ⚠ RÈGLES DU SERVEUR PUBLIC NOMINATIM — https://operations.osmfoundation.org/policies/nominatim/
//   • 1 requête par seconde au maximum pour TOUTE l'application ;
//   • pas d'auto-complétion : jamais de requête à chaque lettre tapée ;
//   • l'application s'identifie (User-Agent sur mobile, Referer envoyé par le navigateur) ;
//   • résultats gardés en mémoire, mention « © OpenStreetMap contributors » visible ;
//   • aucune donnée personnelle : seule l'adresse tapée est envoyée (ni nom, ni téléphone).
//   Pour la production : hébergement propre ou fournisseur dédié, voir geocodage_service.dart.

import '../../core/services/geocodage_service.dart';

/// Adresse retrouvée sur la carte
class AdresseLocalisee {
  /// Meilleur résultat de Nominatim
  final LieuTrouve lieu;

  /// Texte réellement envoyé au serveur pour l'obtenir
  final String requete;

  /// 0 = adresse complète (nettoyée) ; 1, 2 = version raccourcie
  final int essai;

  const AdresseLocalisee({
    required this.lieu,
    required this.requete,
    required this.essai,
  });

  /// L'adresse complète a été trouvée (et non une version raccourcie)
  bool get complete => essai == 0;
}

class GeocodageAdresse {
  GeocodageAdresse._();

  /// Nombre maximal de requêtes pour une adresse
  static const int maxEssais = 3;

  // Morceaux séparés par virgule, point-virgule, retour à la ligne ou « - »
  static final RegExp _separateurs = RegExp(r'[,;\n\r]+|\s[-–—]\s');

  // Indications de proximité (sur le texte sans accents, en minuscules)
  static final RegExp _proximite = RegExp(
      r'^(?:pres|proche|a cote|derriere|devant|en face|face|juste|apres|avant|vers|non loin|au niveau|a proximite|proximite|chez)\b');

  // « Villa 23 », « Lot 5B », « N° 12 », « Porte 3 »… au début d'un morceau
  static final RegExp _uniteNumero = RegExp(
      r'^(?:villa|lot|lots|porte|appt|appartement|etage|batiment|bat|immeuble|numero|num|no|n)\s*[°.:]?\s*\d+\s*[a-z]?(?=\s|$)\s*');

  // Un morceau qui n'est qu'un numéro : « 23 », « 23b »
  static final RegExp _numeroSeul = RegExp(r'^\d+\s*[a-z]?$');

  // Le pays est déjà imposé par GeocodageService (countrycodes)
  static final RegExp _pays =
      RegExp(r'^(?:republique du senegal|senegal|sn)$');

  static const Map<String, String> _accents = <String, String>{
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

  // Remplace lettre par lettre : la longueur ne change pas, les positions restent valables
  static String _sansAccents(String s) {
    final b = StringBuffer();
    for (final c in s.split('')) {
      b.write(_accents[c] ?? c);
    }
    return b.toString();
  }

  /// Un morceau d'adresse nettoyé ; null s'il ne sert à rien pour chercher sur la carte.
  static String? _nettoyerMorceau(String morceau) {
    var texte = GeocodageService.normaliserRequete(morceau);
    if (texte.isEmpty) return null;

    var simple = _sansAccents(texte).toLowerCase();
    if (_proximite.hasMatch(simple)) return null;
    if (_pays.hasMatch(simple)) return null;

    final m = _uniteNumero.firstMatch(simple);
    if (m != null && simple.length == texte.length) {
      texte = texte.substring(m.end).trim();
      simple = simple.substring(m.end).trim();
    }
    if (texte.isEmpty) return null;
    if (_numeroSeul.hasMatch(simple)) return null;
    return texte;
  }

  /// Les requêtes à essayer, de la plus précise à la plus large (3 au plus, sans doublon).
  /// Liste vide = rien d'exploitable (ex. : « près de la mosquée » seul).
  static List<String> variantes(String saisie) {
    final utiles = <String>[];
    for (final brut in saisie.split(_separateurs)) {
      final morceau = _nettoyerMorceau(brut);
      if (morceau != null) utiles.add(morceau);
    }
    if (utiles.isEmpty) return const <String>[];

    final candidats = <String>[];
    for (var k = 0; k < utiles.length && candidats.length < maxEssais; k++) {
      final texte = utiles.sublist(k).join(', ');
      if (texte.length < GeocodageService.longueurMin ||
          texte.length > GeocodageService.longueurMax) {
        continue;
      }
      if (candidats.any((c) => c.toLowerCase() == texte.toLowerCase())) {
        continue;
      }
      candidats.add(texte);
    }
    return candidats;
  }

  /// Cherche l'adresse sur la carte. null = introuvable.
  /// Lève une GeocodageException (message prêt à afficher) si le service est injoignable :
  /// dans ce cas on n'insiste pas avec les versions raccourcies.
  /// À appeler SEULEMENT quand la personne valide (jamais à chaque lettre tapée).
  static Future<AdresseLocalisee?> localiser(String saisie) async {
    final essais = variantes(saisie);
    for (var i = 0; i < essais.length; i++) {
      final lieux = await GeocodageService.rechercher(essais[i]);
      if (lieux.isNotEmpty) {
        return AdresseLocalisee(lieu: lieux.first, requete: essais[i], essai: i);
      }
    }
    return null;
  }
}