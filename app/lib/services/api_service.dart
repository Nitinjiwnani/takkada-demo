import 'dart:convert';
import 'package:http/http.dart' as http;

/// Talks to the Node connector running on the Windows laptop.
///
/// IMPORTANT: set [baseUrl] to the Windows laptop's IPv4 address on your Wi-Fi.
/// Find it on Windows: open Command Prompt and run `ipconfig`,
/// look for "IPv4 Address" under your active adapter (e.g. 192.168.1.5).
class ApiService {
static const String baseUrl = 'http://10.178.16.144:4000';
  static const _timeout = Duration(seconds: 6);

  static Future<Map<String, dynamic>> health() async {
    final r = await http.get(Uri.parse('$baseUrl/health')).timeout(_timeout);
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  static Future<List<dynamic>> payments() async {
    final r = await http.get(Uri.parse('$baseUrl/payments')).timeout(_timeout);
    return jsonDecode(r.body) as List<dynamic>;
  }

  static Future<Map<String, dynamic>> reconcile(Map<String, dynamic> payment) async {
    final r = await http
        .post(
          Uri.parse('$baseUrl/reconcile'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(payment),
        )
        .timeout(_timeout);
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  /// Demo: connector commits the voucher + mapping but the response is "lost"
  /// (returns 504). The next call to [reconcile] for the same payment_id
  /// should return "Duplicate Prevented" — the entire point of the assignment.
  static Future<Map<String, dynamic>> simulateLostResponse(
      Map<String, dynamic> payment) async {
    final r = await http
        .post(
          Uri.parse('$baseUrl/reconcile/lost-response'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(payment),
        )
        .timeout(_timeout);
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  static Future<void> reset() async {
    await http.post(Uri.parse('$baseUrl/reset')).timeout(_timeout);
  }
}
