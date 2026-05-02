import "package:shared_preferences/shared_preferences.dart";

class LinkoPreferencesService {
  static const backendUrlKey = "linko.backend_url.v1";
  static const defaultBackendUrl = "http://127.0.0.1:8787";

  Future<String> loadBackendUrl() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(backendUrlKey)?.trim();
    if (saved == null || saved.isEmpty) {
      return defaultBackendUrl;
    }
    return saved;
  }

  Future<void> saveBackendUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(backendUrlKey, url.trim());
  }
}
