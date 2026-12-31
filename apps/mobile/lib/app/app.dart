import 'package:dream_force/app/app_shell.dart';
import 'package:dream_force/core/local/pro_mode.dart';
import 'package:dream_force/core/local/pro_refresh.dart';
import 'package:dream_force/core/theme/dream_force_theme.dart';
import 'package:dream_force/features/auth/presentation/auth_gate.dart';
import 'package:material_ui/material_ui.dart';

class DreamForceApp extends StatelessWidget {
  const DreamForceApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Dream Force Pro',
    theme: DreamForceTheme.light(),
    darkTheme: DreamForceTheme.dark(),
    home: ProMode.enabled
        ? ValueListenableBuilder<int>(
            valueListenable: ProRefresh.generation,
            builder: (context, generation, _) => AppShell(
              key: ValueKey(generation),
              user: const SignedInUser('', 'Local profile', null),
              onLogout: () async {},
            ),
          )
        : AuthGate(
            child: (user, onLogout) => AppShell(user: user, onLogout: onLogout),
          ),
  );
}
