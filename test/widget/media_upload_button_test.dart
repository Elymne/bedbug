import 'package:bedbug/application/l10n/generated/app_localizations.dart';
import 'package:bedbug/application/router/app_router.dart';
import 'package:bedbug/application/screens/create/create_form/create_form.notifier.dart';
import 'package:bedbug/application/screens/create/media_upload_button/media_upload_button.widget.dart';
import 'package:bedbug/core/domain/either.dart';
import 'package:bedbug/core/domain/params.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_account.value_object.dart';
import 'package:bedbug/infra/resources/image_host/image_host_account/image_host_kind.enum.dart';
import 'package:bedbug/infra/resources/image_host/uploaded_image/uploaded_image.entity.dart';
import 'package:bedbug/logic/usecases/image_host/connect_image_host/connect_image_host.failure.dart';
import 'package:bedbug/logic/usecases/image_host/connect_image_host/connect_image_host.params.dart';
import 'package:bedbug/logic/usecases/image_host/connect_image_host/connect_image_host.usecase.dart';
import 'package:bedbug/logic/usecases/image_host/get_image_hosts/get_image_hosts.failure.dart';
import 'package:bedbug/logic/usecases/image_host/get_image_hosts/get_image_hosts.result.dart';
import 'package:bedbug/logic/usecases/image_host/get_image_hosts/get_image_hosts.usecase.dart';
import 'package:bedbug/logic/usecases/image_host/upload_image/upload_image.failure.dart';
import 'package:bedbug/logic/usecases/image_host/upload_image/upload_image.params.dart';
import 'package:bedbug/logic/usecases/image_host/upload_image/upload_image.usecase.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/drift_test_helper.dart';

/// Fake [GetImageHostsUsecase] : rend l'hébergeur réglé, modifiable entre deux lectures.
class _FakeGetImageHostsUsecase implements GetImageHostsUsecase {
  /// Crée un [_FakeGetImageHostsUsecase].
  ///
  /// - [host] : hébergeur rendu.
  _FakeGetImageHostsUsecase(this.host);

  /// Hébergeur rendu.
  ImageHostOverview host;

  @override
  Future<Either<GetImageHostsFailure, List<ImageHostOverview>>> call(NoParams params) async {
    return Right([host]);
  }
}

/// Fake [UploadImageUsecase] : Dropbox refuse le jeton, et la lecture des hébergeurs voit alors le compte expiré.
class _RefusedTokenUploadImageUsecase implements UploadImageUsecase {
  /// Crée un [_RefusedTokenUploadImageUsecase].
  ///
  /// - [hosts] : lecture des hébergeurs, dont le compte passe expiré au refus.
  _RefusedTokenUploadImageUsecase(this.hosts);

  /// Lecture des hébergeurs, dont le compte passe expiré au refus.
  final _FakeGetImageHostsUsecase hosts;

  @override
  Future<Either<UploadImageFailure, UploadedImage>> call(UploadImageParams params) async {
    hosts.host = _expired;
    return const Left(UploadImageFailure.reconnectionRequired);
  }
}

/// Fake [ConnectImageHostUsecase] : la reconnexion réussit et rend le compte de nouveau utilisable.
class _FakeConnectImageHostUsecase implements ConnectImageHostUsecase {
  /// Crée un [_FakeConnectImageHostUsecase].
  ///
  /// - [hosts] : lecture des hébergeurs, dont le compte redevient utilisable à la reconnexion.
  _FakeConnectImageHostUsecase(this.hosts);

  /// Lecture des hébergeurs, dont le compte redevient utilisable à la reconnexion.
  final _FakeGetImageHostsUsecase hosts;

  /// Nombre de reconnexions demandées.
  int callCount = 0;

  @override
  Future<Either<ConnectImageHostFailure, ImageHostAccount>> call(ConnectImageHostParams params) async {
    callCount++;
    hosts.host = _connected;
    return Right(_connected.account!);
  }
}

/// Dropbox sans compte associé.
final _withoutAccount = ImageHostOverview(
  kind: ImageHostKind.dropbox,
  isAvailable: true,
  signUpUrl: Uri.parse('https://www.dropbox.com/register'),
);

/// Dropbox avec un compte utilisable.
final _connected = ImageHostOverview(
  kind: ImageHostKind.dropbox,
  isAvailable: true,
  signUpUrl: Uri.parse('https://www.dropbox.com/register'),
  account: ImageHostAccount(
    kind: ImageHostKind.dropbox,
    accountId: '42',
    username: 'bedbug',
    accessToken: 'secret-token',
    accessTokenExpiresAt: DateTime.fromMillisecondsSinceEpoch(4102444800000),
    refreshToken: 'refresh-token',
    expiresAt: DateTime(2100),
  ),
);

/// Dropbox avec un compte dont le jeton a été refusé.
final _expired = ImageHostOverview(
  kind: ImageHostKind.dropbox,
  isAvailable: true,
  signUpUrl: Uri.parse('https://www.dropbox.com/register'),
  account: _connected.account,
  isExpired: true,
);

/// Monte le bouton d'envoi, avec la page des hébergeurs derrière son lien.
///
/// Le formulaire de création est observé à côté, comme le fait l'écran : le bouton lit ses médias.
///
/// - [tester] : testeur de widgets.
/// - [usecase] : lecture des hébergeurs.
/// - [overrides] : autres cas d'usage remplacés.
Future<void> _pump(
  WidgetTester tester,
  _FakeGetImageHostsUsecase usecase, {
  List<Override> overrides = const [],
}) async {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) {
          return Scaffold(
            body: Consumer(
              builder: (context, ref, child) {
                ref.watch(createFormNotifierProvider);
                return const MediaUploadButton();
              },
            ),
          );
        },
      ),
      GoRoute(
        path: settingsImageHostsPath,
        builder: (context, state) => const Scaffold(body: Text('hébergeurs')),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [testDatabaseOverride(), getImageHostsUsecaseProvider.overrideWithValue(usecase), ...overrides],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('fr'),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('connecté : propose d\'envoyer une photo', (tester) async {
    await _pump(tester, _FakeGetImageHostsUsecase(_connected));

    expect(find.text('Envoyer une photo'), findsOneWidget);
    expect(find.text('Me connecter'), findsNothing);
  });

  testWidgets('sans compte : le lien mène aux hébergeurs, et le bouton apparaît au retour', (tester) async {
    final usecase = _FakeGetImageHostsUsecase(_withoutAccount);
    await _pump(tester, usecase);

    expect(find.text('Envoyer une photo'), findsNothing);
    await tester.tap(find.text('Me connecter'));
    await tester.pumpAndSettle();
    expect(find.text('hébergeurs'), findsOneWidget);

    usecase.host = _connected;
    tester.state<NavigatorState>(find.byType(Navigator).last).pop();
    await tester.pumpAndSettle();

    expect(find.text('Envoyer une photo'), findsOneWidget);
  });

  testWidgets('jeton refusé : la popup propose de se reconnecter, et le bouton revient', (tester) async {
    final hosts = _FakeGetImageHostsUsecase(_connected);
    final connect = _FakeConnectImageHostUsecase(hosts);
    await _pump(
      tester,
      hosts,
      overrides: [
        uploadImageUsecaseProvider.overrideWithValue(_RefusedTokenUploadImageUsecase(hosts)),
        connectImageHostUsecaseProvider.overrideWithValue(connect),
      ],
    );

    await tester.tap(find.text('Envoyer une photo'));
    await tester.pumpAndSettle();
    expect(find.text('Connexion expirée'), findsOneWidget);

    await tester.tap(find.text('Se reconnecter'));
    await tester.pumpAndSettle();

    expect(connect.callCount, 1);
    expect(find.text('Connexion expirée'), findsNothing);
    expect(find.text('Envoyer une photo'), findsOneWidget);
  });

  testWidgets('jeton refusé puis popup annulée : le lien vers les hébergeurs reste', (tester) async {
    final hosts = _FakeGetImageHostsUsecase(_connected);
    final connect = _FakeConnectImageHostUsecase(hosts);
    await _pump(
      tester,
      hosts,
      overrides: [
        uploadImageUsecaseProvider.overrideWithValue(_RefusedTokenUploadImageUsecase(hosts)),
        connectImageHostUsecaseProvider.overrideWithValue(connect),
      ],
    );

    await tester.tap(find.text('Envoyer une photo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();

    expect(connect.callCount, 0);
    expect(find.text('Me connecter'), findsOneWidget);
  });

  testWidgets('build sans hébergeur disponible : rien n\'est proposé', (tester) async {
    await _pump(
      tester,
      _FakeGetImageHostsUsecase(
        ImageHostOverview(
          kind: ImageHostKind.dropbox,
          isAvailable: false,
          signUpUrl: Uri.parse('https://www.dropbox.com'),
        ),
      ),
    );

    expect(find.text('Envoyer une photo'), findsNothing);
    expect(find.text('Me connecter'), findsNothing);
  });
}
