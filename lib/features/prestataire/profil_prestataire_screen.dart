// lib/features/prestataire/profil_prestataire_screen.dart  (version 2)
//
// MENU PRESTATAIRE : " Mon profil ".
//
//   MES COORDONNEES   prenom, nom, telephone (modifiables), e-mail (identifiant de connexion, lecture seule)
//   MON ACTIVITE      nom commercial (modifiable) ; type de service, zone, note moyenne (lecture seule)
//   GERER MON COMPTE  modifier mon mot de passe ; membre depuis
//
// Routes du serveur :
//   GET /api/compte/moi              coordonnees (tous les roles)               <- lot " Mon compte "
//   PUT /api/compte/moi              modifier prenom, nom, telephone             <- lot " Mon compte "
//   GET /api/prestataire/{id}        nom commercial, zone, note, etat du compte, type de service
//   PUT /api/prestataire/{id}        modifier le nom commercial (un champ absent est ignore : la zone ne change pas)
//   GET /api/service-config/actifs   libelle du service (ex. " Soins & Beaute "), lu dans la configuration
//
// Le telephone sert a se connecter (code SMS) : le changer demande le mot de passe actuel.
// Si le serveur n'est pas a jour (la route " mon compte " n'existe pas), l'ecran reste utilisable :
// l'identite gardee sur le telephone s'affiche en lecture seule et seul le nom commercial se modifie.
//
// Le type de service est choisi a l'inscription : lecture seule. La zone de couverture se modifie dans
// " Configurer mon service ". " Parametres " (langue, mode sombre, notifications) est une entree du menu.
//
// COUCHE 1 : un prestataire est un prestataire, quel que soit son service. Aucun if(typeService) :
// le libelle du service vient de la configuration (Couche 2).

import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:memoireserviprox/core/i18n/texte.dart';
import 'package:memoireserviprox/features/client/menu_client_outils.dart';
import 'package:memoireserviprox/features/compte/changer_mot_de_passe_screen.dart';
import 'package:memoireserviprox/features/compte/service_compte.dart';
import 'package:memoireserviprox/features/compte/validation_compte.dart';

import '../../core/constants/api_constants.dart';
import '../../core/constants/app_colors.dart';
import '../../core/services/auth_storage.dart';
import 'parametres_screen.dart';

/// Ouvre " Parametres " (langue, mode sombre, notifications, deconnexion). Appelee par le menu.
void ouvrirParametresPrestataire(BuildContext context) {
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => const ParametresScreen()),
  );
}

class ProfilPrestataireScreen extends StatefulWidget {
  const ProfilPrestataireScreen({super.key});

  @override
  State<ProfilPrestataireScreen> createState() => _ProfilPrestataireScreenState();
}

class _ProfilPrestataireScreenState extends State<ProfilPrestataireScreen> {
  final _formKey = GlobalKey<FormState>();
  final _prenomCtrl = TextEditingController();
  final _nomCtrl = TextEditingController();
  final _telCtrl = TextEditingController();
  final _nomCommercialCtrl = TextEditingController();

  bool _chargement = true;
  bool _enregistrement = false;
  String? _erreur;

  // Le serveur a-t-il repondu a " mon compte " ? Sinon : coordonnees en lecture seule.
  bool _compteLu = false;

  String _email = '';
  DateTime? _membreDepuis;

  // Lu sur le serveur (activite).
  String _libelleService = '';
  String _zone = '';
  double _note = 0;
  bool _actif = true;

  // Valeurs enregistrees : servent a savoir ce qui a change.
  String _prenom0 = '';
  String _nom0 = '';
  String _tel0 = '';
  String _nomCommercial0 = '';

  @override
  void initState() {
    super.initState();
    _charger();
  }

  @override
  void dispose() {
    _prenomCtrl.dispose();
    _nomCtrl.dispose();
    _telCtrl.dispose();
    _nomCommercialCtrl.dispose();
    super.dispose();
  }

  bool get _coordonneesModifiees =>
      _compteLu &&
      (ValidationCompte.nettoyer(_prenomCtrl.text) != _prenom0 ||
          ValidationCompte.nettoyer(_nomCtrl.text) != _nom0 ||
          !ValidationCompte.memeNumero(_telCtrl.text, _tel0));

  bool get _activiteModifiee => _nomCommercialCtrl.text.trim() != _nomCommercial0;

  bool get _modifie => _coordonneesModifiees || _activiteModifiee;

  // -- Lecture du profil ----------------------------------------------
  Future<void> _charger() async {
    setState(() {
      _chargement = true;
      _erreur = null;
    });
    try {
      final session = await SessionMenuClient.lire();
      if (!mounted) {
        return;
      }
      if (session == null) {
        setState(() {
          _chargement = false;
          _erreur = 'Votre session a expiré. Reconnectez-vous.';
        });
        return;
      }
      final typeLocal = await AuthStorage.getTypeService();

      // 1. L'activite : GET /api/prestataire/{id}
      final r = await http
          .get(
            Uri.parse('${ApiConstants.baseUrl}/prestataire/${session.userId}'),
            headers: session.entetes,
          )
          .timeout(const Duration(seconds: 20));
      if (!mounted) {
        return;
      }
      final brut = r.statusCode == 200 ? OutilsMenuClient.lireJson(r) : null;
      if (brut is! Map) {
        setState(() {
          _chargement = false;
          _erreur = r.statusCode == 403
              ? 'Accès refusé à ce profil.'
              : 'Impossible de charger votre profil (code ${r.statusCode}).';
        });
        return;
      }
      final m = Map<String, dynamic>.from(brut);
      final type = (m['typeService'] ?? typeLocal).toString().trim();
      final libelle = await _libelleDuService(type);
      if (!mounted) {
        return;
      }

      // 2. Les coordonnees : GET /api/compte/moi (si le serveur n'est pas a jour : identite gardee sur le telephone)
      final compte = await ServiceCompte.lire();
      if (!mounted) {
        return;
      }
      if (!compte.ok && compte.code == 401) {
        setState(() {
          _chargement = false;
          _erreur = compte.message;
        });
        return;
      }
      String prenom;
      String nom;
      String email;
      String telephone;
      DateTime? depuis;
      final c = compte.compte;
      if (compte.ok && c != null) {
        prenom = c.prenom;
        nom = c.nom;
        email = c.email;
        telephone = c.telephone;
        depuis = c.dateCreation;
      } else {
        prenom = await AuthStorage.getPrenom();
        nom = await AuthStorage.getNom();
        email = await AuthStorage.getEmail();
        telephone = '';
        depuis = null;
      }
      if (!mounted) {
        return;
      }

      _prenom0 = prenom;
      _nom0 = nom;
      _tel0 = telephone;
      _nomCommercial0 = (m['nomCommercial'] ?? '').toString().trim();
      _prenomCtrl.text = prenom;
      _nomCtrl.text = nom;
      _telCtrl.text = telephone;
      _nomCommercialCtrl.text = _nomCommercial0;
      setState(() {
        _compteLu = compte.ok && c != null;
        _email = email;
        _membreDepuis = depuis;
        _libelleService = libelle;
        _zone = (m['zone'] ?? '').toString().trim();
        _note = (m['noteMoyenne'] as num?)?.toDouble() ?? 0;
        _actif = m['ouvert'] != false;
        _chargement = false;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _chargement = false;
        _erreur = 'Connexion impossible. Vérifiez votre réseau puis réessayez.';
      });
    }
  }

  /// Le libelle du service vient de la configuration (liste publique des services actifs).
  /// Si la liste est injoignable, on affiche le code du service avec une majuscule.
  Future<String> _libelleDuService(String type) async {
    if (type.isEmpty) {
      return '';
    }
    try {
      final r = await http
          .get(Uri.parse('${ApiConstants.baseUrl}/service-config/actifs'))
          .timeout(const Duration(seconds: 15));
      if (r.statusCode == 200) {
        final brut = OutilsMenuClient.lireJson(r);
        if (brut is List) {
          for (final service in brut) {
            if (service is Map &&
                (service['typeService'] ?? '').toString().toLowerCase() == type.toLowerCase()) {
              final libelle = (service['labelAffiche'] ?? '').toString().trim();
              if (libelle.isNotEmpty) {
                return libelle;
              }
            }
          }
        }
      }
    } catch (_) {
      // Liste injoignable : on garde le code du service.
    }
    return type[0].toUpperCase() + type.substring(1);
  }

  // -- Regles de saisie (messages traduits) ---------------------------
  String? _valider(String? Function(String?) regle, String? valeur) {
    final erreur = regle(valeur);
    return erreur == null ? null : tr(context, erreur);
  }

  String? _validerNomCommercial(String? valeur) {
    final texte = (valeur ?? '').trim();
    if (texte.isEmpty) {
      return tr(context, 'Obligatoire');
    }
    if (texte.length < 2) {
      return tr(context, 'Au moins 2 caractères');
    }
    return null;
  }

  // -- Enregistrement -------------------------------------------------
  Future<void> _enregistrer() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final coordonnees = _coordonneesModifiees;
    final activite = _activiteModifiee;
    if (!coordonnees && !activite) {
      return;
    }
    final prenom = ValidationCompte.nettoyer(_prenomCtrl.text);
    final nom = ValidationCompte.nettoyer(_nomCtrl.text);
    final telephone = _telCtrl.text.trim();
    final nomCommercial = _nomCommercialCtrl.text.trim();

    // Le telephone sert a se connecter : le changer demande le mot de passe actuel.
    final telephoneChange = coordonnees && !ValidationCompte.memeNumero(telephone, _tel0);
    String? motDePasse;
    if (telephoneChange) {
      motDePasse = await _demanderMotDePasse();
      if (!mounted || motDePasse == null) {
        return;
      }
    }

    setState(() => _enregistrement = true);

    // 1. Les coordonnees (seulement les champs qui ont change)
    if (coordonnees) {
      final r = await ServiceCompte.modifier(
        prenom: prenom != _prenom0 ? prenom : null,
        nom: nom != _nom0 ? nom : null,
        telephone: telephoneChange ? telephone : null,
        motDePasse: motDePasse,
      );
      if (!mounted) {
        return;
      }
      if (!r.ok) {
        setState(() => _enregistrement = false);
        OutilsMenuClient.afficher(context, r.message, erreur: true);
        return;
      }
      final c = r.compte;
      if (c != null) {
        _prenom0 = c.prenom;
        _nom0 = c.nom;
        _tel0 = c.telephone;
        _prenomCtrl.text = c.prenom;
        _nomCtrl.text = c.nom;
        _telCtrl.text = c.telephone;
      }
    }

    // 2. L'activite (nom commercial)
    if (activite) {
      final erreur = await _enregistrerActivite(nomCommercial);
      if (!mounted) {
        return;
      }
      if (erreur != null) {
        setState(() => _enregistrement = false);
        OutilsMenuClient.afficher(context, erreur, erreur: true);
        return;
      }
    }

    setState(() => _enregistrement = false);
    OutilsMenuClient.afficher(context, 'Profil mis à jour.');
  }

  /// Seul le nom commercial est envoye : le serveur ignore un champ absent (la zone reste inchangee).
  /// Renvoie le message d'erreur, ou null si tout s'est bien passe.
  Future<String?> _enregistrerActivite(String nomCommercial) async {
    try {
      final session = await SessionMenuClient.lire();
      if (session == null) {
        return 'Votre session a expiré. Reconnectez-vous.';
      }
      final r = await http
          .put(
            Uri.parse('${ApiConstants.baseUrl}/prestataire/${session.userId}'),
            headers: session.entetesJson,
            body: jsonEncode({'nomCommercial': nomCommercial}),
          )
          .timeout(const Duration(seconds: 20));
      if (r.statusCode == 200) {
        _nomCommercial0 = nomCommercial;
        return null;
      }
      return OutilsMenuClient.messageErreur(r, 'Enregistrement impossible (code ${r.statusCode}).');
    } catch (_) {
      return 'Connexion impossible. Réessayez.';
    }
  }

  /// Demande le mot de passe actuel (changement de numero). Null si l'utilisateur annule.
  Future<String?> _demanderMotDePasse() {
    return showDialog<String>(
      context: context,
      builder: (_) => const _DialogueMotDePasse(),
    );
  }

  // -- Affichage ------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          'Mon profil',
          style: GoogleFonts.poppins(
              color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      body: _corps(),
    );
  }

  Widget _corps() {
    if (_chargement) {
      return const Center(child: CircularProgressIndicator(color: AppColors.green));
    }
    if (_erreur != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 48, color: AppColors.textMuted),
              const SizedBox(height: 12),
              Text(
                _erreur!,
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(minimumSize: const Size(160, 44)),
                onPressed: _charger,
                icon: const Icon(Icons.refresh, size: 18),
                label: Text('Réessayer', style: GoogleFonts.poppins(fontSize: 13)),
              ),
            ],
          ),
        ),
      );
    }

    final peutEnregistrer = _modifie && !_enregistrement;

    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _entete(),
            const SizedBox(height: 20),

            // ---- MES COORDONNEES ----
            _titreSection('MES COORDONNÉES'),
            if (!_compteLu) ...[
              _avis("Modification des coordonnées indisponible : le serveur n'est peut-être pas à jour."),
              const SizedBox(height: 12),
            ],
            _champTexte(
              controleur: _prenomCtrl,
              libelle: 'Prénom',
              icone: Icons.person_outline,
              validateur: (v) => _valider(ValidationCompte.nom, v),
              majuscules: TextCapitalization.words,
              actif: _compteLu,
            ),
            const SizedBox(height: 12),
            _champTexte(
              controleur: _nomCtrl,
              libelle: 'Nom',
              icone: Icons.badge_outlined,
              validateur: (v) => _valider(ValidationCompte.nom, v),
              majuscules: TextCapitalization.words,
              actif: _compteLu,
            ),
            const SizedBox(height: 12),
            _champTexte(
              controleur: _telCtrl,
              libelle: 'Téléphone',
              icone: Icons.phone_outlined,
              validateur: (v) => _valider(ValidationCompte.telephone, v),
              clavier: TextInputType.phone,
              maxLongueur: 20,
              aide: 'Ce numéro sert à vous connecter (code SMS).',
              actif: _compteLu,
            ),
            const SizedBox(height: 12),
            _ligneInfo(
              icone: Icons.alternate_email,
              libelle: 'E-mail',
              valeur: _email.isEmpty ? '-' : _email,
              aide: 'Votre identifiant de connexion : il ne peut pas être modifié.',
              verrou: true,
            ),
            const SizedBox(height: 24),

            // ---- MON ACTIVITE ----
            _titreSection('MON ACTIVITÉ'),
            _champTexte(
              controleur: _nomCommercialCtrl,
              libelle: 'Nom commercial',
              icone: Icons.storefront_outlined,
              validateur: _validerNomCommercial,
              majuscules: TextCapitalization.words,
              maxLongueur: 80,
              aide: 'Le nom que voient vos clients.',
            ),
            const SizedBox(height: 12),
            _ligneInfo(
              icone: Icons.category_outlined,
              libelle: 'Type de service',
              valeur: _libelleService.isEmpty ? '-' : _libelleService,
              aide: "Choisi à l'inscription : il détermine la configuration de votre service.",
              verrou: true,
            ),
            const SizedBox(height: 12),
            _ligneInfo(
              icone: Icons.place_outlined,
              libelle: 'Zone de couverture',
              valeur: _zone.isEmpty ? 'Non renseignée' : _zone,
              aide: 'Se modifie dans Configurer mon service.',
            ),
            const SizedBox(height: 12),
            _ligneInfo(
              icone: Icons.star_outline_rounded,
              libelle: 'Note moyenne',
              valeur: _note > 0 ? '${_note.toStringAsFixed(1)} / 5' : 'Aucun avis pour le moment',
            ),
            const SizedBox(height: 24),

            ElevatedButton(
              onPressed: peutEnregistrer ? _enregistrer : null,
              child: _enregistrement
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : Text(
                      'Enregistrer les modifications',
                      style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w500),
                    ),
            ),
            const SizedBox(height: 28),

            // ---- GERER MON COMPTE ----
            _titreSection('GÉRER MON COMPTE'),
            _ligneAction(
              icone: Icons.lock_outline,
              titre: 'Mot de passe',
              sousTitre: 'Modifier mon mot de passe',
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ChangerMotDePasseScreen()),
                );
              },
            ),
            if (_membreDepuis != null) ...[
              const SizedBox(height: 12),
              _ligneInfo(
                icone: Icons.event_outlined,
                libelle: 'Membre depuis',
                valeur: OutilsMenuClient.dateCourte(_membreDepuis!),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _titreSection(String texte) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        texte,
        style: GoogleFonts.poppins(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.6,
            color: AppColors.textSecond),
      ),
    );
  }

  // Un champ a remplir. Desactive (lecture seule) quand [actif] est faux : alors il n'est pas verifie.
  Widget _champTexte({
    required TextEditingController controleur,
    required String libelle,
    required IconData icone,
    required String? Function(String?) validateur,
    String? aide,
    bool actif = true,
    TextInputType? clavier,
    TextCapitalization majuscules = TextCapitalization.none,
    int maxLongueur = 50,
  }) {
    return TextFormField(
      controller: controleur,
      validator: actif ? validateur : (_) => null,
      keyboardType: clavier,
      textCapitalization: majuscules,
      maxLength: maxLongueur,
      enabled: actif && !_enregistrement,
      onChanged: (_) => setState(() {}),
      style: GoogleFonts.poppins(fontSize: 14, color: AppColors.textPrimary),
      decoration: InputDecoration(
        labelText: tr(context, libelle),
        helperText: aide == null ? null : tr(context, aide),
        helperMaxLines: 2,
        helperStyle: GoogleFonts.poppins(fontSize: 11, color: AppColors.textMuted),
        labelStyle: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
        prefixIcon: Icon(icone, size: 20, color: AppColors.textSecond),
        counterText: '',
      ),
    );
  }

  // Un avis (cadre orange) : une information a lire avant de continuer.
  Widget _avis(String texte) {
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.amberLight,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, size: 18, color: AppColors.amber),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              texte,
              style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }

  // -- En-tete : initiales, nom, e-mail, service et etat du compte --
  Widget _entete() {
    final nomComplet = '$_prenom0 $_nom0'.trim();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 30,
            backgroundColor: AppColors.green,
            child: Text(
              OutilsMenuClient.initiales(_prenom0, _nom0),
              style: GoogleFonts.poppins(
                  color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  nomComplet.isEmpty ? '-' : nomComplet,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary),
                ),
                if (_email.isNotEmpty)
                  Text(
                    _email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(fontSize: 12, color: AppColors.textSecond),
                  ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (_libelleService.isNotEmpty)
                      _puce(_libelleService, Colors.blue.shade50, Colors.blue.shade700),
                    _puce(
                      _actif ? 'Compte actif' : 'Compte désactivé',
                      _actif ? AppColors.greenLight : AppColors.redLight,
                      _actif ? AppColors.green : AppColors.red,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _puce(String texte, Color fond, Color encre) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: fond,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        texte,
        style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w600, color: encre),
      ),
    );
  }

  // -- Une information en lecture seule (cadre grise, cadenas si elle ne se modifie pas) --
  Widget _ligneInfo({
    required IconData icone,
    required String libelle,
    required String valeur,
    String? aide,
    bool verrou = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Icon(icone, size: 20, color: AppColors.textMuted),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(libelle,
                        style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textMuted)),
                    Text(
                      valeur,
                      style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
                    ),
                  ],
                ),
              ),
              if (verrou) const Icon(Icons.lock_outline, size: 16, color: AppColors.textMuted),
            ],
          ),
        ),
        if (aide != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 6, start: 4),
            child: Text(
              aide,
              style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textMuted),
            ),
          ),
      ],
    );
  }

  // -- Une ligne qui ouvre un autre ecran --
  Widget _ligneAction({
    required IconData icone,
    required String titre,
    required String sousTitre,
    required VoidCallback onTap,
  }) {
    final versDroite = Directionality.of(context) == TextDirection.ltr;
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Icon(icone, size: 22, color: AppColors.green),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titre,
                      style: GoogleFonts.poppins(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textPrimary),
                    ),
                    Text(
                      sousTitre,
                      style: GoogleFonts.poppins(fontSize: 11, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              Icon(
                versDroite ? Icons.chevron_right_rounded : Icons.chevron_left_rounded,
                color: AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// Fenetre " Confirmer avec votre mot de passe " (changement de numero)
// Son champ appartient a la fenetre : il est libere quand la fenetre est completement fermee.
// ============================================================
class _DialogueMotDePasse extends StatefulWidget {
  const _DialogueMotDePasse();

  @override
  State<_DialogueMotDePasse> createState() => _DialogueMotDePasseState();
}

class _DialogueMotDePasseState extends State<_DialogueMotDePasse> {
  final _ctrl = TextEditingController();
  bool _visible = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _confirmer() {
    final valeur = _ctrl.text;
    Navigator.of(context).pop(valeur.isEmpty ? null : valeur);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        'Confirmer avec votre mot de passe',
        style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 16),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Ce numéro sert à vous connecter. Votre mot de passe actuel est nécessaire pour le changer.',
            style: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            obscureText: !_visible,
            autofocus: true,
            enableSuggestions: false,
            autocorrect: false,
            onSubmitted: (_) => _confirmer(),
            style: GoogleFonts.poppins(fontSize: 14, color: AppColors.textPrimary),
            decoration: InputDecoration(
              labelText: tr(context, 'Mot de passe actuel'),
              labelStyle: GoogleFonts.poppins(fontSize: 13, color: AppColors.textSecond),
              suffixIcon: IconButton(
                icon: Icon(
                  _visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                  size: 20,
                  color: AppColors.textMuted,
                ),
                onPressed: () => setState(() => _visible = !_visible),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('Annuler', style: GoogleFonts.poppins(color: AppColors.textSecond)),
        ),
        ElevatedButton(
          onPressed: _confirmer,
          child: Text('Confirmer', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
        ),
      ],
    );
  }
}