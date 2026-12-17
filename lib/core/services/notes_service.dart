import '../../../core/services/api_service.dart';
import '../../../core/utils/error_handler.dart';
import '../../../models/note_model.dart';

class NotesService {
  // Récupérer toutes les notes d'un étudiant
  static Future<List<NoteModel>> getNotesByStudentId(int studentId) async {
    try {
      final response = await ApiService.get('/notes/etudiant/$studentId');
      final List<dynamic> data = ApiService.decodeJson(response);
      return data.map((json) => _fromJson(json)).toList();
    } catch (e) {
      throw ErrorHandler.handleException(e);
    }
  }

  // Récupérer les notes d'un étudiant par période (trimestre)
  static Future<List<NoteModel>> getNotesByStudentIdAndPeriod(
    int studentId,
    int periode,
  ) async {
    try {
      final response = await ApiService.get(
        '/notes/etudiant/$studentId/periode?periode=$periode&typePeriode=TRIMESTRE',
      );
      final List<dynamic> data = ApiService.decodeJson(response);
      return data.map((json) => _fromJson(json)).toList();
    } catch (e) {
      throw ErrorHandler.handleException(e);
    }
  }

  // Moyenne officielle d'un étudiant pour une période (calculée par le back :
  // moyenne par matière puis pondérée par le coefficient de la matière).
  static Future<double> getStudentAverage(int studentId, int periode,
      {String typePeriode = 'TRIMESTRE'}) async {
    try {
      final response = await ApiService.get(
        '/notes/etudiant/$studentId/moyenne?periode=$periode&typePeriode=$typePeriode',
      );
      final v = ApiService.decodeJson(response);
      return v is num ? v.toDouble() : double.tryParse('$v') ?? 0.0;
    } catch (e) {
      throw ErrorHandler.handleException(e);
    }
  }

  /// Type de période utilisé par l'école, déduit des notes (le plus fréquent).
  static String typePeriodeDominant(List<NoteModel> notes) {
    final sem = notes.where((n) => n.typePeriode == 'SEMESTRE').length;
    return sem > notes.length - sem ? 'SEMESTRE' : 'TRIMESTRE';
  }

  /// Moyennes officielles (back) de chaque période présente dans les notes,
  /// pour le type de période dominant. Clé = numéro de période.
  /// Même calcul que le bulletin, au lieu d'une moyenne approximative côté mobile.
  static Future<Map<int, double>> moyennesOfficielles(
      int studentId, List<NoteModel> notes) async {
    final type = typePeriodeDominant(notes);
    final periodes = notes
        .where((n) => n.typePeriode == type)
        .map((n) => n.trimestre)
        .toSet()
        .toList()
      ..sort();
    final result = <int, double>{};
    for (final p in periodes) {
      result[p] = await getStudentAverage(studentId, p, typePeriode: type);
    }
    return result;
  }

  // Convertir le JSON du backend en NoteModel
  static NoteModel _fromJson(Map<String, dynamic> json) {
    // Le backend renvoie l'objet matière imbriqué
    final matiere = json['matiere'] ?? {};

    return NoteModel(
      id: json['id']?.toString() ?? '',
      childId: json['etudiant']?['id']?.toString() ?? '',
      subject: matiere['nom'] ?? matiere['libelle'] ?? 'Inconnu',
      value: (json['valeur'] ?? 0.0).toDouble(),
      maxNote: 20.0, // Le backend utilise 20 comme note maximale
      coefficient: json['coefficient']?.toString() ?? '1',
      date: json['dateEvaluation'] ?? '',
      type: _mapTypeNote(json['type']),
      comment: null,
      trimestre: json['periode'] ?? 1,
      typePeriode: json['typePeriode']?.toString() ?? 'TRIMESTRE',
    );
  }

  // Mapper le type de note du backend vers le frontend
  static String _mapTypeNote(dynamic type) {
    if (type == null) return 'devoir';
    final typeStr = type.toString().toLowerCase();
    if (typeStr.contains('devoir')) return 'devoir';
    if (typeStr.contains('interrogation')) return 'interrogation';
    if (typeStr.contains('examen')) return 'examen';
    if (typeStr.contains('composition')) return 'composition';
    if (typeStr == 'tp') return 'tp';
    if (typeStr.contains('participation')) return 'participation';
    return 'devoir';
  }
}
