// ═══════════════════════════════════════════════════════════════════
// Formulaire d'une fiche : un champ d'écran par type de champ de la configuration
// ═══════════════════════════════════════════════════════════════════
//
// Le formulaire se construit TOUT SEUL à partir de la définition reçue du serveur (Couche 2) :
// texte, nombre, choix, oui/non, date, heure, durée, note. Aucun champ n'est écrit « en dur »
// pour la réparation ou les soins. Le serveur contrôle ensuite chaque saisie ; ici on vérifie
// seulement ce qui évite un aller-retour inutile (un champ obligatoire vide).

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/constants/app_colors.dart';
import 'fiche_modeles.dart';

const Color _rouge = Color(0xFFC62828);

// ═══════════════════════════════════════════════════════════════════
// Les bornes d'une durée (en minutes)
// ═══════════════════════════════════════════════════════════════════

class _BornesDuree {
  final int min;
  final int max;
  final int pas;
  const _BornesDuree(this.min, this.max, this.pas);
}

_BornesDuree _bornesDuree(FicheChamp c) {
  var min = c.min != null ? c.min!.round() : 5;
  var max = c.max != null ? c.max!.round() : 1440;
  if (min < 1) min = 1;
  if (max < min) max = min;
  final pas = c.pas > 0 ? c.pas : 5;
  return _BornesDuree(min, max, pas);
}

/// La durée proposée au départ : une heure, ramenée dans les bornes et alignée sur le pas.
int _dureeDeDepart(FicheChamp c) {
  final b = _bornesDuree(c);
  var v = 60;
  if (v < b.min) v = b.min;
  if (v > b.max) v = b.max;
  final alignee = b.min + ((v - b.min) / b.pas).round() * b.pas;
  return alignee > b.max ? b.max : alignee;
}

// ═══════════════════════════════════════════════════════════════════
// L'état d'un formulaire
// ═══════════════════════════════════════════════════════════════════

class FicheFormulaireControleur extends ChangeNotifier {
  final FicheEtape fiche;
  final Map<String, dynamic> _valeurs = <String, dynamic>{};
  bool _erreursVisibles = false;

  /// Adresse de l'intervention (seulement à la commande, quand un choix l'exige).
  String adresse = '';
  String repere = '';

  FicheFormulaireControleur(this.fiche, {Map<String, dynamic>? depart}) {
    final source = depart ?? fiche.valeursDeDepart;
    for (final c in fiche.champs) {
      final v = source[c.code];
      if (v != null && !(v is String && v.trim().isEmpty)) {
        _valeurs[c.code] = v;
      }
      // Une durée obligatoire démarre à une valeur raisonnable : il suffit de l'ajuster.
      if (c.type == FicheType.duree &&
          c.requis &&
          !_valeurs.containsKey(c.code)) {
        _valeurs[c.code] = _dureeDeDepart(c);
      }
    }
  }

  Map<String, dynamic> get valeurs => Map<String, dynamic>.from(_valeurs);

  dynamic valeur(String code) => _valeurs[code];

  void definir(String code, dynamic v) {
    if (v == null || (v is String && v.trim().isEmpty)) {
      _valeurs.remove(code);
    } else {
      _valeurs[code] = v;
    }
    notifyListeners();
  }

  bool get erreursVisibles => _erreursVisibles;

  /// La personne tape l'adresse : on ne redessine que pour effacer ou faire apparaître l'erreur.
  void definirAdresse(String texte) {
    final etaitVide = adresse.trim().isEmpty;
    adresse = texte;
    if (_erreursVisibles && etaitVide != texte.trim().isEmpty) notifyListeners();
  }

  void definirRepere(String texte) => repere = texte;

  void montrerErreurs() {
    _erreursVisibles = true;
    notifyListeners();
  }

  String? erreurChamp(FicheChamp c) {
    if (c.requis && !_valeurs.containsKey(c.code)) return 'Champ obligatoire';
    return null;
  }

  /// Un choix de la fiche exige-t-il une adresse (intervention chez le client) ?
  bool get adresseExigee {
    for (final c in fiche.champs) {
      if (c.type == FicheType.liste && c.exigeAdresse(_valeurs[c.code])) {
        return true;
      }
    }
    return false;
  }

  /// Le premier problème qu'on voit sans interroger le serveur, ou null.
  String? premiereErreur({bool avecAdresse = false}) {
    for (final c in fiche.champs) {
      if (erreurChamp(c) != null) return '« ${c.label} » est obligatoire.';
    }
    if (avecAdresse && adresseExigee && adresse.trim().isEmpty) {
      return "Indiquez l'adresse de l'intervention.";
    }
    return null;
  }
}

// ═══════════════════════════════════════════════════════════════════
// Le formulaire complet d'une fiche
// ═══════════════════════════════════════════════════════════════════

class FicheFormulaire extends StatelessWidget {
  final FicheEtape fiche;
  final FicheFormulaireControleur controleur;
  final Color couleur;

  /// À la commande : demander l'adresse si un choix l'exige (elle est enregistrée avec la commande).
  final bool avecAdresse;

  const FicheFormulaire({
    super.key,
    required this.fiche,
    required this.controleur,
    this.couleur = AppColors.primary,
    this.avecAdresse = false,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controleur,
      builder: (context, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final champ in fiche.champs)
              FicheChampWidget(
                key: ValueKey('${fiche.code}.${champ.code}'),
                champ: champ,
                controleur: controleur,
                couleur: couleur,
              ),
            if (controleur.adresseExigee)
              avecAdresse ? _blocAdresse() : _noteAdresse(),
          ],
        );
      },
    );
  }

  Widget _noteAdresse() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.amberLight,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, size: 16, color: AppColors.amber),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              "L'intervention aura lieu à l'adresse enregistrée avec la commande.",
              style: GoogleFonts.poppins(fontSize: 11, color: AppColors.amber),
            ),
          ),
        ],
      ),
    );
  }

  Widget _blocAdresse() {
    final erreur = controleur.erreursVisibles && controleur.adresse.trim().isEmpty;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.amberLight,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: erreur ? _rouge : AppColors.amber.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.place_outlined, size: 16, color: AppColors.amber),
              const SizedBox(width: 6),
              Text("Adresse de l'intervention *",
                  style: GoogleFonts.poppins(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.amber)),
            ],
          ),
          const SizedBox(height: 8),
          _ChampLibre(
            valeurInitiale: controleur.adresse,
            indice: 'Quartier, rue, numéro…',
            couleur: couleur,
            lignes: 2,
            auChangement: controleur.definirAdresse,
          ),
          const SizedBox(height: 8),
          _ChampLibre(
            valeurInitiale: controleur.repere,
            indice: 'Repère pour vous trouver (facultatif)',
            couleur: couleur,
            lignes: 1,
            auChangement: controleur.definirRepere,
          ),
          if (erreur)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Champ obligatoire',
                  style: GoogleFonts.poppins(fontSize: 11, color: _rouge)),
            ),
        ],
      ),
    );
  }
}

/// Une zone de texte sans lien avec un champ de la configuration (adresse, repère).
class _ChampLibre extends StatefulWidget {
  final String valeurInitiale;
  final String indice;
  final Color couleur;
  final int lignes;
  final ValueChanged<String> auChangement;

  const _ChampLibre({
    required this.valeurInitiale,
    required this.indice,
    required this.couleur,
    required this.lignes,
    required this.auChangement,
  });

  @override
  State<_ChampLibre> createState() => _ChampLibreEtat();
}

class _ChampLibreEtat extends State<_ChampLibre> {
  late final TextEditingController _c;

  @override
  void initState() {
    super.initState();
    _c = TextEditingController(text: widget.valeurInitiale);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _c,
      minLines: widget.lignes,
      maxLines: widget.lignes,
      textCapitalization: TextCapitalization.sentences,
      cursorColor: widget.couleur,
      style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textPrimary),
      onChanged: widget.auChangement,
      decoration: _decoration(widget.couleur, indice: widget.indice),
    );
  }
}

InputDecoration _decoration(Color couleur,
    {String? indice, String? suffixe, bool erreur = false}) {
  OutlineInputBorder bord(Color c, [double largeur = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: c, width: largeur),
      );
  return InputDecoration(
    isDense: true,
    filled: true,
    fillColor: Colors.white,
    hintText: indice,
    hintStyle: GoogleFonts.poppins(fontSize: 12, color: AppColors.textMuted),
    suffixText: suffixe,
    suffixStyle: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    enabledBorder: bord(erreur ? _rouge : AppColors.border),
    focusedBorder: bord(erreur ? _rouge : couleur, 1.6),
    border: bord(AppColors.border),
  );
}

// ═══════════════════════════════════════════════════════════════════
// Un champ : étiquette + éditeur adapté à son type + aide + erreur
// ═══════════════════════════════════════════════════════════════════

class FicheChampWidget extends StatelessWidget {
  final FicheChamp champ;
  final FicheFormulaireControleur controleur;
  final Color couleur;

  const FicheChampWidget({
    super.key,
    required this.champ,
    required this.controleur,
    required this.couleur,
  });

  @override
  Widget build(BuildContext context) {
    final erreur =
        controleur.erreursVisibles ? controleur.erreurChamp(champ) : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              text: champ.label,
              style: GoogleFonts.poppins(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary),
              children: [
                if (champ.requis)
                  const TextSpan(text: ' *', style: TextStyle(color: _rouge)),
              ],
            ),
          ),
          const SizedBox(height: 6),
          _editeur(context, erreur != null),
          if (champ.aide != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(champ.aide!,
                  style: GoogleFonts.poppins(
                      fontSize: 11, color: AppColors.textSecond)),
            ),
          if (erreur != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(erreur,
                  style: GoogleFonts.poppins(fontSize: 11, color: _rouge)),
            ),
        ],
      ),
    );
  }

  Widget _editeur(BuildContext context, bool enErreur) {
    switch (champ.type) {
      case FicheType.nombre:
        return _ChampTexteFiche(
            champ: champ,
            controleur: controleur,
            couleur: couleur,
            nombre: true,
            enErreur: enErreur);
      case FicheType.liste:
        return _choix(champ.valeurs, enErreur);
      case FicheType.booleen:
        return _ouiNon();
      case FicheType.date:
        return _boite(
          context,
          Icons.calendar_today_outlined,
          controleur.valeur(champ.code) == null
              ? 'Choisir une date'
              : FicheFormat.date(controleur.valeur(champ.code).toString()),
          controleur.valeur(champ.code) != null,
          enErreur,
          () => _choisirDate(context),
        );
      case FicheType.heure:
        return _boite(
          context,
          Icons.access_time,
          controleur.valeur(champ.code) == null
              ? 'Choisir une heure'
              : controleur.valeur(champ.code).toString(),
          controleur.valeur(champ.code) != null,
          enErreur,
          () => _choisirHeure(context),
        );
      case FicheType.duree:
        return _duree(enErreur);
      case FicheType.note:
        return _note();
      default:
        return _ChampTexteFiche(
            champ: champ,
            controleur: controleur,
            couleur: couleur,
            nombre: false,
            enErreur: enErreur);
    }
  }

  // ── Choix dans une liste ──────────────────────────────────────

  Widget _choix(List<String> options, bool enErreur) {
    final actuel = controleur.valeur(champ.code)?.toString().toLowerCase();
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final o in options)
          _pastille(
            o,
            actuel == o.toLowerCase(),
            enErreur,
            (choisi) {
              if (choisi) {
                controleur.definir(champ.code, o);
              } else if (!champ.requis) {
                controleur.definir(champ.code, null);
              }
            },
          ),
      ],
    );
  }

  Widget _ouiNon() {
    final v = controleur.valeur(champ.code);
    final actuel = v is bool ? v : null;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _pastille('Oui', actuel == true, false, (choisi) {
          controleur.definir(champ.code, choisi ? true : (champ.requis ? true : null));
        }),
        _pastille('Non', actuel == false, false, (choisi) {
          controleur.definir(champ.code, choisi ? false : (champ.requis ? false : null));
        }),
      ],
    );
  }

  Widget _pastille(
      String texte, bool choisie, bool enErreur, ValueChanged<bool> auChoix) {
    return ChoiceChip(
      label: Text(
        texte,
        style: GoogleFonts.poppins(
          fontSize: 12,
          fontWeight: choisie ? FontWeight.w700 : FontWeight.w500,
          color: choisie ? couleur : AppColors.textPrimary,
        ),
      ),
      selected: choisie,
      showCheckmark: false,
      onSelected: auChoix,
      backgroundColor: Colors.white,
      selectedColor: couleur.withValues(alpha: 0.12),
      side: BorderSide(
        color: choisie ? couleur : (enErreur ? _rouge : AppColors.border),
        width: choisie ? 1.6 : 1,
      ),
    );
  }

  // ── Boîte cliquable (date, heure) ─────────────────────────────

  Widget _boite(BuildContext context, IconData icone, String texte,
      bool rempli, bool enErreur, VoidCallback auClic) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: auClic,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: enErreur ? _rouge : AppColors.border),
        ),
        child: Row(
          children: [
            Icon(icone, size: 18, color: rempli ? couleur : AppColors.textMuted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                texte,
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: rempli ? FontWeight.w600 : FontWeight.w400,
                  color: rempli ? AppColors.textPrimary : AppColors.textMuted,
                ),
              ),
            ),
            const Icon(Icons.chevron_right, size: 18, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }

  Widget _avecCouleur(BuildContext context, Widget? enfant) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(primary: couleur),
      ),
      child: enfant ?? const SizedBox.shrink(),
    );
  }

  Future<void> _choisirDate(BuildContext context) async {
    final maintenant = DateTime.now();
    final aujourdhui = DateTime(maintenant.year, maintenant.month, maintenant.day);
    final premier = champ.futur ? aujourdhui : DateTime(aujourdhui.year - 5, 1, 1);
    final dernier = DateTime(aujourdhui.year + 3, 12, 31);
    var depart = DateTime.tryParse(controleur.valeur(champ.code)?.toString() ?? '') ??
        aujourdhui;
    if (depart.isBefore(premier)) depart = premier;
    if (depart.isAfter(dernier)) depart = dernier;
    final choisie = await showDatePicker(
      context: context,
      initialDate: depart,
      firstDate: premier,
      lastDate: dernier,
      builder: (ctx, enfant) => _avecCouleur(ctx, enfant),
    );
    if (choisie != null) {
      controleur.definir(champ.code, FicheFormat.iso(choisie));
    }
  }

  Future<void> _choisirHeure(BuildContext context) async {
    TimeOfDay depart = const TimeOfDay(hour: 9, minute: 0);
    final actuel = controleur.valeur(champ.code)?.toString() ?? '';
    final morceaux = actuel.split(':');
    if (morceaux.length >= 2) {
      final h = int.tryParse(morceaux[0]);
      final m = int.tryParse(morceaux[1]);
      if (h != null && m != null && h >= 0 && h < 24 && m >= 0 && m < 60) {
        depart = TimeOfDay(hour: h, minute: m);
      }
    }
    final choisie = await showTimePicker(
      context: context,
      initialTime: depart,
      builder: (ctx, enfant) {
        return MediaQuery(
          data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
          child: _avecCouleur(ctx, enfant),
        );
      },
    );
    if (choisie != null) {
      final h = choisie.hour < 10 ? '0${choisie.hour}' : '${choisie.hour}';
      final m = choisie.minute < 10 ? '0${choisie.minute}' : '${choisie.minute}';
      controleur.definir(champ.code, '$h:$m');
    }
  }

  // ── Durée (en minutes, par pas) ───────────────────────────────

  Widget _duree(bool enErreur) {
    final b = _bornesDuree(champ);
    final brut = controleur.valeur(champ.code);
    final actuelle = brut is num ? brut.round() : int.tryParse('${brut ?? ''}');

    if (actuelle == null) {
      return OutlinedButton.icon(
        onPressed: () => controleur.definir(champ.code, _dureeDeDepart(champ)),
        icon: Icon(Icons.timer_outlined, size: 18, color: couleur),
        label: Text('Définir la durée',
            style: GoogleFonts.poppins(
                fontSize: 12, fontWeight: FontWeight.w600, color: couleur)),
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: enErreur ? _rouge : AppColors.border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
    }

    void changer(int delta) {
      var v = actuelle + delta;
      if (v < b.min) v = b.min;
      if (v > b.max) v = b.max;
      controleur.definir(champ.code, v);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const Icon(Icons.remove_circle_outline),
            color: couleur,
            onPressed: actuelle <= b.min ? null : () => changer(-b.pas),
          ),
          Text(FicheFormat.duree(actuelle),
              style: GoogleFonts.poppins(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary)),
          IconButton(
            icon: const Icon(Icons.add_circle_outline),
            color: couleur,
            onPressed: actuelle >= b.max ? null : () => changer(b.pas),
          ),
        ],
      ),
    );
  }

  // ── Note de 1 à 5 ─────────────────────────────────────────────

  Widget _note() {
    final brut = controleur.valeur(champ.code);
    final actuelle = brut is num ? brut.round() : int.tryParse('${brut ?? ''}') ?? 0;
    return Row(
      children: [
        for (var i = 1; i <= 5; i++)
          IconButton(
            padding: const EdgeInsets.all(4),
            constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
            onPressed: () {
              if (actuelle == i && !champ.requis) {
                controleur.definir(champ.code, null);
              } else {
                controleur.definir(champ.code, i);
              }
            },
            icon: Icon(
              i <= actuelle ? Icons.star : Icons.star_border,
              size: 30,
              color: i <= actuelle ? const Color(0xFFF5A623) : AppColors.textMuted,
            ),
          ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// Texte et nombre : une vraie zone de saisie (elle garde son curseur)
// ═══════════════════════════════════════════════════════════════════

class _ChampTexteFiche extends StatefulWidget {
  final FicheChamp champ;
  final FicheFormulaireControleur controleur;
  final Color couleur;
  final bool nombre;
  final bool enErreur;

  const _ChampTexteFiche({
    required this.champ,
    required this.controleur,
    required this.couleur,
    required this.nombre,
    required this.enErreur,
  });

  @override
  State<_ChampTexteFiche> createState() => _ChampTexteFicheEtat();
}

class _ChampTexteFicheEtat extends State<_ChampTexteFiche> {
  late final TextEditingController _c;

  @override
  void initState() {
    super.initState();
    final v = widget.controleur.valeur(widget.champ.code);
    var texte = '';
    if (v != null) {
      if (widget.nombre && v is num) {
        texte = v == v.roundToDouble()
            ? v.toInt().toString()
            : v.toString().replaceAll('.', ',');
      } else {
        texte = v.toString();
      }
    }
    _c = TextEditingController(text: texte);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final champ = widget.champ;
    final multiligne = !widget.nombre && champ.lignes > 1;
    return TextField(
      controller: _c,
      minLines: multiligne ? champ.lignes : 1,
      maxLines: multiligne ? champ.lignes + 2 : 1,
      keyboardType: widget.nombre
          ? TextInputType.numberWithOptions(decimal: !champ.entier)
          : (multiligne ? TextInputType.multiline : TextInputType.text),
      textCapitalization: widget.nombre
          ? TextCapitalization.none
          : TextCapitalization.sentences,
      cursorColor: widget.couleur,
      style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textPrimary),
      onChanged: (t) => widget.controleur.definir(champ.code, t),
      decoration: _decoration(
        widget.couleur,
        suffixe: widget.nombre ? champ.unite : null,
        erreur: widget.enErreur,
      ),
    );
  }
}