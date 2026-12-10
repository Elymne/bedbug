import 'package:bedbug/application/l10n/generated/app_localizations.dart';
import 'package:bedbug/application/screens/settings/image_hosts_section/image_hosts_section.widget.dart';
import 'package:bedbug/core/domain/either.dart';
import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/logic/usecases/image_host/get_image_hosts/get_image_hosts.failure.dart';
import 'package:bedbug/logic/usecases/image_host/get_image_hosts/get_image_hosts.result.dart';
import 'package:bedbug/logic/usecases/image_host/get_image_hosts/get_image_hosts.usecase.dart';
import 'package:bedbug/logic/usecases/image_host/verify_image_host_accounts/verify_image_host_accounts.failure.dart';
import 'package:bedbug/logic/usecases/image_host/verify_image_host_accounts/verify_image_host_accounts.usecase.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fake [GetImageHostsUsecase] : rend l'hébergeur réglé.
class _FakeGetImageHostsUsecase implements GetImageHostsUsecase {
  /// Crée un [_FakeGetImageHostsUsecase].
  ///
  /// - [host] : hébergeur rendu.
  _FakeGetImageHostsUsecase(this.host);

  /// Hébergeur rendu.
  final ImageHostOverview host;

  @override
  Future<Either<GetImageHostsFailure, List<ImageHostOverview>>> call(NoParams params) async {
    return Right([host]);
  }
}

/// Fake [VerifyImageHostAccountsUsecase] : tous les jetons sont acceptés, aucun appel réseau.
class _FakeVerifyImageHostAccountsUsecase implements VerifyImageHostAccountsUsecase {
  @override
  Future<Either<VerifyImageHostAccountsFailure, int>> call(NoParams params) async {
    return const Right(0);
  }
}

/// Compte Dropbox de test.
final _account = ImageHostAccount(
  kind: ImageHostKind.dropbox,
  accountId: '42',
  username: 'bedbug',
  accessToken: 'secret-token',
  accessTokenExpiresAt: DateTime.fromMillisecondsSinceEpoch(4102444800000),
  refreshToken: 'refresh-token',
  expiresAt: DateTime(2027),
);

/// Monte la page des hébergeurs, avec [host] pour seul hébergeur.
///
/// - [tester] : testeur de widgets.
/// - [host] : hébergeur présenté.
Future<void> _pump(WidgetTester tester, ImageHostOverview host) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        getImageHostsUsecaseProvider.overrideWithValue(_FakeGetImageHostsUsecase(host)),
        verifyImageHostAccountsUsecaseProvider.overrideWithValue(_FakeVerifyImageHostAccountsUsecase()),
      ],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale('fr'),
        home: Scaffold(body: ImageHostsSection()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final signUpUrl = Uri.parse('https://www.dropbox.com/register');

  testWidgets('sans compte : propose de se connecter ou de créer un compte', (tester) async {
    await _pump(tester, ImageHostOverview(kind: ImageHostKind.dropbox, isAvailable: true, signUpUrl: signUpUrl));

    expect(find.text('Aucun compte associé.'), findsOneWidget);
    expect(find.text('Se connecter'), findsOneWidget);
    expect(find.text('Créer un compte'), findsOneWidget);
    expect(find.text('Se déconnecter'), findsNothing);
  });

  testWidgets('connecté : montre le pseudo, le lien vers ses photos et la déconnexion', (tester) async {
    await _pump(
      tester,
      ImageHostOverview(
        kind: ImageHostKind.dropbox,
        isAvailable: true,
        signUpUrl: signUpUrl,
        account: _account,
        accountUrl: Uri.parse('https://www.dropbox.com/home'),
      ),
    );

    expect(find.text('Connecté en tant que bedbug'), findsOneWidget);
    expect(find.text('Voir mes photos'), findsOneWidget);
    expect(find.text('Se déconnecter'), findsOneWidget);
    expect(find.text('Se connecter'), findsNothing);
  });

  testWidgets('expiré : propose de se reconnecter', (tester) async {
    await _pump(
      tester,
      ImageHostOverview(
        kind: ImageHostKind.dropbox,
        isAvailable: true,
        signUpUrl: signUpUrl,
        account: _account,
        accountUrl: Uri.parse('https://www.dropbox.com/home'),
        isExpired: true,
      ),
    );

    expect(find.text('Se reconnecter'), findsOneWidget);
    expect(find.textContaining('Connexion expirée pour bedbug'), findsOneWidget);
  });

  testWidgets('indisponible dans ce build : les boutons sont désactivés', (tester) async {
    await _pump(tester, ImageHostOverview(kind: ImageHostKind.dropbox, isAvailable: false, signUpUrl: signUpUrl));

    expect(find.text('Indisponible dans cette version de l\'app.'), findsOneWidget);
    final connectButton = tester.widget<ButtonStyleButton>(
      find.ancestor(of: find.text('Se connecter'), matching: find.bySubtype<ButtonStyleButton>()),
    );
    expect(connectButton.onPressed, isNull);
  });
}
