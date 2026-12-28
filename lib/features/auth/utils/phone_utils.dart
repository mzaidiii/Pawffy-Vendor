class Country {
  final String name;
  final String code;
  final String dialCode;

  const Country({
    required this.name,
    required this.code,
    required this.dialCode,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Country &&
          runtimeType == other.runtimeType &&
          code == other.code &&
          dialCode == other.dialCode;

  @override
  int get hashCode => code.hashCode ^ dialCode.hashCode;
}

const List<Country> kCountries = [
  Country(name: 'United States', code: 'US', dialCode: '+1'),
  Country(name: 'United Kingdom', code: 'GB', dialCode: '+44'),
  Country(name: 'Canada', code: 'CA', dialCode: '+1'),
  Country(name: 'India', code: 'IN', dialCode: '+91'),
  Country(name: 'Australia', code: 'AU', dialCode: '+61'),
  Country(name: 'Afghanistan', code: 'AF', dialCode: '+93'),
  Country(name: 'Albania', code: 'AL', dialCode: '+355'),
  Country(name: 'Algeria', code: 'DZ', dialCode: '+213'),
  Country(name: 'Argentina', code: 'AR', dialCode: '+54'),
  Country(name: 'Austria', code: 'AT', dialCode: '+43'),
  Country(name: 'Bahrain', code: 'BH', dialCode: '+973'),
  Country(name: 'Bangladesh', code: 'BD', dialCode: '+880'),
  Country(name: 'Belgium', code: 'BE', dialCode: '+32'),
  Country(name: 'Brazil', code: 'BR', dialCode: '+55'),
  Country(name: 'Chile', code: 'CL', dialCode: '+56'),
  Country(name: 'China', code: 'CN', dialCode: '+86'),
  Country(name: 'Colombia', code: 'CO', dialCode: '+57'),
  Country(name: 'Czech Republic', code: 'CZ', dialCode: '+420'),
  Country(name: 'Denmark', code: 'DK', dialCode: '+45'),
  Country(name: 'Egypt', code: 'EG', dialCode: '+20'),
  Country(name: 'Finland', code: 'FI', dialCode: '+358'),
  Country(name: 'France', code: 'FR', dialCode: '+33'),
  Country(name: 'Germany', code: 'DE', dialCode: '+49'),
  Country(name: 'Greece', code: 'GR', dialCode: '+30'),
  Country(name: 'Hong Kong', code: 'HK', dialCode: '+852'),
  Country(name: 'Hungary', code: 'HU', dialCode: '+36'),
  Country(name: 'Indonesia', code: 'ID', dialCode: '+62'),
  Country(name: 'Ireland', code: 'IE', dialCode: '+353'),
  Country(name: 'Israel', code: 'IL', dialCode: '+972'),
  Country(name: 'Italy', code: 'IT', dialCode: '+39'),
  Country(name: 'Japan', code: 'JP', dialCode: '+81'),
  Country(name: 'Jordan', code: 'JO', dialCode: '+962'),
  Country(name: 'Kenya', code: 'KE', dialCode: '+254'),
  Country(name: 'Kuwait', code: 'KW', dialCode: '+965'),
  Country(name: 'Lebanon', code: 'LB', dialCode: '+961'),
  Country(name: 'Malaysia', code: 'MY', dialCode: '+60'),
  Country(name: 'Mexico', code: 'MX', dialCode: '+52'),
  Country(name: 'Morocco', code: 'MA', dialCode: '+212'),
  Country(name: 'Nepal', code: 'NP', dialCode: '+977'),
  Country(name: 'Netherlands', code: 'NL', dialCode: '+31'),
  Country(name: 'New Zealand', code: 'NZ', dialCode: '+64'),
  Country(name: 'Nigeria', code: 'NG', dialCode: '+234'),
  Country(name: 'Norway', code: 'NO', dialCode: '+47'),
  Country(name: 'Oman', code: 'OM', dialCode: '+968'),
  Country(name: 'Pakistan', code: 'PK', dialCode: '+92'),
  Country(name: 'Peru', code: 'PE', dialCode: '+51'),
  Country(name: 'Philippines', code: 'PH', dialCode: '+63'),
  Country(name: 'Poland', code: 'PL', dialCode: '+48'),
  Country(name: 'Portugal', code: 'PT', dialCode: '+351'),
  Country(name: 'Qatar', code: 'QA', dialCode: '+974'),
  Country(name: 'Romania', code: 'RO', dialCode: '+40'),
  Country(name: 'Russia', code: 'RU', dialCode: '+7'),
  Country(name: 'Saudi Arabia', code: 'SA', dialCode: '+966'),
  Country(name: 'Singapore', code: 'SG', dialCode: '+65'),
  Country(name: 'South Africa', code: 'ZA', dialCode: '+27'),
  Country(name: 'South Korea', code: 'KR', dialCode: '+82'),
  Country(name: 'Spain', code: 'ES', dialCode: '+34'),
  Country(name: 'Sri Lanka', code: 'LK', dialCode: '+94'),
  Country(name: 'Sweden', code: 'SE', dialCode: '+46'),
  Country(name: 'Switzerland', code: 'CH', dialCode: '+41'),
  Country(name: 'Taiwan', code: 'TW', dialCode: '+886'),
  Country(name: 'Thailand', code: 'TH', dialCode: '+66'),
  Country(name: 'Turkey', code: 'TR', dialCode: '+90'),
  Country(name: 'Ukraine', code: 'UA', dialCode: '+380'),
  Country(name: 'United Arab Emirates', code: 'AE', dialCode: '+971'),
  Country(name: 'Vietnam', code: 'VN', dialCode: '+84'),
];

String countryFlag(String code) => code
    .toUpperCase()
    .codeUnits
    .map((c) => String.fromCharCode(0x1F1E6 + c - 65))
    .join();

/// Normalizes a user-typed phone string to E.164 format (no spaces/dashes).
String formatToE164(String raw, {required String dialCode}) {
  String cleaned = raw.trim().replaceAll(RegExp(r'[\s\-\(\)]'), '');
  if (cleaned.startsWith('+')) {
    return '+${cleaned.substring(1).replaceAll(RegExp(r'\D'), '')}';
  }
  cleaned = cleaned.replaceAll(RegExp(r'\D'), '');
  if (cleaned.startsWith('0')) {
    cleaned = cleaned.substring(1);
  }
  return '$dialCode$cleaned';
}

/// Validates a local or E.164 phone input field.
String? validatePhoneInput(String value) {
  final cleaned = value.trim().replaceAll(RegExp(r'[\s\-\(\)]'), '');
  if (cleaned.isEmpty) return 'Phone number is required';
  if (cleaned.startsWith('+')) {
    final digits = cleaned.substring(1);
    if (!RegExp(r'^[0-9]+$').hasMatch(digits)) {
      return 'Enter valid digits only';
    }
    if (digits.length < 7 || digits.length > 15) {
      return 'Enter a valid phone number with country code';
    }
    return null;
  }
  if (!RegExp(r'^[0-9]+$').hasMatch(cleaned)) {
    return 'Enter valid digits only';
  }
  if (cleaned.length < 6) return 'Phone number is too short';
  if (cleaned.length > 15) return 'Phone number is too long';
  return null;
}

/// Validates an email address input field.
String? validateEmailInput(String value) {
  final email = value.trim();
  if (email.isEmpty) return 'Email is required';
  final emailRegex = RegExp(r'^[\w\.\+\-]+@([\w\-]+\.)+[\w\-]{2,}$');
  if (!emailRegex.hasMatch(email)) return 'Enter a valid email address';
  return null;
}

/// Validates a 6-digit OTP code while keeping it as a string (preserving leading zeros).
String? validateOtpCode(String value) {
  final code = value.trim();
  if (code.isEmpty) return 'OTP code is required';
  if (!RegExp(r'^\d{6}$').hasMatch(code)) {
    return 'OTP must be 6 digits';
  }
  return null;
}
