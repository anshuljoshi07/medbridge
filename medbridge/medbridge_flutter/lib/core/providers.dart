import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:med_core/med_core.dart' hide Clock;
import 'package:medbridge_client/medbridge_client.dart';
import 'package:serverpod_auth_idp_flutter/serverpod_auth_idp_flutter.dart';

/// The Serverpod client, created once in `bootstrap()` and overridden there.
final clientProvider = Provider<Client>(
  (ref) => throw StateError('clientProvider must be overridden in bootstrap'),
);

/// Whether someone is signed in, and a signal when that changes. The
/// router's guards read this; tests fake it.
abstract interface class AuthSession {
  Listenable get changes;
  bool get isSignedIn;
}

class _ClientAuthSession implements AuthSession {
  _ClientAuthSession(this._client);
  final Client _client;

  @override
  Listenable get changes => _client.auth.authInfoListenable;

  @override
  bool get isSignedIn => _client.auth.isAuthenticated;
}

final authSessionProvider = Provider<AuthSession>(
  (ref) => _ClientAuthSession(ref.watch(clientProvider)),
);

/// Google sign-in is on only when the build passes its OAuth client IDs
/// (`--dart-define=GOOGLE_CLIENT_ID=...`, `GOOGLE_SERVER_CLIENT_ID`, and on
/// web `GOOGLE_REDIRECT_URI`). Without them the button is hidden, because the
/// server's Google endpoint alone would show a button that cannot work.
const googleClientId = String.fromEnvironment('GOOGLE_CLIENT_ID');
const googleRedirectUri = String.fromEnvironment('GOOGLE_REDIRECT_URI');
const kGoogleSignIn =
    googleClientId != '' && (!kIsWeb || googleRedirectUri != '');

/// The shipped rule set (same version as the server).
final rulesProvider = Provider<RuleSet>((ref) => ShippedRules.ruleSet);

/// The RxNorm name lexicon, loaded from the med_core asset once.
final lexiconProvider = FutureProvider<Lexicon>((ref) async {
  final tsv = await rootBundle.loadString(
    'packages/med_core/assets/lexicon.tsv',
  );
  return Lexicon.fromTsv(tsv);
});

/// Minutes east of UTC on this device, read once per call so that a
/// time-zone change is picked up on the next reminder computation.
int deviceUtcOffsetMin() => clock.now().timeZoneOffset.inMinutes;

/// The one source of "now" for feature code; tests pin it with
/// `Clock.fixed`.
final clockProvider = Provider<Clock>((ref) => const Clock());
