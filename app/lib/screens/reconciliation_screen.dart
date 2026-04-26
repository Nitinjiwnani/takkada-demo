import 'package:flutter/material.dart';
import '../services/api_service.dart';

class ReconciliationScreen extends StatefulWidget {
  const ReconciliationScreen({super.key});
  @override
  State<ReconciliationScreen> createState() => _ReconciliationScreenState();
}

class _ReconciliationScreenState extends State<ReconciliationScreen> {
  List<dynamic> _payments = [];
  bool _loading = false;
  String? _busyPaymentId;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    try {
      final p = await ApiService.payments();
      if (mounted) setState(() { _payments = p; _loading = false; });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load: $e')),
        );
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _action(String action, Map<String, dynamic> p) async {
    setState(() => _busyPaymentId = p['payment_id']?.toString());
    try {
      final result = action == 'reconcile'
          ? await ApiService.reconcile(p)
          : await ApiService.simulateLostResponse(p);
      if (!mounted) return;
      final status = (result['status'] ?? 'done').toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${p['payment_id']} → $status')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    } finally {
      setState(() => _busyPaymentId = null);
      await _refresh();
    }
  }

  Color _statusColor(String s) {
    switch (s) {
      case 'Reconciled':
        return Colors.green;
      case 'Duplicate Prevented':
        return Colors.blue;
      case 'Tally Unreachable':
      case 'Wrong Company':
      case 'Needs Review':
        return Colors.orange;
      default:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reconciliation Demo'),
        actions: [
          IconButton(
            icon: const Icon(Icons.restart_alt),
            tooltip: 'Reset connector state',
            onPressed: () async {
              await ApiService.reset();
              await _refresh();
            },
          ),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _refresh),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: _payments.isEmpty && _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: _payments.length + 1,
                itemBuilder: (ctx, i) {
                  if (i == 0) return _howToCard();
                  final p = _payments[i - 1] as Map<String, dynamic>;
                  return _paymentCard(p);
                },
              ),
      ),
    );
  }

  Widget _howToCard() => Card(
        color: Colors.blue[50],
        child: const Padding(
          padding: EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('How to demo idempotency',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              SizedBox(height: 6),
              Text(
                '1. Tap "Simulate Lost Response" on pay_001 → server commits the voucher but the response is lost (504).\n'
                '2. Tap "Reconcile" on pay_001 again → it returns "Duplicate Prevented" instead of creating a second voucher.\n'
                '3. Use the reset button (↻) in the app bar to clear state and replay.',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
      );

  Widget _paymentCard(Map<String, dynamic> p) {
    final status = (p['status'] ?? 'Pending Sync').toString();
    final isBusy = _busyPaymentId == p['payment_id']?.toString();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('${p['party']}',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 16)),
                ),
                Text('₹${p['amount']}'),
              ],
            ),
            Text('${p['payment_id']} • ${p['invoice_ref']}',
                style: TextStyle(color: Colors.grey[600], fontSize: 12)),
            const SizedBox(height: 8),
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _statusColor(status).withOpacity(0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    status,
                    style: TextStyle(
                      color: _statusColor(status),
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ),
                const Spacer(),
                if (p['tally_master_id'] != null)
                  Text('MID: ${p['tally_master_id']}',
                      style: const TextStyle(
                          fontSize: 11, fontFamily: 'monospace')),
              ],
            ),
            if ((p['attempts'] ?? 0) > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'attempts: ${p['attempts']}'
                  '${p['last_error'] != null ? ' • ${p['last_error']}' : ''}',
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: isBusy ? null : () => _action('reconcile', p),
                  child: isBusy
                      ? const SizedBox(
                          height: 14,
                          width: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Reconcile'),
                ),
                OutlinedButton(
                  onPressed: isBusy ? null : () => _action('lost', p),
                  child: const Text('Simulate Lost Response'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
