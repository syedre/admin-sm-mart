import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'services/admin_push_notifications.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  var configured = false;

  try {
    await dotenv.load(fileName: '.env');
    final supabaseUrl = dotenv.env['SUPABASE_URL']?.trim() ?? '';
    final supabaseKey =
        dotenv.env['SUPABASE_PUBLISHABLE_KEY']?.trim() ?? '';

    if (supabaseUrl.isNotEmpty && supabaseKey.isNotEmpty) {
      await Supabase.initialize(
        url: supabaseUrl,
        publishableKey: supabaseKey,
      );
      configured = true;
    }
  } catch (error) {
    debugPrint('SM mart Admin configuration could not be loaded: $error');
  }

  // Render the admin UI as soon as Supabase is ready. Firebase messaging,
  // notification permissions, APNs token retrieval, and device registration
  // must not delay the first frame.
  runApp(SmMartAdminApp(configured: configured));

  if (configured) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_initializePushNotifications());
    });
  }
}

Future<void> _initializePushNotifications() async {
  try {
    await AdminPushNotifications.initialize(
      apiBaseUrl: dotenv.env['ADMIN_PUSH_API_URL']?.trim() ?? '',
    );
  } catch (error) {
    debugPrint('SM mart Admin push notifications could not be initialized: $error');
  }
}
