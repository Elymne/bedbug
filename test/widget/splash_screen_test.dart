import 'package:bedbug/application/l10n/generated/app_localizations.dart';
import 'package:bedbug/application/screens/splash/app_title_text/app_title_text.widget.dart';
import 'package:bedbug/application/screens/splash/splash.screen.dart';
import 'package:bedbug/core/domain/either.dart';
import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/infra/resources/signature/signature/signature.entity.dart';
import 'package:bedbug/logic/usecases/image_host/forget_previous_install_accounts/forget_previous_install_accounts.failure.dart';
import 'package:bedbug/logic/usecases/image_host/forget_previous_install_accounts/forget_previous_install_accounts.usecase.dart';
import 'package:bedbug/logic/usecases/image_host/purge_orphan_hosted_images/purge_orphan_hosted_images.failure.dart';
import 'package:bedbug/logic/usecases/image_host/purge_orphan_hosted_images/purge_orphan_hosted_images.usecase.dart';
import 'package:bedbug/logic/usecases/signature/get_local_signature/get_local_signature.failure.dart';
import 'package:bedbug/logic/usecases/signature/get_local_signature/get_local_signature.usecase.dart';
import 'package:bedbug/logic/usecases/trust/delete_untrusted_contents/delete_untrusted_contents.failure.dart';
import 'package:bedbug/logic/usecases/trust/delete_untrusted_contents/delete_untrusted_contents.usecase.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Fake [GetLocalSignatureUsecase] retournant le résultat fourni.
class _FakeGetLocalSignatureUsecase implements GetLocalSignatureUsecase {
  /// Crée un [_FakeGetLocalSignatureUsecase].
  ///
  /// - [result] : résultat de la lecture de la signature locale.
  _FakeGetLocalSignatureUsecase(this.result);

  /// Résultat de la lecture de la signature locale.
  final Either<GetLocalSignatureFailure, Signature?> result;

  @override
  Future<Either<GetLocalSignatureFailure, Signature?>> call(NoParams params) async => result;
}

/// Fake [DeleteUntrustedContentsUsecase] sans effet.
class _FakeDeleteUntrustedContentsUsecase implements DeleteUntrustedContentsUsecase {
  @override
  Future<Either<DeleteUntrustedContentsFailure, int>> call(NoParams params) async {
    return const Right(0);
  }
}

/// Fake [PurgeOrphanHostedImagesUsecase] : le splash n'a aucune photo à supprimer chez un hébergeur.
class _FakePurgeOrphanHostedImagesUsecase implements PurgeOrphanHostedImagesUsecase {
  @override
  Future<Either<PurgeOrphanHostedImagesFailure, int>> call(NoParams params) async {
    return const Right(0);
  }
}

/// Fake [ForgetPreviousInstallAccountsUsecase] : le splash n'a aucun compte d'hébergeur à oublier.
class _FakeForgetPreviousInstallAccountsUsecase implements ForgetPreviousInstallAccountsUsecase {
  @override
  Future<Either<ForgetPreviousInstallAccountsFailure, void>> call(NoParams params) async {
    return const Right(null);
  }
}

/// Monte le splashscreen avec des destinations factices et laisse passer son délai.
Future<void> pumpSplash(WidgetTester tester, Either<GetLocalSignatureFailure, Signature?> signatureResult) async {
  final router = GoRouter(
    initialLocation: '/splash',
    routes: [
      GoRoute(path: '/splash', builder: (context, state) => const SplashScreen()),
      GoRoute(
        path: '/home',
        builder: (context, state) => const Scaffold(body: Text('home')),
      ),
      GoRoute(
        path: '/signature-setup',
        builder: (context, state) => const Scaffold(body: Text('setup')),
      ),
    ],
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        getLocalSignatureUsecaseProvider.overrideWithValue(_FakeGetLocalSignatureUsecase(signatureResult)),
        deleteUntrustedContentsUsecaseProvider.overrideWithValue(_FakeDeleteUntrustedContentsUsecase()),
        forgetPreviousInstallAccountsUsecaseProvider.overrideWithValue(_FakeForgetPreviousInstallAccountsUsecase()),
        purgeOrphanHostedImagesUsecaseProvider.overrideWithValue(_FakePurgeOrphanHostedImagesUsecase()),
      ],
      child: MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('fr'),
        routerConfig: router,
      ),
    ),
  );

  expect(find.byType(AppTitleText), findsOneWidget);

  await tester.pump();
  await tester.pump(const Duration(seconds: 4));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('avec une signature, affiche le logo et le titre puis navigue vers /home', (tester) async {
    final signature = Signature(id: 'local', createdAt: DateTime(2026), updatedAt: DateTime(2026), pseudo: 'punaise');

    await pumpSplash(tester, Right(signature));

    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('sans signature, navigue vers la page de création', (tester) async {
    await pumpSplash(tester, const Right(null));

    expect(find.text('setup'), findsOneWidget);
  });

  testWidgets('une lecture en échec ne renvoie pas vers la création', (tester) async {
    await pumpSplash(tester, const Left(GetLocalSignatureFailure.storageError));

    expect(find.text('home'), findsOneWidget);
  });
}
