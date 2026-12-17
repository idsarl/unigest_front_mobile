import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:stomp_dart_client/stomp.dart';
import 'package:stomp_dart_client/stomp_config.dart';
import '../../../core/config/app_config.dart';
import '../../../core/session/app_session.dart';
import '../../../core/state_management/getx_helpers.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/notes_service.dart';
import '../../../core/services/absences_service.dart';
import '../../../core/services/emploi_service.dart';
import '../../../core/services/messages_service.dart';
import '../../../core/services/bulletin_service.dart';
import '../../../core/services/paiement_service.dart';
import '../../../models/child_model.dart';
import '../../../models/note_model.dart';
import '../../../models/absence_model.dart';
import '../../../models/emploi_model.dart';
import '../../../models/message_model.dart';
import '../../../models/teacher_model.dart';
import '../../../models/bulletin_model.dart';
import '../../../models/paiement_model.dart';
import '../../auth/controllers/auth_controller.dart';

class ChildDetailsController extends BaseController
    with GetTickerProviderStateMixin {
  final Rx<ChildModel?> child = Rx<ChildModel?>(null);
  final RxInt selectedTab = 0.obs;
  final RxList<NoteModel> notes = <NoteModel>[].obs;
  final RxDouble generalAverage = 0.0.obs;
  final RxList<AbsenceModel> absences = <AbsenceModel>[].obs;
  final RxList<EmploiModel> emploiDuTemps = <EmploiModel>[].obs;
  final RxList<MessageModel> messages = <MessageModel>[].obs;
  final RxList<TeacherModel> teachers = <TeacherModel>[].obs;
  final Rx<TeacherModel?> selectedTeacher = Rx<TeacherModel?>(null);
  final RxString messageText = ''.obs;
  final RxList<BulletinModel> bulletins = <BulletinModel>[].obs;
  final RxBool isDownloadingBulletin = false.obs;
  final RxList<PaiementModel> paiements = <PaiementModel>[].obs;
  final Rx<PaiementResumeModel?> paiementResume = Rx<PaiementResumeModel?>(null);

  /// Chargement de la conversation seulement (sans masquer tout l'écran).
  final RxBool isLoadingMessages = false.obs;
  final RxBool isSendingMessage = false.obs;

  /// Une partie des données n'a pas pu être chargée (les autres restent affichées).
  final RxString avertissement = ''.obs;

  /// Champ de saisie du message (vidé après l'envoi).
  final TextEditingController messageController = TextEditingController();

  late TabController tabController;
  StompClient? _stomp;

  int get _childId => int.tryParse(child.value?.id ?? '') ?? 0;
  int get _parentId => Get.find<AuthController>().userId.value;

  @override
  void onInit() {
    super.onInit();
    tabController = TabController(length: 6, vsync: this);
    if (Get.arguments != null) {
      child.value = Get.arguments as ChildModel;
      loadAllData();
    }
    _connectTempsReel();
  }

  @override
  void onClose() {
    _stomp?.deactivate();
    messageController.dispose();
    tabController.dispose();
    super.onClose();
  }

  Future<void> loadAllData() async {
    setLoading(true);
    final echecs = <String>[];
    Future<void> charger(String nom, Future<void> Function() action) async {
      try {
        await action();
      } catch (_) {
        echecs.add(nom);
      }
    }

    try {
      final childIdVal = _childId;
      final className = child.value?.className ?? '';
      final classId = int.tryParse(child.value?.classId ?? '');

      if (childIdVal != 0) {
        // Chaque bloc est indépendant : une panne sur l'un ne vide pas les autres.
        await Future.wait([
          charger('notes', () => _chargerNotes(childIdVal)),
          charger('absences', () async {
            absences.value =
                await AbsencesService.getAbsencesByStudentId(childIdVal);
          }),
          charger('emploi du temps', () async {
            emploiDuTemps.value = await EmploiService.getEmploiDuTemps(
              className,
              childIdVal,
              classId: classId,
            );
          }),
        ]);
      }

      // Enseignants, bulletins, paiements : ne bloquent pas le reste.
      await Future.wait([
        charger('enseignants', loadTeachers),
        loadBulletins(),
        loadPaiements(),
      ]);

      avertissement.value = echecs.isEmpty
          ? ''
          : 'Impossible de charger : ${echecs.join(', ')}. Tirez vers le bas pour réessayer.';
      if (echecs.length >= 3) {
        setError('Serveur injoignable');
      } else {
        clearError();
      }
    } finally {
      setLoading(false);
    }
  }

  /// Notes + moyenne générale officielle (back) : moyenne des périodes,
  /// chacune calculée comme sur le bulletin.
  Future<void> _chargerNotes(int childIdVal) async {
    notes.value = await NotesService.getNotesByStudentId(childIdVal);
    generalAverage.value = 0.0;
    if (notes.isEmpty) return;
    final moyennes = await NotesService.moyennesOfficielles(childIdVal, notes);
    if (moyennes.isNotEmpty) {
      final m = moyennes.values.reduce((a, b) => a + b) / moyennes.length;
      generalAverage.value = double.parse(m.toStringAsFixed(2));
    }
  }

  Future<void> loadNotes() async {
    try {
      if (_childId != 0) await _chargerNotes(_childId);
      clearError();
    } catch (e) {
      Get.snackbar('Notes', 'Chargement impossible. Vérifiez votre connexion.',
          snackPosition: SnackPosition.BOTTOM);
    }
  }

  Map<String, double> getSubjectAverages() {
    final Map<String, List<double>> subjectNotes = {};

    for (var note in notes) {
      subjectNotes.putIfAbsent(note.subject, () => []).add(note.value);
    }

    final Map<String, double> averages = {};
    subjectNotes.forEach((subject, values) {
      final sum = values.reduce((a, b) => a + b);
      averages[subject] =
          double.parse((sum / values.length).toStringAsFixed(2));
    });

    return averages;
  }

  Future<void> loadAbsences() async {
    try {
      if (_childId != 0) {
        absences.value = await AbsencesService.getAbsencesByStudentId(_childId);
      }
    } catch (_) {
      Get.snackbar('Absences', 'Chargement impossible. Vérifiez votre connexion.',
          snackPosition: SnackPosition.BOTTOM);
    }
  }

  Future<void> loadEmploiDuTemps() async {
    try {
      final className = child.value?.className ?? '';
      final classId = int.tryParse(child.value?.classId ?? '');
      if (_childId != 0) {
        emploiDuTemps.value = await EmploiService.getEmploiDuTemps(
          className,
          _childId,
          classId: classId,
        );
      }
    } catch (_) {
      Get.snackbar('Emploi du temps',
          'Chargement impossible. Vérifiez votre connexion.',
          snackPosition: SnackPosition.BOTTOM);
    }
  }

  /// Enseignants de la classe de l'enfant (d'après son emploi du temps),
  /// et non tous les enseignants de l'école.
  Future<void> loadTeachers() async {
    final classId = int.tryParse(child.value?.classId ?? '');
    if (classId == null || classId <= 0) {
      teachers.clear();
      return;
    }
    final response = await ApiService.get('/emplois-du-temps/classe/$classId');
    final data = ApiService.decodeJson(response);
    final parId = <String, TeacherModel>{};
    final matieres = <String, Set<String>>{};
    if (data is List) {
      for (final e in data) {
        if (e is! Map) continue;
        final ens = e['enseignant'];
        if (ens is! Map || ens['id'] == null) continue;
        final id = ens['id'].toString();
        final matiere = (e['matiere'] as Map?)?['nom']?.toString();
        if (matiere != null) matieres.putIfAbsent(id, () => {}).add(matiere);
        parId.putIfAbsent(
          id,
          () => TeacherModel(
            id: id,
            firstName: ens['prenom']?.toString() ?? '',
            lastName: ens['nom']?.toString() ?? '',
            subject: '',
            email: ens['email']?.toString() ?? '',
          ),
        );
      }
    }
    teachers.value = parId.values
        .map((t) => TeacherModel(
              id: t.id,
              firstName: t.firstName,
              lastName: t.lastName,
              subject: (matieres[t.id] ?? {}).join(', ').isEmpty
                  ? 'Enseignant'
                  : (matieres[t.id] ?? {}).join(', '),
              email: t.email,
            ))
        .toList()
      ..sort((a, b) => a.lastName.compareTo(b.lastName));
  }

  Future<void> loadBulletins() async {
    try {
      if (_childId != 0) {
        bulletins.value = await BulletinService.getBulletinsByStudentId(_childId);
      }
    } catch (_) {
      // Aucun bulletin publié pour l'instant : pas une erreur bloquante.
      bulletins.clear();
    }
  }

  Future<void> downloadBulletinPdf(BulletinModel bulletin) async {
    if (isDownloadingBulletin.value) return;
    isDownloadingBulletin.value = true;
    try {
      final fileName =
          'bulletin_${bulletin.periodeLabel.replaceAll(' ', '_')}.pdf';
      await BulletinService.downloadAndOpenPdf(bulletin.id, fileName);
    } catch (e) {
      Get.snackbar('Téléchargement impossible',
          'Le bulletin n\'a pas pu être téléchargé. Vérifiez votre connexion.',
          snackPosition: SnackPosition.BOTTOM);
    } finally {
      isDownloadingBulletin.value = false;
    }
  }

  /// Paiements et résumé de l'année active (le back liste les paiements de
  /// l'année active) ; le résumé inclut les arriérés des années précédentes.
  Future<void> loadPaiements() async {
    try {
      if (_childId == 0) return;

      paiements.value = await PaiementService.getPaiementsByStudentId(_childId);

      final inscriptionsResponse =
          await ApiService.get('/inscriptions/etudiant/$_childId');
      final inscriptions = (ApiService.decodeJson(inscriptionsResponse) as List)
          .whereType<Map<String, dynamic>>()
          .toList();
      if (inscriptions.isNotEmpty) {
        final inscription = inscriptions.firstWhereOrNull(
              (i) => (i['anneeScolaire'] as Map?)?['active'] == true,
            ) ??
            inscriptions.first;
        final inscriptionId = int.tryParse(inscription['id']?.toString() ?? '');
        if (inscriptionId != null) {
          paiementResume.value = await PaiementService.getResume(inscriptionId);
        }
      }
    } catch (_) {
      // Aucun paiement enregistré, ou inscription introuvable : pas bloquant.
      paiements.clear();
      paiementResume.value = null;
    }
  }

  Future<void> loadMessages() async {
    final teacherIdVal = int.tryParse(selectedTeacher.value?.id ?? '') ?? 0;
    if (_parentId == 0 || teacherIdVal == 0) return;
    isLoadingMessages.value = true;
    try {
      messages.value = await MessagesService.getMessages(_parentId, teacherIdVal);
    } catch (_) {
      Get.snackbar('Messages', 'Chargement impossible. Vérifiez votre connexion.',
          snackPosition: SnackPosition.BOTTOM);
    } finally {
      isLoadingMessages.value = false;
    }
  }

  void selectTeacher(TeacherModel? teacher) {
    selectedTeacher.value = teacher;
    messages.clear();
    if (teacher != null) {
      loadMessages();
    }
  }

  Future<void> sendMessage() async {
    final content = messageText.value.trim();
    if (content.isEmpty || selectedTeacher.value == null || isSendingMessage.value) {
      return;
    }
    final teacherIdVal = int.tryParse(selectedTeacher.value?.id ?? '') ?? 0;
    if (_parentId == 0 || teacherIdVal == 0) return;

    isSendingMessage.value = true;
    try {
      final sentMessage =
          await MessagesService.sendMessage(_parentId, teacherIdVal, content);
      messages.add(sentMessage);
      messageText.value = '';
      messageController.clear();
    } catch (e) {
      Get.snackbar('Envoi impossible',
          'Le message n\'a pas été envoyé. Vérifiez votre connexion.',
          snackPosition: SnackPosition.BOTTOM);
    } finally {
      isSendingMessage.value = false;
    }
  }

  /// Réception des messages en temps réel (canal /topic/messages/{monId}).
  void _connectTempsReel() {
    final token = AppSession.instance.token;
    final meId = AppSession.instance.teacherId;
    if (token == null || token.isEmpty || meId == 0) return;
    _stomp = StompClient(
      config: StompConfig.sockJS(
        url: AppConfig.wsUrl,
        stompConnectHeaders: {'Authorization': 'Bearer $token'},
        webSocketConnectHeaders: {'Authorization': 'Bearer $token'},
        reconnectDelay: const Duration(seconds: 10),
        onConnect: (_) {
          _stomp?.subscribe(
            destination: '/topic/messages/$meId',
            callback: (frame) {
              if (frame.body == null) return;
              try {
                final json = jsonDecode(frame.body!) as Map<String, dynamic>;
                final msg = MessagesService.fromBackend(json, meId: meId);
                final teacherId = selectedTeacher.value?.id;
                // N'ajouter que si la conversation ouverte est celle de l'expéditeur
                if (teacherId != null &&
                    msg.senderId == teacherId &&
                    !messages.any((m) => m.id == msg.id)) {
                  messages.add(msg);
                }
              } catch (_) {}
            },
          );
        },
        onWebSocketError: (_) {},
        onStompError: (_) {},
      ),
    );
    _stomp?.activate();
  }
}
