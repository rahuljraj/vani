// lib/core/constants.dart

class VaniStrings {
  static const appName       = 'VANI';
  static const tagline       = 'Aapki awaaz. Aapka phone.';
}

class VaniPackages {
  // Blinkit kept the legacy Grofers package after the rebrand (device-verified)
  static const blinkit   = 'com.grofers.customerapp';
  static const swiggy    = 'in.swiggy.android';
  static const zomato    = 'com.application.zomato';
  static const whatsapp  = 'com.whatsapp';
  static const maps      = 'com.google.android.apps.maps';
  static const youtube   = 'com.google.android.youtube';
  static const amazon    = 'in.amazon.mShop.android.shopping';
  static const flipkart  = 'com.flipkart.android';
  static const phonePe   = 'com.phonepe.app';
  static const gpay      = 'com.google.android.apps.nbu.paisa.user';

  /// Uber, Ola, Rapido and Namma Yatri.
  static const rides = {
    'com.ubercab',
    'com.olacabs.customer',
    'com.rapido.passenger',
    'in.juspay.nammayatri',
  };
}

class VaniDurations {
  static const splashDelay        = Duration(seconds: 2);
  static const speechStartDelay   = Duration(milliseconds: 800);
  static const appOpenDelay       = Duration(milliseconds: 600);
  static const accessibilityDelay = Duration(milliseconds: 1200);
  static const pulseAnimation     = Duration(milliseconds: 1200);
  static const fadeAnimation      = Duration(milliseconds: 300);
}
