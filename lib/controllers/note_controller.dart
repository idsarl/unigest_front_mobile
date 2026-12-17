import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../core/utils/presence_utils.dart';
import '../services/teacher_repository.dart';
import '../core/storage/hive_service.dart';
import 'teacher_home_controller.dart';

class NoteController extends GetxController {
  final TeacherRepository _repo = TeacherRepository.instance;

  final RxBool isLoading = true.obs;
  final RxString error = ''.obs;
  final RxBool isSaving = false.obs;

  final RxList<Map<String, dynamic>> affectations =
      <Map<String, dynamic>>[].obs;
  final RxInt selectedAffectationIndex = 0.obs;
  final RxInt selectedMatiereIndex = 0.obs;
  final RxList<Map<String, dynamic>> evaluations = <Map<String, dynamic>>[].obs;
  final RxList<Map<String, dynamic>> students = <Map<String, dynamic>>[].obs;

  /// Période des nouvelles évaluations (comme le front web) : TRIMESTRE/SEMESTRE + numéro.
  /// Le dernier choix est retenu ; à défaut, la période en cours d'après le mois.
  final RxString typePeriode = 'TRIMESTRE'.obs;
  final RxInt periode = 1.obs;

  static const _kTypePeriode = 'note_type_periode';
  static const _kPeriode = 'note_periode';

  /// Les notes sont stockées sur 20 par le back.
  static const double baremeServeur = 20;

  List<int> get periodesDisponibles =>
      typePeriode.value == 'SEMESTRE' ? [1, 2] : [1, 2, 3];

  void setTypePeriode(String value) {
    typePeriode.value = value;
    if (!periodesDisponibles.contains(periode.value)) {
      periode.value = _periodeParDefaut(value);
    }
    _savePeriode();
  }

  void setPeriode(int value) {
    periode.value = value;
    _savePeriode();
  }

  void _savePeriode() {
    HiveService.instance.saveCache(_kTypePeriode, typePeriode.value);
    HiveService.instance.saveCache(_kPeriode, periode.value);
  }

  void _restorePeriode() {
    final t = HiveService.instance.getCache(_kTypePeriode)?.toString();
    typePeriode.value = (t == 'SEMESTRE' || t == 'TRIMESTRE') ? t! : 'TRIMESTRE';
    final p = int.tryParse(HiveService.instance.getCache(_kPeriode)?.toString() ?? '');
    periode.value = (p != null && periodesDisponibles.contains(p))
        ? p
        : _periodeParDefaut(typePeriode.value);
  }

  /// Année scolaire de septembre à juin.
  int _periodeParDefaut(String type) {
    final m = DateTime.now().month;
    if (type == 'SEMESTRE') return (m >= 9 || m == 1) ? 1 : 2;
    if (m >= 9) return 1;
    if (m <= 3) return 2;
    return 3;
  }

  static String periodeLabel(String? type, dynamic numero) {
    if (numero == null) return '';
    return type == 'SEMESTRE' ? 'Semestre $numero' : 'Trimestre $numero';
  }

  Map<String, dynamic>? get selectedAffectation {
    if (affectations.isEmpty) return null;
    final i = selectedAffectationIndex.value.clamp(0, affectations.length - 1);
    return affectations[i];
  }

  int? get affectationId =>
      int.tryParse(selectedAffectation?['id']?.toString() ?? '');

  List<dynamic> get currentMatieres {
    final mats = selectedAffectation?['matieres'];
    return mats is List ? mats : [];
  }

  int? get matiereId {
    final mats = currentMatieres;
    if (mats.isNotEmpty) {
      final i = selectedMatiereIndex.value.clamp(0, mats.length - 1);
      return int.tryParse(mats[i]['id']?.toString() ?? '');
    }
    return null;
  }

  String get classeLabel =>
      selectedAffectation?['classe']?['nom']?.toString() ?? '—';

  String get matiereLabel {
    final mats = currentMatieres;
    if (mats.isNotEmpty) {
      final i = selectedMatiereIndex.value.clamp(0, mats.length - 1);
      return mats[i]['nom']?.toString() ?? '—';
    }
    return '—';
  }

  @override
  void onInit() {
    super.onInit();
    _restorePeriode();
    loadData();
  }

  Future<void> loadData() async {
    isLoading.value = true;
    error.value = '';
    try {
      final affs = await _repo.getAffectations();
      affectations.assignAll(
        affs.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList(),
      );
      if (affectations.isNotEmpty) {
        await loadNotes();
      }
    } catch (e) {
      error.value = 'Impossible de charger les notes : $e';
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> selectAffectation(int index) async {
    selectedAffectationIndex.value = index;
    selectedMatiereIndex.value = 0;
    await loadNotes();
  }

  Future<void> selectMatiere(int index) async {
    selectedMatiereIndex.value = index;
    await loadNotes();
  }

  Future<void> loadNotes() async {
    final affId = affectationId;
    final cId =
        int.tryParse(selectedAffectation?['classe']?['id']?.toString() ?? '');
    if (affId == null || cId == null) return;

    isLoading.value = true;
    try {
      final notes = await _repo.getNotesAffectation(affId);
      final grouped = <String, Map<String, dynamic>>{};
      final currentMatId = matiereId;

      for (final n in notes) {
        if (n is! Map) continue;

        final mId = n['matiere']?['id']?.toString();
        if (currentMatId != null &&
            mId != null &&
            mId != currentMatId.toString()) {
          continue;
        }

        final type = n['type']?.toString() ?? 'DEVOIR';
        var date = n['dateEvaluation']?.toString() ?? '';
        if (n['dateEvaluation'] is List) {
          final l = n['dateEvaluation'] as List;
          if (l.length >= 3) {
            date =
                '${l[0]}-${l[1].toString().padLeft(2, '0')}-${l[2].toString().padLeft(2, '0')}';
          }
        }
        final per = int.tryParse(n['periode']?.toString() ?? '');
        final typePer = n['typePeriode']?.toString();
        final key = '$type|$date|$typePer|$per';
        grouped.putIfAbsent(
          key,
          () => {
            'type': type,
            'date': date,
            'periode': per,
            'typePeriode': typePer,
            'dateLabel': [
              _formatDateLabel(date),
              periodeLabel(typePer, per),
            ].where((e) => e.isNotEmpty).join(' · '),
            'title': HiveService.instance
                    .getCache('titre_eval_${affId}_${type}_$date') ??
                _typeLabel(type),
            'noteMax': '20',
            'notes': <Map<String, dynamic>>[],
          },
        );
        (grouped[key]!['notes'] as List).add(Map<String, dynamic>.from(n));
      }

      evaluations.assignAll(grouped.values.toList()
        ..sort((a, b) => (b['date'] as String).compareTo(a['date'] as String)));
      evaluations.refresh();

      final etudiants = await _repo.getEtudiantsClasse(cId);
      students.assignAll(etudiants.map((e) {
        final map = Map<String, dynamic>.from(e as Map);
        final name = PresenceUtils.fullName(map);
        return {
          'id': int.tryParse(map['id']?.toString() ?? '') ?? 0,
          'name': name,
          'initial': PresenceUtils.initials(name),
          'note': '',
        };
      }));
    } catch (e) {
      error.value = '$e';
    } finally {
      isLoading.value = false;
    }
  }

  /// Publie les notes d'une nouvelle évaluation. Renvoie true si c'est enregistré.
  /// Les notes saisies sur [noteMax] sont ramenées sur 20 (barème du serveur).
  Future<bool> saveEvaluationNotes({
    required String title,
    required String type,
    required String dateIso,
    required double noteMax,
    required List<Map<String, dynamic>> studentNotes,
  }) async {
    final affId = affectationId;
    final matId = matiereId;
    if (affId == null || matId == null) return false;
    if (noteMax <= 0) {
      Get.snackbar('Erreur', 'La note maximale doit être supérieure à 0',
          snackPosition: SnackPosition.BOTTOM);
      return false;
    }

    final batch = <Map<String, dynamic>>[];
    for (final s in studentNotes) {
      final saisie = parseNote(s['note']);
      if (saisie == null) continue;
      if (saisie < 0 || saisie > noteMax) {
        Get.snackbar('Note invalide',
            '${s['name'] ?? 'Un élève'} : $saisie n\'est pas entre 0 et ${_fmt(noteMax)}',
            snackPosition: SnackPosition.BOTTOM);
        return false;
      }
      batch.add({
        'etudiantId': s['id'],
        'affectationId': affId,
        'matiereId': matId,
        'valeur': _surVingt(saisie, noteMax),
        'type': type,
        'periode': periode.value,
        'typePeriode': typePeriode.value,
        'dateEvaluation': dateIso,
      });
    }
    if (batch.isEmpty) {
      Get.snackbar('Info', 'Aucune note à enregistrer',
          snackPosition: SnackPosition.BOTTOM);
      return false;
    }

    isSaving.value = true;
    try {

      await _repo.saveNotesBatch(batch);

      // Sauvegarde du titre localement SEULEMENT en cas de succès
      if (title.isNotEmpty) {
        final key = 'titre_eval_${affId}_${type}_$dateIso';
        HiveService.instance.saveCache(key, title);
      }

      await loadNotes();
      Get.snackbar('Succès', 'Notes publiées avec succès',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: Colors.green,
          colorText: Colors.white);
      try {
        if (Get.isRegistered<TeacherHomeController>()) {
          Get.find<TeacherHomeController>().fetchDashboardData();
        }
      } catch (_) {}
      return true;
    } catch (e) {
      String errorMsg = e.toString();
      if (errorMsg.contains('Duplicate entry') ||
          errorMsg.contains('uk_note_unique') ||
          errorMsg.contains('DataIntegrityViolationException')) {
        errorMsg =
            "Une évaluation de ce type (ex: Devoir) existe déjà à cette date pour cette classe. Veuillez choisir une autre date ou un autre type.";
      } else {
        // Nettoyage de l'erreur brute pour la rendre plus lisible
        if (errorMsg.contains('"message":')) {
          final RegExp regex = RegExp(r'"message":"(.*?)"');
          final match = regex.firstMatch(errorMsg);
          if (match != null) {
            errorMsg = match.group(1) ?? errorMsg;
          }
        }
      }
      Get.snackbar('Attention', errorMsg,
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: Colors.orange.shade800,
          colorText: Colors.white,
          duration: const Duration(seconds: 5));
      return false;
    } finally {
      isSaving.value = false;
    }
  }

  List<Map<String, dynamic>> notesForEvaluation(Map<String, dynamic> eval) {
    final notes = eval['notes'] as List? ?? [];
    final byStudent = <int, Map<String, dynamic>>{};
    for (final n in notes) {
      if (n is! Map) continue;
      final etu = n['etudiant'];
      if (etu is Map) {
        final id = int.tryParse(etu['id']?.toString() ?? '');
        if (id != null) byStudent[id] = Map<String, dynamic>.from(n);
      }
    }

    return students.map((s) {
      final existing = byStudent[s['id'] as int];
      return {
        ...s,
        'note': existing != null ? existing['valeur']?.toString() ?? '' : '',
        'noteId': existing?['id'],
      };
    }).toList();
  }

  /// Modifie les notes déjà publiées d'une évaluation existante (édition),
  /// et crée une note pour les étudiants qui n'en avaient pas encore.
  Future<bool> updateEvaluationNotes({
    required Map<String, dynamic> eval,
    required List<Map<String, dynamic>> studentNotes,
  }) async {
    final affId = affectationId;
    final matId = matiereId;
    if (affId == null || matId == null) return false;
    for (final s in studentNotes) {
      final v = parseNote(s['note']);
      if (v != null && (v < 0 || v > baremeServeur)) {
        Get.snackbar('Note invalide', '$v n\'est pas entre 0 et 20',
            snackPosition: SnackPosition.BOTTOM);
        return false;
      }
    }

    isSaving.value = true;
    try {
      final type = eval['type']?.toString() ?? 'DEVOIR';
      final dateIso = eval['date']?.toString() ?? '';
      final existingByStudentId = <int, Map<String, dynamic>>{
        for (final n in notesForEvaluation(eval)) (n['id'] as int): n,
      };

      for (final s in studentNotes) {
        final studentId = s['id'] as int;
        final existing = existingByStudentId[studentId];
        final noteId = existing?['noteId'] as int?;
        final valeurStr = s['note']?.toString().trim() ?? '';
        final valeur = parseNote(valeurStr);

        if (noteId != null) {
          if (valeur == null) continue;
          final currentValeurStr = existing?['note']?.toString() ?? '';
          if (currentValeurStr == valeurStr) continue;
          await _repo.updateNote(noteId, valeur, type);
        } else if (valeur != null) {
          await _repo.saveNotesBatch([
            {
              'etudiantId': studentId,
              'affectationId': affId,
              'matiereId': matId,
              'valeur': valeur,
              'type': type,
              // Même période que l'évaluation existante
              'periode': eval['periode'] ?? periode.value,
              'typePeriode': eval['typePeriode'] ?? typePeriode.value,
              'dateEvaluation': dateIso,
            }
          ]);
        }
      }

      await loadNotes();
      Get.snackbar('Succès', 'Notes mises à jour',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: Colors.green,
          colorText: Colors.white);
      return true;
    } catch (e) {
      String errorMsg = e.toString();
      if (errorMsg.contains('"message":')) {
        final RegExp regex = RegExp(r'"message":"(.*?)"');
        final match = regex.firstMatch(errorMsg);
        if (match != null) {
          errorMsg = match.group(1) ?? errorMsg;
        }
      }
      Get.snackbar('Attention', errorMsg,
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: Colors.orange.shade800,
          colorText: Colors.white,
          duration: const Duration(seconds: 5));
      return false;
    } finally {
      isSaving.value = false;
    }
  }

  Future<void> deleteNote(int noteId) async {
    try {
      await _repo.deleteNote(noteId);
      await loadNotes();
      Get.snackbar('Succès', 'Note supprimée',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: Colors.green,
          colorText: Colors.white);
    } catch (e) {
      Get.snackbar('Erreur', 'Impossible de supprimer la note : $e',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: Colors.red,
          colorText: Colors.white);
    }
  }

  String _formatDateLabel(String iso) {
    if (iso.isEmpty) return '';
    try {
      final d = DateTime.parse(iso);
      const mois = [
        'Janvier',
        'Février',
        'Mars',
        'Avril',
        'Mai',
        'Juin',
        'Juillet',
        'Août',
        'Septembre',
        'Octobre',
        'Novembre',
        'Décembre'
      ];
      return '${d.day} ${mois[d.month - 1]} ${d.year}';
    } catch (_) {
      return iso;
    }
  }

  String _typeLabel(String type) {
    switch (type) {
      case 'DEVOIR':
        return 'Devoir';
      case 'EXAMEN':
        return 'Examen';
      case 'INTERROGATION':
        return 'Interrogation';
      case 'PARTICIPATION':
        return 'Participation';
      case 'COMPOSITION':
        return 'Composition';
      case 'TP':
        return 'TP';
      default:
        return type;
    }
  }

  String typeLabel(String type) => _typeLabel(type);

  /// Accepte "12,5" comme "12.5".
  static double? parseNote(dynamic v) =>
      double.tryParse(v?.toString().trim().replaceAll(',', '.') ?? '');

  double _surVingt(double saisie, double noteMax) {
    if (noteMax == baremeServeur) return saisie;
    final v = saisie * baremeServeur / noteMax;
    return (v * 100).round() / 100; // 2 décimales
  }

  String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();
}
