// lib/features/prestataire/position_atelier_carte.dart
//
// Carte "Position de l'atelier" de l'ecran "Configurer mon service".
//
// Le prestataire indique ICI ou se trouve son atelier (ou son pressing) : ses clients voient
// cette position sur la carte et calculent leur trajet pour venir deposer leur commande
// (fiche du prestataire, detail de la commande).
//
//   - Une vignette de carte (OpenStreetMap) avec l'epingle. Toucher la vignette ou le bouton
//     ouvre l'ecran "Choisir sur la carte" deja existant : recherche d'un lieu par son nom,
//     toucher la carte, ou "Ma position" (GPS).
//   - C'est la MEME position que celle de "Presentation de mon service" : une seule position
//     par prestataire (table profils_vitrine, route PUT /api/vitrine/prestataires/{id}/profil).
//   - Enregistrement IMMEDIAT quand on valide sur la carte : pas besoin d'appuyer sur
//     "Valider la configuration". Le serveur remplace le profil en entier ; on relit donc
//     d'abord la description, le delai et les horaires et on les renvoie tels quels avec la
//     nouvelle position. Si cette lecture echoue, rien n'est ecrit.
//   - Aucun changement cote serveur.
//   - La carte se range quand l'ecran est trop bas (clavier ouvert, telephone couche) : elle
//     laisserait trop peu de place aux onglets.

import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import 'package:memoireserviprox/core/i18n/texte.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:memoireserviprox/core/constants/api_constants.dart';
import 'package:memoireserviprox/core/constants/app_colors.dart';
import 'package:memoireserviprox/core/services/auth_storage.dart';
import 'package:memoireserviprox/core/services/geo_service.dart';
import 'package:memoireserviprox/features/carte/osm_widgets.dart';
import 'package:memoireserviprox/features/carte/selecteur_position_screen.dart';

/// Erreur lisible : le message est pret a afficher.
class _ErreurPosition implements Exception {
  final String message;
  const _ErreurPosition(this.message);
}

enum _Etat { chargement, pret, erreur }

class PositionAtelierCarte extends StatefulWidget {
  const PositionAtelierCarte({super.key});

  @override
  State<PositionAtelierCarte> createState() => _PositionAtelierCarteState();
}

class _PositionAtelierCarteState extends State<PositionAtelierCarte> {
  _Etat _etat = _Etat.chargement;
  String _erreur = '';
  bool _enregistrement = false;
  double? _latitude;
  double? _longitude;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Uri _url(int prestataireId) => Uri.parse(
      '${ApiConstants.baseUrl}/vitrine/prestataires/$prestataireId/profil');

  // ── Serveur ────────────────────────────────────────────────

  // Message du serveur ({"error": ...}) ou, a defaut, le code de la reponse
  String _messageServeur(http.Response res) {
    try {
      final corps = jsonDecode(utf8.decode(res.bodyBytes));
      if (corps is Map && corps['error'] != null) {
        return corps['error'].toString();
      }
    } catch (_) {}
    if (res.statusCode == 403) return 'Accès refusé (403)';
    return 'Erreur ${res.statusCode}';
  }

  // Profil complet enregistre : description, delai, horaires, position
  Future<Map<String, dynamic>> _lireProfil(int prestataireId, String token) async {
    final res = await http
        .get(_url(prestataireId), headers: {'Authorization': 'Bearer $token'})
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw _ErreurPosition(_messageServeur(res));
    }
    final donnees = jsonDecode(utf8.decode(res.bodyBytes));
    if (donnees is! Map) {
      throw const _ErreurPosition('Réponse inattendue du serveur');
    }
    return donnees.cast<String, dynamic>();
  }

  Future<void> _charger() async {
    try {
      final id = await AuthStorage.getUserId();
      final token = await AuthStorage.getToken();
      if (id == null || token == null) {
        throw const _ErreurPosition('Session expirée : reconnectez-vous');
      }
      final profil = await _lireProfil(id, token);
      if (!mounted) return;
      setState(() {
        _latitude = (profil['latitude'] as num?)?.toDouble();
        _longitude = (profil['longitude'] as num?)?.toDouble();
        _etat = _Etat.pret;
      });
    } on _ErreurPosition catch (e) {
      if (!mounted) return;
      setState(() {
        _erreur = e.message;
        _etat = _Etat.erreur;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _erreur = 'Serveur injoignable';
        _etat = _Etat.erreur;
      });
    }
  }

  void _reessayer() {
    setState(() => _etat = _Etat.chargement);
    _charger();
  }

  void _annoncer(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  // Enregistre la position (ou l'efface avec deux valeurs nulles), sans toucher au reste du profil
  Future<void> _enregistrer(double? latitude, double? longitude) async {
    if (_enregistrement) return;
    setState(() => _enregistrement = true);
    try {
      final id = await AuthStorage.getUserId();
      final token = await AuthStorage.getToken();
      if (id == null || token == null) {
        throw const _ErreurPosition('Session expirée : reconnectez-vous');
      }

      // Le serveur remplace le profil en entier : on relit d'abord ce qui est enregistre
      // pour renvoyer la description, le delai et les horaires tels quels.
      final profil = await _lireProfil(id, token);

      final res = await http
          .put(
            _url(id),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'description': profil['description'],
              'delaiHeures': profil['delaiHeures'],
              'horaires': profil['horaires'],
              'latitude': latitude,
              'longitude': longitude,
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (!mounted) return;

      if (res.statusCode == 200) {
        setState(() {
          _latitude = latitude;
          _longitude = longitude;
        });
        _annoncer(latitude == null
            ? 'Position effacée'
            : "Position enregistrée : vos clients peuvent calculer leur trajet jusqu'à vous");
      } else {
        _annoncer(_messageServeur(res));
      }
    } on _ErreurPosition catch (e) {
      _annoncer(e.message);
    } catch (_) {
      _annoncer('Serveur injoignable');
    } finally {
      if (mounted) setState(() => _enregistrement = false);
    }
  }

  // ── Actions ────────────────────────────────────────────────

  Future<void> _choisir() async {
    if (_enregistrement) return;
    final choix = await Navigator.push<PositionGps>(
      context,
      MaterialPageRoute(
        builder: (_) => SelecteurPositionRechercheScreen(
          latitude: _latitude,
          longitude: _longitude,
          couleur: AppColors.primary,
        ),
      ),
    );
    if (choix == null || !mounted) return;
    await _enregistrer(choix.latitude, choix.longitude);
  }

  Future<void> _effacer() async {
    if (_enregistrement) return;
    final confirme = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Effacer la position ?'),
        content: const Text(
            "Vos clients ne verront plus votre atelier sur la carte et ne pourront plus calculer leur trajet."),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Effacer'),
          ),
        ],
      ),
    );
    if (confirme != true || !mounted) return;
    await _enregistrer(null, null);
  }

  // ── Interface ──────────────────────────────────────────────

  TextStyle get _petit =>
      GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond, height: 1.4);

  @override
  Widget build(BuildContext context) {
    // Hauteur vraiment disponible : l'ecran moins le clavier. Trop bas = on range la carte.
    final ecran = MediaQuery.of(context);
    if (ecran.size.height - ecran.viewInsets.bottom < 520) {
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      color: Colors.white,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Divider(height: 1, color: AppColors.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: _contenu(),
          ),
        ],
      ),
    );
  }

  Widget _contenu() {
    if (_etat == _Etat.chargement) {
      return Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text("Lecture de la position de l'atelier...", style: _petit),
          ),
        ],
      );
    }
    if (_etat == _Etat.erreur) {
      return Row(
        children: [
          const Icon(Icons.location_off_outlined,
              size: 20, color: AppColors.textMuted),
          const SizedBox(width: 10),
          Expanded(
            child: Text("Position de l'atelier : $_erreur", style: _petit),
          ),
          TextButton(onPressed: _reessayer, child: const Text('Réessayer')),
        ],
      );
    }
    return _principal();
  }

  Widget _principal() {
    final lat = _latitude;
    final lng = _longitude;
    final aPosition = lat != null && lng != null;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _vignette(),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "Position de l'atelier sur la carte",
                style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary),
              ),
              const SizedBox(height: 2),
              Text(
                aPosition
                    ? "Vos clients la voient et calculent leur trajet jusqu'à vous."
                    : "Pas encore indiquée : vos clients ne peuvent pas calculer leur trajet.",
                style: _petit,
              ),
              if (lat != null && lng != null) ...[
                const SizedBox(height: 2),
                Text(
                  '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}  ·  © OpenStreetMap contributors',
                  style: GoogleFonts.poppins(
                      fontSize: 10, color: AppColors.textMuted),
                ),
              ],
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: _enregistrement ? null : _choisir,
                    icon: _enregistrement
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.map_outlined, size: 18),
                    label: Text(
                      aPosition ? 'Modifier' : 'Choisir sur la carte',
                      style: GoogleFonts.poppins(
                          fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(color: AppColors.primary),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                  if (aPosition)
                    TextButton.icon(
                      onPressed: _enregistrement ? null : _effacer,
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: Text(
                        'Effacer',
                        style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.red,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  // Vignette : la carte autour de l'epingle (aucun geste, un toucher ouvre le choix sur la carte)
  Widget _vignette() {
    final lat = _latitude;
    final lng = _longitude;
    final Widget contenu;
    if (lat == null || lng == null) {
      contenu = Container(
        color: AppColors.primaryLight,
        alignment: Alignment.center,
        child: const Icon(Icons.add_location_alt_outlined,
            size: 32, color: AppColors.primary),
      );
    } else {
      final centre = LatLng(lat, lng);
      contenu = IgnorePointer(
        child: FlutterMap(
          // Une cle par position : la vignette se recentre quand la position change
          key: ValueKey('$lat/$lng'),
          options: MapOptions(initialCenter: centre, initialZoom: 15),
          children: [
            tuilesOsm(),
            MarkerLayer(
              markers: [
                Marker(
                  point: centre,
                  width: 34,
                  height: 34,
                  alignment: Alignment.topCenter,
                  child: const Icon(Icons.location_on,
                      size: 34, color: AppColors.primary),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return InkWell(
      onTap: _enregistrement ? null : _choisir,
      borderRadius: BorderRadius.circular(12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(width: 88, height: 88, child: contenu),
      ),
    );
  }
}