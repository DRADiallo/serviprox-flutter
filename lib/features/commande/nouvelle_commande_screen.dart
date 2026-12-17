// lib/features/commande/nouvelle_commande_carte_screen.dart
//
// NOUVELLE COMMANDE — version avec carte et contenu dans le récapitulatif
// ───────────────────────────────────────────────────────────────────────
// Même écran, mêmes champs et même appel serveur que nouvelle_commande_screen.dart
// (qui reste inchangé : on peut revenir en arrière en changeant 2 lignes de navigation).
// Ce qui change :
//   • ADRESSE DE COLLECTE : champ à gauche, carte à droite (étroit : l'un sous l'autre).
//     « Localiser sur la carte » retrouve l'adresse tapée ; toucher la carte pose le repère.
//     Les coordonnées partent dans la commande (latitudeCollecte / longitudeCollecte).
//   • CONTENU DE LA COMMANDE : l'éditeur (core/widgets/contenu_declare.dart) est dans
//     l'écran ; le texte part dans descriptionColis (champ déjà géré par le serveur).
//   • RÉCAPITULATIF : il reprend le contenu déclaré, signale un écart entre le nombre
//     d'éléments et les pièces comptées dans les prestations (avec un bouton pour corriger),
//     et rappelle l'adresse de collecte.
//   • Chaque ligne envoyée porte maintenant son unité (pièce, kg…) : le bilan du prestataire
//     peut l'afficher et comparer au contenu.
// ─────────────────────────────────────────────────────────────

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:memoireserviprox/features/agent/mission/enregistrer_lieu_commande.dart';
import 'package:memoireserviprox/features/fiches/fiche_creation.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/api_constants.dart';
import '../../core/services/auth_storage.dart';
import '../../core/services/geo_service.dart';
import '../../core/widgets/contenu_declare.dart';
import '../carte/adresse_collecte_carte.dart';
import 'recap_contenu.dart';

class NouvelleCommandeCarteScreen extends StatefulWidget {
  final Map<String, dynamic> prestataire;

  const NouvelleCommandeCarteScreen({super.key, required this.prestataire});

  @override
  State<NouvelleCommandeCarteScreen> createState() =>
      _NouvelleCommandeCarteScreenState();
}

class _NouvelleCommandeCarteScreenState extends State<NouvelleCommandeCarteScreen> {
  // ── State ──
  final Map<int, int> _quantites = {}; // typePrestationId → quantité
  String? _selectedMode;
  final _adresseController = TextEditingController();
  bool _isSubmitting = false;
  final _formKey = GlobalKey<FormState>();

  // Contenu déclaré (facultatif) : mis à jour par l'éditeur, lu par le récapitulatif
  final ValueNotifier<List<ArticleDeclare>> _articles =
      ValueNotifier<List<ArticleDeclare>>(const <ArticleDeclare>[]);

  // Repère posé sur la carte pour l'adresse de collecte (null = aucun)
  PositionGps? _positionCollecte;

  // ── Accesseurs ───
  Map<String, dynamic> get _p => widget.prestataire;

  String _str(String key) => _p[key]?.toString() ?? '';

  /// Position du prestataire si elle est connue : la carte s'ouvre dans sa zone
  PositionGps? get _positionPrestataire {
    final lat = double.tryParse('${_p['latitude'] ?? ''}');
    final lng = double.tryParse('${_p['longitude'] ?? ''}');
    if (lat == null || lng == null) return null;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
    return PositionGps(lat, lng);
  }

  String get _nomPrestataire =>
      _str('nomCommercial').isNotEmpty ? _str('nomCommercial') : 'Prestataire';

  String get _icone {
    final i = _p['icone'] ?? _p['emoji'];
    if (i != null && i.toString().isNotEmpty) return i.toString();
    const map = {
      'pressing': '',
      'reparation': '🔧',
      'coiffure': '',
      'soins': '',
    };
    return map[_str('typeService').toLowerCase()] ?? '🏪';
  }

  /// Liste des types de prestation depuis le map prestataire
  List<Map<String, dynamic>> get _prestations {
    try {
      final raw = _p['typesPrestation'] ?? _p['prestationsAjoutees'];
      List items = [];
      if (raw is List) {
        items = raw;
      } else if (raw is String && raw.isNotEmpty) {
        items = jsonDecode(raw) as List;
      }
      return items
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Modes de dépôt effectifs
  List<String> get _modesDepot {
    try {
      final m = _p['modesDepotEffectifs'];
      if (m is List) return m.map((e) => e.toString()).toList();
      if (m is String && m.isNotEmpty) {
        return (jsonDecode(m) as List).map((e) => e.toString()).toList();
      }
    } catch (_) {}
    return []; // null côté backend → section masquée
  }
  // List<String> get _modesDepot {
  //   try {
  //     final m = _p['modesDepotEffectifs'];
  //     if (m is List) return m.map((e) => e.toString()).toList();
  //     if (m is String && m.isNotEmpty) {
  //       return (jsonDecode(m) as List).map((e) => e.toString()).toList();
  //     }
  //   } catch (_) {}
  //   final avecAgent = _p['avecAgent'] as bool? ?? false;
  //   return ['DEPOT_MAGASIN', if (avecAgent) 'COLLECTE_DOMICILE'];
  // }

  /// Prix unitaire d'une prestation (gère prix ou prixUnitaire)
  int _prixUnitaire(Map<String, dynamic> p) {
    final v = p['prixUnitaire'] ?? p['prix'] ?? p['price'] ?? 0;
    return (v as num).toInt();
  }

  /// Quantité courante pour un id
  int _qte(int id) => _quantites[id] ?? 0;

  /// Libellé lisible d'un mode dépôt (clé API → texte FR)
  String _libelleModeDepot(String mode) {
    const labels = {
      'COLLECTE_DOMICILE': 'Collecte à domicile',
      'DEPOT_MAGASIN': 'Dépôt en magasin / atelier',
      'LIVRAISON_DOMICILE': 'Livraison à domicile',
      'DEPOT_POINT_RELAIS': 'Point relais',
    };
    if (labels.containsKey(mode)) return labels[mode]!;
    // Modes déjà lisibles (ex: 'Dépôt atelier')
    return mode.replaceAll('_', ' ').toLowerCase().split(' ').map((w) {
      if (w.isEmpty) return w;
      return w[0].toUpperCase() + w.substring(1);
    }).join(' ');
  }

  /// Icône pour un mode dépôt
  IconData _iconeModeDepot(String mode) {
    if (mode.contains('COLLECTE') || mode.toLowerCase().contains('domicile')) {
      return Icons.home_outlined;
    }
    if (mode.contains('MAGASIN') || mode.toLowerCase().contains('atelier')) {
      return Icons.storefront_outlined;
    }
    if (mode.contains('LIVRAISON')) return Icons.local_shipping_outlined;
    if (mode.contains('RELAIS')) return Icons.location_on_outlined;
    return Icons.swap_horiz_outlined;
  }

  /// Vrai si le mode sélectionné requiert une adresse
  bool get _needsAdresse {
    if (_selectedMode == null) return false;
    final m = _selectedMode!.toUpperCase();
    return m.contains('COLLECTE') || m.contains('DOMICILE');
  }

  /// Total calculé
 int get _total {
    int t = 0;
    final list = _prestations;
    for (int i = 0; i < list.length; i++) {
      final p = list[i];
      final id = p['id'] as int? ?? p['typePrestationId'] as int? ?? i;
      final qte = _qte(id);
      if (qte > 0) t += _prixUnitaire(p) * qte;
    }
    return t;
  }

  /// Au moins une prestation sélectionnée
  bool get _hasLignes =>
      _quantites.values.any((q) => q > 0);

  // ── Actions ──────────────────────────────────────────────

  void _incr(int id) => setState(() => _quantites[id] = (_qte(id)) + 1);

  void _decr(int id) {
    final v = _qte(id);
    if (v <= 0) return;
    setState(() {
      if (v == 1) {
        _quantites.remove(id);
      } else {
        _quantites[id] = v - 1;
      }
    });
  }

  Future<void> _soumettre() async {
    if (!_hasLignes) {
      _snack('Sélectionnez au moins une prestation.', isError: true);
      return;
    }
        // Si pas de modes configurés → dépôt atelier silencieux
    if (_selectedMode == null) {
      if (_modesDepot.isEmpty) {
        _selectedMode = 'DEPOT_MAGASIN';
      } else {
        _snack('Choisissez un mode de dépôt / collecte.', isError: true);
        return;
      }
    }
    if (_needsAdresse &&
        _adresseController.text.trim().isEmpty) {
      _snack('Saisissez votre adresse pour la collecte.', isError: true);
      return;
    }

    // New add 
    final fiches = await FicheCreation.demander(
      context,
      _p['id'] as int? ?? _p['prestataireId'] as int? ?? 0,
      couleur: AppColors.primary,
    );
    if (fiches == null || !mounted) return;


    setState(() => _isSubmitting = true);

    try {
      final token = await AuthStorage.getToken();
      final userId = await AuthStorage.getUserId();

      final prestataireId =
          _p['id'] as int? ?? _p['prestataireId'] as int? ?? 0;

      // Construction des lignes commande
       final lignes = <Map<String, dynamic>>[];
      final prestList = _prestations;
      for (int i = 0; i < prestList.length; i++) {
        final p = prestList[i];
        final id = p['id'] as int? ?? p['typePrestationId'] as int? ?? i;
        final qte = _qte(id);
        if (qte <= 0) continue;
        lignes.add({
          'typePrestationId': id,
          'typePrestation': p['nom']?.toString() ??
              p['label']?.toString() ??
              p['typePrestation']?.toString() ??
              '',
          'quantite': qte,
          'prixUnitaire': _prixUnitaire(p),
          'unite': p['unite']?.toString() ?? 'pièce',
        });
      }

      final body = <String, dynamic>{
        'prestataireId': prestataireId,
        'lignes': lignes,
        'modeDepot': _selectedMode,
      };
      // Contenu déclaré → descriptionColis (champ déjà géré par le serveur)
      final contenu = ContenuDeclare.format(_articles.value);
      if (contenu.isNotEmpty) body['descriptionColis'] = contenu;

      if (_needsAdresse && _adresseController.text.trim().isNotEmpty) {
        body['adresseCollecte'] = _adresseController.text.trim();
        // Repère de la carte (ignoré par le serveur tant qu'il ne l'enregistre pas)
        final repere = _positionCollecte;
        if (repere != null) {
          body['latitudeCollecte'] = repere.latitude;
          body['longitudeCollecte'] = repere.longitude;
        }
      }

      final uri = Uri.parse(
          '${ApiConstants.commandes}/client/$userId');
      final res = await http.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode(body),
      );

      if (!mounted) return;
      setState(() => _isSubmitting = false);

      if (res.statusCode == 200 || res.statusCode == 201) {
        // 1) Fiche « Demande » (réparation, soins) : elle peut aussi donner une adresse.
        await fiches.enregistrerApresCreation(context, res.body);
        // 2) Le lieu choisi sur cette page (adresse + épingle) passe EN DERNIER : le serveur
        //    remplace le lieu en entier, donc UN SEUL appel, avec les trois valeurs.
        await enregistrerLieuApresCreation(
          reponseCommande: utf8.decode(res.bodyBytes),
          adresse: _needsAdresse ? _adresseController.text : null,
          latitude: _needsAdresse ? _positionCollecte?.latitude : null,
          longitude: _needsAdresse ? _positionCollecte?.longitude : null,
        );

        await _showSuccessDialog();
      } else {
        final msg = _parseError(res.body);
        _snack(msg, isError: true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      _snack('Erreur réseau : $e', isError: true);
    }
  }

  String _parseError(String body) {
    try {
      final data = jsonDecode(body);
      if (data is Map) {
        return data['message']?.toString() ??
            data['error']?.toString() ??
            'Erreur lors de la commande.';
      }
    } catch (_) {}
    return 'Erreur lors de la commande.';
  }

  Future<void> _showSuccessDialog() async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        contentPadding:
            const EdgeInsets.fromLTRB(24, 32, 24, 24),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: AppColors.greenLight,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.check_rounded,
                  color: AppColors.green, size: 36),
            ),
            const SizedBox(height: 20),
            Text(
              'Commande envoyée !',
              style: GoogleFonts.poppins(
                  fontSize: 17, fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            Text(
              'Votre commande a bien été transmise à $_nomPrestataire.'
              ' Vous pouvez suivre son avancement dans l\'onglet Commandes.',
              style: GoogleFonts.poppins(
                  fontSize: 13, color: AppColors.textSecond),
              textAlign: TextAlign.center,
            ),
          ],
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx); // ferme dialog
                // Dépile tous les écrans jusqu'au root (home)
                Navigator.popUntil(context, (route) => route.isFirst);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.green,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.symmetric(vertical: 14),
                elevation: 0,
              ),
              child: Text(
                'Voir mes commandes',
                style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _snack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg, style: GoogleFonts.poppins(fontSize: 13)),
      backgroundColor: isError ? AppColors.red : AppColors.green,
      behavior: SnackBarBehavior.floating,
      shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      margin: const EdgeInsets.all(16),
    ));
  }


    @override
  void initState() {
    super.initState();
    // Auto-sélectionner si un seul mode disponible
    final modes = _modesDepot;
    if (modes.length == 1) {
      _selectedMode = modes.first;
    }
  }

  // ── Build ────────────────────────────────────────────────

  @override
  void dispose() {
    _adresseController.dispose();
    _articles.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: _buildAppBar(),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Récap prestataire ──────────────────────
              _buildPrestataireHeader(),
              const SizedBox(height: 24),

              // ── Prestations ───────────────────────────
              _buildSectionTitle('PRESTATIONS',
                  Icons.dry_cleaning_outlined),
              const SizedBox(height: 10),
              _buildPrestationsCard(),
              const SizedBox(height: 24),

              // ── Mode dépôt (masqué si prestataire n'a pas configuré) ──
              if (_modesDepot.isNotEmpty) ...[
                _buildSectionTitle('MODE DE DÉPÔT / COLLECTE',
                    Icons.local_shipping_outlined),
                const SizedBox(height: 10),
                _buildModesDepotCard(),
                const SizedBox(height: 8),
              ],

              // ── Adresse + carte (conditionnel) ─────────
              // (pas d'AnimatedCrossFade : il construit aussi le côté caché,
              //  donc la carte chargerait ses tuiles même en dépôt à l'atelier)
              AnimatedSize(
                duration: const Duration(milliseconds: 250),
                alignment: Alignment.topCenter,
                child: _needsAdresse
                    ? Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: _buildAdresseField(),
                      )
                    : const SizedBox(width: double.infinity),
              ),

              const SizedBox(height: 24),

              // ── Contenu de la commande (facultatif) ────
              ContenuDeclareEditor(onChanged: (liste) => _articles.value = liste),

              const SizedBox(height: 24),

              // ── Récapitulatif total ───────────────────
              _buildRecap(),
            ],
          ),
        ),
      ),

      // ── Bouton commander ──────────────────────────────
      bottomNavigationBar: _buildBottomBar(),
    );
  }

  // ── Widgets ──────────────────────────────────────────────

  AppBar _buildAppBar() => AppBar(
        backgroundColor: AppColors.primary,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new,
              color: Colors.white, size: 18),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Nouvelle commande',
                style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700)),
            Text(_nomPrestataire,
                style: GoogleFonts.poppins(
                    color: Colors.white70, fontSize: 12)),
          ],
        ),
        elevation: 0,
      );

  Widget _buildPrestataireHeader() {
    final note =
        (_p['moyenneNotes'] ?? _p['note'] ?? 0) as num;
    final nbAvis =
        (_p['nombreAvis'] ?? _p['nbAvis'] ?? 0) as num;
    final zone = _str('zone').isNotEmpty
        ? _str('zone')
        : _str('quartier');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border, width: 0.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          )
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: AppColors.primaryLight,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Center(
              child: Text(_icone,
                  style: const TextStyle(fontSize: 24)),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _nomPrestataire,
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                if (zone.isNotEmpty)
                  Text(
                    zone,
                    style: GoogleFonts.poppins(
                        fontSize: 12, color: AppColors.textSecond),
                  ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Icon(Icons.star_rounded,
                        color: Color(0xFFFFB800), size: 15),
                    const SizedBox(width: 3),
                    Text(
                      note > 0
                          ? '${note.toStringAsFixed(1)} ($nbAvis avis)'
                          : 'Pas encore noté',
                      style: GoogleFonts.poppins(
                          fontSize: 12, color: AppColors.textSecond),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(
                horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: AppColors.greenLight,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              'Disponible',
              style: GoogleFonts.poppins(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.green),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String text, IconData icon) => Row(
        children: [
          Icon(icon, color: AppColors.primary, size: 16),
          const SizedBox(width: 6),
          Text(
            text,
            style: GoogleFonts.poppins(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
              letterSpacing: 1.1,
            ),
          ),
        ],
      );

  Widget _buildPrestationsCard() {
    final prestations = _prestations;
    if (prestations.isEmpty) {
      return _emptyCard(
          'Aucune prestation configurée pour ce prestataire.');
    }

    return Container(
      decoration: _cardDecoration(),
      child: Column(
        children: [
          for (int i = 0; i < prestations.length; i++) ...[
            if (i > 0) _divider(),
            _buildPrestationRow(prestations[i], i),
          ],
        ],
      ),
    );
  }

  Widget _buildPrestationRow(Map<String, dynamic> p, int idx) {
    final id =
        p['id'] as int? ?? p['typePrestationId'] as int? ?? idx;
    final nom = p['nom']?.toString() ??
        p['label']?.toString() ??
        p['typePrestation']?.toString() ??
        '—';
    final unite = p['unite']?.toString() ?? 'pièce';
    final prix = _prixUnitaire(p);
    final qte = _qte(id);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          // Nom + prix
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  nom,
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  prix > 0
                      ? '${_formatPrix(prix)} FCFA / $unite'
                      : 'Sur devis',
                  style: GoogleFonts.poppins(
                      fontSize: 12, color: AppColors.primary),
                ),
              ],
            ),
          ),

          // Compteur
          _buildQteSelector(id, qte),
        ],
      ),
    );
  }

  Widget _buildQteSelector(int id, int qte) {
    return Container(
      decoration: BoxDecoration(
        color: qte > 0 ? AppColors.primaryLight : AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: qte > 0 ? AppColors.primary : AppColors.border,
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Bouton –
          GestureDetector(
            onTap: qte > 0 ? () => _decr(id) : null,
            child: Container(
              width: 36,
              height: 36,
              child: Icon(
                Icons.remove_rounded,
                size: 18,
                color: qte > 0 ? AppColors.primary : AppColors.border,
              ),
            ),
          ),

          // Quantité
          SizedBox(
            width: 32,
            child: Center(
              child: Text(
                '$qte',
                style: GoogleFonts.poppins(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: qte > 0 ? AppColors.primary : AppColors.textMuted,
                ),
              ),
            ),
          ),

          // Bouton +
          GestureDetector(
            onTap: () => _incr(id),
            child: Container(
              width: 36,
              height: 36,
              child: const Icon(
                Icons.add_rounded,
                size: 18,
                color: AppColors.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModesDepotCard() {
    final modes = _modesDepot;
    if (modes.isEmpty) {
      return _emptyCard('Aucun mode de dépôt configuré.');
    }

    return Container(
      decoration: _cardDecoration(),
      child: Column(
        children: [
          for (int i = 0; i < modes.length; i++) ...[
            if (i > 0) _divider(),
            _buildModeDepotRow(modes[i]),
          ],
        ],
      ),
    );
  }

  Widget _buildModeDepotRow(String mode) {
    final selected = _selectedMode == mode;
    return InkWell(
      onTap: () => setState(() => _selectedMode = mode),
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            // Icône mode
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: selected
                    ? AppColors.greenLight
                    : AppColors.background,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: selected ? AppColors.green : AppColors.border,
                  width: selected ? 1.2 : 0.5,
                ),
              ),
              child: Icon(
                _iconeModeDepot(mode),
                size: 20,
                color: selected ? AppColors.green : AppColors.textSecond,
              ),
            ),
            const SizedBox(width: 14),

            // Label
            Expanded(
              child: Text(
                _libelleModeDepot(mode),
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected
                      ? AppColors.textPrimary
                      : AppColors.textSecond,
                ),
              ),
            ),

            // Radio indicator
            Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked,
              color: selected ? AppColors.green : AppColors.border,
              size: 22,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAdresseField() {
    return AdresseCollecteCarte(
      controleur: _adresseController,
      positionInitiale: _positionCollecte,
      centreInitial: _positionPrestataire,
      onPositionChange: (p) => setState(() => _positionCollecte = p),
    );
  }

  Widget _buildRecap() {
    if (!_hasLignes) return const SizedBox.shrink();

    final lignes = <Map<String, dynamic>>[];
    // Quantités + unités : sert à comparer le contenu déclaré aux pièces comptées
    final quantites = <QuantiteLigne>[];
    // Prestation à la pièce choisie (c'est elle qu'on ajuste si elle est la seule)
    int? idPiece;
    final recapList = _prestations;
    for (int i = 0; i < recapList.length; i++) {
      final p = recapList[i];
      final id = p['id'] as int? ?? p['typePrestationId'] as int? ?? i;
      final qte = _qte(id);
      if (qte > 0) {
        final unite = p['unite']?.toString() ?? 'pièce';
        lignes.add({
          'nom': p['nom']?.toString() ?? p['label']?.toString() ?? '—',
          'unite': unite,
          'qte': qte,
          'prix': _prixUnitaire(p),
        });
        quantites.add(QuantiteLigne(unite, qte));
        if (ControleContenu.estUnitePiece(unite)) idPiece = id;
      }
    }

    return Container(
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: AppColors.primary.withOpacity(0.2), width: 1),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.receipt_long_outlined,
                  color: AppColors.primary, size: 16),
              const SizedBox(width: 6),
              Text(
                'RÉCAPITULATIF',
                style: GoogleFonts.poppins(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                  letterSpacing: 1.1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Lignes
          for (final l in lignes) ...[
            Row(
              children: [
                Text('${l['qte']}×',
                    style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(l['nom'],
                      style: GoogleFonts.poppins(
                          fontSize: 13,
                          color: AppColors.textPrimary)),
                ),
                Text(
                  l['prix'] > 0
                      ? '${_formatPrix((l['prix'] as int) * (l['qte'] as int))} FCFA'
                      : 'Sur devis',
                  style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary),
                ),
              ],
            ),
            const SizedBox(height: 6),
          ],

          // Contenu déclaré (se met à jour pendant la saisie)
          ValueListenableBuilder<List<ArticleDeclare>>(
            valueListenable: _articles,
            builder: (context, articles, _) =>
                _buildRecapContenu(articles, quantites, idPiece),
          ),

          if (_total > 0) ...[
            const Divider(color: AppColors.primary, thickness: 0.3),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Total estimé',
                    style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary)),
                Text(
                  '${_formatPrix(_total)} FCFA',
                  style: GoogleFonts.poppins(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
          ],

          if (_selectedMode != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(_iconeModeDepot(_selectedMode!),
                    size: 14, color: AppColors.green),
                const SizedBox(width: 6),
                Text(
                  _libelleModeDepot(_selectedMode!),
                  style: GoogleFonts.poppins(
                      fontSize: 12, color: AppColors.green),
                ),
              ],
            ),
          ],

          // Adresse de collecte (se met à jour pendant la saisie)
          if (_needsAdresse)
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _adresseController,
              builder: (context, valeur, _) =>
                  _buildRecapAdresse(valeur.text),
            ),
        ],
      ),
    );
  }

  /// Contenu déclaré dans le récapitulatif + écart avec les pièces comptées
  Widget _buildRecapContenu(
    List<ArticleDeclare> articles,
    List<QuantiteLigne> quantites,
    int? idPiece,
  ) {
    if (articles.isEmpty) return const SizedBox.shrink();

    final r = ControleContenu.evaluer(articles, quantites);
    final pieceId = idPiece;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(color: AppColors.primary, thickness: 0.3),
        const SizedBox(height: 6),
        ContenuRecapBloc(articles: articles, accent: AppColors.primary),
        if (r != null && !r.coherent) ...[
          const SizedBox(height: 10),
          AvisRapprochement(
            rapprochement: r,
            onAjuster: pieceId == null
                ? null
                : () => _compterPieces(pieceId, r.declares),
          ),
        ],
        const SizedBox(height: 8),
        Text(
          'Le prestataire vérifie ce contenu et confirme le montant définitif.',
          style: GoogleFonts.poppins(
              fontSize: 11, color: AppColors.textSecond, height: 1.4),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  /// « Compter 9 pièces » : aligne la quantité de la prestation à la pièce sur le contenu
  void _compterPieces(int id, int quantite) {
    if (quantite < 1) return;
    setState(() => _quantites[id] = quantite);
  }

  /// Adresse de collecte rappelée en bas du récapitulatif
  Widget _buildRecapAdresse(String texte) {
    final adresse = texte.trim();
    if (adresse.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.place_outlined, size: 14, color: AppColors.green),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              _positionCollecte != null
                  ? '$adresse · repère placé sur la carte'
                  : adresse,
              style:
                  GoogleFonts.poppins(fontSize: 12, color: AppColors.green),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    return Container(
      padding: EdgeInsets.fromLTRB(
          16, 12, 16, MediaQuery.of(context).padding.bottom + 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border:
            Border(top: BorderSide(color: AppColors.border, width: 0.5)),
      ),
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          onPressed: _isSubmitting ? null : _soumettre,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.green,
            foregroundColor: Colors.white,
            disabledBackgroundColor: AppColors.border,
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16)),
            elevation: 0,
          ),
          child: _isSubmitting
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.5, color: Colors.white),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.send_rounded, size: 18),
                    const SizedBox(width: 10),
                    Text(
                      _total > 0
                          ? 'Commander · ${_formatPrix(_total)} FCFA'
                          : 'Commander',
                      style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  // ── Helpers visuels ──────────────────────────────────────

  BoxDecoration _cardDecoration() => BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border, width: 0.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      );

  Widget _divider() => const Divider(
        height: 1,
        thickness: 0.5,
        indent: 16,
        endIndent: 16,
        color: AppColors.border,
      );

  Widget _emptyCard(String msg) => Container(
        decoration: _cardDecoration(),
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            const Icon(Icons.info_outline,
                color: AppColors.textMuted, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                msg,
                style: GoogleFonts.poppins(
                    fontSize: 13, color: AppColors.textSecond),
              ),
            ),
          ],
        ),
      );

  String _formatPrix(int prix) {
    if (prix >= 1000) {
      final parts = prix.toString();
      final buffer = StringBuffer();
      final rem = parts.length % 3;
      for (int i = 0; i < parts.length; i++) {
        if (i > 0 && (i - rem) % 3 == 0) buffer.write(' ');
        buffer.write(parts[i]);
      }
      return buffer.toString();
    }
    return prix.toString();
  }
}









// // lib/features/commande/nouvelle_commande_screen.dart
// //
// // Formulaire de création d'une commande client
// // - Reçoit le prestataire depuis FichePrestataireScreen
// // - Sélecteurs quantité +/- par typePrestation
// // - Sélection mode dépôt (COLLECTE_DOMICILE, DEPOT_MAGASIN, etc.)
// // - Champ adresse conditionnel (si collecte domicile)
// // - Récapitulatif total en temps réel
// // - POST /api/commande/client/{clientId} avec JWT
// // ─────────────────────────────────────────────────────────────

// import 'dart:convert';
// import 'package:flutter/material.dart';
// import 'package:google_fonts/google_fonts.dart';
// import 'package:http/http.dart' as http;

// import '../../core/constants/app_colors.dart';
// import '../../core/constants/api_constants.dart';
// import '../../core/services/auth_storage.dart';
// import '../../core/widgets/contenu_declare.dart';

// class NouvelleCommandeScreen extends StatefulWidget {
//   final Map<String, dynamic> prestataire;

//   const NouvelleCommandeScreen({super.key, required this.prestataire});

//   @override
//   State<NouvelleCommandeScreen> createState() =>
//       _NouvelleCommandeScreenState();
// }

// class _NouvelleCommandeScreenState extends State<NouvelleCommandeScreen> {
//   // ── State ────────────────────────────────────────────────
//   final Map<int, int> _quantites = {}; // typePrestationId → quantité
//   String? _selectedMode;
//   final _adresseController = TextEditingController();
//   bool _isSubmitting = false;
//   final _formKey = GlobalKey<FormState>();

//   List<ArticleDeclare> _contenu = [];

//   // ── Accesseurs ───────────────────────────────────────────
//   Map<String, dynamic> get _p => widget.prestataire;

//   String _str(String key) => _p[key]?.toString() ?? '';

//   String get _nomPrestataire =>
//       _str('nomCommercial').isNotEmpty ? _str('nomCommercial') : 'Prestataire';

//   String get _icone {
//     final i = _p['icone'] ?? _p['emoji'];
//     if (i != null && i.toString().isNotEmpty) return i.toString();
//     const map = {
//       'pressing': '',
//       'reparation': '🔧',
//       'coiffure': '',
//       'soins': '',
//     };
//     return map[_str('typeService').toLowerCase()] ?? '🏪';
//   }

//   /// Liste des types de prestation depuis le map prestataire
//   List<Map<String, dynamic>> get _prestations {
//     try {
//       final raw = _p['typesPrestation'] ?? _p['prestationsAjoutees'];
//       List items = [];
//       if (raw is List) {
//         items = raw;
//       } else if (raw is String && raw.isNotEmpty) {
//         items = jsonDecode(raw) as List;
//       }
//       return items
//           .whereType<Map>()
//           .map((e) => e.cast<String, dynamic>())
//           .toList();
//     } catch (_) {
//       return [];
//     }
//   }

//   /// Modes de dépôt effectifs
//   List<String> get _modesDepot {
//     try {
//       final m = _p['modesDepotEffectifs'];
//       if (m is List) return m.map((e) => e.toString()).toList();
//       if (m is String && m.isNotEmpty) {
//         return (jsonDecode(m) as List).map((e) => e.toString()).toList();
//       }
//     } catch (_) {}
//     return []; // null côté backend → section masquée
//   }
//   // List<String> get _modesDepot {
//   //   try {
//   //     final m = _p['modesDepotEffectifs'];
//   //     if (m is List) return m.map((e) => e.toString()).toList();
//   //     if (m is String && m.isNotEmpty) {
//   //       return (jsonDecode(m) as List).map((e) => e.toString()).toList();
//   //     }
//   //   } catch (_) {}
//   //   final avecAgent = _p['avecAgent'] as bool? ?? false;
//   //   return ['DEPOT_MAGASIN', if (avecAgent) 'COLLECTE_DOMICILE'];
//   // }

//   /// Prix unitaire d'une prestation (gère prix ou prixUnitaire)
//   int _prixUnitaire(Map<String, dynamic> p) {
//     final v = p['prixUnitaire'] ?? p['prix'] ?? p['price'] ?? 0;
//     return (v as num).toInt();
//   }

//   /// Quantité courante pour un id
//   int _qte(int id) => _quantites[id] ?? 0;

//   /// Libellé lisible d'un mode dépôt (clé API → texte FR)
//   String _libelleModeDepot(String mode) {
//     const labels = {
//       'COLLECTE_DOMICILE': 'Collecte à domicile',
//       'DEPOT_MAGASIN': 'Dépôt en magasin / atelier',
//       'LIVRAISON_DOMICILE': 'Livraison à domicile',
//       'DEPOT_POINT_RELAIS': 'Point relais',
//     };
//     if (labels.containsKey(mode)) return labels[mode]!;
//     // Modes déjà lisibles (ex: 'Dépôt atelier')
//     return mode.replaceAll('_', ' ').toLowerCase().split(' ').map((w) {
//       if (w.isEmpty) return w;
//       return w[0].toUpperCase() + w.substring(1);
//     }).join(' ');
//   }

//   /// Icône pour un mode dépôt
//   IconData _iconeModeDepot(String mode) {
//     if (mode.contains('COLLECTE') || mode.toLowerCase().contains('domicile')) {
//       return Icons.home_outlined;
//     }
//     if (mode.contains('MAGASIN') || mode.toLowerCase().contains('atelier')) {
//       return Icons.storefront_outlined;
//     }
//     if (mode.contains('LIVRAISON')) return Icons.local_shipping_outlined;
//     if (mode.contains('RELAIS')) return Icons.location_on_outlined;
//     return Icons.swap_horiz_outlined;
//   }

//   /// Vrai si le mode sélectionné requiert une adresse
//   bool get _needsAdresse {
//     if (_selectedMode == null) return false;
//     final m = _selectedMode!.toUpperCase();
//     return m.contains('COLLECTE') || m.contains('DOMICILE');
//   }

//   /// Total calculé
//  int get _total {
//     int t = 0;
//     final list = _prestations;
//     for (int i = 0; i < list.length; i++) {
//       final p = list[i];
//       final id = p['id'] as int? ?? p['typePrestationId'] as int? ?? i;
//       final qte = _qte(id);
//       if (qte > 0) t += _prixUnitaire(p) * qte;
//     }
//     return t;
//   }

//   /// Au moins une prestation sélectionnée
//   bool get _hasLignes =>
//       _quantites.values.any((q) => q > 0);

//   // ── Actions ──────────────────────────────────────────────

//   void _incr(int id) => setState(() => _quantites[id] = (_qte(id)) + 1);

//   void _decr(int id) {
//     final v = _qte(id);
//     if (v <= 0) return;
//     setState(() {
//       if (v == 1) {
//         _quantites.remove(id);
//       } else {
//         _quantites[id] = v - 1;
//       }
//     });
//   }

//   Future<void> _soumettre() async {
//     if (!_hasLignes) {
//       _snack('Sélectionnez au moins une prestation.', isError: true);
//       return;
//     }
//         // Si pas de modes configurés → dépôt atelier silencieux
//     if (_selectedMode == null) {
//       if (_modesDepot.isEmpty) {
//         _selectedMode = 'DEPOT_MAGASIN';
//       } else {
//         _snack('Choisissez un mode de dépôt / collecte.', isError: true);
//         return;
//       }
//     }
//     if (_needsAdresse &&
//         _adresseController.text.trim().isEmpty) {
//       _snack('Saisissez votre adresse pour la collecte.', isError: true);
//       return;
//     }

//     setState(() => _isSubmitting = true);

//     try {
//       final token = await AuthStorage.getToken();
//       final userId = await AuthStorage.getUserId();

//       final prestataireId =
//           _p['id'] as int? ?? _p['prestataireId'] as int? ?? 0;

//       // Construction des lignes commande
//        final lignes = <Map<String, dynamic>>[];
//       final prestList = _prestations;
//       for (int i = 0; i < prestList.length; i++) {
//         final p = prestList[i];
//         final id = p['id'] as int? ?? p['typePrestationId'] as int? ?? i;
//         final qte = _qte(id);
//         if (qte <= 0) continue;
//         lignes.add({
//           'typePrestationId': id,
//           'typePrestation': p['nom']?.toString() ??
//               p['label']?.toString() ??
//               p['typePrestation']?.toString() ??
//               '',
//           'quantite': qte,
//           'prixUnitaire': _prixUnitaire(p),
//         });
//       }

//       final body = <String, dynamic>{
//         'prestataireId': prestataireId,
//         'lignes': lignes,
//         'modeDepot': _selectedMode,
//       };
//       if (_needsAdresse && _adresseController.text.trim().isNotEmpty) {
//         body['adresseCollecte'] = _adresseController.text.trim();
//       }

//       // new pour la liste d elements dune commande
//       final contenuTxt = ContenuDeclare.format(_contenu);
//       if (contenuTxt.isNotEmpty) body['descriptionColis'] = contenuTxt;

//       final uri = Uri.parse(
//           '${ApiConstants.commandes}/client/$userId');
//       final res = await http.post(
//         uri,
//         headers: {
//           'Content-Type': 'application/json',
//           'Authorization': 'Bearer $token',
//         },
//         body: jsonEncode(body),
//       );

//       if (!mounted) return;
//       setState(() => _isSubmitting = false);

//       if (res.statusCode == 200 || res.statusCode == 201) {
//         await _showSuccessDialog();
//       } else {
//         final msg = _parseError(res.body);
//         _snack(msg, isError: true);
//       }
//     } catch (e) {
//       if (!mounted) return;
//       setState(() => _isSubmitting = false);
//       _snack('Erreur réseau : $e', isError: true);
//     }
//   }

//   String _parseError(String body) {
//     try {
//       final data = jsonDecode(body);
//       if (data is Map) {
//         return data['message']?.toString() ??
//             data['error']?.toString() ??
//             'Erreur lors de la commande.';
//       }
//     } catch (_) {}
//     return 'Erreur lors de la commande.';
//   }

//   Future<void> _showSuccessDialog() async {
//     await showDialog(
//       context: context,
//       barrierDismissible: false,
//       builder: (ctx) => AlertDialog(
//         shape:
//             RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
//         contentPadding:
//             const EdgeInsets.fromLTRB(24, 32, 24, 24),
//         content: Column(
//           mainAxisSize: MainAxisSize.min,
//           children: [
//             Container(
//               width: 64,
//               height: 64,
//               decoration: BoxDecoration(
//                 color: AppColors.greenLight,
//                 shape: BoxShape.circle,
//               ),
//               child: const Icon(Icons.check_rounded,
//                   color: AppColors.green, size: 36),
//             ),
//             const SizedBox(height: 20),
//             Text(
//               'Commande envoyée !',
//               style: GoogleFonts.poppins(
//                   fontSize: 17, fontWeight: FontWeight.w700),
//               textAlign: TextAlign.center,
//             ),
//             const SizedBox(height: 10),
//             Text(
//               'Votre commande a bien été transmise à $_nomPrestataire.'
//               ' Vous pouvez suivre son avancement dans l\'onglet Commandes.',
//               style: GoogleFonts.poppins(
//                   fontSize: 13, color: AppColors.textSecond),
//               textAlign: TextAlign.center,
//             ),
//           ],
//         ),
//         actions: [
//           SizedBox(
//             width: double.infinity,
//             child: ElevatedButton(
//               onPressed: () {
//                 Navigator.pop(ctx); // ferme dialog
//                 // Dépile tous les écrans jusqu'au root (home)
//                 Navigator.popUntil(context, (route) => route.isFirst);
//               },
//               style: ElevatedButton.styleFrom(
//                 backgroundColor: AppColors.green,
//                 foregroundColor: Colors.white,
//                 shape: RoundedRectangleBorder(
//                     borderRadius: BorderRadius.circular(12)),
//                 padding: const EdgeInsets.symmetric(vertical: 14),
//                 elevation: 0,
//               ),
//               child: Text(
//                 'Voir mes commandes',
//                 style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
//               ),
//             ),
//           ),
//         ],
//       ),
//     );
//   }

//   void _snack(String msg, {bool isError = false}) {
//     if (!mounted) return;
//     ScaffoldMessenger.of(context).showSnackBar(SnackBar(
//       content: Text(msg, style: GoogleFonts.poppins(fontSize: 13)),
//       backgroundColor: isError ? AppColors.red : AppColors.green,
//       behavior: SnackBarBehavior.floating,
//       shape:
//           RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
//       margin: const EdgeInsets.all(16),
//     ));
//   }


//     @override
//   void initState() {
//     super.initState();
//     // Auto-sélectionner si un seul mode disponible
//     final modes = _modesDepot;
//     if (modes.length == 1) {
//       _selectedMode = modes.first;
//     }
//   }

//   // ── Build ────────────────────────────────────────────────

//   @override
//   void dispose() {
//     _adresseController.dispose();
//     super.dispose();
//   }

//   @override
//   Widget build(BuildContext context) {
//     return Scaffold(
//       backgroundColor: AppColors.background,
//       appBar: _buildAppBar(),
//       body: Form(
//         key: _formKey,
//         child: SingleChildScrollView(
//           padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
//           child: Column(
//             crossAxisAlignment: CrossAxisAlignment.start,
//             children: [
//               // ── Récap prestataire ──────────────────────
//               _buildPrestataireHeader(),
//               const SizedBox(height: 24),

//               // ── Prestations ───────────────────────────
//               _buildSectionTitle('PRESTATIONS',
//                   Icons.dry_cleaning_outlined),
//               const SizedBox(height: 10),
//               _buildPrestationsCard(),
//               const SizedBox(height: 24),

//               // ── Mode dépôt (masqué si prestataire n'a pas configuré) ──
//               if (_modesDepot.isNotEmpty) ...[
//                 _buildSectionTitle('MODE DE DÉPÔT / COLLECTE',
//                     Icons.local_shipping_outlined),
//                 const SizedBox(height: 10),
//                 _buildModesDepotCard(),
//                 const SizedBox(height: 8),
//               ],

//               // ── Adresse (conditionnel) ─────────────────
//               AnimatedCrossFade(
//                 duration: const Duration(milliseconds: 250),
//                 crossFadeState: _needsAdresse
//                     ? CrossFadeState.showFirst
//                     : CrossFadeState.showSecond,
//                 firstChild: Padding(
//                   padding: const EdgeInsets.only(top: 16),
//                   child: _buildAdresseField(),
//                 ),
//                 secondChild: const SizedBox.shrink(),
//               ),

//               //const SizedBox(height: 24),

//               //New pour la liste d elements d une commande 
//               ContenuDeclareEditor(onChanged: (l) => _contenu = l),
//               const SizedBox(height: 24),

//               // ── Récapitulatif total ───────────────────
//               _buildRecap(),
//             ],
//           ),
//         ),
//       ),

//       // ── Bouton commander ──────────────────────────────
//       bottomNavigationBar: _buildBottomBar(),
//     );
//   }

//   // ── Widgets ──────────────────────────────────────────────

//   AppBar _buildAppBar() => AppBar(
//         backgroundColor: AppColors.primary,
//         leading: IconButton(
//           icon: const Icon(Icons.arrow_back_ios_new,
//               color: Colors.white, size: 18),
//           onPressed: () => Navigator.pop(context),
//         ),
//         title: Column(
//           crossAxisAlignment: CrossAxisAlignment.start,
//           children: [
//             Text('Nouvelle commande',
//                 style: GoogleFonts.poppins(
//                     color: Colors.white,
//                     fontSize: 15,
//                     fontWeight: FontWeight.w700)),
//             Text(_nomPrestataire,
//                 style: GoogleFonts.poppins(
//                     color: Colors.white70, fontSize: 12)),
//           ],
//         ),
//         elevation: 0,
//       );

//   Widget _buildPrestataireHeader() {
//     final note =
//         (_p['moyenneNotes'] ?? _p['note'] ?? 0) as num;
//     final nbAvis =
//         (_p['nombreAvis'] ?? _p['nbAvis'] ?? 0) as num;
//     final zone = _str('zone').isNotEmpty
//         ? _str('zone')
//         : _str('quartier');

//     return Container(
//       padding: const EdgeInsets.all(16),
//       decoration: BoxDecoration(
//         color: Colors.white,
//         borderRadius: BorderRadius.circular(16),
//         border: Border.all(color: AppColors.border, width: 0.5),
//         boxShadow: [
//           BoxShadow(
//             color: Colors.black.withOpacity(0.04),
//             blurRadius: 8,
//             offset: const Offset(0, 2),
//           )
//         ],
//       ),
//       child: Row(
//         children: [
//           Container(
//             width: 50,
//             height: 50,
//             decoration: BoxDecoration(
//               color: AppColors.primaryLight,
//               borderRadius: BorderRadius.circular(14),
//             ),
//             child: Center(
//               child: Text(_icone,
//                   style: const TextStyle(fontSize: 24)),
//             ),
//           ),
//           const SizedBox(width: 14),
//           Expanded(
//             child: Column(
//               crossAxisAlignment: CrossAxisAlignment.start,
//               children: [
//                 Text(
//                   _nomPrestataire,
//                   style: GoogleFonts.poppins(
//                     fontSize: 14,
//                     fontWeight: FontWeight.w700,
//                     color: AppColors.textPrimary,
//                   ),
//                 ),
//                 const SizedBox(height: 2),
//                 if (zone.isNotEmpty)
//                   Text(
//                     zone,
//                     style: GoogleFonts.poppins(
//                         fontSize: 12, color: AppColors.textSecond),
//                   ),
//                 const SizedBox(height: 4),
//                 Row(
//                   children: [
//                     const Icon(Icons.star_rounded,
//                         color: Color(0xFFFFB800), size: 15),
//                     const SizedBox(width: 3),
//                     Text(
//                       note > 0
//                           ? '${note.toStringAsFixed(1)} ($nbAvis avis)'
//                           : 'Pas encore noté',
//                       style: GoogleFonts.poppins(
//                           fontSize: 12, color: AppColors.textSecond),
//                     ),
//                   ],
//                 ),
//               ],
//             ),
//           ),
//           Container(
//             padding: const EdgeInsets.symmetric(
//                 horizontal: 10, vertical: 5),
//             decoration: BoxDecoration(
//               color: AppColors.greenLight,
//               borderRadius: BorderRadius.circular(20),
//             ),
//             child: Text(
//               'Disponible',
//               style: GoogleFonts.poppins(
//                   fontSize: 11,
//                   fontWeight: FontWeight.w600,
//                   color: AppColors.green),
//             ),
//           ),
//         ],
//       ),
//     );
//   }

//   Widget _buildSectionTitle(String text, IconData icon) => Row(
//         children: [
//           Icon(icon, color: AppColors.primary, size: 16),
//           const SizedBox(width: 6),
//           Text(
//             text,
//             style: GoogleFonts.poppins(
//               fontSize: 11,
//               fontWeight: FontWeight.w700,
//               color: AppColors.primary,
//               letterSpacing: 1.1,
//             ),
//           ),
//         ],
//       );

//   Widget _buildPrestationsCard() {
//     final prestations = _prestations;
//     if (prestations.isEmpty) {
//       return _emptyCard(
//           'Aucune prestation configurée pour ce prestataire.');
//     }

//     return Container(
//       decoration: _cardDecoration(),
//       child: Column(
//         children: [
//           for (int i = 0; i < prestations.length; i++) ...[
//             if (i > 0) _divider(),
//             _buildPrestationRow(prestations[i], i),
//           ],
//         ],
//       ),
//     );
//   }

//   Widget _buildPrestationRow(Map<String, dynamic> p, int idx) {
//     final id =
//         p['id'] as int? ?? p['typePrestationId'] as int? ?? idx;
//     final nom = p['nom']?.toString() ??
//         p['label']?.toString() ??
//         p['typePrestation']?.toString() ??
//         '—';
//     final unite = p['unite']?.toString() ?? 'pièce';
//     final prix = _prixUnitaire(p);
//     final qte = _qte(id);

//     return Padding(
//       padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
//       child: Row(
//         children: [
//           // Nom + prix
//           Expanded(
//             child: Column(
//               crossAxisAlignment: CrossAxisAlignment.start,
//               children: [
//                 Text(
//                   nom,
//                   style: GoogleFonts.poppins(
//                     fontSize: 14,
//                     fontWeight: FontWeight.w500,
//                     color: AppColors.textPrimary,
//                   ),
//                 ),
//                 const SizedBox(height: 2),
//                 Text(
//                   prix > 0
//                       ? '${_formatPrix(prix)} FCFA / $unite'
//                       : 'Sur devis',
//                   style: GoogleFonts.poppins(
//                       fontSize: 12, color: AppColors.primary),
//                 ),
//               ],
//             ),
//           ),

//           // Compteur
//           _buildQteSelector(id, qte),
//         ],
//       ),
//     );
//   }

//   Widget _buildQteSelector(int id, int qte) {
//     return Container(
//       decoration: BoxDecoration(
//         color: qte > 0 ? AppColors.primaryLight : AppColors.background,
//         borderRadius: BorderRadius.circular(12),
//         border: Border.all(
//           color: qte > 0 ? AppColors.primary : AppColors.border,
//           width: 1,
//         ),
//       ),
//       child: Row(
//         mainAxisSize: MainAxisSize.min,
//         children: [
//           // Bouton –
//           GestureDetector(
//             onTap: qte > 0 ? () => _decr(id) : null,
//             child: Container(
//               width: 36,
//               height: 36,
//               child: Icon(
//                 Icons.remove_rounded,
//                 size: 18,
//                 color: qte > 0 ? AppColors.primary : AppColors.border,
//               ),
//             ),
//           ),

//           // Quantité
//           SizedBox(
//             width: 32,
//             child: Center(
//               child: Text(
//                 '$qte',
//                 style: GoogleFonts.poppins(
//                   fontSize: 15,
//                   fontWeight: FontWeight.w700,
//                   color: qte > 0 ? AppColors.primary : AppColors.textMuted,
//                 ),
//               ),
//             ),
//           ),

//           // Bouton +
//           GestureDetector(
//             onTap: () => _incr(id),
//             child: Container(
//               width: 36,
//               height: 36,
//               child: const Icon(
//                 Icons.add_rounded,
//                 size: 18,
//                 color: AppColors.primary,
//               ),
//             ),
//           ),
//         ],
//       ),
//     );
//   }

//   Widget _buildModesDepotCard() {
//     final modes = _modesDepot;
//     if (modes.isEmpty) {
//       return _emptyCard('Aucun mode de dépôt configuré.');
//     }

//     return Container(
//       decoration: _cardDecoration(),
//       child: Column(
//         children: [
//           for (int i = 0; i < modes.length; i++) ...[
//             if (i > 0) _divider(),
//             _buildModeDepotRow(modes[i]),
//           ],
//         ],
//       ),
//     );
//   }

//   Widget _buildModeDepotRow(String mode) {
//     final selected = _selectedMode == mode;
//     return InkWell(
//       onTap: () => setState(() => _selectedMode = mode),
//       borderRadius: BorderRadius.circular(14),
//       child: Padding(
//         padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
//         child: Row(
//           children: [
//             // Icône mode
//             Container(
//               width: 40,
//               height: 40,
//               decoration: BoxDecoration(
//                 color: selected
//                     ? AppColors.greenLight
//                     : AppColors.background,
//                 borderRadius: BorderRadius.circular(12),
//                 border: Border.all(
//                   color: selected ? AppColors.green : AppColors.border,
//                   width: selected ? 1.2 : 0.5,
//                 ),
//               ),
//               child: Icon(
//                 _iconeModeDepot(mode),
//                 size: 20,
//                 color: selected ? AppColors.green : AppColors.textSecond,
//               ),
//             ),
//             const SizedBox(width: 14),

//             // Label
//             Expanded(
//               child: Text(
//                 _libelleModeDepot(mode),
//                 style: GoogleFonts.poppins(
//                   fontSize: 14,
//                   fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
//                   color: selected
//                       ? AppColors.textPrimary
//                       : AppColors.textSecond,
//                 ),
//               ),
//             ),

//             // Radio indicator
//             Icon(
//               selected
//                   ? Icons.check_circle_rounded
//                   : Icons.radio_button_unchecked,
//               color: selected ? AppColors.green : AppColors.border,
//               size: 22,
//             ),
//           ],
//         ),
//       ),
//     );
//   }

//   Widget _buildAdresseField() {
//     return Container(
//       decoration: _cardDecoration(),
//       padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
//       child: Column(
//         crossAxisAlignment: CrossAxisAlignment.start,
//         children: [
//           Row(
//             children: [
//               const Icon(Icons.location_on_outlined,
//                   color: AppColors.primary, size: 16),
//               const SizedBox(width: 6),
//               Text(
//                 'ADRESSE DE COLLECTE',
//                 style: GoogleFonts.poppins(
//                   fontSize: 11,
//                   fontWeight: FontWeight.w700,
//                   color: AppColors.primary,
//                   letterSpacing: 1.1,
//                 ),
//               ),
//             ],
//           ),
//           const SizedBox(height: 10),
//           TextFormField(
//             controller: _adresseController,
//             maxLines: 3,
//             style: GoogleFonts.poppins(
//                 fontSize: 14, color: AppColors.textPrimary),
//             decoration: InputDecoration(
//               hintText:
//                   'Ex : Villa 23, Almadies, près du rond-point…',
//               hintStyle: GoogleFonts.poppins(
//                   fontSize: 13, color: AppColors.textMuted),
//               filled: true,
//               fillColor: AppColors.background,
//               contentPadding: const EdgeInsets.all(14),
//               border: OutlineInputBorder(
//                 borderRadius: BorderRadius.circular(12),
//                 borderSide:
//                     const BorderSide(color: AppColors.border, width: 0.5),
//               ),
//               enabledBorder: OutlineInputBorder(
//                 borderRadius: BorderRadius.circular(12),
//                 borderSide:
//                     const BorderSide(color: AppColors.border, width: 0.5),
//               ),
//               focusedBorder: OutlineInputBorder(
//                 borderRadius: BorderRadius.circular(12),
//                 borderSide:
//                     const BorderSide(color: AppColors.primary, width: 1.5),
//               ),
//             ),
//           ),
//         ],
//       ),
//     );
//   }

//   Widget _buildRecap() {
//     if (!_hasLignes) return const SizedBox.shrink();

    
//     final lignes = <Map<String, dynamic>>[];
//     final recapList = _prestations;
//     for (int i = 0; i < recapList.length; i++) {
//       final p = recapList[i];
//       final id = p['id'] as int? ?? p['typePrestationId'] as int? ?? i;
//       final qte = _qte(id);
//       if (qte > 0) {
//         lignes.add({
//           'nom': p['nom']?.toString() ?? p['label']?.toString() ?? '—',
//           'unite': p['unite']?.toString() ?? 'pièce',
//           'qte': qte,
//           'prix': _prixUnitaire(p),
//         });
//       }
//     }

//     return Container(
//       decoration: BoxDecoration(
//         color: AppColors.primaryLight,
//         borderRadius: BorderRadius.circular(16),
//         border: Border.all(
//             color: AppColors.primary.withOpacity(0.2), width: 1),
//       ),
//       padding: const EdgeInsets.all(16),
//       child: Column(
//         crossAxisAlignment: CrossAxisAlignment.start,
//         children: [
//           Row(
//             children: [
//               const Icon(Icons.receipt_long_outlined,
//                   color: AppColors.primary, size: 16),
//               const SizedBox(width: 6),
//               Text(
//                 'RÉCAPITULATIF',
//                 style: GoogleFonts.poppins(
//                   fontSize: 11,
//                   fontWeight: FontWeight.w700,
//                   color: AppColors.primary,
//                   letterSpacing: 1.1,
//                 ),
//               ),
//             ],
//           ),
//           const SizedBox(height: 12),

//           // Lignes
//           for (final l in lignes) ...[
//             Row(
//               children: [
//                 Text('${l['qte']}×',
//                     style: GoogleFonts.poppins(
//                         fontSize: 13,
//                         fontWeight: FontWeight.w600,
//                         color: AppColors.primary)),
//                 const SizedBox(width: 6),
//                 Expanded(
//                   child: Text(l['nom'],
//                       style: GoogleFonts.poppins(
//                           fontSize: 13,
//                           color: AppColors.textPrimary)),
//                 ),
//                 Text(
//                   l['prix'] > 0
//                       ? '${_formatPrix((l['prix'] as int) * (l['qte'] as int))} FCFA'
//                       : 'Sur devis',
//                   style: GoogleFonts.poppins(
//                       fontSize: 13,
//                       fontWeight: FontWeight.w600,
//                       color: AppColors.textPrimary),
//                 ),
//               ],
//             ),
//             const SizedBox(height: 6),
//           ],

//           if (_total > 0) ...[
//             const Divider(color: AppColors.primary, thickness: 0.3),
//             const SizedBox(height: 6),
//             Row(
//               mainAxisAlignment: MainAxisAlignment.spaceBetween,
//               children: [
//                 Text('Total estimé',
//                     style: GoogleFonts.poppins(
//                         fontSize: 14,
//                         fontWeight: FontWeight.w700,
//                         color: AppColors.textPrimary)),
//                 Text(
//                   '${_formatPrix(_total)} FCFA',
//                   style: GoogleFonts.poppins(
//                     fontSize: 16,
//                     fontWeight: FontWeight.w800,
//                     color: AppColors.primary,
//                   ),
//                 ),
//               ],
//             ),
//           ],

//           if (_selectedMode != null) ...[
//             const SizedBox(height: 10),
//             Row(
//               children: [
//                 Icon(_iconeModeDepot(_selectedMode!),
//                     size: 14, color: AppColors.green),
//                 const SizedBox(width: 6),
//                 Text(
//                   _libelleModeDepot(_selectedMode!),
//                   style: GoogleFonts.poppins(
//                       fontSize: 12, color: AppColors.green),
//                 ),
//               ],
//             ),
//           ],
//         ],
//       ),
//     );
//   }

//   Widget _buildBottomBar() {
//     return Container(
//       padding: EdgeInsets.fromLTRB(
//           16, 12, 16, MediaQuery.of(context).padding.bottom + 12),
//       decoration: const BoxDecoration(
//         color: Colors.white,
//         border:
//             Border(top: BorderSide(color: AppColors.border, width: 0.5)),
//       ),
//       child: SizedBox(
//         width: double.infinity,
//         child: ElevatedButton(
//           onPressed: _isSubmitting ? null : _soumettre,
//           style: ElevatedButton.styleFrom(
//             backgroundColor: AppColors.green,
//             foregroundColor: Colors.white,
//             disabledBackgroundColor: AppColors.border,
//             padding: const EdgeInsets.symmetric(vertical: 16),
//             shape: RoundedRectangleBorder(
//                 borderRadius: BorderRadius.circular(16)),
//             elevation: 0,
//           ),
//           child: _isSubmitting
//               ? const SizedBox(
//                   width: 22,
//                   height: 22,
//                   child: CircularProgressIndicator(
//                       strokeWidth: 2.5, color: Colors.white),
//                 )
//               : Row(
//                   mainAxisAlignment: MainAxisAlignment.center,
//                   children: [
//                     const Icon(Icons.send_rounded, size: 18),
//                     const SizedBox(width: 10),
//                     Text(
//                       _total > 0
//                           ? 'Commander · ${_formatPrix(_total)} FCFA'
//                           : 'Commander',
//                       style: GoogleFonts.poppins(
//                         fontSize: 15,
//                         fontWeight: FontWeight.w700,
//                       ),
//                     ),
//                   ],
//                 ),
//         ),
//       ),
//     );
//   }

//   // ── Helpers visuels ──────────────────────────────────────

//   BoxDecoration _cardDecoration() => BoxDecoration(
//         color: Colors.white,
//         borderRadius: BorderRadius.circular(16),
//         border: Border.all(color: AppColors.border, width: 0.5),
//         boxShadow: [
//           BoxShadow(
//             color: Colors.black.withOpacity(0.04),
//             blurRadius: 8,
//             offset: const Offset(0, 2),
//           ),
//         ],
//       );

//   Widget _divider() => const Divider(
//         height: 1,
//         thickness: 0.5,
//         indent: 16,
//         endIndent: 16,
//         color: AppColors.border,
//       );

//   Widget _emptyCard(String msg) => Container(
//         decoration: _cardDecoration(),
//         padding: const EdgeInsets.all(20),
//         child: Row(
//           children: [
//             const Icon(Icons.info_outline,
//                 color: AppColors.textMuted, size: 18),
//             const SizedBox(width: 10),
//             Expanded(
//               child: Text(
//                 msg,
//                 style: GoogleFonts.poppins(
//                     fontSize: 13, color: AppColors.textSecond),
//               ),
//             ),
//           ],
//         ),
//       );

//   String _formatPrix(int prix) {
//     if (prix >= 1000) {
//       final parts = prix.toString();
//       final buffer = StringBuffer();
//       final rem = parts.length % 3;
//       for (int i = 0; i < parts.length; i++) {
//         if (i > 0 && (i - rem) % 3 == 0) buffer.write(' ');
//         buffer.write(parts[i]);
//       }
//       return buffer.toString();
//     }
//     return prix.toString();
//   }
// }

















