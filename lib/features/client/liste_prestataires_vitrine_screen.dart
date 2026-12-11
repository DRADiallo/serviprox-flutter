// lib/features/client/liste_prestataires_vitrine_screen.dart
//
// NOUVELLE liste des prestataires, alimentée par les VRAIES données :
//   GET /api/vitrine/prestataires?typeService=…
//
// • Aucune donnée fictive : serveur injoignable → message + « Réessayer ».
// • Chaque information de la carte vient de la base (saisie du prestataire ou calcul) :
//   note, nombre d'avis, étiquettes, « À partir de », description, délai.
// • Information inconnue → la ligne est masquée (jamais de faux « 0.0 km » / « 0h »).
// • « Ouvert / Fermé » vient des jours et horaires SAISIS PAR LE PRESTATAIRE
//   (calculé par le serveur, à l'heure du Sénégal) + de son interrupteur « Disponible ».
// • « Autour de moi » : trie du plus proche au plus éloigné. La distance est calculée SUR
//   L'APPAREIL (Haversine, à vol d'oiseau) : la position du client n'est jamais envoyée au serveur.
// • ZÉRO if(typeService) : le type n'est qu'un filtre transmis à l'API.
//
// L'ancien écran Liste_prestataires_screen.dart n'est PAS modifié.
// Pour revenir en arrière : remettre ListePrestatairesScreen là où l'on navigue.

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:memoireserviprox/features/client/Fiche_prestataire_screen.dart';
import '../../core/services/auth_storage.dart';
import '../../core/constants/api_constants.dart';
import '../../core/services/geo_service.dart';

class ListePrestatairesVitrineScreen extends StatefulWidget {
  final String typeServiceNom;   // 'PRESSING', 'REPARATION', 'SOINS'
  final String titre;            // 'Pressing', 'Réparateurs', 'Soins à domicile'
  final Color themeColor;        // bleu, violet, etc.

  const ListePrestatairesVitrineScreen({
    super.key,
    required this.typeServiceNom,
    required this.titre,
    required this.themeColor,
  });

  @override
  State<ListePrestatairesVitrineScreen> createState() => _ListePrestatairesVitrineScreenState();
}

class _ListePrestatairesVitrineScreenState extends State<ListePrestatairesVitrineScreen> {
  List<Map<String, dynamic>> _prestataires = [];
  List<Map<String, dynamic>> _filtres = [];
  String _selectedFiltre = 'Tout';
  String _searchQuery = '';
  bool _loading = true;
  String? _error;

  // « Autour de moi » : la position reste sur l'appareil
  PositionGps? _maPosition;
  bool _autourDeMoi = false;
  bool _localisationEnCours = false;

  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadPrestataires();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  // Chargement (JWT dans l'en-tête Authorization) ───────────
  Future<void> _loadPrestataires() async {
    setState(() { _loading = true; _error = null; });
    try {
      final token = await AuthStorage.getToken();
      final res = await http.get(
        Uri.parse('${ApiConstants.baseUrl}/vitrine/prestataires'
            '?typeService=${Uri.encodeQueryComponent(widget.typeServiceNom)}'),
        headers: {
          'Authorization': 'Bearer $token',
        },
      );
      if (res.statusCode == 200) {
        final List data = jsonDecode(res.body) as List;
        final prestataires = data.cast<Map<String, dynamic>>();

        // Dériver les chips filtres depuis les tags des prestataires (zéro if typeService)
        final Set<String> tagsSet = {};
        for (final p in prestataires) {
          final tags = p['categoriesTags'] as List? ?? [];
          for (final t in tags) {
            tagsSet.add(t.toString());
          }
        }
        final filtres = <Map<String, dynamic>>[
          {'label': 'Tout', 'emoji': ''},
          ...tagsSet.map((t) => {'label': t, 'emoji': ''}),
        ];

        setState(() {
          _prestataires = prestataires;
          _filtres = filtres;
          _loading = false;
        });
      } else {
        setState(() { _error = 'Erreur ${res.statusCode}'; _loading = false; });
      }
    } catch (e) {
      // Plus de faux prestataires : si le serveur est injoignable on le dit,
      // et « Réessayer » relance la requête.
      if (!mounted) return;
      setState(() {
        _error = 'Serveur injoignable';
        _loading = false;
      });
    }
  }

  List<Map<String, dynamic>> get _prestatairesFiltres {
    final filtres = _prestataires.where((p) {
      final matchFiltre = _selectedFiltre == 'Tout' ||
          (p['categoriesTags'] as List? ?? []).contains(_selectedFiltre);
      final q = _searchQuery.toLowerCase();
      final matchSearch = q.isEmpty ||
          (p['nomCommercial'] ?? p['nom'] ?? '').toString().toLowerCase().contains(q) ||
          (p['description'] ?? p['descriptionService'] ?? '').toString().toLowerCase().contains(q);
      return matchFiltre && matchSearch;
    }).toList();

    // « Autour de moi » : du plus proche au plus éloigné ; sans position = à la fin.
    // On trie des indices pour que l'ordre d'origine soit conservé entre égaux.
    if (_autourDeMoi && _maPosition != null) {
      final indices = List<int>.generate(filtres.length, (i) => i);
      final distances = filtres.map(_distanceVers).toList();
      indices.sort((a, b) {
        final da = distances[a];
        final db = distances[b];
        if (da == null && db == null) return a.compareTo(b);
        if (da == null) return 1;
        if (db == null) return -1;
        final c = da.compareTo(db);
        return c != 0 ? c : a.compareTo(b);
      });
      return [for (final i in indices) filtres[i]];
    }
    return filtres;
  }

  // Distance à vol d'oiseau client → prestataire, calculée sur l'appareil.
  // Hors « Autour de moi » (ou prestataire sans position) : champ « distanceKm » du serveur, s'il existe.
  double? _distanceVers(Map<String, dynamic> p) {
    final moi = _autourDeMoi ? _maPosition : null;
    final lat = (p['latitude'] as num?)?.toDouble();
    final lng = (p['longitude'] as num?)?.toDouble();
    if (moi != null && lat != null && lng != null) {
      return GeoService.distanceKm(moi.latitude, moi.longitude, lat, lng);
    }
    return (p['distanceKm'] as num?)?.toDouble();
  }

  // Chip « Autour de moi » : active (demande la position) ou désactive le tri par proximité
  Future<void> _basculerAutourDeMoi() async {
    if (_localisationEnCours) return;
    if (_autourDeMoi) {
      setState(() => _autourDeMoi = false);
      return;
    }
    setState(() => _localisationEnCours = true);
    try {
      final position = await GeoService.positionActuelle();
      if (!mounted) return;
      setState(() {
        _maPosition = position;
        _autourDeMoi = true;
      });
    } on GeoException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _localisationEnCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: widget.themeColor,
        foregroundColor: Colors.white,
        title: Text(widget.titre, style: const TextStyle(fontWeight: FontWeight.w700)),
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.tune_rounded),
            onPressed: () {},
            tooltip: 'Filtres avancés',
          ),
        ],
      ),
      body: Column(
        children: [
          _buildSearchBar(),
          _buildChips(),
          _buildLegendeTri(),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? _buildError()
                    : _buildListe(),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Container(
      color: widget.themeColor,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: TextField(
        controller: _searchCtrl,
        onChanged: (v) => setState(() => _searchQuery = v),
        style: const TextStyle(color: Colors.black87),
        decoration: InputDecoration(
          hintText: 'Rechercher un ${widget.titre.toLowerCase()}...',
          hintStyle: TextStyle(color: Colors.grey.shade500),
          prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFF64748B)),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.close_rounded, color: Color(0xFF64748B)),
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() => _searchQuery = '');
                  },
                )
              : null,
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        ),
      ),
    );
  }

  Widget _buildChips() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            _buildChipAutourDeMoi(),
            ..._filtres.map((f) {
              final label = f['label'] as String;
              final emoji = f['emoji'] as String;
              final selected = _selectedFiltre == label;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilterChip(
                  label: Text(
                    emoji.isEmpty ? label : '$emoji $label',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: selected ? Colors.white : const Color(0xFF475569),
                    ),
                  ),
                  selected: selected,
                  onSelected: (_) => setState(() => _selectedFiltre = label),
                  selectedColor: widget.themeColor,
                  backgroundColor: const Color(0xFFF1F5F9),
                  showCheckmark: false,
                  side: BorderSide.none,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  // Premier chip : trie les prestataires du plus proche au plus éloigné
  Widget _buildChipAutourDeMoi() {
    final actif = _autourDeMoi;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        avatar: _localisationEnCours
            ? SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: actif ? Colors.white : widget.themeColor,
                ),
              )
            : Icon(Icons.near_me,
                size: 16, color: actif ? Colors.white : widget.themeColor),
        label: Text(
          'Autour de moi',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13,
            color: actif ? Colors.white : const Color(0xFF475569),
          ),
        ),
        selected: actif,
        onSelected: (_) => _basculerAutourDeMoi(),
        selectedColor: widget.themeColor,
        backgroundColor: const Color(0xFFF1F5F9),
        showCheckmark: false,
        side: BorderSide.none,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      ),
    );
  }

  // Petite ligne sous les chips quand « Autour de moi » est actif
  Widget _buildLegendeTri() {
    if (!_autourDeMoi || _maPosition == null) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: const Text(
        "Du plus proche au plus éloigné · distance à vol d'oiseau",
        style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
      ),
    );
  }

  Widget _buildListe() {
    final liste = _prestatairesFiltres;
    if (liste.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.search_off_rounded, size: 64, color: Colors.grey.shade300),
            const SizedBox(height: 16),
            Text(
              'Aucun résultat',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: Colors.grey.shade500,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Essayez un autre filtre ou une autre recherche',
              style: TextStyle(fontSize: 13, color: Colors.grey.shade400),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: liste.length,
      itemBuilder: (context, i) => _buildCard(liste[i]),
    );
  }

  // La fiche lit la note sous « moyenneNotes » alors que l'API vitrine la renvoie
  // sous « noteMoyenne » : on fournit les deux.
  // On lui donne aussi le texte de sa pastille (« Ouvert · Ferme à 19h »…) ;
  // « disponible » reste l'interrupteur du prestataire : c'est lui qui autorise la commande.
  // Avec « Autour de moi » actif, la fiche reçoit aussi la distance et la position du client
  // (elles restent dans l'appli : la carte de la fiche en a besoin pour tracer l'itinéraire).
  Map<String, dynamic> _pourFiche(Map<String, dynamic> p) {
    final disponible = p['disponible'] as bool? ?? true;
    final ouvert = (p['ouvert'] ?? p['disponible']) as bool? ?? true;
    final libelle = (p['horaireLibelle'] ?? '').toString().trim();
    final String pastille = !disponible
        ? 'Indisponible actuellement'
        : '${ouvert ? 'Ouvert' : 'Fermé'}${libelle.isEmpty ? '' : ' · $libelle'}';
    final moi = _autourDeMoi ? _maPosition : null;
    final distance = _distanceVers(p);
    return {
      ...p,
      'moyenneNotes': p['noteMoyenne'] ?? p['moyenneNotes'] ?? 0,
      'pastille': pastille,
      if (distance != null) 'distanceKm': distance,
      if (moi != null) 'clientLatitude': moi.latitude,
      if (moi != null) 'clientLongitude': moi.longitude,
    };
  }

  Widget _buildCard(Map<String, dynamic> p) {
    // ── Champs lus tels que le backend les renvoie ───────────────
    // Valeur ABSENTE = inconnue : on n'affiche rien plutôt qu'un faux « 0.0 km » ou « 0h ».
    // « Ouvert » = dans ses horaires ET interrupteur Disponible activé (calculé par le serveur).
    // Sans horaires saisis, il suit seulement l'interrupteur.
    final ouvert   = (p['ouvert'] ?? p['disponible']) as bool? ?? true;
    final disponible = p['disponible'] as bool? ?? true;
    final String horaireLibelle = (p['horaireLibelle'] ?? '').toString().trim();
    // Ligne « Ferme à 19h » / « Ouvre demain à 8h » ; l'indisponibilité prime sur les horaires
    final String? ligneHoraire = !disponible
        ? 'Indisponible actuellement'
        : (horaireLibelle.isNotEmpty ? horaireLibelle : null);
    final note     = ((p['noteMoyenne'] ?? p['moyenneNotes'] ?? p['note'] ?? 0) as num).toDouble();
    final nAvis    = ((p['nombreAvis']   ?? p['nbAvis']  ?? 0) as num).toInt();
    final double? distance = _distanceVers(p);
    final int? delai   = (p['delaiHeures'] as num?)?.toInt();
    final int? prixMin = ((p['prixMinimal'] ?? p['prixMin']) as num?)?.toInt();
    final String description =
        (p['description'] ?? p['descriptionService'] ?? '').toString().trim();

    // Tags : champ API ou dérivé depuis typesPrestation
    final List<String> tags = (() {
      final ct = p['categoriesTags'];
      if (ct is List && ct.isNotEmpty) return ct.cast<String>();
      final tp = p['typesPrestation'] as List? ?? [];
      return tp
          .map((t) => (t['nom'] ?? t['typePrestation'] ?? '').toString())
          .where((s) => s.isNotEmpty)
          .toList();
    })();

    // Initiale = 1ère lettre du nom commercial
    final nomAffiche = (p['nomCommercial'] ?? p['nom'] ?? '').toString();
    final initiale   = nomAffiche.isNotEmpty ? nomAffiche[0].toUpperCase() : '?';

    // Couleur avatar = themeColor si absent du JSON
    Color avatarColor;
    try {
      final hex = (p['avatarColor'] as String?)?.replaceFirst('#', '');
      avatarColor = (hex != null && hex.isNotEmpty)
          ? Color(int.parse('FF$hex', radix: 16))
          : widget.themeColor;
    } catch (_) {
      avatarColor = widget.themeColor;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      // ✅ CORRECTIF 2a : MaterialPageRoute au lieu de pushNamed ─
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => FichePrestataireScreen(prestataire: _pourFiche(p)),
          ),
        ),
        child: Column(
          children: [
            // En-tête carte
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  // Avatar
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: avatarColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Center(
                      child: Text(
                        initiale,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: avatarColor,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                nomAffiche,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: ouvert
                                    ? const Color(0xFFDCFCE7)
                                    : const Color(0xFFFEE2E2),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                ouvert ? 'Ouvert' : 'Fermé',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: ouvert
                                      ? const Color(0xFF16A34A)
                                      : const Color(0xFFDC2626),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (description.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            description,
                            style: const TextStyle(
                              fontSize: 13,
                              color: Color(0xFF64748B),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                        const SizedBox(height: 8),
                        // Stats inline
                        Row(
                          children: [
                            if (nAvis > 0) ...[
                              const Icon(Icons.star_rounded,
                                  size: 14, color: Color(0xFFF59E0B)),
                              const SizedBox(width: 3),
                              Text(
                                note.toStringAsFixed(1),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              Text(
                                ' ($nAvis avis)',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF94A3B8),
                                ),
                              ),
                            ] else
                              // Aucun avis encore : pas de « 0.0 (0 avis) » trompeur
                              const Text(
                                'Nouveau',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF16A34A),
                                ),
                              ),
                            if (distance != null) ...[
                              const SizedBox(width: 12),
                              const Icon(Icons.location_on_outlined,
                                  size: 13, color: Color(0xFF94A3B8)),
                              Text(
                                ' ${GeoService.formaterDistance(distance)}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                            if (delai != null && delai > 0) ...[
                              const SizedBox(width: 12),
                              const Icon(Icons.schedule_rounded,
                                  size: 13, color: Color(0xFF94A3B8)),
                              Text(
                                ' ${delai}h',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (ligneHoraire != null) ...[
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Icon(Icons.access_time_rounded,
                                  size: 13,
                                  color: ouvert
                                      ? const Color(0xFF16A34A)
                                      : const Color(0xFF94A3B8)),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  ligneHoraire,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: ouvert
                                        ? const Color(0xFF16A34A)
                                        : const Color(0xFF64748B),
                                  ),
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
            ),

            // Tags
            if (tags.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 16, right: 16, bottom: 12),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: tags.map((tag) => Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: widget.themeColor.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      tag,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: widget.themeColor,
                      ),
                    ),
                  )).toList(),
                ),
              ),

            // Footer prix + bouton
            Container(
              decoration: const BoxDecoration(
                color: Color(0xFFF8FAFC),
                borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(16)),
              ),
              padding: const EdgeInsets.symmetric(
                  horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  if (prixMin != null && prixMin > 0) ...[
                    const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'À partir de',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFF94A3B8),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '$prixMin FCFA',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ],
                  const Spacer(),
                  // ✅ CORRECTIF 2b : même fix sur le bouton "Voir →" ─
                  TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => FichePrestataireScreen(prestataire: _pourFiche(p)),
                      ),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: widget.themeColor,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(color: widget.themeColor, width: 1.5),
                      ),
                    ),
                    child: const Text(
                      'Voir →',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.wifi_off_rounded, size: 64, color: Colors.grey.shade300),
          const SizedBox(height: 16),
          Text(
            'Impossible de charger',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Colors.grey.shade500,
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _loadPrestataires,
            style: ElevatedButton.styleFrom(
                backgroundColor: widget.themeColor,
                foregroundColor: Colors.white),
            child: const Text('Réessayer'),
          ),
        ],
      ),
    );
  }
}

// // lib/features/client/liste_prestataires_vitrine_screen.dart
// //
// // NOUVELLE liste des prestataires, alimentée par les VRAIES données :
// //   GET /api/vitrine/prestataires?typeService=…
// //
// // • Aucune donnée fictive : serveur injoignable → message + « Réessayer ».
// // • Chaque information de la carte vient de la base (saisie du prestataire ou calcul) :
// //   note, nombre d'avis, étiquettes, « À partir de », description, délai.
// // • Information inconnue → la ligne est masquée (jamais de faux « 0.0 km » / « 0h »).
// // • « Ouvert / Fermé » vient des jours et horaires SAISIS PAR LE PRESTATAIRE
// //   (calculé par le serveur, à l'heure du Sénégal) + de son interrupteur « Disponible ».
// // • ZÉRO if(typeService) : le type n'est qu'un filtre transmis à l'API.
// //
// // L'ancien écran Liste_prestataires_screen.dart n'est PAS modifié.
// // Pour revenir en arrière : remettre ListePrestatairesScreen là où l'on navigue.

// import 'dart:convert';
// import 'package:flutter/material.dart';
// import 'package:http/http.dart' as http;
// import 'package:memoireserviprox/features/client/Fiche_prestataire_screen.dart';
// import '../../core/services/auth_storage.dart';
// import '../../core/constants/api_constants.dart';

// class ListePrestatairesVitrineScreen extends StatefulWidget {
//   final String typeServiceNom;   // 'PRESSING', 'REPARATION', 'SOINS'
//   final String titre;            // 'Pressing', 'Réparateurs', 'Soins à domicile'
//   final Color themeColor;        // bleu, violet, etc.

//   const ListePrestatairesVitrineScreen({
//     super.key,
//     required this.typeServiceNom,
//     required this.titre,
//     required this.themeColor,
//   });

//   @override
//   State<ListePrestatairesVitrineScreen> createState() => _ListePrestatairesVitrineScreenState();
// }

// class _ListePrestatairesVitrineScreenState extends State<ListePrestatairesVitrineScreen> {
//   List<Map<String, dynamic>> _prestataires = [];
//   List<Map<String, dynamic>> _filtres = [];
//   String _selectedFiltre = 'Tout';
//   String _searchQuery = '';
//   bool _loading = true;
//   String? _error;

//   final TextEditingController _searchCtrl = TextEditingController();

//   @override
//   void initState() {
//     super.initState();
//     _loadPrestataires();
//   }

//   @override
//   void dispose() {
//     _searchCtrl.dispose();
//     super.dispose();
//   }

//   // Chargement (JWT dans l'en-tête Authorization) ───────────
//   Future<void> _loadPrestataires() async {
//     setState(() { _loading = true; _error = null; });
//     try {
//       final token = await AuthStorage.getToken();
//       final res = await http.get(
//         Uri.parse('${ApiConstants.baseUrl}/vitrine/prestataires'
//             '?typeService=${Uri.encodeQueryComponent(widget.typeServiceNom)}'),
//         headers: {
//           'Authorization': 'Bearer $token',
//         },
//       );
//       if (res.statusCode == 200) {
//         final List data = jsonDecode(res.body) as List;
//         final prestataires = data.cast<Map<String, dynamic>>();

//         // Dériver les chips filtres depuis les tags des prestataires (zéro if typeService)
//         final Set<String> tagsSet = {};
//         for (final p in prestataires) {
//           final tags = p['categoriesTags'] as List? ?? [];
//           for (final t in tags) {
//             tagsSet.add(t.toString());
//           }
//         }
//         final filtres = <Map<String, dynamic>>[
//           {'label': 'Tout', 'emoji': ''},
//           ...tagsSet.map((t) => {'label': t, 'emoji': ''}),
//         ];

//         setState(() {
//           _prestataires = prestataires;
//           _filtres = filtres;
//           _loading = false;
//         });
//       } else {
//         setState(() { _error = 'Erreur ${res.statusCode}'; _loading = false; });
//       }
//     } catch (e) {
//       // Plus de faux prestataires : si le serveur est injoignable on le dit,
//       // et « Réessayer » relance la requête.
//       if (!mounted) return;
//       setState(() {
//         _error = 'Serveur injoignable';
//         _loading = false;
//       });
//     }
//   }

//   List<Map<String, dynamic>> get _prestatairesFiltres {
//     return _prestataires.where((p) {
//       final matchFiltre = _selectedFiltre == 'Tout' ||
//           (p['categoriesTags'] as List? ?? []).contains(_selectedFiltre);
//       final q = _searchQuery.toLowerCase();
//       final matchSearch = q.isEmpty ||
//           (p['nomCommercial'] ?? p['nom'] ?? '').toString().toLowerCase().contains(q) ||
//           (p['description'] ?? p['descriptionService'] ?? '').toString().toLowerCase().contains(q);
//       return matchFiltre && matchSearch;
//     }).toList();
//   }

//   @override
//   Widget build(BuildContext context) {
//     return Scaffold(
//       backgroundColor: const Color(0xFFF8FAFC),
//       appBar: AppBar(
//         backgroundColor: widget.themeColor,
//         foregroundColor: Colors.white,
//         title: Text(widget.titre, style: const TextStyle(fontWeight: FontWeight.w700)),
//         elevation: 0,
//         actions: [
//           IconButton(
//             icon: const Icon(Icons.tune_rounded),
//             onPressed: () {},
//             tooltip: 'Filtres avancés',
//           ),
//         ],
//       ),
//       body: Column(
//         children: [
//           _buildSearchBar(),
//           _buildChips(),
//           Expanded(
//             child: _loading
//                 ? const Center(child: CircularProgressIndicator())
//                 : _error != null
//                     ? _buildError()
//                     : _buildListe(),
//           ),
//         ],
//       ),
//     );
//   }

//   Widget _buildSearchBar() {
//     return Container(
//       color: widget.themeColor,
//       padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
//       child: TextField(
//         controller: _searchCtrl,
//         onChanged: (v) => setState(() => _searchQuery = v),
//         style: const TextStyle(color: Colors.black87),
//         decoration: InputDecoration(
//           hintText: 'Rechercher un ${widget.titre.toLowerCase()}...',
//           hintStyle: TextStyle(color: Colors.grey.shade500),
//           prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFF64748B)),
//           suffixIcon: _searchQuery.isNotEmpty
//               ? IconButton(
//                   icon: const Icon(Icons.close_rounded, color: Color(0xFF64748B)),
//                   onPressed: () {
//                     _searchCtrl.clear();
//                     setState(() => _searchQuery = '');
//                   },
//                 )
//               : null,
//           filled: true,
//           fillColor: Colors.white,
//           border: OutlineInputBorder(
//             borderRadius: BorderRadius.circular(12),
//             borderSide: BorderSide.none,
//           ),
//           contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
//         ),
//       ),
//     );
//   }

//   Widget _buildChips() {
//     return Container(
//       color: Colors.white,
//       padding: const EdgeInsets.symmetric(vertical: 12),
//       child: SingleChildScrollView(
//         scrollDirection: Axis.horizontal,
//         padding: const EdgeInsets.symmetric(horizontal: 16),
//         child: Row(
//           children: _filtres.map((f) {
//             final label = f['label'] as String;
//             final emoji = f['emoji'] as String;
//             final selected = _selectedFiltre == label;
//             return Padding(
//               padding: const EdgeInsets.only(right: 8),
//               child: FilterChip(
//                 label: Text(
//                   emoji.isEmpty ? label : '$emoji $label',
//                   style: TextStyle(
//                     fontWeight: FontWeight.w600,
//                     fontSize: 13,
//                     color: selected ? Colors.white : const Color(0xFF475569),
//                   ),
//                 ),
//                 selected: selected,
//                 onSelected: (_) => setState(() => _selectedFiltre = label),
//                 selectedColor: widget.themeColor,
//                 backgroundColor: const Color(0xFFF1F5F9),
//                 showCheckmark: false,
//                 side: BorderSide.none,
//                 padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
//               ),
//             );
//           }).toList(),
//         ),
//       ),
//     );
//   }

//   Widget _buildListe() {
//     final liste = _prestatairesFiltres;
//     if (liste.isEmpty) {
//       return Center(
//         child: Column(
//           mainAxisAlignment: MainAxisAlignment.center,
//           children: [
//             Icon(Icons.search_off_rounded, size: 64, color: Colors.grey.shade300),
//             const SizedBox(height: 16),
//             Text(
//               'Aucun résultat',
//               style: TextStyle(
//                 fontSize: 18,
//                 fontWeight: FontWeight.w700,
//                 color: Colors.grey.shade500,
//               ),
//             ),
//             const SizedBox(height: 8),
//             Text(
//               'Essayez un autre filtre ou une autre recherche',
//               style: TextStyle(fontSize: 13, color: Colors.grey.shade400),
//             ),
//           ],
//         ),
//       );
//     }
//     return ListView.builder(
//       padding: const EdgeInsets.all(16),
//       itemCount: liste.length,
//       itemBuilder: (context, i) => _buildCard(liste[i]),
//     );
//   }

//   // La fiche lit la note sous « moyenneNotes » alors que l'API vitrine la renvoie
//   // sous « noteMoyenne » : on fournit les deux.
//   // On lui donne aussi le texte de sa pastille (« Ouvert · Ferme à 19h »…) ;
//   // « disponible » reste l'interrupteur du prestataire : c'est lui qui autorise la commande.
//   Map<String, dynamic> _pourFiche(Map<String, dynamic> p) {
//     final disponible = p['disponible'] as bool? ?? true;
//     final ouvert = (p['ouvert'] ?? p['disponible']) as bool? ?? true;
//     final libelle = (p['horaireLibelle'] ?? '').toString().trim();
//     final String pastille = !disponible
//         ? 'Indisponible actuellement'
//         : '${ouvert ? 'Ouvert' : 'Fermé'}${libelle.isEmpty ? '' : ' · $libelle'}';
//     return {
//       ...p,
//       'moyenneNotes': p['noteMoyenne'] ?? p['moyenneNotes'] ?? 0,
//       'pastille': pastille,
//     };
//   }

//   Widget _buildCard(Map<String, dynamic> p) {
//     // ── Champs lus tels que le backend les renvoie ───────────────
//     // Valeur ABSENTE = inconnue : on n'affiche rien plutôt qu'un faux « 0.0 km » ou « 0h ».
//     // « Ouvert » = dans ses horaires ET interrupteur Disponible activé (calculé par le serveur).
//     // Sans horaires saisis, il suit seulement l'interrupteur.
//     final ouvert   = (p['ouvert'] ?? p['disponible']) as bool? ?? true;
//     final disponible = p['disponible'] as bool? ?? true;
//     final String horaireLibelle = (p['horaireLibelle'] ?? '').toString().trim();
//     // Ligne « Ferme à 19h » / « Ouvre demain à 8h » ; l'indisponibilité prime sur les horaires
//     final String? ligneHoraire = !disponible
//         ? 'Indisponible actuellement'
//         : (horaireLibelle.isNotEmpty ? horaireLibelle : null);
//     final note     = ((p['noteMoyenne'] ?? p['moyenneNotes'] ?? p['note'] ?? 0) as num).toDouble();
//     final nAvis    = ((p['nombreAvis']   ?? p['nbAvis']  ?? 0) as num).toInt();
//     final double? distance = (p['distanceKm'] as num?)?.toDouble();
//     final int? delai   = (p['delaiHeures'] as num?)?.toInt();
//     final int? prixMin = ((p['prixMinimal'] ?? p['prixMin']) as num?)?.toInt();
//     final String description =
//         (p['description'] ?? p['descriptionService'] ?? '').toString().trim();

//     // Tags : champ API ou dérivé depuis typesPrestation
//     final List<String> tags = (() {
//       final ct = p['categoriesTags'];
//       if (ct is List && ct.isNotEmpty) return ct.cast<String>();
//       final tp = p['typesPrestation'] as List? ?? [];
//       return tp
//           .map((t) => (t['nom'] ?? t['typePrestation'] ?? '').toString())
//           .where((s) => s.isNotEmpty)
//           .toList();
//     })();

//     // Initiale = 1ère lettre du nom commercial
//     final nomAffiche = (p['nomCommercial'] ?? p['nom'] ?? '').toString();
//     final initiale   = nomAffiche.isNotEmpty ? nomAffiche[0].toUpperCase() : '?';

//     // Couleur avatar = themeColor si absent du JSON
//     Color avatarColor;
//     try {
//       final hex = (p['avatarColor'] as String?)?.replaceFirst('#', '');
//       avatarColor = (hex != null && hex.isNotEmpty)
//           ? Color(int.parse('FF$hex', radix: 16))
//           : widget.themeColor;
//     } catch (_) {
//       avatarColor = widget.themeColor;
//     }

//     return Container(
//       margin: const EdgeInsets.only(bottom: 16),
//       decoration: BoxDecoration(
//         color: Colors.white,
//         borderRadius: BorderRadius.circular(16),
//         boxShadow: [
//           BoxShadow(
//             color: Colors.black.withValues(alpha: 0.06),
//             blurRadius: 12,
//             offset: const Offset(0, 4),
//           ),
//         ],
//       ),
//       // ✅ CORRECTIF 2a : MaterialPageRoute au lieu de pushNamed ─
//       child: InkWell(
//         borderRadius: BorderRadius.circular(16),
//         onTap: () => Navigator.push(
//           context,
//           MaterialPageRoute(
//             builder: (_) => FichePrestataireScreen(prestataire: _pourFiche(p)),
//           ),
//         ),
//         child: Column(
//           children: [
//             // En-tête carte
//             Padding(
//               padding: const EdgeInsets.all(16),
//               child: Row(
//                 children: [
//                   // Avatar
//                   Container(
//                     width: 56,
//                     height: 56,
//                     decoration: BoxDecoration(
//                       color: avatarColor.withValues(alpha: 0.12),
//                       borderRadius: BorderRadius.circular(14),
//                     ),
//                     child: Center(
//                       child: Text(
//                         initiale,
//                         style: TextStyle(
//                           fontSize: 22,
//                           fontWeight: FontWeight.w800,
//                           color: avatarColor,
//                         ),
//                       ),
//                     ),
//                   ),
//                   const SizedBox(width: 12),
//                   Expanded(
//                     child: Column(
//                       crossAxisAlignment: CrossAxisAlignment.start,
//                       children: [
//                         Row(
//                           children: [
//                             Expanded(
//                               child: Text(
//                                 nomAffiche,
//                                 style: const TextStyle(
//                                   fontSize: 16,
//                                   fontWeight: FontWeight.w700,
//                                   color: Color(0xFF0F172A),
//                                 ),
//                               ),
//                             ),
//                             Container(
//                               padding: const EdgeInsets.symmetric(
//                                   horizontal: 8, vertical: 3),
//                               decoration: BoxDecoration(
//                                 color: ouvert
//                                     ? const Color(0xFFDCFCE7)
//                                     : const Color(0xFFFEE2E2),
//                                 borderRadius: BorderRadius.circular(20),
//                               ),
//                               child: Text(
//                                 ouvert ? 'Ouvert' : 'Fermé',
//                                 style: TextStyle(
//                                   fontSize: 11,
//                                   fontWeight: FontWeight.w700,
//                                   color: ouvert
//                                       ? const Color(0xFF16A34A)
//                                       : const Color(0xFFDC2626),
//                                 ),
//                               ),
//                             ),
//                           ],
//                         ),
//                         if (description.isNotEmpty) ...[
//                           const SizedBox(height: 4),
//                           Text(
//                             description,
//                             style: const TextStyle(
//                               fontSize: 13,
//                               color: Color(0xFF64748B),
//                             ),
//                             maxLines: 1,
//                             overflow: TextOverflow.ellipsis,
//                           ),
//                         ],
//                         const SizedBox(height: 8),
//                         // Stats inline
//                         Row(
//                           children: [
//                             if (nAvis > 0) ...[
//                               const Icon(Icons.star_rounded,
//                                   size: 14, color: Color(0xFFF59E0B)),
//                               const SizedBox(width: 3),
//                               Text(
//                                 note.toStringAsFixed(1),
//                                 style: const TextStyle(
//                                   fontSize: 12,
//                                   fontWeight: FontWeight.w700,
//                                   color: Color(0xFF0F172A),
//                                 ),
//                               ),
//                               Text(
//                                 ' ($nAvis avis)',
//                                 style: const TextStyle(
//                                   fontSize: 12,
//                                   color: Color(0xFF94A3B8),
//                                 ),
//                               ),
//                             ] else
//                               // Aucun avis encore : pas de « 0.0 (0 avis) » trompeur
//                               const Text(
//                                 'Nouveau',
//                                 style: TextStyle(
//                                   fontSize: 12,
//                                   fontWeight: FontWeight.w700,
//                                   color: Color(0xFF16A34A),
//                                 ),
//                               ),
//                             if (distance != null) ...[
//                               const SizedBox(width: 12),
//                               const Icon(Icons.location_on_outlined,
//                                   size: 13, color: Color(0xFF94A3B8)),
//                               Text(
//                                 ' ${distance.toStringAsFixed(1)} km',
//                                 style: const TextStyle(
//                                   fontSize: 12,
//                                   color: Color(0xFF64748B),
//                                 ),
//                               ),
//                             ],
//                             if (delai != null && delai > 0) ...[
//                               const SizedBox(width: 12),
//                               const Icon(Icons.schedule_rounded,
//                                   size: 13, color: Color(0xFF94A3B8)),
//                               Text(
//                                 ' ${delai}h',
//                                 style: const TextStyle(
//                                   fontSize: 12,
//                                   color: Color(0xFF64748B),
//                                 ),
//                               ),
//                             ],
//                           ],
//                         ),
//                         if (ligneHoraire != null) ...[
//                           const SizedBox(height: 6),
//                           Row(
//                             children: [
//                               Icon(Icons.access_time_rounded,
//                                   size: 13,
//                                   color: ouvert
//                                       ? const Color(0xFF16A34A)
//                                       : const Color(0xFF94A3B8)),
//                               const SizedBox(width: 4),
//                               Flexible(
//                                 child: Text(
//                                   ligneHoraire,
//                                   maxLines: 1,
//                                   overflow: TextOverflow.ellipsis,
//                                   style: TextStyle(
//                                     fontSize: 12,
//                                     fontWeight: FontWeight.w600,
//                                     color: ouvert
//                                         ? const Color(0xFF16A34A)
//                                         : const Color(0xFF64748B),
//                                   ),
//                                 ),
//                               ),
//                             ],
//                           ),
//                         ],
//                       ],
//                     ),
//                   ),
//                 ],
//               ),
//             ),

//             // Tags
//             if (tags.isNotEmpty)
//               Padding(
//                 padding: const EdgeInsets.only(left: 16, right: 16, bottom: 12),
//                 child: Wrap(
//                   spacing: 6,
//                   runSpacing: 6,
//                   children: tags.map((tag) => Container(
//                     padding: const EdgeInsets.symmetric(
//                         horizontal: 10, vertical: 4),
//                     decoration: BoxDecoration(
//                       color: widget.themeColor.withValues(alpha: 0.08),
//                       borderRadius: BorderRadius.circular(20),
//                     ),
//                     child: Text(
//                       tag,
//                       style: TextStyle(
//                         fontSize: 11,
//                         fontWeight: FontWeight.w600,
//                         color: widget.themeColor,
//                       ),
//                     ),
//                   )).toList(),
//                 ),
//               ),

//             // Footer prix + bouton
//             Container(
//               decoration: const BoxDecoration(
//                 color: Color(0xFFF8FAFC),
//                 borderRadius: BorderRadius.vertical(
//                     bottom: Radius.circular(16)),
//               ),
//               padding: const EdgeInsets.symmetric(
//                   horizontal: 16, vertical: 12),
//               child: Row(
//                 children: [
//                   if (prixMin != null && prixMin > 0) ...[
//                     const Column(
//                       crossAxisAlignment: CrossAxisAlignment.start,
//                       children: [
//                         Text(
//                           'À partir de',
//                           style: TextStyle(
//                             fontSize: 11,
//                             color: Color(0xFF94A3B8),
//                           ),
//                         ),
//                       ],
//                     ),
//                     const SizedBox(width: 6),
//                     Text(
//                       '$prixMin FCFA',
//                       style: const TextStyle(
//                         fontSize: 16,
//                         fontWeight: FontWeight.w800,
//                         color: Color(0xFF0F172A),
//                       ),
//                     ),
//                   ],
//                   const Spacer(),
//                   // ✅ CORRECTIF 2b : même fix sur le bouton "Voir →" ─
//                   TextButton(
//                     onPressed: () => Navigator.push(
//                       context,
//                       MaterialPageRoute(
//                         builder: (_) => FichePrestataireScreen(prestataire: _pourFiche(p)),
//                       ),
//                     ),
//                     style: TextButton.styleFrom(
//                       foregroundColor: widget.themeColor,
//                       padding: const EdgeInsets.symmetric(
//                           horizontal: 20, vertical: 10),
//                       shape: RoundedRectangleBorder(
//                         borderRadius: BorderRadius.circular(10),
//                         side: BorderSide(color: widget.themeColor, width: 1.5),
//                       ),
//                     ),
//                     child: const Text(
//                       'Voir →',
//                       style: TextStyle(
//                         fontWeight: FontWeight.w700,
//                         fontSize: 13,
//                       ),
//                     ),
//                   ),
//                 ],
//               ),
//             ),
//           ],
//         ),
//       ),
//     );
//   }

//   Widget _buildError() {
//     return Center(
//       child: Column(
//         mainAxisAlignment: MainAxisAlignment.center,
//         children: [
//           Icon(Icons.wifi_off_rounded, size: 64, color: Colors.grey.shade300),
//           const SizedBox(height: 16),
//           Text(
//             'Impossible de charger',
//             style: TextStyle(
//               fontSize: 16,
//               fontWeight: FontWeight.w700,
//               color: Colors.grey.shade500,
//             ),
//           ),
//           const SizedBox(height: 16),
//           ElevatedButton(
//             onPressed: _loadPrestataires,
//             style: ElevatedButton.styleFrom(
//                 backgroundColor: widget.themeColor,
//                 foregroundColor: Colors.white),
//             child: const Text('Réessayer'),
//           ),
//         ],
//       ),
//     );
//   }
// }



