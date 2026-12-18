import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:med_ui/med_ui.dart';

import '../../data/app_data.dart';
import '../home/device_sync.dart';
import '../home/state_views.dart';

/// Shown right after sign-in (or a reload) while the app learns who the
/// user is, so it can open the patient tabs or the care-team area. The
/// router leaves this page by itself once `me()` arrives.
class StartScreen extends ConsumerWidget {
  const StartScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = MedL10n.of(context);
    final me = ref.watch(meProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(l.appName),
        actions: [
          IconButton(
            tooltip: l.signOut,
            icon: const Icon(Icons.logout),
            onPressed: () => ref.read(deviceSyncProvider).signOut(),
          ),
        ],
      ),
      body: me.hasError && !me.isLoading
          ? ErrorView(
              error: me.error!,
              onRetry: () => ref.invalidate(meProvider),
            )
          : const DelayedSkeleton(),
    );
  }
}
