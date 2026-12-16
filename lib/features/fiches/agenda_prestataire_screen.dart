// ═══════════════════════════════════════════════════════════════════
// Agenda du prestataire : ses rendez-vous confirmés et les demandes des clients
// ═══════════════════════════════════════════════════════════════════
//
// Construit à partir des fiches qui portent une date, une heure et une durée (le service les
// désigne dans sa configuration : « agenda »). Rien ici n'est propre aux soins : tout service qui
// planifie des rendez-vous obtient le même agenda.
//
//   Navigator.push(context, MaterialPageRoute(
//     builder: (_) => AgendaPrestataireScreen(prestataireId: id)));

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/constants/app_colors.dart';
import 'fiche_api.dart';
import 'fiche_modeles.dart';

class AgendaPrestataireScreen extends StatefulWidget {
  final int prestataireId;

  /// Nombre de jours affichés à partir d'aujourd'hui.
  final int jours;

  const AgendaPrestataireScreen({
    super.key,
    required this.prestataireId,
    this.jours = 30,
  });

  @override
  State<AgendaPrestataireScreen> createState() =>
      _AgendaPrestataireScreenEtat();
}

class _AgendaPrestataireScreenEtat extends State<AgendaPrestataireScreen> {
  List<RendezVousAgenda> _rendezVous = const [];
  bool _chargement = true;
  String? _erreur;

  static const List<String> _jours = [
    'lundi',
    'mardi',
    'mercredi',
    'jeudi',
    'vendredi',
    'samedi',
    'dimanche',
  ];
  static const List<String> _mois = [
    'janvier',
    'février',
    'mars',
    'avril',
    'mai',
    'juin',
    'juillet',
    'août',
    'septembre',
    'octobre',
    'novembre',
    'décembre',
  ];

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    setState(() {
      _chargement = true;
      _erreur = null;
    });
    final maintenant = DateTime.now();
    final debut = DateTime(maintenant.year, maintenant.month, maintenant.day);
    try {
      final liste = await FicheApi.agenda(
        widget.prestataireId,
        du: debut,
        au: debut.add(Duration(days: widget.jours)),
      );
      if (!mounted) return;
      setState(() {
        _rendezVous = liste;
        _chargement = false;
      });
    } on FicheApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _erreur = e.message;
        _chargement = false;
      });
    }
  }

  String _titreDuJour(DateTime d) {
    final maintenant = DateTime.now();
    final aujourdhui = DateTime(maintenant.year, maintenant.month, maintenant.day);
    final ecart = DateTime(d.year, d.month, d.day).difference(aujourdhui).inDays;
    final long = '${_jours[d.weekday - 1]} ${d.day} ${_mois[d.month - 1]}';
    if (ecart == 0) return "Aujourd'hui · $long";
    if (ecart == 1) return 'Demain · $long';
    return long[0].toUpperCase() + long.substring(1);
  }

  /// Les rendez-vous regroupés par jour, dans l'ordre (le serveur les trie déjà).
  List<List<RendezVousAgenda>> _parJour() {
    final groupes = <List<RendezVousAgenda>>[];
    DateTime? courant;
    for (final r in _rendezVous) {
      if (courant == null || r.date != courant) {
        groupes.add(<RendezVousAgenda>[]);
        courant = r.date;
      }
      groupes.last.add(r);
    }
    return groupes;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.green,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text('Mon agenda',
            style: GoogleFonts.poppins(
                fontWeight: FontWeight.w600, fontSize: 18)),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _chargement ? null : _charger,
          ),
        ],
      ),
      body: _corps(),
    );
  }

  Widget _corps() {
    if (_chargement && _rendezVous.isEmpty) {
      return const Center(
          child: CircularProgressIndicator(color: AppColors.green));
    }
    if (_erreur != null && _rendezVous.isEmpty) {
      return _message(Icons.cloud_off, _erreur!, avecBouton: true);
    }
    if (_rendezVous.isEmpty) {
      return _message(
        Icons.event_available,
        'Aucun rendez-vous dans les ${widget.jours} prochains jours.',
      );
    }
    final groupes = _parJour();
    return RefreshIndicator(
      color: AppColors.green,
      onRefresh: _charger,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: groupes.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) return _legende();
          final groupe = groupes[i - 1];
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(_titreDuJour(groupe.first.date),
                      style: GoogleFonts.poppins(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary)),
                ),
                for (final r in groupe) _carte(r),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _message(IconData icone, String texte, {bool avecBouton = false}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icone, size: 48, color: AppColors.textMuted),
            const SizedBox(height: 12),
            Text(texte,
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                    fontSize: 13, color: AppColors.textSecond)),
            if (avecBouton) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: _charger,
                child: Text('Réessayer',
                    style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _legende() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          _pastille(AppColors.green, 'Confirmé'),
          const SizedBox(width: 14),
          _pastille(AppColors.amber, 'Demande à confirmer'),
        ],
      ),
    );
  }

  Widget _pastille(Color couleur, String texte) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: couleur, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(texte,
            style: GoogleFonts.poppins(
                fontSize: 11, color: AppColors.textSecond)),
      ],
    );
  }

  Widget _carte(RendezVousAgenda r) {
    final couleur = r.confirme ? AppColors.green : AppColors.amber;
    final fond = r.confirme ? AppColors.greenLight : AppColors.amberLight;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 5,
              decoration: BoxDecoration(
                color: couleur,
                borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(12)),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r.debut,
                            style: GoogleFonts.poppins(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary)),
                        Text(r.fin,
                            style: GoogleFonts.poppins(
                                fontSize: 12, color: AppColors.textSecond)),
                      ],
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.client ?? r.titre,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                                fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              r.titre,
                              FicheFormat.duree(r.dureeMinutes),
                              if (r.commandeId != null) 'commande n° ${r.commandeId}',
                            ].join(' · '),
                            style: GoogleFonts.poppins(
                                fontSize: 11, color: AppColors.textSecond),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: fond,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(r.confirme ? 'Confirmé' : 'À confirmer',
                          style: GoogleFonts.poppins(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: couleur)),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}