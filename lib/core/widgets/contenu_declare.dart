// lib/core/widgets/contenu_declare.dart
//
// CONTENU DÉCLARÉ D'UNE COMMANDE (facultatif)
// ─────────────────────────────────────────────
// Le client liste ce qu'il confie ("2 × Chemises blanches, 3 × Robes…")
// pour aider le prestataire (et l'agent) à tout identifier.
//
// • Stockage  : Commande.descriptionColis — champ DÉJÀ géré par le backend
//               (CommandeRequest → Commande → CommandeDTO → AffectationDTO)
//               → aucun changement backend, aucune migration.
// • Format    : texte lisible tel quel partout (liste client, missions agent,
//               admin) : "2 × Chemises blanches, 3 × Robes"
// • Générique : un élément = (quantité, désignation) — aucun if(typeService).
//
// Contenu du fichier :
//   ArticleDeclare         modèle
//   ContenuDeclare         format() / parse() / total()
//   ContenuDeclareEditor   saisie         → écran de création de commande
//   ContenuDeclareCard     lecture seule  → écrans de détail

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_colors.dart';

// ═══════════════════════════════════════════════════════════════
// Modèle + conversion texte
// ═══════════════════════════════════════════════════════════════

class ArticleDeclare {
  /// 0 = quantité non précisée (texte libre saisi ailleurs).
  final int quantite;
  final String designation;
  const ArticleDeclare(this.quantite, this.designation);
}

class ContenuDeclare {
  ContenuDeclare._();

  static final RegExp _separateurs = RegExp(r'[,;\n\r]+');
  static final RegExp _espaces = RegExp(r'\s+');
  // "2 × Chemises" · "2*Chemises"
  static final RegExp _signe = RegExp(r'^(\d{1,3})\s*[×*]\s*(.+)$');
  // "2x Chemises" · "2 x Chemises"
  static final RegExp _lettreX = RegExp(r'^(\d{1,3})\s*[xX]\s+(.+)$');
  // "3 robes" · "03 robes"
  static final RegExp _espace = RegExp(r'^(\d{1,3})\s+(.+)$');

  /// Désignation propre : sans séparateur, espaces normalisés,
  /// première lettre en majuscule.
  static String nettoyer(String s) {
    final p = s.replaceAll(_separateurs, ' ').replaceAll(_espaces, ' ').trim();
    if (p.isEmpty) return '';
    return p[0].toUpperCase() + p.substring(1);
  }

  /// Liste → texte stocké dans descriptionColis ('' si vide).
  static String format(List<ArticleDeclare> articles) {
    return articles
        .where((a) => a.designation.trim().isNotEmpty)
        .map((a) => a.quantite > 0
            ? '${a.quantite} × ${a.designation.trim()}'
            : a.designation.trim())
        .join(', ');
  }

  /// Texte stocké → liste. Tolérant : un segment sans quantité reconnue
  /// est conservé tel quel (quantite = 0).
  static List<ArticleDeclare> parse(String? texte) {
    if (texte == null || texte.trim().isEmpty) return const [];
    final out = <ArticleDeclare>[];
    for (final brut in texte.split(_separateurs)) {
      final seg = brut.trim();
      if (seg.isEmpty) continue;
      final m = _signe.firstMatch(seg) ??
          _lettreX.firstMatch(seg) ??
          _espace.firstMatch(seg);
      if (m != null) {
        final q = int.tryParse(m.group(1)!) ?? 0;
        final d = m.group(2)!.trim();
        if (q > 0 && d.isNotEmpty) {
          out.add(ArticleDeclare(q, d));
          continue;
        }
      }
      out.add(ArticleDeclare(0, seg));
    }
    return out;
  }

  /// Nombre total d'éléments, ou null si une ligne n'a pas de quantité.
  static int? total(List<ArticleDeclare> articles) {
    if (articles.isEmpty || articles.any((a) => a.quantite <= 0)) return null;
    return articles.fold<int>(0, (s, a) => s + a.quantite);
  }
}

// ═══════════════════════════════════════════════════════════════
// Saisie — écran de création de commande
// ═══════════════════════════════════════════════════════════════

class ContenuDeclareEditor extends StatefulWidget {
  /// Appelé à chaque modification avec la liste ACTUELLE : éléments ajoutés
  /// + élément en cours de saisie (pour ne rien perdre si le client appuie
  /// directement sur « Commander » sans avoir cliqué sur « Ajouter »).
  final ValueChanged<List<ArticleDeclare>> onChanged;

  const ContenuDeclareEditor({super.key, required this.onChanged});

  @override
  State<ContenuDeclareEditor> createState() => _ContenuDeclareEditorState();
}

class _ContenuDeclareEditorState extends State<ContenuDeclareEditor> {
  final List<ArticleDeclare> _articles = [];
  final TextEditingController _ctrl = TextEditingController();
  final FocusNode _focus = FocusNode();
  int _qte = 1;

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _notifier() {
    final brouillon = ContenuDeclare.nettoyer(_ctrl.text);
    widget.onChanged([
      ..._articles,
      if (brouillon.isNotEmpty) ArticleDeclare(_qte, brouillon),
    ]);
  }

  void _ajouter() {
    final d = ContenuDeclare.nettoyer(_ctrl.text);
    if (d.isEmpty) return;
    setState(() {
      final i = _articles
          .indexWhere((a) => a.designation.toLowerCase() == d.toLowerCase());
      if (i >= 0) {
        // Même désignation → on cumule les quantités
        final somme = _articles[i].quantite + _qte;
        _articles[i] = ArticleDeclare(
            somme > 999 ? 999 : somme, _articles[i].designation);
      } else {
        _articles.add(ArticleDeclare(_qte, d));
      }
      _ctrl.clear();
      _qte = 1;
    });
    _notifier();
    _focus.requestFocus();
  }

  void _retirer(int i) {
    setState(() => _articles.removeAt(i));
    _notifier();
  }

  void _changerQte(int delta) {
    setState(() {
      final n = _qte + delta;
      _qte = n < 1 ? 1 : (n > 99 ? 99 : n);
    });
    _notifier();
  }

  @override
  Widget build(BuildContext context) {
    final total = ContenuDeclare.total(_articles) ?? 0;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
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
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.list_alt_outlined,
                  color: AppColors.primary, size: 16),
              const SizedBox(width: 6),
              Text(
                'CONTENU DE LA COMMANDE',
                style: GoogleFonts.poppins(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                  letterSpacing: 1.1,
                ),
              ),
              const Spacer(),
              Text(
                'Facultatif',
                style: GoogleFonts.poppins(
                    fontSize: 11, color: AppColors.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Listez ce que vous confiez : cela aide le prestataire à tout identifier.',
            style: GoogleFonts.poppins(
                fontSize: 12, color: AppColors.textSecond),
          ),
          const SizedBox(height: 12),
          _champ(),
          const SizedBox(height: 10),
          Row(
            children: [
              _stepper(),
              const Spacer(),
              ElevatedButton.icon(
                onPressed: _ajouter,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(
                  'Ajouter',
                  style: GoogleFonts.poppins(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
                style: ElevatedButton.styleFrom(
                  // Le thème global impose minimumSize = Size(double.infinity, 48) :
                  // dans une Row, ça donne une largeur infinie → écran blanc.
                  minimumSize: const Size(0, 40),
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ),
          if (_articles.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (int i = 0; i < _articles.length; i++) _pastille(i),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              '$total élément${total > 1 ? 's' : ''} au total',
              style: GoogleFonts.poppins(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecond,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _champ() {
    OutlineInputBorder bord(Color c, double w) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: c, width: w),
        );

    return TextField(
      controller: _ctrl,
      focusNode: _focus,
      textCapitalization: TextCapitalization.sentences,
      textInputAction: TextInputAction.done,
      inputFormatters: [LengthLimitingTextInputFormatter(40)],
      onChanged: (_) => _notifier(),
      onSubmitted: (_) => _ajouter(),
      style: GoogleFonts.poppins(fontSize: 14, color: AppColors.textPrimary),
      decoration: InputDecoration(
        hintText: 'Ex : Chemise blanche',
        hintStyle:
            GoogleFonts.poppins(fontSize: 13, color: AppColors.textMuted),
        filled: true,
        fillColor: AppColors.background,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: bord(AppColors.border, 0.5),
        enabledBorder: bord(AppColors.border, 0.5),
        focusedBorder: bord(AppColors.primary, 1.5),
      ),
    );
  }

  Widget _stepper() {
    Widget bouton(IconData icone, VoidCallback onTap) => GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(icone, size: 18, color: AppColors.primary),
          ),
        );

    return Container(
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.primary, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          bouton(Icons.remove_rounded, () => _changerQte(-1)),
          SizedBox(
            width: 30,
            child: Center(
              child: Text(
                '$_qte',
                style: GoogleFonts.poppins(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
            ),
          ),
          bouton(Icons.add_rounded, () => _changerQte(1)),
        ],
      ),
    );
  }

  Widget _pastille(int i) {
    final a = _articles[i];
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.primary, width: 0.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              '${a.quantite} × ${a.designation}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.primary,
              ),
            ),
          ),
          const SizedBox(width: 4),
          GestureDetector(
            onTap: () => _retirer(i),
            behavior: HitTestBehavior.opaque,
            child: const Padding(
              padding: EdgeInsets.all(2),
              child: Icon(Icons.close_rounded,
                  size: 16, color: AppColors.primary),
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// Affichage lecture seule — écrans de détail (client, prestataire)
// ═══════════════════════════════════════════════════════════════

class ContenuDeclareCard extends StatelessWidget {
  /// Valeur brute de Commande.descriptionColis (cmd['descriptionColis']).
  final String? texte;
  final Color accent;
  final Color accentLight;

  /// Espace sous la carte (14 côté client, 16 côté prestataire).
  final double bottomGap;

  /// Petite remarque optionnelle sous la liste.
  final String? note;

  const ContenuDeclareCard({
    super.key,
    required this.texte,
    this.accent = AppColors.primary,
    this.accentLight = AppColors.primaryLight,
    this.bottomGap = 14,
    this.note,
  });

  @override
  Widget build(BuildContext context) {
    final articles = ContenuDeclare.parse(texte);
    // Rien de déclaré → la carte n'existe pas (ni espace en trop)
    if (articles.isEmpty) return const SizedBox.shrink();
    final total = ContenuDeclare.total(articles);

    return Padding(
      padding: EdgeInsets.only(bottom: bottomGap),
      child: Container(
        width: double.infinity,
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
              children: [
                Icon(Icons.list_alt_outlined, color: accent, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Contenu déclaré',
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                if (total != null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: accentLight,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '$total élément${total > 1 ? 's' : ''}',
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: accent,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            for (final a in articles) _ligne(a),
            if (note != null) ...[
              const SizedBox(height: 2),
              Text(
                note!,
                style: GoogleFonts.poppins(
                    fontSize: 11, color: AppColors.textMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _ligne(ArticleDeclare a) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 40,
            child: a.quantite > 0
                ? Container(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: accentLight,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${a.quantite}×',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                  )
                : const Padding(
                    padding: EdgeInsets.only(top: 7),
                    child: Icon(Icons.circle,
                        size: 6, color: AppColors.textMuted),
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              a.designation,
              style: GoogleFonts.poppins(
                  fontSize: 13, color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}