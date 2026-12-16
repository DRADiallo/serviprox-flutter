// lib/features/commande/date_heure_commande.dart
//
// DATE + HEURE DE LA COMMANDE
// ───────────────────────────
// Le serveur envoie deux champs :
//   • dateCommande       → « 2026-12-11 »                (date seule, historique)
//   • dateHeureCommande  → « 2026-12-11T12:11:05.123 »   (date + heure, pour l'affichage)
//
// DateHeureCommande.format(commande) rend « 11/12/2026 à 12h 11 mn ».
// Tant que le serveur n'envoie pas encore dateHeureCommande, on retombe sur la date
// seule (« 11/12/2026 ») : rien ne casse, l'heure apparaît dès que le backend la fournit.
//
// L'heure est celle que le serveur a enregistrée quand le client a validé la commande.

class DateHeureCommande {
  DateHeureCommande._();

  // Java envoie jusqu'à 9 chiffres de fraction (« .123456789 ») : inutiles ici.
  static final RegExp _fraction = RegExp(r'\.\d+');
  static final RegExp _contientHeure = RegExp(r'\d{1,2}:\d{2}');

  /// Texte ISO → DateTime, ou null si illisible.
  static DateTime? lire(dynamic brut) {
    final s = brut?.toString().trim() ?? '';
    if (s.isEmpty) return null;
    final dt = DateTime.tryParse(s.replaceFirst(_fraction, ''));
    if (dt == null) return null;
    return dt.isUtc ? dt.toLocal() : dt;
  }

  static String _deux(int n) => n.toString().padLeft(2, '0');

  /// « 11/12/2026 à 12h 11 mn ». Si le texte ne contient pas d'heure → « 11/12/2026 ».
  /// null si le texte est vide ou illisible.
  static String? depuisTexte(dynamic brut) {
    final dt = lire(brut);
    if (dt == null) return null;
    final date = '${_deux(dt.day)}/${_deux(dt.month)}/${dt.year}';
    final aHeure = _contientHeure.hasMatch(brut.toString());
    return aHeure ? '$date à ${_deux(dt.hour)}h ${_deux(dt.minute)} mn' : date;
  }

  /// Date (+ heure) de la commande telle que le serveur l'a renvoyée.
  /// Ordre : dateHeureCommande (date + heure) → dateCommande (date seule) → « - ».
  static String format(Map<String, dynamic> commande) {
    return depuisTexte(commande['dateHeureCommande']) ??
        depuisTexte(commande['dateCommande']) ??
        '-';
  }
}