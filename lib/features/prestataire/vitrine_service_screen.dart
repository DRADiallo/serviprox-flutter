// lib/features/prestataire/vitrine_service_screen.dart
//
// Écran « Présentation de mon service » (côté prestataire) — version avec horaires et position.
//
// Le prestataire saisit LUI-MÊME ce que ses clients voient sur sa carte :
//   • une description courte (80 caractères maximum)
//   • son délai habituel de traitement (en heures)
//   • ses JOURS DE TRAVAIL et ses HORAIRES d'ouverture, jour par jour
//   • la POSITION de son atelier sur la carte OpenStreetMap (GPS ou toucher sur la carte)
//
// Données : GET / PUT  /api/vitrine/prestataires/{id}/profil
//
// Ce fichier REMPLACE la version précédente du même nom : même classe
// (VitrineServiceScreen), même constructeur → la navigation existante ne change pas.

import 'dart:convert';

//import 'package:flutter/material.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:memoireserviprox/core/i18n/texte.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
//import 'package:memoireserviprox/core/i18n/texte.dart' hide Text;

import '../../core/constants/api_constants.dart';
import '../../core/constants/app_colors.dart';
import '../../core/services/auth_storage.dart';
import '../../core/services/geo_service.dart';
import '../carte/selecteur_position_screen.dart';

// Index 0 = lundi … 6 = dimanche (le serveur numérote de 1 à 7)
const List<String> _nomsJours = [
  'Lundi',
  'Mardi',
  'Mercredi',
  'Jeudi',
  'Vendredi',
  'Samedi',
  'Dimanche',
];

// Horaire d'ouverture d'un jour
class _JourHoraire {
  bool ouvert;
  TimeOfDay de;
  TimeOfDay a;
  _JourHoraire({required this.ouvert, required this.de, required this.a});
}

// Valeurs PROPOSÉES au départ (modifiables) : du lundi au samedi, 8h–19h ; dimanche fermé.
// Rien n'est enregistré ni affiché aux clients tant que le prestataire n'a pas
// activé ses horaires et appuyé sur « Enregistrer ».
List<_JourHoraire> _joursParDefaut() => List.generate(
      7,
      (i) => _JourHoraire(
        ouvert: i < 6,
        de: const TimeOfDay(hour: 8, minute: 0),
        a: const TimeOfDay(hour: 19, minute: 0),
      ),
    );

String _hhmm(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

// « 08:00 » ou « 8:00 » → TimeOfDay ; tout le reste → null
TimeOfDay? _lireHeure(dynamic valeur) {
  if (valeur is! String) return null;
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(valeur.trim());
  if (m == null) return null;
  final heures = int.parse(m.group(1)!);
  final minutes = int.parse(m.group(2)!);
  if (heures > 23 || minutes > 59) return null;
  return TimeOfDay(hour: heures, minute: minutes);
}

int _enMinutes(TimeOfDay t) => t.hour * 60 + t.minute;

class VitrineServiceScreen extends StatefulWidget {
  const VitrineServiceScreen({super.key});

  @override
  State<VitrineServiceScreen> createState() => _VitrineServiceScreenState();
}

class _VitrineServiceScreenState extends State<VitrineServiceScreen> {
  static const int _descriptionMax = 80;

  final TextEditingController _descriptionCtrl = TextEditingController();
  final TextEditingController _delaiCtrl = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  String? _error;
  int? _prestataireId;
  String? _token;

  // Horaires : désactivés = le prestataire n'affiche aucun horaire
  bool _horairesActifs = false;
  List<_JourHoraire> _jours = _joursParDefaut();

  // Position de l'atelier sur la carte (choisie avec « Choisir sur la carte »).
  // Les deux valeurs sont renseignées ou vides ; elles partent avec le reste à l'enregistrement.
  double? _latitude;
  double? _longitude;
  bool _positionModifiee = false; // choisie ou effacée ici, pas encore enregistrée

  @override
  void initState() {
    super.initState();
    // L'aperçu se met à jour pendant la frappe
    _descriptionCtrl.addListener(_rafraichir);
    _delaiCtrl.addListener(_rafraichir);
    _charger();
  }

  @override
  void dispose() {
    _descriptionCtrl.dispose();
    _delaiCtrl.dispose();
    super.dispose();
  }

  void _rafraichir() {
    if (mounted) setState(() {});
  }

  Uri _url() => Uri.parse(
      '${ApiConstants.baseUrl}/vitrine/prestataires/$_prestataireId/profil');

  // ── Chargement du profil existant ────────────────────────────
  Future<void> _charger() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _prestataireId = await AuthStorage.getUserId();
      _token = await AuthStorage.getToken();
      if (!mounted) return;
      if (_prestataireId == null || _token == null) {
        setState(() {
          _error = 'Session expirée : reconnectez-vous';
          _loading = false;
        });
        return;
      }

      final res = await http.get(
        _url(),
        headers: {'Authorization': 'Bearer $_token'},
      );
      if (!mounted) return;

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        _descriptionCtrl.text = (data['description'] ?? '').toString();
        final delai = data['delaiHeures'];
        _delaiCtrl.text = delai == null ? '' : delai.toString();
        _lireHoraires(data['horaires']);
        _latitude = (data['latitude'] as num?)?.toDouble();
        _longitude = (data['longitude'] as num?)?.toDouble();
        _positionModifiee = false;
        setState(() => _loading = false);
      } else {
        setState(() {
          _error = 'Erreur ${res.statusCode}';
          _loading = false;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Serveur injoignable';
        _loading = false;
      });
    }
  }

  // Horaires reçus du serveur : liste de 7 jours {jour 1..7, ouvert, de, a}.
  // Absents (null) = le prestataire n'a pas encore saisi d'horaires.
  void _lireHoraires(dynamic brut) {
    final jours = _joursParDefaut();
    if (brut is List && brut.isNotEmpty) {
      for (final j in jours) {
        j.ouvert = false; // un jour absent de la liste = fermé
      }
      for (final e in brut) {
        if (e is! Map) continue;
        final jour = e['jour'];
        if (jour is! int || jour < 1 || jour > 7) continue;
        final j = jours[jour - 1];
        j.ouvert = e['ouvert'] == true;
        j.de = _lireHeure(e['de']) ?? j.de; // jour fermé : de / a sont nuls
        j.a = _lireHeure(e['a']) ?? j.a;
      }
      _horairesActifs = true;
    } else {
      _horairesActifs = false;
    }
    _jours = jours;
  }

  // ── Horaires : saisie ────────────────────────────────────────
  Future<void> _choisirHeure(int index, {required bool ouverture}) async {
    final j = _jours[index];
    final choisie = await showTimePicker(
      context: context,
      initialTime: ouverture ? j.de : j.a,
      helpText:
          '${ouverture ? 'Ouverture' : 'Fermeture'} · ${_nomsJours[index]}',
      cancelText: tr(context, 'Annuler'),
      confirmText: 'OK',
      hourLabelText: tr(context, 'Heure'),
      minuteLabelText: tr(context, 'Minute'),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (choisie == null || !mounted) return;
    setState(() {
      if (ouverture) {
        j.de = choisie;
      } else {
        j.a = choisie;
      }
    });
  }

  // Applique l'horaire du premier jour ouvert à tous les autres jours ouverts
  void _memeHoraire() {
    final modele = _jours.firstWhere((j) => j.ouvert, orElse: () => _jours.first);
    setState(() {
      for (final j in _jours) {
        if (j.ouvert) {
          j.de = modele.de;
          j.a = modele.a;
        }
      }
    });
  }

  bool _jourInvalide(_JourHoraire j) =>
      j.ouvert && _enMinutes(j.a) <= _enMinutes(j.de);

  // Message à afficher si la saisie est incorrecte, sinon null.
  // Mêmes règles que le serveur (qui les revérifie de toute façon).
  String? _verifierHoraires() {
    if (!_horairesActifs) return null;
    if (!_jours.any((j) => j.ouvert)) {
      return 'Choisissez au moins un jour de travail (ou désactivez les horaires)';
    }
    for (var i = 0; i < 7; i++) {
      if (_jourInvalide(_jours[i])) {
        return "${_nomsJours[i]} : la fermeture doit être après l'ouverture";
      }
    }
    return null;
  }

  List<Map<String, dynamic>> _horairesEnJson() => [
        for (var i = 0; i < 7; i++)
          {
            'jour': i + 1,
            'ouvert': _jours[i].ouvert,
            'de': _jours[i].ouvert ? _hhmm(_jours[i].de) : null,
            'a': _jours[i].ouvert ? _hhmm(_jours[i].a) : null,
          },
      ];

  // « Aujourd'hui : 08:00 – 19:00 » pour l'aperçu (jour de l'appareil : 1 = lundi … 7 = dimanche)
  String? get _ligneAujourdhui {
    if (!_horairesActifs) return null;
    final j = _jours[DateTime.now().weekday - 1];
    return j.ouvert
        ? "Aujourd'hui : ${_hhmm(j.de)} – ${_hhmm(j.a)}"
        : "Aujourd'hui : fermé";
  }

  // ── Position de l'atelier ────────────────────────────────────
  // Ouvre la carte : le prestataire touche l'endroit de son atelier ou utilise le GPS.
  Future<void> _choisirPosition() async {
    final choix = await Navigator.push<PositionGps>(
      context,
      MaterialPageRoute(
        builder: (_) => SelecteurPositionRechercheScreen(   // ← seule ligne modifiée
          latitude: _latitude,
          longitude: _longitude,
        ),
      ),
    );
    if (choix == null || !mounted) return;
    setState(() {
      _latitude = choix.latitude;
      _longitude = choix.longitude;
      _positionModifiee = true;
    });
  }

  // « Effacer » : à l'enregistrement, le serveur supprime la position (les deux valeurs vides)
  void _effacerPosition() {
    setState(() {
      _latitude = null;
      _longitude = null;
      _positionModifiee = true;
    });
  }

  // ── Enregistrement ───────────────────────────────────────────
  // Texte vide, délai 0 ou horaires désactivés = « effacer » côté serveur.
  Future<void> _enregistrer() async {
    if (_saving) return;

    final probleme = _verifierHoraires();
    if (probleme != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(probleme)));
      return;
    }

    setState(() => _saving = true);
    try {
      final delai = int.tryParse(_delaiCtrl.text.trim());
      final res = await http.put(
        _url(),
        headers: {
          'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'description': _descriptionCtrl.text.trim(),
          'delaiHeures': delai ?? 0,
          'horaires': _horairesActifs ? _horairesEnJson() : null,
          'latitude': _latitude,
          'longitude': _longitude,
        }),
      );
      if (!mounted) return;

      if (res.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Présentation enregistrée')),
        );
        Navigator.pop(context, true);
        return;
      }

      // Message de validation renvoyé par le serveur (400) ou code brut
      String message = 'Erreur ${res.statusCode}';
      try {
        final corps = jsonDecode(res.body);
        if (corps is Map && corps['error'] != null) {
          message = corps['error'].toString();
        }
      } catch (_) {}
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Serveur injoignable')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ══════════════════════════════════════════════════════════════
  // INTERFACE
  // ══════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    final pret = !_loading && _error == null;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.green,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text('Présentation de mon service',
            style: GoogleFonts.poppins(
                fontWeight: FontWeight.w600, fontSize: 18)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _buildErreur()
              : _buildFormulaire(),
      bottomNavigationBar: pret ? _buildBarreEnregistrer() : null,
    );
  }

  Widget _buildErreur() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded,
                size: 48, color: AppColors.textMuted),
            const SizedBox(height: 12),
            Text(_error ?? 'Erreur',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                    fontSize: 15, color: AppColors.textSecond)),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _charger,
              child: Text('Réessayer',
                  style: GoogleFonts.poppins(
                      fontWeight: FontWeight.w600, color: AppColors.green)),
            ),
          ],
        ),
      ),
    );
  }

  BoxDecoration _decorationCarte() => BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      );

  Widget _buildFormulaire() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: _decorationCarte(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Ce que vos clients voient',
                  style: GoogleFonts.poppins(
                      fontSize: 14, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text('Affiché sur votre carte dans la liste des prestataires.',
                  style: GoogleFonts.poppins(
                      fontSize: 11, color: AppColors.textMuted)),
              const SizedBox(height: 16),
              TextField(
                controller: _descriptionCtrl,
                maxLength: _descriptionMax,
                maxLines: 2,
                textCapitalization: TextCapitalization.sentences,
                style: GoogleFonts.poppins(fontSize: 13),
                decoration: InputDecoration(
                labelText: tr(context, 'Description courte'),
                hintText: tr(context, 'Ex : Spécialiste habits de fête et costumes'),
              ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _delaiCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                maxLength: 3,
                style: GoogleFonts.poppins(fontSize: 13),
                decoration: InputDecoration(
                  labelText: tr(context, 'Délai habituel de traitement'),
                  hintText: tr(context, 'Ex : 48'),
                  suffixText: tr(context, 'heures'),
                ),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                children: [
                  for (final h in [24, 48, 72])
                    ChoiceChip(
                      label: Text('${h}h',
                          style: GoogleFonts.poppins(fontSize: 12)),
                      selected: _delaiCtrl.text.trim() == '$h',
                      selectedColor: AppColors.greenLight,
                      onSelected: (_) => _delaiCtrl.text = '$h',
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _buildCarteHoraires(),
        const SizedBox(height: 16),
        _buildCartePosition(),
        const SizedBox(height: 20),
        Text('Aperçu sur la carte',
            style: GoogleFonts.poppins(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecond)),
        const SizedBox(height: 8),
        _buildApercu(),
        const SizedBox(height: 12),
        Text(
          "Laissez un champ vide pour ne pas l'afficher. "
          "La note, le nombre d'avis, vos tarifs et vos options "
          "(Express, collecte, livraison) viennent automatiquement de votre activité.",
          style: GoogleFonts.poppins(
              fontSize: 11, color: AppColors.textMuted, height: 1.4),
        ),
      ],
    );
  }

  // ── Carte « Jours et horaires de travail » ───────────────────
  Widget _buildCarteHoraires() {
    final nbOuverts = _jours.where((j) => j.ouvert).length;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _decorationCarte(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Jours et horaires de travail',
                        style: GoogleFonts.poppins(
                            fontSize: 14, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(
                        _horairesActifs
                            ? 'Activez vos jours de travail et réglez vos heures.'
                            : 'Désactivés : aucun horaire n\'est affiché.',
                        style: GoogleFonts.poppins(
                            fontSize: 11, color: AppColors.textMuted)),
                  ],
                ),
              ),
              Switch(
                value: _horairesActifs,
                activeColor: AppColors.green,
                onChanged: (v) => setState(() => _horairesActifs = v),
              ),
            ],
          ),
          if (_horairesActifs) ...[
            const SizedBox(height: 8),
            for (var i = 0; i < 7; i++) _buildLigneJour(i),
            if (nbOuverts > 1)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _memeHoraire,
                  child: Text('Même horaire pour tous les jours ouverts',
                      style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.green)),
                ),
              ),
            const SizedBox(height: 4),
            Text(
              'Heures du Sénégal. En dehors de ces horaires, votre carte affiche '
              '« Fermé » avec l\'heure de réouverture. '
              'L\'interrupteur « Disponible » de votre accueil reste prioritaire : '
              'indisponible = jamais « Ouvert ».',
              style: GoogleFonts.poppins(
                  fontSize: 11, color: AppColors.textMuted, height: 1.4),
            ),
          ] else ...[
            const SizedBox(height: 8),
            Text(
              'Sans horaires, « Ouvert » sur votre carte suit uniquement '
              'l\'interrupteur « Disponible » de votre accueil.',
              style: GoogleFonts.poppins(
                  fontSize: 11, color: AppColors.textMuted, height: 1.4),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLigneJour(int i) {
    final j = _jours[i];
    final invalide = _jourInvalide(j);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Interrupteur réduit : « ce jour-là, je travaille »
              SizedBox(
                width: 44,
                height: 30,
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: Switch(
                    value: j.ouvert,
                    activeColor: AppColors.green,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onChanged: (v) => setState(() => j.ouvert = v),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => j.ouvert = !j.ouvert),
                  child: Text(
                    _nomsJours[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: j.ouvert
                          ? AppColors.textPrimary
                          : AppColors.textMuted,
                    ),
                  ),
                ),
              ),
              if (j.ouvert) ...[
                _boiteHeure(j.de, invalide,
                    () => _choisirHeure(i, ouverture: true)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text('–',
                      style: GoogleFonts.poppins(
                          fontSize: 13, color: AppColors.textMuted)),
                ),
                _boiteHeure(j.a, invalide,
                    () => _choisirHeure(i, ouverture: false)),
              ] else
                Text('Fermé',
                    style: GoogleFonts.poppins(
                        fontSize: 12, color: AppColors.textMuted)),
            ],
          ),
          if (invalide)
            Padding(
              padding: const EdgeInsets.only(left: 52, top: 2),
              child: Text("La fermeture doit être après l'ouverture",
                  style: GoogleFonts.poppins(
                      fontSize: 11, color: AppColors.red)),
            ),
        ],
      ),
    );
  }

  // Heure cliquable : ouvre le sélecteur d'heure (24 h)
  Widget _boiteHeure(TimeOfDay t, bool invalide, VoidCallback onTap) {
    return Material(
      color: AppColors.background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: invalide ? AppColors.red : AppColors.border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Text(_hhmm(t),
              style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary)),
        ),
      ),
    );
  }

  // ── Carte « Position de mon atelier » ────────────────────────
  Widget _buildCartePosition() {
    final aPosition = _latitude != null && _longitude != null;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _decorationCarte(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Position de mon atelier',
              style: GoogleFonts.poppins(
                  fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(
              'Vos clients vous voient sur la carte, calculent leur trajet '
              'et la distance qui les sépare de vous.',
              style: GoogleFonts.poppins(
                  fontSize: 11, color: AppColors.textMuted)),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                aPosition ? Icons.location_on : Icons.location_off_outlined,
                size: 20,
                color: aPosition ? AppColors.green : AppColors.textMuted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  aPosition
                      ? 'Position choisie : ${_latitude!.toStringAsFixed(5)}, '
                          '${_longitude!.toStringAsFixed(5)}'
                      : 'Aucune position enregistrée : vos clients ne peuvent '
                          'pas vous situer sur la carte.',
                  style: GoogleFonts.poppins(
                      fontSize: 12, color: AppColors.textSecond, height: 1.4),
                ),
              ),
            ],
          ),
          if (_positionModifiee) ...[
            const SizedBox(height: 6),
            Text(
              "Pas encore enregistrée : appuyez sur « Enregistrer » en bas de l'écran.",
              style: GoogleFonts.poppins(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.amber),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              OutlinedButton.icon(
                onPressed: _choisirPosition,
                icon: const Icon(Icons.map_outlined, size: 18),
                label: Text(
                  aPosition ? 'Modifier sur la carte' : 'Choisir sur la carte',
                  style: GoogleFonts.poppins(
                      fontWeight: FontWeight.w600, fontSize: 13),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.green,
                  side: const BorderSide(color: AppColors.green),
                ),
              ),
              if (aPosition)
                TextButton.icon(
                  onPressed: _effacerPosition,
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: Text('Effacer',
                      style: GoogleFonts.poppins(
                          fontWeight: FontWeight.w600, fontSize: 13)),
                  style: TextButton.styleFrom(foregroundColor: AppColors.red),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Aperçu de la carte ───────────────────────────────────────
  Widget _buildApercu() {
    final description = _descriptionCtrl.text.trim();
    final delai = int.tryParse(_delaiCtrl.text.trim());
    final aDelai = delai != null && delai > 0;
    final aujourdhui = _ligneAujourdhui;
    final aPosition = _latitude != null && _longitude != null;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _decorationCarte(),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.greenLight,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.storefront_rounded,
                color: AppColors.green),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Votre service',
                    style: GoogleFonts.poppins(
                        fontSize: 14, fontWeight: FontWeight.w600)),
                if (description.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                          fontSize: 12, color: AppColors.textSecond)),
                ],
                if (aDelai) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(Icons.schedule_rounded,
                          size: 14, color: AppColors.textMuted),
                      const SizedBox(width: 4),
                      Text('${delai}h',
                          style: GoogleFonts.poppins(
                              fontSize: 12, color: AppColors.textSecond)),
                    ],
                  ),
                ],
                if (aujourdhui != null) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(Icons.access_time_rounded,
                          size: 14, color: AppColors.textMuted),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(aujourdhui,
                            style: GoogleFonts.poppins(
                                fontSize: 12, color: AppColors.textSecond)),
                      ),
                    ],
                  ),
                ],
                if (aPosition) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(Icons.location_on_outlined,
                          size: 14, color: AppColors.textMuted),
                      const SizedBox(width: 4),
                      Text('Visible sur la carte',
                          style: GoogleFonts.poppins(
                              fontSize: 12, color: AppColors.textSecond)),
                    ],
                  ),
                ],
                if (description.isEmpty &&
                    !aDelai &&
                    aujourdhui == null &&
                    !aPosition) ...[
                  const SizedBox(height: 2),
                  Text('Renseignez les champs ci-dessus : ils apparaîtront ici.',
                      style: GoogleFonts.poppins(
                          fontSize: 12, color: AppColors.textMuted)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBarreEnregistrer() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        // SizedBox à largeur finie : le thème global impose un bouton de largeur
        // infinie, qui ne doit jamais se retrouver dans un Row.
        child: SizedBox(
          width: double.infinity,
          height: 48,
          child: ElevatedButton(
            onPressed: _saving ? null : _enregistrer,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.green,
              foregroundColor: Colors.white,
            ),
            child: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white),
                  )
                : Text('Enregistrer',
                    style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
          ),
        ),
      ),
    );
  }
}



// // lib/features/prestataire/vitrine_service_screen.dart
// //
// // Écran « Présentation de mon service » (côté prestataire) — version avec horaires.
// //
// // Le prestataire saisit LUI-MÊME ce que ses clients voient sur sa carte :
// //   • une description courte (80 caractères maximum)
// //   • son délai habituel de traitement (en heures)
// //   • ses JOURS DE TRAVAIL et ses HORAIRES d'ouverture, jour par jour
// //
// // Données : GET / PUT  /api/vitrine/prestataires/{id}/profil
// //
// // Ce fichier REMPLACE la version précédente du même nom : même classe
// // (VitrineServiceScreen), même constructeur → la navigation existante ne change pas.

// import 'dart:convert';

// import 'package:flutter/material.dart';
// import 'package:flutter/services.dart';
// import 'package:google_fonts/google_fonts.dart';
// import 'package:http/http.dart' as http;

// import '../../core/constants/api_constants.dart';
// import '../../core/constants/app_colors.dart';
// import '../../core/services/auth_storage.dart';

// // Index 0 = lundi … 6 = dimanche (le serveur numérote de 1 à 7)
// const List<String> _nomsJours = [
//   'Lundi',
//   'Mardi',
//   'Mercredi',
//   'Jeudi',
//   'Vendredi',
//   'Samedi',
//   'Dimanche',
// ];

// // Horaire d'ouverture d'un jour
// class _JourHoraire {
//   bool ouvert;
//   TimeOfDay de;
//   TimeOfDay a;
//   _JourHoraire({required this.ouvert, required this.de, required this.a});
// }

// // Valeurs PROPOSÉES au départ (modifiables) : du lundi au samedi, 8h–19h ; dimanche fermé.
// // Rien n'est enregistré ni affiché aux clients tant que le prestataire n'a pas
// // activé ses horaires et appuyé sur « Enregistrer ».
// List<_JourHoraire> _joursParDefaut() => List.generate(
//       7,
//       (i) => _JourHoraire(
//         ouvert: i < 6,
//         de: const TimeOfDay(hour: 8, minute: 0),
//         a: const TimeOfDay(hour: 19, minute: 0),
//       ),
//     );

// String _hhmm(TimeOfDay t) =>
//     '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

// // « 08:00 » ou « 8:00 » → TimeOfDay ; tout le reste → null
// TimeOfDay? _lireHeure(dynamic valeur) {
//   if (valeur is! String) return null;
//   final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(valeur.trim());
//   if (m == null) return null;
//   final heures = int.parse(m.group(1)!);
//   final minutes = int.parse(m.group(2)!);
//   if (heures > 23 || minutes > 59) return null;
//   return TimeOfDay(hour: heures, minute: minutes);
// }

// int _enMinutes(TimeOfDay t) => t.hour * 60 + t.minute;

// class VitrineServiceScreen extends StatefulWidget {
//   const VitrineServiceScreen({super.key});

//   @override
//   State<VitrineServiceScreen> createState() => _VitrineServiceScreenState();
// }

// class _VitrineServiceScreenState extends State<VitrineServiceScreen> {
//   static const int _descriptionMax = 80;

//   final TextEditingController _descriptionCtrl = TextEditingController();
//   final TextEditingController _delaiCtrl = TextEditingController();

//   bool _loading = true;
//   bool _saving = false;
//   String? _error;
//   int? _prestataireId;
//   String? _token;

//   // Horaires : désactivés = le prestataire n'affiche aucun horaire
//   bool _horairesActifs = false;
//   List<_JourHoraire> _jours = _joursParDefaut();

//   // Position de l'atelier : pas encore saisie sur cet écran. On la garde telle que le
//   // serveur l'a renvoyée et on la renvoie à l'enregistrement, pour ne jamais l'effacer.
//   double? _latitude;
//   double? _longitude;

//   @override
//   void initState() {
//     super.initState();
//     // L'aperçu se met à jour pendant la frappe
//     _descriptionCtrl.addListener(_rafraichir);
//     _delaiCtrl.addListener(_rafraichir);
//     _charger();
//   }

//   @override
//   void dispose() {
//     _descriptionCtrl.dispose();
//     _delaiCtrl.dispose();
//     super.dispose();
//   }

//   void _rafraichir() {
//     if (mounted) setState(() {});
//   }

//   Uri _url() => Uri.parse(
//       '${ApiConstants.baseUrl}/vitrine/prestataires/$_prestataireId/profil');

//   // ── Chargement du profil existant ────────────────────────────
//   Future<void> _charger() async {
//     setState(() {
//       _loading = true;
//       _error = null;
//     });
//     try {
//       _prestataireId = await AuthStorage.getUserId();
//       _token = await AuthStorage.getToken();
//       if (!mounted) return;
//       if (_prestataireId == null || _token == null) {
//         setState(() {
//           _error = 'Session expirée : reconnectez-vous';
//           _loading = false;
//         });
//         return;
//       }

//       final res = await http.get(
//         _url(),
//         headers: {'Authorization': 'Bearer $_token'},
//       );
//       if (!mounted) return;

//       if (res.statusCode == 200) {
//         final data = jsonDecode(res.body) as Map<String, dynamic>;
//         _descriptionCtrl.text = (data['description'] ?? '').toString();
//         final delai = data['delaiHeures'];
//         _delaiCtrl.text = delai == null ? '' : delai.toString();
//         _lireHoraires(data['horaires']);
//         _latitude = (data['latitude'] as num?)?.toDouble();
//         _longitude = (data['longitude'] as num?)?.toDouble();
//         setState(() => _loading = false);
//       } else {
//         setState(() {
//           _error = 'Erreur ${res.statusCode}';
//           _loading = false;
//         });
//       }
//     } catch (_) {
//       if (!mounted) return;
//       setState(() {
//         _error = 'Serveur injoignable';
//         _loading = false;
//       });
//     }
//   }

//   // Horaires reçus du serveur : liste de 7 jours {jour 1..7, ouvert, de, a}.
//   // Absents (null) = le prestataire n'a pas encore saisi d'horaires.
//   void _lireHoraires(dynamic brut) {
//     final jours = _joursParDefaut();
//     if (brut is List && brut.isNotEmpty) {
//       for (final j in jours) {
//         j.ouvert = false; // un jour absent de la liste = fermé
//       }
//       for (final e in brut) {
//         if (e is! Map) continue;
//         final jour = e['jour'];
//         if (jour is! int || jour < 1 || jour > 7) continue;
//         final j = jours[jour - 1];
//         j.ouvert = e['ouvert'] == true;
//         j.de = _lireHeure(e['de']) ?? j.de; // jour fermé : de / a sont nuls
//         j.a = _lireHeure(e['a']) ?? j.a;
//       }
//       _horairesActifs = true;
//     } else {
//       _horairesActifs = false;
//     }
//     _jours = jours;
//   }

//   // ── Horaires : saisie ────────────────────────────────────────
//   Future<void> _choisirHeure(int index, {required bool ouverture}) async {
//     final j = _jours[index];
//     final choisie = await showTimePicker(
//       context: context,
//       initialTime: ouverture ? j.de : j.a,
//       helpText:
//           '${ouverture ? 'Ouverture' : 'Fermeture'} · ${_nomsJours[index]}',
//       cancelText: 'Annuler',
//       confirmText: 'OK',
//       hourLabelText: 'Heure',
//       minuteLabelText: 'Minute',
//       builder: (context, child) => MediaQuery(
//         data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
//         child: child ?? const SizedBox.shrink(),
//       ),
//     );
//     if (choisie == null || !mounted) return;
//     setState(() {
//       if (ouverture) {
//         j.de = choisie;
//       } else {
//         j.a = choisie;
//       }
//     });
//   }

//   // Applique l'horaire du premier jour ouvert à tous les autres jours ouverts
//   void _memeHoraire() {
//     final modele = _jours.firstWhere((j) => j.ouvert, orElse: () => _jours.first);
//     setState(() {
//       for (final j in _jours) {
//         if (j.ouvert) {
//           j.de = modele.de;
//           j.a = modele.a;
//         }
//       }
//     });
//   }

//   bool _jourInvalide(_JourHoraire j) =>
//       j.ouvert && _enMinutes(j.a) <= _enMinutes(j.de);

//   // Message à afficher si la saisie est incorrecte, sinon null.
//   // Mêmes règles que le serveur (qui les revérifie de toute façon).
//   String? _verifierHoraires() {
//     if (!_horairesActifs) return null;
//     if (!_jours.any((j) => j.ouvert)) {
//       return 'Choisissez au moins un jour de travail (ou désactivez les horaires)';
//     }
//     for (var i = 0; i < 7; i++) {
//       if (_jourInvalide(_jours[i])) {
//         return "${_nomsJours[i]} : la fermeture doit être après l'ouverture";
//       }
//     }
//     return null;
//   }

//   List<Map<String, dynamic>> _horairesEnJson() => [
//         for (var i = 0; i < 7; i++)
//           {
//             'jour': i + 1,
//             'ouvert': _jours[i].ouvert,
//             'de': _jours[i].ouvert ? _hhmm(_jours[i].de) : null,
//             'a': _jours[i].ouvert ? _hhmm(_jours[i].a) : null,
//           },
//       ];

//   // « Aujourd'hui : 08:00 – 19:00 » pour l'aperçu (jour de l'appareil : 1 = lundi … 7 = dimanche)
//   String? get _ligneAujourdhui {
//     if (!_horairesActifs) return null;
//     final j = _jours[DateTime.now().weekday - 1];
//     return j.ouvert
//         ? "Aujourd'hui : ${_hhmm(j.de)} – ${_hhmm(j.a)}"
//         : "Aujourd'hui : fermé";
//   }

//   // ── Enregistrement ───────────────────────────────────────────
//   // Texte vide, délai 0 ou horaires désactivés = « effacer » côté serveur.
//   Future<void> _enregistrer() async {
//     if (_saving) return;

//     final probleme = _verifierHoraires();
//     if (probleme != null) {
//       ScaffoldMessenger.of(context)
//           .showSnackBar(SnackBar(content: Text(probleme)));
//       return;
//     }

//     setState(() => _saving = true);
//     try {
//       final delai = int.tryParse(_delaiCtrl.text.trim());
//       final res = await http.put(
//         _url(),
//         headers: {
//           'Authorization': 'Bearer $_token',
//           'Content-Type': 'application/json',
//         },
//         body: jsonEncode({
//           'description': _descriptionCtrl.text.trim(),
//           'delaiHeures': delai ?? 0,
//           'horaires': _horairesActifs ? _horairesEnJson() : null,
//           'latitude': _latitude,
//           'longitude': _longitude,
//         }),
//       );
//       if (!mounted) return;

//       if (res.statusCode == 200) {
//         ScaffoldMessenger.of(context).showSnackBar(
//           const SnackBar(content: Text('Présentation enregistrée')),
//         );
//         Navigator.pop(context, true);
//         return;
//       }

//       // Message de validation renvoyé par le serveur (400) ou code brut
//       String message = 'Erreur ${res.statusCode}';
//       try {
//         final corps = jsonDecode(res.body);
//         if (corps is Map && corps['error'] != null) {
//           message = corps['error'].toString();
//         }
//       } catch (_) {}
//       ScaffoldMessenger.of(context)
//           .showSnackBar(SnackBar(content: Text(message)));
//     } catch (_) {
//       if (!mounted) return;
//       ScaffoldMessenger.of(context).showSnackBar(
//         const SnackBar(content: Text('Serveur injoignable')),
//       );
//     } finally {
//       if (mounted) setState(() => _saving = false);
//     }
//   }

//   // ══════════════════════════════════════════════════════════════
//   // INTERFACE
//   // ══════════════════════════════════════════════════════════════
//   @override
//   Widget build(BuildContext context) {
//     final pret = !_loading && _error == null;
//     return Scaffold(
//       backgroundColor: AppColors.background,
//       appBar: AppBar(
//         backgroundColor: AppColors.green,
//         foregroundColor: Colors.white,
//         elevation: 0,
//         title: Text('Présentation de mon service',
//             style: GoogleFonts.poppins(
//                 fontWeight: FontWeight.w600, fontSize: 18)),
//       ),
//       body: _loading
//           ? const Center(child: CircularProgressIndicator())
//           : _error != null
//               ? _buildErreur()
//               : _buildFormulaire(),
//       bottomNavigationBar: pret ? _buildBarreEnregistrer() : null,
//     );
//   }

//   Widget _buildErreur() {
//     return Center(
//       child: Padding(
//         padding: const EdgeInsets.all(24),
//         child: Column(
//           mainAxisSize: MainAxisSize.min,
//           children: [
//             const Icon(Icons.cloud_off_rounded,
//                 size: 48, color: AppColors.textMuted),
//             const SizedBox(height: 12),
//             Text(_error ?? 'Erreur',
//                 textAlign: TextAlign.center,
//                 style: GoogleFonts.poppins(
//                     fontSize: 15, color: AppColors.textSecond)),
//             const SizedBox(height: 8),
//             TextButton(
//               onPressed: _charger,
//               child: Text('Réessayer',
//                   style: GoogleFonts.poppins(
//                       fontWeight: FontWeight.w600, color: AppColors.green)),
//             ),
//           ],
//         ),
//       ),
//     );
//   }

//   BoxDecoration _decorationCarte() => BoxDecoration(
//         color: Colors.white,
//         borderRadius: BorderRadius.circular(14),
//         border: Border.all(color: AppColors.border),
//       );

//   Widget _buildFormulaire() {
//     return ListView(
//       padding: const EdgeInsets.all(16),
//       children: [
//         Container(
//           padding: const EdgeInsets.all(16),
//           decoration: _decorationCarte(),
//           child: Column(
//             crossAxisAlignment: CrossAxisAlignment.start,
//             children: [
//               Text('Ce que vos clients voient',
//                   style: GoogleFonts.poppins(
//                       fontSize: 14, fontWeight: FontWeight.w600)),
//               const SizedBox(height: 2),
//               Text('Affiché sur votre carte dans la liste des prestataires.',
//                   style: GoogleFonts.poppins(
//                       fontSize: 11, color: AppColors.textMuted)),
//               const SizedBox(height: 16),
//               TextField(
//                 controller: _descriptionCtrl,
//                 maxLength: _descriptionMax,
//                 maxLines: 2,
//                 textCapitalization: TextCapitalization.sentences,
//                 style: GoogleFonts.poppins(fontSize: 13),
//                 decoration: const InputDecoration(
//                   labelText: 'Description courte',
//                   hintText: 'Ex : Spécialiste habits de fête et costumes',
//                 ),
//               ),
//               const SizedBox(height: 8),
//               TextField(
//                 controller: _delaiCtrl,
//                 keyboardType: TextInputType.number,
//                 inputFormatters: [FilteringTextInputFormatter.digitsOnly],
//                 maxLength: 3,
//                 style: GoogleFonts.poppins(fontSize: 13),
//                 decoration: const InputDecoration(
//                   labelText: 'Délai habituel de traitement',
//                   hintText: 'Ex : 48',
//                   suffixText: 'heures',
//                 ),
//               ),
//               const SizedBox(height: 4),
//               Wrap(
//                 spacing: 8,
//                 children: [
//                   for (final h in [24, 48, 72])
//                     ChoiceChip(
//                       label: Text('${h}h',
//                           style: GoogleFonts.poppins(fontSize: 12)),
//                       selected: _delaiCtrl.text.trim() == '$h',
//                       selectedColor: AppColors.greenLight,
//                       onSelected: (_) => _delaiCtrl.text = '$h',
//                     ),
//                 ],
//               ),
//             ],
//           ),
//         ),
//         const SizedBox(height: 16),
//         _buildCarteHoraires(),
//         const SizedBox(height: 20),
//         Text('Aperçu sur la carte',
//             style: GoogleFonts.poppins(
//                 fontSize: 13,
//                 fontWeight: FontWeight.w600,
//                 color: AppColors.textSecond)),
//         const SizedBox(height: 8),
//         _buildApercu(),
//         const SizedBox(height: 12),
//         Text(
//           "Laissez un champ vide pour ne pas l'afficher. "
//           "La note, le nombre d'avis, vos tarifs et vos options "
//           "(Express, collecte, livraison) viennent automatiquement de votre activité.",
//           style: GoogleFonts.poppins(
//               fontSize: 11, color: AppColors.textMuted, height: 1.4),
//         ),
//       ],
//     );
//   }

//   // ── Carte « Jours et horaires de travail » ───────────────────
//   Widget _buildCarteHoraires() {
//     final nbOuverts = _jours.where((j) => j.ouvert).length;
//     return Container(
//       padding: const EdgeInsets.all(16),
//       decoration: _decorationCarte(),
//       child: Column(
//         crossAxisAlignment: CrossAxisAlignment.start,
//         children: [
//           Row(
//             children: [
//               Expanded(
//                 child: Column(
//                   crossAxisAlignment: CrossAxisAlignment.start,
//                   children: [
//                     Text('Jours et horaires de travail',
//                         style: GoogleFonts.poppins(
//                             fontSize: 14, fontWeight: FontWeight.w600)),
//                     const SizedBox(height: 2),
//                     Text(
//                         _horairesActifs
//                             ? 'Activez vos jours de travail et réglez vos heures.'
//                             : 'Désactivés : aucun horaire n\'est affiché.',
//                         style: GoogleFonts.poppins(
//                             fontSize: 11, color: AppColors.textMuted)),
//                   ],
//                 ),
//               ),
//               Switch(
//                 value: _horairesActifs,
//                 activeColor: AppColors.green,
//                 onChanged: (v) => setState(() => _horairesActifs = v),
//               ),
//             ],
//           ),
//           if (_horairesActifs) ...[
//             const SizedBox(height: 8),
//             for (var i = 0; i < 7; i++) _buildLigneJour(i),
//             if (nbOuverts > 1)
//               Align(
//                 alignment: Alignment.centerLeft,
//                 child: TextButton(
//                   onPressed: _memeHoraire,
//                   child: Text('Même horaire pour tous les jours ouverts',
//                       style: GoogleFonts.poppins(
//                           fontSize: 12,
//                           fontWeight: FontWeight.w600,
//                           color: AppColors.green)),
//                 ),
//               ),
//             const SizedBox(height: 4),
//             Text(
//               'Heures du Sénégal. En dehors de ces horaires, votre carte affiche '
//               '« Fermé » avec l\'heure de réouverture. '
//               'L\'interrupteur « Disponible » de votre accueil reste prioritaire : '
//               'indisponible = jamais « Ouvert ».',
//               style: GoogleFonts.poppins(
//                   fontSize: 11, color: AppColors.textMuted, height: 1.4),
//             ),
//           ] else ...[
//             const SizedBox(height: 8),
//             Text(
//               'Sans horaires, « Ouvert » sur votre carte suit uniquement '
//               'l\'interrupteur « Disponible » de votre accueil.',
//               style: GoogleFonts.poppins(
//                   fontSize: 11, color: AppColors.textMuted, height: 1.4),
//             ),
//           ],
//         ],
//       ),
//     );
//   }

//   Widget _buildLigneJour(int i) {
//     final j = _jours[i];
//     final invalide = _jourInvalide(j);
//     return Padding(
//       padding: const EdgeInsets.symmetric(vertical: 4),
//       child: Column(
//         crossAxisAlignment: CrossAxisAlignment.start,
//         children: [
//           Row(
//             children: [
//               // Interrupteur réduit : « ce jour-là, je travaille »
//               SizedBox(
//                 width: 44,
//                 height: 30,
//                 child: FittedBox(
//                   fit: BoxFit.contain,
//                   child: Switch(
//                     value: j.ouvert,
//                     activeColor: AppColors.green,
//                     materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
//                     onChanged: (v) => setState(() => j.ouvert = v),
//                   ),
//                 ),
//               ),
//               const SizedBox(width: 8),
//               Expanded(
//                 child: GestureDetector(
//                   behavior: HitTestBehavior.opaque,
//                   onTap: () => setState(() => j.ouvert = !j.ouvert),
//                   child: Text(
//                     _nomsJours[i],
//                     maxLines: 1,
//                     overflow: TextOverflow.ellipsis,
//                     style: GoogleFonts.poppins(
//                       fontSize: 13,
//                       fontWeight: FontWeight.w500,
//                       color: j.ouvert
//                           ? AppColors.textPrimary
//                           : AppColors.textMuted,
//                     ),
//                   ),
//                 ),
//               ),
//               if (j.ouvert) ...[
//                 _boiteHeure(j.de, invalide,
//                     () => _choisirHeure(i, ouverture: true)),
//                 Padding(
//                   padding: const EdgeInsets.symmetric(horizontal: 6),
//                   child: Text('–',
//                       style: GoogleFonts.poppins(
//                           fontSize: 13, color: AppColors.textMuted)),
//                 ),
//                 _boiteHeure(j.a, invalide,
//                     () => _choisirHeure(i, ouverture: false)),
//               ] else
//                 Text('Fermé',
//                     style: GoogleFonts.poppins(
//                         fontSize: 12, color: AppColors.textMuted)),
//             ],
//           ),
//           if (invalide)
//             Padding(
//               padding: const EdgeInsets.only(left: 52, top: 2),
//               child: Text("La fermeture doit être après l'ouverture",
//                   style: GoogleFonts.poppins(
//                       fontSize: 11, color: AppColors.red)),
//             ),
//         ],
//       ),
//     );
//   }

//   // Heure cliquable : ouvre le sélecteur d'heure (24 h)
//   Widget _boiteHeure(TimeOfDay t, bool invalide, VoidCallback onTap) {
//     return Material(
//       color: AppColors.background,
//       shape: RoundedRectangleBorder(
//         borderRadius: BorderRadius.circular(8),
//         side: BorderSide(color: invalide ? AppColors.red : AppColors.border),
//       ),
//       child: InkWell(
//         onTap: onTap,
//         borderRadius: BorderRadius.circular(8),
//         child: Padding(
//           padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
//           child: Text(_hhmm(t),
//               style: GoogleFonts.poppins(
//                   fontSize: 13,
//                   fontWeight: FontWeight.w600,
//                   color: AppColors.textPrimary)),
//         ),
//       ),
//     );
//   }

//   // ── Aperçu de la carte ───────────────────────────────────────
//   Widget _buildApercu() {
//     final description = _descriptionCtrl.text.trim();
//     final delai = int.tryParse(_delaiCtrl.text.trim());
//     final aDelai = delai != null && delai > 0;
//     final aujourdhui = _ligneAujourdhui;

//     return Container(
//       padding: const EdgeInsets.all(14),
//       decoration: _decorationCarte(),
//       child: Row(
//         crossAxisAlignment: CrossAxisAlignment.start,
//         children: [
//           Container(
//             width: 44,
//             height: 44,
//             decoration: BoxDecoration(
//               color: AppColors.greenLight,
//               borderRadius: BorderRadius.circular(12),
//             ),
//             child: const Icon(Icons.storefront_rounded,
//                 color: AppColors.green),
//           ),
//           const SizedBox(width: 12),
//           Expanded(
//             child: Column(
//               crossAxisAlignment: CrossAxisAlignment.start,
//               children: [
//                 Text('Votre service',
//                     style: GoogleFonts.poppins(
//                         fontSize: 14, fontWeight: FontWeight.w600)),
//                 if (description.isNotEmpty) ...[
//                   const SizedBox(height: 2),
//                   Text(description,
//                       maxLines: 2,
//                       overflow: TextOverflow.ellipsis,
//                       style: GoogleFonts.poppins(
//                           fontSize: 12, color: AppColors.textSecond)),
//                 ],
//                 if (aDelai) ...[
//                   const SizedBox(height: 6),
//                   Row(
//                     children: [
//                       const Icon(Icons.schedule_rounded,
//                           size: 14, color: AppColors.textMuted),
//                       const SizedBox(width: 4),
//                       Text('${delai}h',
//                           style: GoogleFonts.poppins(
//                               fontSize: 12, color: AppColors.textSecond)),
//                     ],
//                   ),
//                 ],
//                 if (aujourdhui != null) ...[
//                   const SizedBox(height: 6),
//                   Row(
//                     children: [
//                       const Icon(Icons.access_time_rounded,
//                           size: 14, color: AppColors.textMuted),
//                       const SizedBox(width: 4),
//                       Flexible(
//                         child: Text(aujourdhui,
//                             style: GoogleFonts.poppins(
//                                 fontSize: 12, color: AppColors.textSecond)),
//                       ),
//                     ],
//                   ),
//                 ],
//                 if (description.isEmpty && !aDelai && aujourdhui == null) ...[
//                   const SizedBox(height: 2),
//                   Text('Renseignez les champs ci-dessus : ils apparaîtront ici.',
//                       style: GoogleFonts.poppins(
//                           fontSize: 12, color: AppColors.textMuted)),
//                 ],
//               ],
//             ),
//           ),
//         ],
//       ),
//     );
//   }

//   Widget _buildBarreEnregistrer() {
//     return SafeArea(
//       child: Padding(
//         padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
//         // SizedBox à largeur finie : le thème global impose un bouton de largeur
//         // infinie, qui ne doit jamais se retrouver dans un Row.
//         child: SizedBox(
//           width: double.infinity,
//           height: 48,
//           child: ElevatedButton(
//             onPressed: _saving ? null : _enregistrer,
//             style: ElevatedButton.styleFrom(
//               backgroundColor: AppColors.green,
//               foregroundColor: Colors.white,
//             ),
//             child: _saving
//                 ? const SizedBox(
//                     width: 20,
//                     height: 20,
//                     child: CircularProgressIndicator(
//                         strokeWidth: 2, color: Colors.white),
//                   )
//                 : Text('Enregistrer',
//                     style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
//           ),
//         ),
//       ),
//     );
//   }
// }




