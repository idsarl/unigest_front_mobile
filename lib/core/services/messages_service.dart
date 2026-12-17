import 'api_service.dart';
import '../utils/error_handler.dart';
import '../../../models/message_model.dart';

class MessagesService {
  /// Convertit un message du back (MessageDTO). [meId] = utilisateur connecté.
  static MessageModel fromBackend(Map<String, dynamic> json, {int? meId}) {
    final senderId = int.tryParse(json['expediteurId']?.toString() ?? '');
    final receiverId = int.tryParse(json['destinataireId']?.toString() ?? '');
    final mine = json['mine'] == true || (meId != null && senderId == meId);
    final date = DateTime.tryParse(json['dateEnvoi']?.toString() ?? '');
    return MessageModel(
      id: json['id']?.toString() ?? '',
      senderId: senderId?.toString() ?? '',
      receiverId: receiverId?.toString() ?? '',
      content: json['contenu']?.toString() ?? '',
      // Le back envoie l'heure en UTC : on l'affiche en heure locale
      timestamp: (date ?? DateTime.now()).toLocal(),
      isRead: true,
      senderName: mine ? 'Vous' : 'Enseignant',
      receiverName: mine ? 'Enseignant' : 'Vous',
      isMine: mine,
    );
  }

  // Récupérer l'historique des messages entre le parent/étudiant connecté et un autre utilisateur (ex: enseignant)
  static Future<List<MessageModel>> getMessages(
      int user1Id, int user2Id) async {
    try {
      // Le backend identifie l'utilisateur courant depuis le JWT.
      final response = await ApiService.get('/messages/conversation/$user2Id');
      final List<dynamic> data = ApiService.decodeJson(response);

      return data
          .map((json) => fromBackend(Map<String, dynamic>.from(json), meId: user1Id))
          .toList();
    } catch (e) {
      throw ErrorHandler.handleException(e);
    }
  }

  // Envoyer un message
  static Future<MessageModel> sendMessage(
      int expediteurId, int destinataireId, String content) async {
    try {
      final response = await ApiService.postMultipart(
        '/messages',
        fields: {
          'destinataireId': destinataireId.toString(),
          'contenu': content,
        },
      );
      final json = ApiService.decodeJson(response);
      final msg = fromBackend(Map<String, dynamic>.from(json), meId: expediteurId);
      // Réponse de l'envoi : toujours « mon » message
      return MessageModel(
        id: msg.id,
        senderId: msg.senderId.isEmpty ? expediteurId.toString() : msg.senderId,
        receiverId: msg.receiverId.isEmpty ? destinataireId.toString() : msg.receiverId,
        content: msg.content,
        timestamp: msg.timestamp,
        isRead: false,
        senderName: 'Vous',
        receiverName: 'Enseignant',
        isMine: true,
      );
    } catch (e) {
      throw ErrorHandler.handleException(e);
    }
  }
}
