import 'package:serverpod_auth_idp_server/providers/google.dart';

/// Google sign-in (F1). Works once the `googleClientSecret` password is set
/// (HUMAN: create the OAuth client, B0); the app shows the button only when
/// it is built with `GOOGLE_CLIENT_ID`.
class GoogleIdpEndpoint extends GoogleIdpBaseEndpoint {}
