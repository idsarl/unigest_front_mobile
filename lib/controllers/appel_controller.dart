import 'package:get/get.dart';
import '../core/utils/presence_utils.dart';
import '../services/teacher_repository.dart';
import 'teacher_home_controller.dart';

class AppelController extends GetxController {
  final TeacherRepository _repo = TeacherRepository.instance;

  final RxBool isLoading = true.obs;
  final RxString error = ''.obs;
  final RxBool isSaving = false.obs;
  final RxBool isAppelSaved = false.obs;

  final RxList<Map<String, dynamic>> affectations =
      <Map<String, dynamic>>[].obs;
  final RxInt selectedAffectationIndex = 0.obs;
  final RxInt selectedMatiereIndex = 0.obs;
  final RxList<Map<String, dynamic>> students = <Map<String, dynamic>>[].obs;
  final RxMap<String, dynamic> resume = <String, dynamic>{}.obs;
  final RxnInt seanceId = RxnInt();
  final RxString searchQuery = ''.obs;

  /// Message affiché quand aucune séance n'existe encore pour la sélection.
  final RxString infoSeance = ''.obs;

  /// Créneaux du jour de l'enseignant : {affectationId, matiere, heureDebut, heureFin}.
  final List<Map<String, dynamic>> _creneauxDuJour = [];

  /// Créneau du jour sans séance créée : la séance sera créée à l'enregistrement.
  final Rxn<Map<String, dynamic>> _creneauEnAttente = Rxn<Map<String, dynamic>>();

  /// L'appel peut être enregistré s'il y a une séance, ou un cours prévu aujourd'hui.
  bool get canSave => seanceId.value != null || _creneauEnAttente.value != null;

  Map<String, dynamic>? get selectedAffectation {
    if (affectations.isEmpty) return null;
    final i = selectedAffectationIndex.value.clamp(0, affectations.length - 1);
    return affectations[i];
  }

  String get classeLabel =>
      selectedAffectation?['classe']?['nom']?.toString() ?? '—';

  List<dynamic> get currentMatieres {
    final mats = selectedAffectation?['matieres'];
    return mats is List ? mats : [];
  }

  String get matiereLabel {
    final mats = currentMatieres;
    if (mats.isNotEmpty) {
      final i = selectedMatiereIndex.value.clamp(0, mats.length - 1);
      return mats[i]['nom']?.toString() ?? '—';
    }
    return '—';
  }

  int? get classeId {
    final c = selectedAffectation?['classe'];
    if (c is Map) return int.tryParse(c['id']?.toString() ?? '');
    return null;
  }

  List<Map<String, dynamic>> get filteredStudents {
    final q = searchQuery.value.trim().toLowerCase();
    if (q.isEmpty) return students;
    return students
        .where((s) => (s['name'] as String).toLowerCase().contains(q))
        .toList();
  }

  @override
  void onInit() {
    super.onInit();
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

      // Essayer de trouver la séance actuelle/prochaine via l'emploi du temps
      if (affectations.isNotEmpty) {
        final emploisDuJour =
            await _repo.getEmploisDuTempsParDate(DateTime.now());
        final now = DateTime.now();
        final currentMins = now.hour * 60 + now.minute;

        Map<String, dynamic>? currentEmploi;
        int? currentAffectationId;

        // Réponse du back : [{emploiDuTemps: {...}, seance: {...}|null, affectationId}]
        _creneauxDuJour.clear();
        for (final item in emploisDuJour) {
          if (item is! Map || item['emploiDuTemps'] is! Map) continue;
          final emploi = Map<String, dynamic>.from(item['emploiDuTemps'] as Map);
          _creneauxDuJour.add({
            'affectationId':
                int.tryParse(item['affectationId']?.toString() ?? ''),
            'matiere': (emploi['matiere'] as Map?)?['nom']?.toString(),
            'heureDebut': emploi['heureDebut']?.toString(),
            'heureFin': emploi['heureFin']?.toString(),
          });
        }

        for (final e in emploisDuJour) {
          if (e is! Map || e['emploiDuTemps'] is! Map) continue;
          final map = Map<String, dynamic>.from(e['emploiDuTemps'] as Map);
          final affIdCreneau = int.tryParse(e['affectationId']?.toString() ?? '');
          final startStr = map['heureDebut']?.toString();
          final endStr = map['heureFin']?.toString();
          if (startStr != null && endStr != null) {
            try {
              final p1 = startStr.split(':');
              final p2 = endStr.split(':');
              final startMins = int.parse(p1[0]) * 60 + int.parse(p1[1]);
              final endMins = int.parse(p2[0]) * 60 + int.parse(p2[1]);
              final crossesMidnight = endMins < startMins;
              final isCurrent = crossesMidnight
                  ? (currentMins >= startMins || currentMins <= endMins)
                  : (currentMins >= startMins && currentMins <= endMins);
              if (isCurrent) {
                currentEmploi = map;
                currentAffectationId = affIdCreneau;
                break;
              } else if (currentMins < startMins) {
                // Sinon, le prochain cours de la journée
                if (currentEmploi == null) {
                  currentEmploi = map;
                  currentAffectationId = affIdCreneau;
                }
              }
            } catch (_) {}
          }
        }

        if (currentEmploi != null) {
          final classeMap = currentEmploi['classe'] as Map?;
          final matiereMap = currentEmploi['matiere'] as Map?;
          final cId = classeMap?['id']?.toString();
          final matNom = matiereMap?['nom']?.toString();

          if (cId != null || currentAffectationId != null) {
            // Priorité à l'affectation du créneau, sinon la classe
            var index = currentAffectationId == null
                ? -1
                : affectations.indexWhere(
                    (a) => a['id']?.toString() == currentAffectationId.toString());
            if (index == -1 && cId != null) {
              index = affectations.indexWhere((a) {
                final aC = a['classe'];
                return aC is Map && aC['id']?.toString() == cId;
              });
            }
            if (index != -1) {
              selectedAffectationIndex.value = index;
              // Selectionner la matiere si possible
              if (matNom != null) {
                final mats = currentMatieres;
                final matIndex =
                    mats.indexWhere((m) => m['nom']?.toString() == matNom);
                if (matIndex != -1) {
                  selectedMatiereIndex.value = matIndex;
                }
              }
            }
          }
        }

        // Ne pas remettre la matière à 0 : elle vient d'être choisie d'après le créneau
        isAppelSaved.value = false;
        await _loadAppelForCurrentSelection();
      }
    } catch (e) {
      error.value = 'Impossible de charger les données : $e';
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> selectMatiere(int index) async {
    selectedMatiereIndex.value = index;
    isAppelSaved.value = false; // Réinitialise le statut d'enregistrement
    await _loadAppelForCurrentSelection();
  }

  Future<void> selectAffectation(int index) async {
    if (affectations.isEmpty) return;
    selectedAffectationIndex.value = index.clamp(0, affectations.length - 1);
    selectedMatiereIndex.value = 0;
    isAppelSaved.value = false; // Réinitialise le statut d'enregistrement
    await _loadAppelForCurrentSelection();
  }

  Future<void> _loadAppelForCurrentSelection() async {
    final aff = selectedAffectation;
    if (aff == null) return;
    final affId = int.tryParse(aff['id']?.toString() ?? '');
    final cId = classeId;
    if (affId == null || cId == null) return;

    isLoading.value = true;
    error.value = '';
    try {
      final matiereNom = matiereLabel == '—' ? '' : matiereLabel;

      final seances =
          await _repo.getSeancesAffectationDate(affId, DateTime.now());

      // Seulement les séances de cette matière (jamais celle d'une autre matière)
      final candidates = seances
          .whereType<Map>()
          .where((s) => matiereNom.isEmpty || s['matiere'] == matiereNom)
          .toList();
      final creneaux = _creneauxDuJour
          .where((c) =>
              c['affectationId'] == affId &&
              (matiereNom.isEmpty || c['matiere'] == matiereNom))
          .toList();
      final creneau = _creneauCourant(creneaux);

      Map? chosen = candidates.firstWhereOrNull((s) => s['statut'] == 'EN_COURS');
      if (chosen == null && creneau != null) {
        final h = _hhmm(creneau['heureDebut']?.toString());
        chosen = candidates
            .firstWhereOrNull((s) => _hhmm(s['heureDebut']?.toString()) == h);
      }
      chosen ??= candidates.firstOrNull;

      final sid = int.tryParse(chosen?['id']?.toString() ?? '');
      seanceId.value = sid;
      // Pas de séance créée à l'ouverture de l'onglet : seulement à l'enregistrement.
      _creneauEnAttente.value = sid == null ? creneau : null;
      if (sid != null) {
        infoSeance.value = '';
      } else if (creneau != null) {
        infoSeance.value =
            'Cours prévu à ${_hhmm(creneau['heureDebut']?.toString())} : la séance sera créée à l\'enregistrement de l\'appel.';
      } else {
        infoSeance.value =
            'Pas de cours prévu aujourd\'hui pour cette classe et cette matière : l\'appel ne peut pas être enregistré.';
      }

      final etudiants = await _repo.getEtudiantsClasse(cId);
      final appels =
          sid != null ? await _repo.getAppelsSeance(sid) : <dynamic>[];

      final appelParEtudiant = <int, Map<String, dynamic>>{};
      for (final a in appels) {
        if (a is! Map) continue;
        final etu = a['etudiant'];
        if (etu is Map) {
          final eid = int.tryParse(etu['id']?.toString() ?? '');
          if (eid != null) appelParEtudiant[eid] = Map<String, dynamic>.from(a);
        }
      }

      students.assignAll(etudiants.map((e) {
        final map = Map<String, dynamic>.from(e as Map);
        final id = int.tryParse(map['id']?.toString() ?? '') ?? 0;
        final name = PresenceUtils.fullName(map);
        final existing = appelParEtudiant[id];
        return {
          'id': id,
          'name': name,
          'initial': PresenceUtils.initials(name),
          'status': existing != null
              ? PresenceUtils.fromApi(existing['statut']?.toString())
              : 'Présent',
          'appelId': existing != null
              ? int.tryParse(existing['id']?.toString() ?? '')
              : null,
          'motif': existing?['motif'],
        };
      }));

      // Vérifie si tous les étudiants ont déjà un appel enregistré
      final allHaveAppelId = students.every((s) => s['appelId'] != null);
      isAppelSaved.value = allHaveAppelId;

      resume.value = await _repo.getResumeClasse(cId, seanceId: sid);
    } catch (e) {
      error.value = 'Erreur chargement appel : $e';
    } finally {
      isLoading.value = false;
    }
  }

  void updateStudentStatus(int studentId, String status) {
    final i = students.indexWhere((s) => s['id'] == studentId);
    if (i >= 0) {
      students[i] = {...students[i], 'status': status};
      students.refresh();
      isAppelSaved.value = false; // Réactive le bouton si le statut change
    }
  }

  Future<void> saveAppels() async {
    var sid = seanceId.value;
    if (sid == null && _creneauEnAttente.value == null) {
      Get.snackbar('Appel impossible', infoSeance.value,
          snackPosition: SnackPosition.BOTTOM);
      return;
    }
    isSaving.value = true;
    try {
      if (sid == null) {
        // Cours prévu aujourd'hui sans séance encore créée : on la crée à l'heure du créneau.
        final aff = selectedAffectation;
        final affId = int.tryParse(aff?['id']?.toString() ?? '');
        final created = await _repo.demarrerSeance(
          affId!,
          matiereLabel == '—' ? '' : matiereLabel,
          heureDebut: _hhmm(_creneauEnAttente.value!['heureDebut']?.toString()),
        );
        sid = int.tryParse(created['id']?.toString() ?? '');
        if (sid == null) throw Exception('Séance non créée par le serveur');
        seanceId.value = sid;
        _creneauEnAttente.value = null;
        infoSeance.value = '';
      }
      final enAttente =
          await _repo.saveAppels(seanceId: sid, students: students.toList());
      if (enAttente) {
        // Hors ligne : l'appel partira à la reconnexion
        isAppelSaved.value = true;
        Get.snackbar('Hors ligne',
            'Appel enregistré sur le téléphone : il sera envoyé dès le retour de la connexion.',
            snackPosition: SnackPosition.BOTTOM);
        return;
      }
      final cId = classeId;
      if (cId != null) {
        resume.value = await _repo.getResumeClasse(cId, seanceId: sid);
        final appels = await _repo.getAppelsSeance(sid);
        for (final s in students) {
          final match = appels.cast<Map?>().firstWhere(
                (a) =>
                    a != null &&
                    (a['etudiant'] as Map?)?['id']?.toString() ==
                        s['id'].toString(),
                orElse: () => null,
              );
          if (match != null) {
            s['appelId'] = int.tryParse(match['id']?.toString() ?? '');
          }
        }
        students.refresh();
      }
      isAppelSaved.value = true; // Marque l'appel comme enregistré
      Get.snackbar('Succès', 'Appel enregistré',
          snackPosition: SnackPosition.BOTTOM);
      try {
        if (Get.isRegistered<TeacherHomeController>()) {
          Get.find<TeacherHomeController>().fetchDashboardData();
        }
      } catch (_) {}
    } catch (e) {
      Get.snackbar('Erreur', '$e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isSaving.value = false;
    }
  }

  Future<void> justifyAppel(int studentId, String motif) async {
    final s = students.firstWhereOrNull((e) => e['id'] == studentId);
    final appelId = s?['appelId'] as int?;
    if (appelId == null) {
      Get.snackbar('Info', 'Enregistrez d\'abord l\'appel',
          snackPosition: SnackPosition.BOTTOM);
      return;
    }
    try {
      await _repo.justifierAppel(appelId, motif);
      // Garder le motif en local : sinon le prochain enregistrement l'effacerait
      final i = students.indexWhere((e) => e['id'] == studentId);
      if (i >= 0) {
        students[i] = {...students[i], 'motif': motif};
        students.refresh();
      }
      Get.snackbar('Succès', 'Absence justifiée',
          snackPosition: SnackPosition.BOTTOM);
    } catch (e) {
      Get.snackbar('Erreur', '$e', snackPosition: SnackPosition.BOTTOM);
    }
  }

  /// Créneau en cours, sinon le prochain, sinon le premier de la journée.
  Map<String, dynamic>? _creneauCourant(List<Map<String, dynamic>> creneaux) {
    if (creneaux.isEmpty) return null;
    final now = DateTime.now();
    final mins = now.hour * 60 + now.minute;
    int? toMins(String? h) {
      final p = h?.split(':');
      if (p == null || p.length < 2) return null;
      final hh = int.tryParse(p[0]), mm = int.tryParse(p[1]);
      return (hh == null || mm == null) ? null : hh * 60 + mm;
    }

    for (final c in creneaux) {
      final d = toMins(c['heureDebut']?.toString());
      final f = toMins(c['heureFin']?.toString());
      if (d != null && f != null && mins >= d && mins <= f) return c;
    }
    for (final c in creneaux) {
      final d = toMins(c['heureDebut']?.toString());
      if (d != null && mins < d) return c;
    }
    return creneaux.first;
  }

  /// "08:00:00" -> "08:00"
  String? _hhmm(String? heure) {
    if (heure == null || heure.isEmpty) return null;
    final p = heure.split(':');
    return p.length >= 2 ? '${p[0]}:${p[1]}' : heure;
  }
}
