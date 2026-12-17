import 'package:get/get.dart';
import '../../../core/state_management/getx_helpers.dart';
import '../../../core/services/notes_service.dart';
import '../../../core/services/api_service.dart';
import '../../../models/note_model.dart';
import '../../../models/emploi_model.dart';
import '../../../models/absence_model.dart';
import '../../../models/notification_model.dart';
import '../../../models/bulletin_model.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../core/services/emploi_service.dart';
import '../../../core/services/absences_service.dart';
import '../../../core/services/notifications_service.dart';
import '../../../core/services/bulletin_service.dart';
import '../../../services/storage_service.dart';

class StudentHomeController extends BaseController {
  // Observables
  final RxInt currentIndex = 0.obs;
  final RxList<NoteModel> notes = <NoteModel>[].obs;
  final RxList<EmploiModel> emploiDuTemps = <EmploiModel>[].obs;
  final RxList<AbsenceModel> absences = <AbsenceModel>[].obs;
  final RxList<NotificationModel> notifications = <NotificationModel>[].obs;
  final RxList<BulletinModel> bulletins = <BulletinModel>[].obs;
  final RxBool isDownloadingBulletin = false.obs;

  final RxDouble moyenneGenerale = 0.0.obs;
  final RxMap<int, double> moyennesParTrimestre =
      <int, double>{1: 0.0, 2: 0.0, 3: 0.0}.obs;
  final RxDouble moyenneRecente = 0.0.obs;
  final RxInt trimestreRecent = 1.obs;
  final RxInt selectedTrimestre = 0.obs; // 0 = tous les trimestres
  final RxInt unreadCount = 0.obs;
  final RxString studentFullName = ''.obs;
  final RxString studentMatricule = ''.obs;
  final RxString studentEmail = ''.obs;
  final RxString studentPhone = ''.obs;
  final RxString studentBirthDate = ''.obs;
  final RxString studentClassName = ''.obs;
  final RxInt studentClassId = 0.obs;
  final RxString studentSchoolYear = ''.obs;
  final RxString studentParentName = ''.obs;
  final RxString studentParentAddress = ''.obs;

  @override
  void onInit() {
    super.onInit();
    loadData();
  }

  Future<void> loadData() async {
    setLoading(true);
    try {
      final authController = Get.find<AuthController>();
      final studentId = authController.userId.value;

      // Charger les données depuis le backend
      await loadStudentProfile(studentId);
      await _loadDataFromBackend(studentId);

      clearError();
    } catch (e) {
      setError(e.toString());
      // Ne jamais masquer une panne API avec des donnees fictives. L'ecran
      // conserve un etat vide et affiche l'erreur geree par BaseController.
      notes.clear();
      emploiDuTemps.clear();
      absences.clear();
      notifications.clear();
      moyenneGenerale.value = 0;
      moyenneRecente.value = 0;
      moyennesParTrimestre.assignAll({1: 0, 2: 0, 3: 0});
      unreadCount.value = 0;
    } finally {
      setLoading(false);
    }
  }

  /// Avertissement si une partie des données n'a pas pu être chargée
  /// (les autres restent affichées).
  final RxString avertissement = ''.obs;

  Future<void> _loadDataFromBackend(int studentId) async {
    final echecs = <String>[];

    // Chaque bloc est indépendant : une panne sur l'un ne vide pas les autres.
    Future<void> charger(String nom, Future<void> Function() action) async {
      try {
        await action();
      } catch (_) {
        echecs.add(nom);
      }
    }

    await Future.wait([
      charger('notes', () async {
        notes.value = await NotesService.getNotesByStudentId(studentId);
      }),
      charger('emploi du temps', () async {
        emploiDuTemps.value = await EmploiService.getEmploiDuTemps(
          studentClassName.value,
          studentId,
          classId: studentClassId.value,
        );
      }),
      charger('absences', () async {
        absences.value =
            await AbsencesService.getAbsencesByStudentId(studentId);
      }),
    ]);

    try {
      bulletins.value = await BulletinService.getBulletinsByStudentId(studentId);
    } catch (_) {
      // Aucun bulletin encore généré : pas une erreur pour l'élève.
      bulletins.clear();
    }

    try {
      notifications.value = NotificationsService.buildStudentNotifications(
        notes: notes,
        absences: absences,
        childName: studentFullName.value,
      );
      unreadCount.value = notifications.where((n) => !n.isRead).length;
    } catch (_) {
      notifications.clear();
      unreadCount.value = 0;
    }

    // Moyennes officielles du back (même calcul que le bulletin)
    moyennesParTrimestre.assignAll({1: 0.0, 2: 0.0, 3: 0.0});
    moyenneGenerale.value = 0;
    moyenneRecente.value = 0;
    if (notes.isNotEmpty) {
      await charger('moyennes', () async {
        final moyennes =
            await NotesService.moyennesOfficielles(studentId, notes);
        moyennesParTrimestre.addAll(moyennes);
        if (moyennes.isNotEmpty) {
          moyenneGenerale.value =
              moyennes.values.reduce((a, b) => a + b) / moyennes.length;
          final dernier = moyennes.keys.reduce((a, b) => a > b ? a : b);
          trimestreRecent.value = dernier;
          moyenneRecente.value = moyennes[dernier] ?? 0.0;
          if (selectedTrimestre.value == 0) selectedTrimestre.value = dernier;
        }
      });
    }

    avertissement.value = echecs.isEmpty
        ? ''
        : 'Impossible de charger : ${echecs.join(', ')}. Tirez vers le bas pour réessayer.';
    if (echecs.length >= 3) {
      throw Exception('Serveur injoignable');
    }
  }

  /// Type de période des notes (TRIMESTRE ou SEMESTRE) pour les libellés.
  String get typePeriode => NotesService.typePeriodeDominant(notes);

  Future<void> loadStudentProfile(int studentId) async {
    if (studentId == 0) return;

    try {
      final results = await Future.wait([
        ApiService.get('/etudiants/$studentId'),
        ApiService.get('/inscriptions/etudiant/$studentId'),
      ]);

      final studentJson =
          ApiService.decodeJson(results[0]) as Map<String, dynamic>;
      final inscriptionsJson =
          ApiService.decodeJson(results[1]) as List<dynamic>;

      final firstName = studentJson['prenom']?.toString() ?? '';
      final lastName = studentJson['nom']?.toString() ?? '';
      studentFullName.value = [firstName, lastName]
          .where((part) => part.trim().isNotEmpty)
          .join(' ');
      studentMatricule.value = studentJson['matricule']?.toString() ?? '';
      studentEmail.value = studentJson['email']?.toString() ?? '';
      studentPhone.value = studentJson['telephone']?.toString() ?? '';
      studentBirthDate.value = studentJson['dateNaissance']?.toString() ?? '';

      final parent = studentJson['parent'];
      if (parent is Map<String, dynamic>) {
        final parentFirstName = parent['prenom']?.toString() ?? '';
        final parentLastName = parent['nom']?.toString() ?? '';
        studentParentName.value = [parentFirstName, parentLastName]
            .where((part) => part.trim().isNotEmpty)
            .join(' ');
        studentParentAddress.value = parent['adresse']?.toString() ?? '';
      }

      if (inscriptionsJson.isNotEmpty) {
        // Inscription de l'année active, sinon la plus récente
        final inscription = (inscriptionsJson.cast<Map<String, dynamic>>().firstWhereOrNull(
                  (i) =>
                      (i['anneeScolaire'] as Map?)?['active'] == true &&
                      (i['statut'] == null || i['statut'] == 'INSCRIT'),
                ) ??
            inscriptionsJson.first) as Map<String, dynamic>;
        final classe = inscription['classe'];
        final anneeScolaire = inscription['anneeScolaire'];

        if (classe is Map<String, dynamic>) {
          studentClassName.value = classe['nom']?.toString() ?? '';
          studentClassId.value =
              int.tryParse(classe['id']?.toString() ?? '') ?? 0;
        }

        if (anneeScolaire is Map<String, dynamic>) {
          studentSchoolYear.value = anneeScolaire['libelle']?.toString() ?? '';
        }
      }
    } catch (e) {
      throw Exception('Erreur lors du chargement du profil: $e');
    }
  }

  List<NoteModel> get notesForSelectedTrimestre {
    if (selectedTrimestre.value == 0) return notes;
    final type = typePeriode;
    return notes
        .where((n) => n.trimestre == selectedTrimestre.value && n.typePeriode == type)
        .toList();
  }

  void selectTrimestre(int trimestre) {
    selectedTrimestre.value =
        selectedTrimestre.value == trimestre ? 0 : trimestre;
  }

  void changeTab(int index) {
    currentIndex.value = index;
  }

  void markAllAsRead() {
    for (var notification in notifications) {
      if (!notification.isRead) {
        notifications[notifications.indexOf(notification)] = NotificationModel(
          id: notification.id,
          title: notification.title,
          message: notification.message,
          timestamp: notification.timestamp,
          type: notification.type,
          isRead: true,
          childId: notification.childId,
          childName: notification.childName,
        );
      }
    }
    unreadCount.value = 0;
    NotificationsService.markManyAsRead(notifications.map((n) => n.id));
  }

  void markNotificationAsRead(String notificationId) {
    final index = notifications.indexWhere((item) => item.id == notificationId);
    if (index == -1 || notifications[index].isRead) return;

    final notification = notifications[index];
    notifications[index] = NotificationModel(
      id: notification.id,
      title: notification.title,
      message: notification.message,
      timestamp: notification.timestamp,
      type: notification.type,
      isRead: true,
      childId: notification.childId,
      childName: notification.childName,
    );
    unreadCount.value = notifications.where((n) => !n.isRead).length;
    NotificationsService.markAsRead(notificationId);
  }

  Future<void> downloadBulletinPdf(BulletinModel bulletin) async {
    if (isDownloadingBulletin.value) return;
    isDownloadingBulletin.value = true;
    try {
      final fileName =
          'bulletin_${bulletin.periodeLabel.replaceAll(' ', '_')}.pdf';
      await BulletinService.downloadAndOpenPdf(bulletin.id, fileName);
    } catch (e) {
      // Message visible (l'erreur d'écran n'est affichée que si rien n'est chargé)
      Get.snackbar('Téléchargement impossible',
          'Le bulletin n\'a pas pu être téléchargé. Vérifiez votre connexion.',
          snackPosition: SnackPosition.BOTTOM);
    } finally {
      isDownloadingBulletin.value = false;
    }
  }

  Future<void> logout() async {
    try {
      await StorageService.logout();
      final authController = Get.find<AuthController>();
      await authController.logout();
    } catch (e) {
      Get.offAllNamed('/auth');
    }
  }
}
