import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_update/in_app_update.dart';

/// One-shot Play in-app update check, fired when the main shell builds.
/// Flexible flow: the update downloads in the background while the user
/// keeps working, then Play's install prompt appears once it's ready.
/// Silently no-ops on sideloaded/debug installs (checkForUpdate throws).
final appUpdateProvider = FutureProvider<void>((ref) async {
  try {
    final info = await InAppUpdate.checkForUpdate();
    if (info.updateAvailability != UpdateAvailability.updateAvailable) {
      return;
    }
    if (info.flexibleUpdateAllowed) {
      await InAppUpdate.startFlexibleUpdate();
      await InAppUpdate.completeFlexibleUpdate();
    } else if (info.immediateUpdateAllowed) {
      await InAppUpdate.performImmediateUpdate();
    }
  } catch (_) {}
});
