/// Production backend configuration for TorqX Auto.
///
/// Override at build/run time with:
/// `flutter run --dart-define=API_BASE_URL=http://10.0.2.2:5000/api`
class ApiConfig {
  ApiConfig._();

  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://torqx-backend.onrender.com/api',
  );
}
