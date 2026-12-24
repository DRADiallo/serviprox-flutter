// ═══════════════════════════════════════════════════════════════════
// « Confier une mission » : le prestataire choisit QUOI faire faire à l'agent
// ═══════════════════════════════════════════════════════════════════
//
// Les types de mission proposés (collecte, livraison, prise en charge, intervention sur
// site, soins à domicile…) ne sont pas écrits ici : ils viennent de la configuration du
// service de la commande (Couche 2), lue par le serveur. Un nouveau service apparaît
// donc dans cette feuille sans que ce fichier change.

import 'package:flutter/material.dart' hide Text;
import 'package:memoireserviprox/core/i18n/texte.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:memoireserviprox/core/constants/app_colors.dart';
import 'package:memoireserviprox/features/agent/mission/mission_agent_api.dart';
import 'package:memoireserviprox/features/agent/mission/mission_modeles.dart';
import 'package:memoireserviprox/features/agent/mission/mission_style.dart';


import '../agent/mission/mission_modeles.dart';
import '../agent/mission/mission_style.dart';

class AffecterAgentSheet extends StatefulWidget {
  final int commandeId;
  final int agentId;
  final String? nomAgent;

  const AffecterAgentSheet({
    super.key,
    required this.commandeId,
    required this.agentId,
    this.nomAgent,
  });

  /// Ouvre la feuille ; renvoie vrai si une mission a bien été confiée à l'agent.
  static Future<bool> ouvrir(
    BuildContext context, {
    required int commandeId,
    required int agentId,
    String? nomAgent,
  }) async {
    final resultat = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => AffecterAgentSheet(
        commandeId: commandeId,
        agentId: agentId,
        nomAgent: nomAgent,
      ),
    );
    return resultat == true;
  }

  @override
  State<AffecterAgentSheet> createState() => _AffecterAgentSheetState();
}

class _AffecterAgentSheetState extends State<AffecterAgentSheet> {
  List<TypeMissionPropose>? _types;
  LieuCommande? _lieu;
  String? _erreurChargement;
  String? _erreurEnvoi;
  String? _choix;
  bool _envoi = false;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {

    setState(() {
      _erreurChargement = null;
      _types = null;
    });
    
    try {
      final types = await MissionAgentApi.types(widget.commandeId);
      if (!mounted) return;
      // final libres = types.where((t) => !t.dejaAssignee).toList();
         final libres =types.where((t) => !t.dejaAssignee && t.assignable).toList();
      setState(() {
        _types = types;
        _choix = libres.length == 1 ? libres.first.code : null;
      });
    } on MissionApiException catch (e) {
      if (!mounted) return;
      setState(() => _erreurChargement = e.message);
      return;
    }
    // Le lieu n'est qu'une information : son absence ou une erreur ne bloque rien.
    try {
      final lieu = await MissionAgentApi.lieu(widget.commandeId);
      if (!mounted) return;
      setState(() => _lieu = lieu);
    } on MissionApiException {
      // ignoré
    }
  }

  Future<void> _confier() async {
    final code = _choix;
    if (code == null || _envoi) return;
    setState(() {
      _envoi = true;
      _erreurEnvoi = null;
    });
    try {
      await MissionAgentApi.assigner(widget.commandeId, widget.agentId, code);
      if (!mounted) return;
      Navigator.pop(context, true);
    } on MissionApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _erreurEnvoi = e.message;
        _envoi = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final clavier = MediaQuery.of(context).viewInsets.bottom;
    final maxHauteur = MediaQuery.of(context).size.height * 0.88;
    final nom = (widget.nomAgent == null || widget.nomAgent!.trim().isEmpty)
        ? "l'agent"
        : widget.nomAgent!.trim();

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHauteur),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + clavier),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text('Confier une mission',
                  style: GoogleFonts.poppins(
                      fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text('Commande #${widget.commandeId} · $nom',
                  style: GoogleFonts.poppins(
                      fontSize: 12, color: AppColors.textSecond)),
              const SizedBox(height: 14),
              _corps(),
              if (_erreurEnvoi != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.redLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(_erreurEnvoi!,
                      style: GoogleFonts.poppins(
                          fontSize: 12, color: AppColors.red)),
                ),
              ],
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: (_choix == null || _envoi) ? null : _confier,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.green,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: _envoi
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : Text('Confier la mission',
                          style: GoogleFonts.poppins(
                              fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _corps() {
    if (_erreurChargement != null) {
      return Column(
        children: [
          Text(_erreurChargement!,
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(fontSize: 12, color: AppColors.red)),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: _charger, child: const Text('Réessayer')),
        ],
      );
    }
    final types = _types;
    if (types == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (types.isEmpty) {
      return Text(
        "Ce service n'a pas de mission à confier à un agent.",
        style:
            GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Que doit faire l\'agent ?',
            style: GoogleFonts.poppins(
                fontSize: 12, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        for (final t in types) _tuileType(t),
        const SizedBox(height: 6),
        _infoLieu(),
      ],
    );
  }

  Widget _tuileType(TypeMissionPropose t) {
    final choisi = _choix == t.code;
    final couleur = MissionStyle.couleur(t.couleur);
    final bloque = t.dejaAssignee || !t.assignable;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: choisi ? MissionStyle.fond(t.couleur) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: bloque ? null : () => setState(() => _choix = t.code),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: choisi ? couleur : AppColors.border,
                width: choisi ? 1.6 : 0.8,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: MissionStyle.fond(t.couleur),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(MissionStyle.icone(t.icone),
                      color: bloque ? AppColors.textMuted : couleur),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.libelle,
                          style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: bloque
                                  ? AppColors.textMuted
                                  : AppColors.textPrimary)),
                      Text(
                          t.dejaAssignee
                            ? 'Déjà confiée${t.nomAgent != null ? ' à ${t.nomAgent}' : ''}'
                                '${t.statutAffectation != null ? ' · ${MissionStyle.libelleStatut(t.statutAffectation!)}' : ''}'
                            : !t.assignable
                                ? (t.raisonRefus ??
                                    'Plus possible pour cette commande.')
                                : '${t.nombreEtapes} étape${t.nombreEtapes > 1 ? 's' : ''}',
                        style: GoogleFonts.poppins(
                            fontSize: 11, color: AppColors.textSecond),
                      ),
                    ],
                  ),
                ),
                if (!bloque)
                  Icon(
                    choisi ? Icons.radio_button_checked : Icons.radio_button_off,
                    color: choisi ? couleur : AppColors.textMuted,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _infoLieu() {
    final l = _lieu;
    String texte;
    IconData icone;
    Color couleur;
    Color fond;
    if (l == null) {
      texte =
          "Aucun lieu précis n'a été enregistré pour cette commande : l'agent utilisera l'adresse du compte du client, ou la cherchera sur la carte.";
      icone = Icons.info_outline;
      couleur = AppColors.amber;
      fond = AppColors.amberLight;
    } else if (l.latitude != null && l.longitude != null) {
      texte =
          'Lieu du client : position GPS connue${l.adresse != null ? ' · ${l.adresse}' : ''}.';
      icone = Icons.check_circle_outline;
      couleur = AppColors.green;
      fond = AppColors.greenLight;
    } else {
      texte =
          "Lieu du client : adresse écrite seulement${l.adresse != null ? ' (${l.adresse})' : ''}. L'agent la cherchera sur la carte.";
      icone = Icons.info_outline;
      couleur = AppColors.amber;
      fond = AppColors.amberLight;
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration:
          BoxDecoration(color: fond, borderRadius: BorderRadius.circular(10)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icone, size: 16, color: couleur),
          const SizedBox(width: 8),
          Expanded(
            child: Text(texte,
                style: GoogleFonts.poppins(
                    fontSize: 11, height: 1.4, color: AppColors.textPrimary)),
          ),
        ],
      ),
    );
  }
}