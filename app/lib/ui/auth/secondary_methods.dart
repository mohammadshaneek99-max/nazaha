import 'package:flutter/widgets.dart';

import 'email_code_step.dart';
import 'google_step.dart';

/// What a secondary sign-in step is given by the login screen.
class SecondaryHost {
  const SecondaryHost({required this.email, required this.onSignedIn});

  /// The address the student already typed on the previous step, or empty.
  final String email;

  /// Takes the server's answer to a successful sign-in, in the shape `nz_login` returns, and opens the app.
  final Future<void> Function(Map<String, dynamic> login) onSignedIn;
}

/// A way to sign in for universities that do not use Microsoft, offered under "another way".
class SecondaryMethod {
  const SecondaryMethod({required this.id, required this.label, required this.build});

  /// The university `login` value in nz_app_config that switches this method on.
  final String id;

  /// Names the action on its button, in Arabic.
  final String label;

  /// The step's own fields and buttons; the screen adds the heading and the way back.
  final Widget Function(BuildContext context, SecondaryHost host) build;
}

/// Extension point: one entry per sign-in method beyond Microsoft and the Nazaha password.
final List<SecondaryMethod> secondaryMethods = [
  SecondaryMethod(
    id: EmailCodeStep.methodId,
    label: EmailCodeStep.label,
    build: (_, host) => EmailCodeStep(email: host.email, onSignedIn: host.onSignedIn),
  ),
  SecondaryMethod(
    id: GoogleStep.methodId,
    label: GoogleStep.label,
    build: (_, host) => GoogleStep(email: host.email, onSignedIn: host.onSignedIn),
  ),
];

/// Only the methods a joined university uses are offered; an id the app does not know never shows.
List<SecondaryMethod> offeredMethods(List<SecondaryMethod> known, Set<String> inUse) =>
    [for (final m in known) if (inUse.contains(m.id)) m];
