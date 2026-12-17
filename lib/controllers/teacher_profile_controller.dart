import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../core/session/app_session.dart';
import '../services/teacher_repository.dart';

class TeacherProfileController extends GetxController {
  final TeacherRepository _repo = TeacherRepository.instance;
  final AppSession _session = AppSession.instance;

  int get teacherId => _session.teacherId;

  final RxString teacherName = ''.obs;
  final RxString teacherEmail = ''.obs;
  final RxBool isLoading = false.obs;
  final RxString error = ''.obs;
  final RxBool isEditMode = false.obs;

  final prenomController = TextEditingController();
  final nomController = TextEditingController();
  final emailController = TextEditingController();
  final currentPasswordController = TextEditingController();
  final passwordController = TextEditingController();
  final confirmPasswordController = TextEditingController();

  /// Téléphone actuel : renvoyé tel quel, sinon le back l'effacerait.
  String? _telephone;
  bool _profilCharge = false;

  @override
  void onInit() {
    super.onInit();
    loadProfileData();
  }

  void loadProfileData() {
    teacherName.value = _session.teacherName;
    teacherEmail.value = _session.teacherEmail;
    emailController.text = _session.teacherEmail;

    String prenom = '';
    String nom = '';
    final parts = _session.teacherName.trim().split(RegExp(r'\s+'));
    if (parts.isNotEmpty) {
      prenom = parts.first;
      if (parts.length > 1) {
        nom = parts.sublist(1).join(' ');
      }
    }
    prenomController.text = prenom;
    nomController.text = nom;

    currentPasswordController.clear();
    passwordController.clear();
    confirmPasswordController.clear();
    _loadFromServer();
  }

  /// Nom, prénom et téléphone exacts depuis le serveur (le nom complet de la
  /// session ne permet pas de séparer un prénom composé).
  Future<void> _loadFromServer() async {
    try {
      final me = await _repo.getMyProfile();
      if (me.isEmpty) return;
      _telephone = me['telephone']?.toString();
      _profilCharge = true;
      if (!isEditMode.value || prenomController.text.isEmpty) {
        prenomController.text = me['prenom']?.toString() ?? prenomController.text;
        nomController.text = me['nom']?.toString() ?? nomController.text;
        emailController.text = me['email']?.toString() ?? emailController.text;
      }
    } catch (_) {
      // Hors ligne : on garde les valeurs de la session
    }
  }

  void toggleEditMode() {
    if (!isEditMode.value) {
      loadProfileData(); // Reset fields when entering edit mode
      error.value = '';
    }
    isEditMode.value = !isEditMode.value;
  }

  Future<void> updateProfile({
    required String prenom,
    required String nom,
    required String email,
  }) async {
    if (prenom.isEmpty || nom.isEmpty || email.isEmpty) {
      error.value = 'Le prénom, nom et email sont obligatoires';
      return;
    }

    final pass = passwordController.text;
    final confirm = confirmPasswordController.text;

    if (pass.isNotEmpty || confirm.isNotEmpty) {
      if (currentPasswordController.text.isEmpty) {
        error.value = 'Saisissez votre mot de passe actuel pour en changer';
        return;
      }
      if (pass != confirm) {
        error.value = 'Les mots de passe ne correspondent pas';
        return;
      }
      if (pass.length < 6) {
        error.value = 'Le mot de passe doit contenir au moins 6 caractères';
        return;
      }
    }

    isLoading.value = true;
    error.value = '';

    try {
      if (!_profilCharge) await _loadFromServer();
      if (!_profilCharge) {
        // Sans le profil serveur, on effacerait le téléphone : on n'envoie rien.
        error.value = 'Connexion au serveur impossible : réessayez plus tard.';
        return;
      }
      final result = await _repo.updateProfile(
        nom: nom.trim(),
        prenom: prenom.trim(),
        email: email.trim(),
        telephone: _telephone,
        currentPassword: currentPasswordController.text,
        newPassword: pass.isNotEmpty ? pass : null,
      );

      final newFullName = '${result['prenom'] ?? prenom} ${result['nom'] ?? nom}'.trim();
      _session.teacherName = newFullName;
      _session.teacherEmail = result['email']?.toString() ?? email;
      // Le jeton contient l'email : le back en renvoie un nouveau, à garder.
      final newToken = result['token']?.toString();
      if (newToken != null && newToken.isNotEmpty) {
        _session.token = newToken;
      }
      await _session.persist();
      currentPasswordController.clear();
      passwordController.clear();
      confirmPasswordController.clear();

      teacherName.value = newFullName;
      teacherEmail.value = _session.teacherEmail;

      isEditMode.value = false; // Sortir du mode édition

      Get.snackbar(
        'Succès',
        'Profil mis à jour avec succès !',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      final msg = e.toString();
      final m = RegExp(r'"message"\s*:\s*"([^"]+)"').firstMatch(msg);
      error.value = m?.group(1) ?? 'Erreur lors de la mise à jour : $msg';
      Get.snackbar(
        'Erreur',
        'Impossible de mettre à jour le profil : $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> logout() async {
    _session.clear();
    await _session.clearStorage();
    Get.offAllNamed('/auth');
  }

  @override
  void onClose() {
    prenomController.dispose();
    nomController.dispose();
    emailController.dispose();
    currentPasswordController.dispose();
    passwordController.dispose();
    confirmPasswordController.dispose();
    super.onClose();
  }
}
