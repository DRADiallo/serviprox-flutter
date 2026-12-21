// lib/features/commande/lieu_depot_carte.dart
//
// Carte "Ou deposer votre commande" / "Ou recuperer votre commande" dans le DETAIL d'une
// commande, cote CLIENT : le nom du prestataire, son adresse, la carte avec l'epingle de son
// atelier, et deux boutons : "Voir l'itineraire" (trace dans l'application, depuis la
// position du client) et "Appeler".
//
// La position vient de ce que le prestataire a indique dans "Configurer mon service"
// (carte "Position de l'atelier") : GET /api/vitrine/prestataires, la meme liste que celle
// des prestataires. Aucun changement cote serveur.
//
// Regle (Couche 1, DeplacementClient.motif, sans widget) : la carte ne s'affiche que si le
// client doit se deplacer.
//   - deposer   : commande "Creee" dont le mode de depot n'est pas "a domicile"
//                 (ni collecte, ni domicile) : le client apporte sa commande ;
//   - recuperer : commande en attente de paiement, sans livraison a domicile choisie
//                 (retrait chez le prestataire).
// Sinon rien ne s'affiche (pas d'espace laisse non plus).

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:memoireserviprox/core/constants/api_constants.dart';
import 'package:memoireserviprox/core/constants/app_colors.dart';
import 'package:memoireserviprox/core/services/auth_storage.dart';
import 'package:memoireserviprox/features/carte/carte_prestataire_screen.dart';
import 'package:memoireserviprox/features/carte/osm_widgets.dart';

/// Pourquoi le client doit se rendre chez le prestataire
enum MotifDeplacement { deposer, recuperer }

/// Regle pure : le client doit-il se deplacer ? (aucun widget, aucun reseau)
class DeplacementClient {
  const DeplacementClient._();

  /// [commande] = la commande telle que l'envoie le serveur (CommandeDTO).
  /// Renvoie null quand le client n'a aucun deplacement a faire.
  static MotifDeplacement? motif(Map<String, dynamic> commande) {
    final statut = (commande['statut'] ?? '').toString().toUpperCase();
    final mode = normaliser((commande['modeDepot'] ?? '').toString());
    if (mode.isEmpty) return null;

    // Meme regle que "adresse requise" de la nouvelle commande : a domicile = pas de deplacement
    final chezLeClient = mode.contains('COLLECTE') || mode.contains('DOMICILE');
    final livraison = commande['livraisonDemandee']; // true, false ou null (pas encore choisi)

    if (statut == 'CREE' && !chezLeClient) {
      return MotifDeplacement.deposer;
    }
    if (statut == 'ATTENTE_PAIEMENT' &&
        livraison != true &&
        (livraison == false || !chezLeClient)) {
      return MotifDeplacement.recuperer;
    }
    return null;
  }

  /// Majuscules et sans accents : "Dépôt atelier" et "DEPOT_ATELIER" se comparent pareil
  static String normaliser(String texte) {
    const accents = {
      'É': 'E', 'È': 'E', 'Ê': 'E', 'Ë': 'E',
      'À': 'A', 'Â': 'A', 'Ä': 'A',
      'Î': 'I', 'Ï': 'I',
      'Ô': 'O', 'Ö': 'O',
      'Ù': 'U', 'Û': 'U', 'Ü': 'U',
      'Ç': 'C',
    };
    final sortie = StringBuffer();
    for (final c in texte.toUpperCase().split('')) {
      sortie.write(accents[c] ?? c);
    }
    return sortie.toString();
  }
}

/// Ce que le client a besoin de savoir du prestataire (lu dans la liste des prestataires)
class _Fiche {
  final String nom;
  final String adresse;
  final String telephone;
  final double? latitude;
  final double? longitude;
  final DateTime lueLe;

  const _Fiche({
    required this.nom,
    required this.adresse,
    required this.telephone,
    required this.latitude,
    required this.longitude,
    required this.lueLe,
  });

  factory _Fiche.depuis(Map<String, dynamic> m) => _Fiche(
        nom: (m['nomCommercial'] ?? '').toString().trim(),
        adresse: (m['adresse'] ?? m['zone'] ?? '').toString().trim(),
        telephone: (m['telephone'] ?? '').toString().trim(),
        latitude: (m['latitude'] as num?)?.toDouble(),
        longitude: (m['longitude'] as num?)?.toDouble(),
        lueLe: DateTime.now(),
      );

  bool get aPosition => latitude != null && longitude != null;
}

// Fiches deja lues pendant cette session (10 minutes) : on ne relit pas la liste a chaque ouverture
final Map<int, _Fiche> _memoire = <int, _Fiche>{};
const Duration _validite = Duration(minutes: 10);

class LieuDepotCarte extends StatefulWidget {
  /// La commande (CommandeDTO) de l'ecran de detail du client
  final Map<String, dynamic> commande;

  /// Espace laisse sous la carte, SEULEMENT quand elle s'affiche
  final double espaceApres;

  const LieuDepotCarte({
    super.key,
    required this.commande,
    this.espaceApres = 0,
  });

  @override
  State<LieuDepotCarte> createState() => _LieuDepotCarteState();
}

class _LieuDepotCarteState extends State<LieuDepotCarte> {
  _Fiche? _fiche; // la fiche du prestataire, une fois lue
  bool _enCours = false; // une lecture est en cours
  bool _echec = false; // lecture impossible ou prestataire absent de la liste

  int? get _prestataireId => (widget.commande['prestataireId'] as num?)?.toInt();

  @override
  void initState() {
    super.initState();
    _verifier();
  }

  @override
  void didUpdateWidget(covariant LieuDepotCarte ancien) {
    super.didUpdateWidget(ancien);
    final avant = (ancien.commande['prestataireId'] as num?)?.toInt();
    if (avant != _prestataireId) {
      _fiche = null;
      _echec = false;
    }
    _verifier();
  }

  // La fiche n'est lue QUE si la carte doit s'afficher : aucun appel reseau pour une commande
  // qui n'en a pas besoin (et la commande arrive apres le premier affichage de l'ecran).
  void _verifier() {
    if (DeplacementClient.motif(widget.commande) == null) return;
    if (_fiche != null || _enCours || _echec) return;
    _charger();
  }

  void _reessayer() {
    setState(() => _echec = false);
    _verifier();
  }

  Future<void> _charger() async {
    final id = _prestataireId;
    if (id == null) {
      _echec = true;
      return;
    }
    final connue = _memoire[id];
    if (connue != null && DateTime.now().difference(connue.lueLe) < _validite) {
      _fiche = connue;
      return;
    }

    _enCours = true;
    _Fiche? trouvee;
    try {
      final token = await AuthStorage.getToken();
      if (token != null) {
        final res = await http
            .get(
              Uri.parse('${ApiConstants.baseUrl}/vitrine/prestataires'),
              headers: {'Authorization': 'Bearer $token'},
            )
            .timeout(const Duration(seconds: 10));
        if (res.statusCode == 200) {
          final liste = jsonDecode(utf8.decode(res.bodyBytes));
          if (liste is List) {
            for (final e in liste) {
              if (e is Map && (e['id'] as num?)?.toInt() == id) {
                trouvee = _Fiche.depuis(e.cast<String, dynamic>());
                break;
              }
            }
          }
        }
      }
    } catch (_) {
      // Pas de reseau ou liste illisible : la carte s'affiche quand meme, avec "Reessayer"
    }

    _enCours = false;
    if (trouvee != null) _memoire[id] = trouvee;
    if (!mounted || _prestataireId != id) return;
    setState(() {
      _fiche = trouvee;
      _echec = trouvee == null;
    });
  }

  // Meme objet que celui de la liste des prestataires : l'ecran carte lit ces 4 cles
  void _voirItineraire(String nom) {
    final f = _fiche;
    if (f == null || !f.aPosition) return;
    ouvrirCartePrestataire(context, {
      'latitude': f.latitude,
      'longitude': f.longitude,
      'nomCommercial': nom,
      'adresse': f.adresse,
    });
  }

  @override
  Widget build(BuildContext context) {
    final motif = DeplacementClient.motif(widget.commande);
    if (motif == null) return const SizedBox.shrink();

    final f = _fiche;
    final nomCommande = (widget.commande['nomPrestataire'] ?? '').toString().trim();
    final nom = (f != null && f.nom.isNotEmpty) ? f.nom : nomCommande;
    final titre = motif == MotifDeplacement.deposer
        ? 'Où déposer votre commande'
        : 'Où récupérer votre commande';

    return Padding(
      padding: EdgeInsets.only(bottom: widget.espaceApres),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.storefront_outlined,
                      color: AppColors.primary, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        titre,
                        style: GoogleFonts.poppins(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary),
                      ),
                      if (nom.isNotEmpty)
                        Text(
                          nom,
                          style: GoogleFonts.poppins(
                              fontSize: 12, color: AppColors.textSecond),
                        ),
                      if (f != null && f.adresse.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.location_on_outlined,
                                size: 14, color: AppColors.textMuted),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                f.adresse,
                                style: GoogleFonts.poppins(
                                    fontSize: 12,
                                    color: AppColors.textPrimary,
                                    height: 1.3),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _zoneCarte(f, nom),
            const SizedBox(height: 12),
            _boutons(f, nom),
          ],
        ),
      ),
    );
  }

  // La carte avec l'epingle, ou le message qui explique pourquoi il n'y en a pas
  Widget _zoneCarte(_Fiche? f, String nom) {
    if (f == null && _echec) {
      return Row(
        children: [
          Expanded(
            child: Text(
              'Position indisponible pour le moment.',
              style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond),
            ),
          ),
          TextButton(onPressed: _reessayer, child: const Text('Réessayer')),
        ],
      );
    }
    if (f == null) {
      return Row(
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 10),
          Text(
            'Chargement de la position...',
            style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond),
          ),
        ],
      );
    }

    final lat = f.latitude;
    final lng = f.longitude;
    if (lat == null || lng == null) {
      return Text(
        "Ce prestataire n'a pas encore indiqué sa position sur la carte.",
        style: GoogleFonts.poppins(
            fontSize: 12, color: AppColors.textSecond, height: 1.4),
      );
    }

    final centre = LatLng(lat, lng);
    return InkWell(
      onTap: () => _voirItineraire(nom),
      borderRadius: BorderRadius.circular(12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: 150,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Aucun geste sur la carte : un toucher ouvre l'itineraire
              IgnorePointer(
                child: FlutterMap(
                  key: ValueKey('$lat/$lng'),
                  options: MapOptions(initialCenter: centre, initialZoom: 15),
                  children: [
                    tuilesOsm(),
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: centre,
                          width: 44,
                          height: 44,
                          alignment: Alignment.topCenter,
                          child: const EpingleCarte(couleur: AppColors.primary),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Positioned(
                right: 0,
                bottom: 0,
                child: AttributionOsm(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _boutons(_Fiche? f, String nom) {
    final aPosition = f != null && f.aPosition;
    final telephone = f?.telephone ?? '';

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (aPosition)
          ElevatedButton.icon(
            onPressed: () => _voirItineraire(nom),
            icon: const Icon(Icons.directions_outlined, size: 18),
            label: Text(
              "Voir l'itinéraire",
              style: GoogleFonts.poppins(
                  fontWeight: FontWeight.w600, fontSize: 13),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
          ),
        if (telephone.isNotEmpty)
          OutlinedButton.icon(
            onPressed: () => appelerPrestataire(context, telephone),
            icon: const Icon(Icons.call, size: 18),
            label: Text(
              'Appeler',
              style: GoogleFonts.poppins(
                  fontWeight: FontWeight.w600, fontSize: 13),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primary,
              side: const BorderSide(color: AppColors.primary),
            ),
          ),
      ],
    );
  }
}