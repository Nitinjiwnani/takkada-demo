import 'dart:async';
import 'package:flutter/material.dart';
import '../services/api_service.dart';

class ConnectorHealthScreen extends StatefulWidget {
  const ConnectorHealthScreen({super.key});
  @override
  State<ConnectorHealthScreen> createState() => _ConnectorHealthScreenState();
}

class _ConnectorHealthScreenState extends State<ConnectorHealthScreen> {
  Map<String, dynamic>? _health;
  String? _error;
  Timer? _timer;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final h = await ApiService.health();
      if (mounted) {
        setState(() {
          _health = h;
          _error = null;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Connector Health'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _refresh),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_error != null) _errorCard(_error!),
            if (_health != null) ..._healthRows(_health!),
            if (_health == null && _error == null)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(40),
                  child: CircularProgressIndicator(),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _healthRows(Map<String, dynamic> h) {
    final tally = (h['tally'] as Map?) ?? {};
    final mode = (h['mode'] ?? '?').toString();
    return [
      _statusTile(
        title: 'Node connector',
        value: 'Connected',
        ok: true,
        subtitle: ApiService.baseUrl,
      ),
      _statusTile(
        title: 'Tally reachable',
        value: tally['reachable'] == true ? 'Yes' : 'No',
        ok: tally['reachable'] == true,
        subtitle: tally['probe_error']?.toString(),
      ),
      _statusTile(
        title: 'Mode',
        value: mode.toUpperCase(),
        ok: mode == 'real',
        subtitle: mode == 'mock'
            ? 'Tally HTTP-XML not detected → using mock voucher writes'
            : 'Real Tally HTTP-XML detected',
      ),
      _statusTile(
        title: 'Voucher map size',
        value: '${h['voucher_map_size'] ?? 0}',
        ok: true,
      ),
      _statusTile(
        title: 'DLQ depth',
        value: '${h['dlq_depth'] ?? 0}',
        ok: (h['dlq_depth'] ?? 0) == 0,
      ),
    ];
  }

  Widget _statusTile({
    required String title,
    required String value,
    required bool ok,
    String? subtitle,
  }) {
    return Card(
      child: ListTile(
        leading: Icon(
          ok ? Icons.check_circle : Icons.warning_amber,
          color: ok ? Colors.green : Colors.orange,
        ),
        title: Text(title),
        subtitle: subtitle != null ? Text(subtitle) : null,
        trailing: Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
    );
  }

  Widget _errorCard(String msg) => Card(
        color: Colors.red[50],
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Cannot reach connector',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(msg),
              const SizedBox(height: 8),
              const Text(
                'Check that:\n'
                '• Mac and Windows are on the same Wi-Fi\n'
                '• server.js is running on Windows (npm start)\n'
                '• ApiService.baseUrl matches the Windows IPv4 (run ipconfig)',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
      );
}
