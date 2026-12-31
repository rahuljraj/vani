// lib/app.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'core/constants.dart';
import 'core/vani_look.dart';
import 'screens/apps_screen.dart';
import 'screens/home_screen.dart';
import 'screens/miss_log_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/people_screen.dart';
import 'screens/splash_screen.dart';

class VaniApp extends StatelessWidget {
  const VaniApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: VaniStrings.appName,
      debugShowCheckedModeBanner: false,
      theme: VaniLook.light.theme,
      darkTheme: VaniLook.dark.theme,

      // The bars of Android follow the page.
      builder: (context, child) {
        final look = VaniLook.of(context);
        final icons = look.isDark ? Brightness.light : Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: icons,
            systemNavigationBarColor: look.background,
            systemNavigationBarIconBrightness: icons,
          ),
          child: child!,
        );
      },

      initialRoute: '/splash',
      routes: {
        '/splash':     (_) => const SplashScreen(),
        '/onboarding': (_) => const OnboardingScreen(),
        '/home':       (_) => const HomeScreen(),
        '/people':     (_) => const PeopleScreen(),
        '/apps':       (_) => const AppsScreen(),
        '/misslog':    (_) => const MissLogScreen(),
      },
    );
  }
}
