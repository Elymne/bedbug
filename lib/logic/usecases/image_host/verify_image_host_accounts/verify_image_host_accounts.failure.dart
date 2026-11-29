import 'package:bedbug/logic/usecases/image_host/verify_image_host_accounts/verify_image_host_accounts.usecase.dart';

/// Échecs possibles du [VerifyImageHostAccountsUsecase].
enum VerifyImageHostAccountsFailure {
  /// Un compte gardé sur l'appareil est illisible.
  invalidData,

  /// Le stockage chiffré des comptes n'a pas pu être lu ou écrit.
  storageError,

  /// Erreur inattendue lors de la vérification.
  unknown,
}
