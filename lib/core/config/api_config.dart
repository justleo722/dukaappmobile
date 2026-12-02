class ApiConfig {
  ApiConfig._();

  // ── Base URL ────────────────────────────────────────────────────────────────
  // Production → https://dukaapp.com (root, no subfolder)
  // Development → http://localhost/dukaapp (switch back before deploying)
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://dukaapp.com',
  );
  static const String _subFolder = '';

  static const String appApiBase = '$baseUrl$_subFolder/api/v1/app';

  static const Duration connectTimeout = Duration(seconds: 30);
  static const Duration receiveTimeout = Duration(seconds: 30);
  static const Duration sendTimeout   = Duration(seconds: 30);

  /// Request/response logging: debug builds only (printing every body —
  /// the whole stock list — slows release builds down).
  static bool enableLogging = !const bool.fromEnvironment('dart.vm.product');

  // Auth endpoints
  static const String authSignin = '$appApiBase/auth/signin';
  static const String authRegister = '$appApiBase/auth/register';
  static const String authAddShop = '$appApiBase/auth/addshop';
  static String authSwitchShop(String shopId) =>
      '$appApiBase/auth/switchshop/$shopId';
  static const String authResetSend = '$appApiBase/auth/reset/send';
  static const String authSignout = '$appApiBase/auth/signout';
  static const String authConstants = '$appApiBase/auth/constants';

  // Generic data endpoints
  static String getData(String key) => '$appApiBase/get/getdata/$key';
  static String getReport(String key) => '$appApiBase/get/getreport/$key';
  static const String dashboard = '$appApiBase/get/dashboard';
  static String postData(String key) => '$appApiBase/post/postdata/$key';
}
