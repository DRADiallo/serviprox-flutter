// ═══════════════════════════════════════════════════════════════════
// Actions rapides de l'agent : appeler, écrire sur WhatsApp, ouvrir une application de navigation
// ═══════════════════════════════════════════════════════════════════

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/geo_service.dart';
import '../../carte/osm_widgets.dart';
import 'mission_modeles.dart';

class MissionActions {
  MissionActions._();

  /// Numéro au format international sans « + » (celui qu'attend wa.me).
  /// Un numéro sénégalais à 9 chiffres (77 123 45 67) reçoit l'indicatif 221.
  static String numeroInternational(String brut) {
    var n = GeoService.telephoneNettoye(brut);
    if (n.startsWith('+')) {
      n = n.substring(1);
    } else if (n.startsWith('00')) {
      n = n.substring(2);
    } else if (n.length == 9) {
      n = '221$n';
    }
    return n.replaceAll(RegExp(r'[^0-9]'), '');
  }

  static void _indisponible(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  static Future<void> appeler(BuildContext context, String? telephone) async {
    final tel = telephone?.trim() ?? '';
    if (tel.isEmpty) {
      _indisponible(context, 'Aucun numéro de téléphone disponible');
      return;
    }
    await ouvrirUrlExterne(
      context,
      Uri(scheme: 'tel', path: GeoService.telephoneNettoye(tel)),
      messageErreur: "Impossible de lancer l'appel. Numéro : $tel",
    );
  }

  static Future<void> whatsapp(BuildContext context, String? telephone,
      {String? message}) async {
    final tel = telephone?.trim() ?? '';
    if (tel.isEmpty) {
      _indisponible(context, 'Aucun numéro de téléphone disponible');
      return;
    }
    final numero = numeroInternational(tel);
    await ouvrirUrlExterne(
      context,
      Uri.https('wa.me', '/$numero',
          message == null ? null : <String, String>{'text': message}),
      messageErreur: "Impossible d'ouvrir WhatsApp. Numéro : $tel",
    );
  }

  static String _c(double v) => v.toStringAsFixed(6);

  /// Propose les applications de navigation et ouvre celle qu'on choisit.
  static Future<void> navigationExterne(
    BuildContext context, {
    required LieuMission lieu,
    PositionGps? depuis,
  }) async {
    if (!lieu.aPosition && !lieu.aAdresse) {
      _indisponible(context, 'Destination inconnue : appelez pour savoir où aller');
      return;
    }
    final choix = <_ChoixNavigation>[];
    if (lieu.aPosition) {
      final lat = lieu.latitude!;
      final lng = lieu.longitude!;
      choix.add(_ChoixNavigation(
        titre: 'OpenStreetMap',
        detail: 'Itinéraire en voiture',
        icone: Icons.map_outlined,
        lien: GeoService.lienItineraire(
          versLatitude: lat,
          versLongitude: lng,
          depuisLatitude: depuis?.latitude,
          depuisLongitude: depuis?.longitude,
        ),
      ));
      choix.add(_ChoixNavigation(
        titre: 'Google Maps',
        detail: 'Guidage vocal',
        icone: Icons.navigation_outlined,
        lien: Uri.https('www.google.com', '/maps/dir/', <String, String>{
          'api': '1',
          'destination': '${_c(lat)},${_c(lng)}',
          'travelmode': 'driving',
          if (depuis != null) 'origin': '${_c(depuis.latitude)},${_c(depuis.longitude)}',
        }),
      ));
      choix.add(_ChoixNavigation(
        titre: 'Waze',
        detail: 'Trafic en direct',
        icone: Icons.directions_car_outlined,
        lien: Uri.https('waze.com', '/ul', <String, String>{
          'll': '${_c(lat)},${_c(lng)}',
          'navigate': 'yes',
        }),
      ));
    } else {
      choix.add(_ChoixNavigation(
        titre: 'Google Maps',
        detail: "Chercher l'adresse « ${lieu.libelleAdresse} »",
        icone: Icons.navigation_outlined,
        lien: Uri.https('www.google.com', '/maps/dir/', <String, String>{
          'api': '1',
          'destination': lieu.libelleAdresse,
          'travelmode': 'driving',
        }),
      ));
    }

    final selection = await showModalBottomSheet<_ChoixNavigation>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (feuille) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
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
              Text('Ouvrir la navigation avec',
                  style: GoogleFonts.poppins(
                      fontSize: 15, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              for (final c in choix)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor: AppColors.primaryLight,
                    child: Icon(c.icone, color: AppColors.primary),
                  ),
                  title: Text(c.titre,
                      style: GoogleFonts.poppins(
                          fontSize: 14, fontWeight: FontWeight.w600)),
                  subtitle: Text(c.detail,
                      style: GoogleFonts.poppins(
                          fontSize: 12, color: AppColors.textSecond)),
                  onTap: () => Navigator.pop(feuille, c),
                ),
            ],
          ),
        ),
      ),
    );
    if (selection == null || !context.mounted) return;
    await ouvrirUrlExterne(context, selection.lien,
        messageErreur: "Impossible d'ouvrir ${selection.titre}");
  }
}

class _ChoixNavigation {
  final String titre;
  final String detail;
  final IconData icone;
  final Uri lien;
  const _ChoixNavigation({
    required this.titre,
    required this.detail,
    required this.icone,
    required this.lien,
  });
}