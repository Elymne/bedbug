import 'package:bedbug/logic/usecases/image_host/forget_previous_install_accounts/forget_previous_install_accounts.usecase.dart';

/// Échecs possibles du [ForgetPreviousInstallAccountsUsecase].
enum ForgetPreviousInstallAccountsFailure {
  /// La donnée lue est invalide ou corrompue.
  invalidData,

  /// Erreur du stockage chiffré ou des préférences.
  storageError,

  /// Erreur inattendue lors de l'oubli des comptes.
  unknown,
}
