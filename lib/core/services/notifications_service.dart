import '../../models/notification_model.dart';
import '../../models/absence_model.dart';
import '../../models/child_model.dart';
import '../../models/note_model.dart';
import 'absences_service.dart';
import 'notes_service.dart';
import 'parent_service.dart';
import '../session/app_session.dart';
import '../storage/hive_service.dart';

/// Il n'y a pas d'endpoint de notifications côté back : elles sont construites à
/// partir des notes et des absences. L'état « lu » est gardé sur le téléphone,
/// par utilisateur, pour survivre au redémarrage de l'application.
class NotificationsService {
  static final Set<String> _readIds = <String>{};
  static int? _readIdsUser;

  static String get _key => 'notifications_lues_${AppSession.instance.teacherId}';

  static void _ensureLoaded() {
    final user = AppSession.instance.teacherId;
    if (_readIdsUser == user) return;
    _readIds.clear();
    try {
      final saved = HiveService.instance.getCache(_key);
      if (saved is List) _readIds.addAll(saved.map((e) => e.toString()));
    } catch (_) {}
    _readIdsUser = user;
  }

  static Future<void> _persist() async {
    try {
      // On ne garde que les 500 derniers identifiants
      final ids = _readIds.toList();
      await HiveService.instance
          .saveCache(_key, ids.length > 500 ? ids.sublist(ids.length - 500) : ids);
    } catch (_) {}
  }

  /// Notifications d'un élève à partir de données déjà chargées (pas de requête).
  static List<NotificationModel> buildStudentNotifications({
    required List<NoteModel> notes,
    required List<AbsenceModel> absences,
    String? childName,
  }) {
    _ensureLoaded();
    return (<NotificationModel>[
      ...notes.map((note) => _noteNotification(note, childName)),
      ...absences.map((absence) => _absenceNotification(absence, childName)),
    ]..sort((a, b) => b.timestamp.compareTo(a.timestamp)))
        .take(30)
        .toList();
  }

  static Future<List<NotificationModel>> getParentNotifications(
      int parentId) async {
    _ensureLoaded();
    final children = await ParentService.getChildren(parentId);
    final notificationGroups = await Future.wait(
      children.map(_buildChildNotifications),
    );

    final notifications = notificationGroups.expand((items) => items).toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

    return notifications.take(30).toList();
  }

  static Future<List<NotificationModel>> getStudentNotifications(
    int studentId, {
    String? childName,
  }) async {
    _ensureLoaded();
    final results = await Future.wait([
      NotesService.getNotesByStudentId(studentId),
      AbsencesService.getAbsencesByStudentId(studentId),
    ]);

    final notes = results[0] as List<NoteModel>;
    final absences = results[1] as List<AbsenceModel>;
    final notifications = <NotificationModel>[
      ...notes.map((note) => _noteNotification(note, childName)),
      ...absences.map((absence) => _absenceNotification(absence, childName)),
    ]..sort((a, b) => b.timestamp.compareTo(a.timestamp));

    return notifications.take(30).toList();
  }

  static Future<List<NotificationModel>> _buildChildNotifications(
    ChildModel child,
  ) async {
    final childId = int.tryParse(child.id) ?? 0;
    if (childId == 0) return [];

    final results = await Future.wait([
      NotesService.getNotesByStudentId(childId),
      AbsencesService.getAbsencesByStudentId(childId),
    ]);

    final childName = child.fullName;
    final notes = results[0] as List<NoteModel>;
    final absences = results[1] as List<AbsenceModel>;

    return [
      ...notes.map((note) => _noteNotification(note, childName)),
      ...absences.map((absence) => _absenceNotification(absence, childName)),
    ];
  }

  static Future<void> markAsRead(String notificationId) async {
    _ensureLoaded();
    _readIds.add(notificationId);
    await _persist();
  }

  static Future<void> markManyAsRead(Iterable<String> ids) async {
    _ensureLoaded();
    _readIds.addAll(ids);
    await _persist();
  }

  static Future<void> markAllAsRead(int parentId) async {
    final notifications = await getParentNotifications(parentId);
    await markManyAsRead(notifications.map((item) => item.id));
  }

  static NotificationModel _noteNotification(
    NoteModel note,
    String? childName,
  ) {
    final id = 'note-${note.id}';
    return NotificationModel(
      id: id,
      title: 'Nouvelle note',
      message:
          '${note.subject}: ${note.value.toStringAsFixed(1)}/${note.maxNote.toStringAsFixed(0)}',
      timestamp: _parseDate(note.date),
      isRead: _readIds.contains(id),
      type: 'success',
      childId: note.childId,
      childName: childName,
    );
  }

  static NotificationModel _absenceNotification(
    AbsenceModel absence,
    String? childName,
  ) {
    final id = 'absence-${absence.id}';
    final isRetard = absence.type == 'retard';

    return NotificationModel(
      id: id,
      title: isRetard ? 'Retard signalé' : 'Absence signalée',
      message: '${absence.subject}: ${absence.reason}',
      timestamp: _parseDate(absence.date),
      isRead: _readIds.contains(id),
      type: 'warning',
      childId: absence.childId,
      childName: childName,
    );
  }

  /// Sans date connue, la notification va en fin de liste (et non en tête).
  static DateTime _parseDate(String value) {
    return DateTime.tryParse(value) ?? DateTime.fromMillisecondsSinceEpoch(0);
  }
}
