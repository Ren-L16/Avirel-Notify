// history_screen.dart
//
// Shows each alert as a card: "Noise detected" and "Notification delivered"
// side by side, with the response time underneath.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'history_log.dart';

String _clock(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.hour)}:${two(d.minute)}:${two(d.second)}.${d.millisecond.toString().padLeft(3, '0')}';
}

String _date(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  Future<void> _confirmClear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear history?'),
        content: const Text('This deletes every logged alert.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Clear')),
        ],
      ),
    );
    if (ok == true) await HistoryLog.instance.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Response history'),
        actions: [
          IconButton(
            tooltip: 'Copy as CSV',
            icon: const Icon(Icons.copy),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: HistoryLog.instance.toCsv()));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('CSV copied. Paste it into Excel or Google Sheets.')),
                );
              }
            },
          ),
          IconButton(
            tooltip: 'Clear history',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _confirmClear(context),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: HistoryLog.instance,
        builder: (context, _) {
          final entries = HistoryLog.instance.entries;
          if (entries.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No alerts logged yet.\nWhen the noise threshold is exceeded, it will appear here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey),
                ),
              ),
            );
          }

          final synced = entries.where((e) => e.synced).map((e) => e.totalMs).toList();
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              _SummaryCard(totals: synced, count: entries.length),
              const SizedBox(height: 8),
              for (final e in entries) _EntryCard(entry: e),
            ],
          );
        },
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final List<int> totals;
  final int count;
  const _SummaryCard({required this.totals, required this.count});

  @override
  Widget build(BuildContext context) {
    final hasData = totals.isNotEmpty;
    final avg = hasData ? totals.reduce((a, b) => a + b) / totals.length : 0;
    final fastest = hasData ? totals.reduce((a, b) => a < b ? a : b) : 0;
    final slowest = hasData ? totals.reduce((a, b) => a > b ? a : b) : 0;

    Widget stat(String label, String value) => Expanded(
          child: Column(
            children: [
              Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 2),
              Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey)),
            ],
          ),
        );

    return Card(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                stat('Alerts', '$count'),
                stat('Average', hasData ? '${avg.round()} ms' : '--'),
                stat('Fastest', hasData ? '$fastest ms' : '--'),
                stat('Slowest', hasData ? '$slowest ms' : '--'),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Response time = notification delivered minus noise detected (clock-synced alerts only)',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}

class _EntryCard extends StatelessWidget {
  final LogEntry entry;
  const _EntryCard({required this.entry});

  Widget _timeBlock(String label, int ms, IconData icon) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(icon, size: 16, color: Colors.grey),
              const SizedBox(width: 4),
              Flexible(child: Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey))),
            ]),
            const SizedBox(height: 4),
            Text(_clock(ms),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()])),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final e = entry;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('${e.db.toStringAsFixed(1)} dB',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const Spacer(),
                Text(_date(e.detectedAtMs), style: const TextStyle(color: Colors.grey)),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _timeBlock('Noise detected', e.detectedAtMs, Icons.mic),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(Icons.arrow_forward, color: Colors.grey),
                ),
                _timeBlock('Notification delivered', e.notifiedAtMs, Icons.notifications_active),
              ],
            ),
            const Divider(height: 20),
            Row(
              children: [
                Chip(
                  label: Text('${e.totalMs} ms', style: const TextStyle(fontWeight: FontWeight.bold)),
                  avatar: const Icon(Icons.timer, size: 16),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Bluetooth ${e.bleDelayMs} ms  +  phone ${e.notifyDelayMs} ms',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
              ],
            ),
            if (!e.synced)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'Clock not synced: detected time is approximate.',
                  style: TextStyle(fontSize: 11, color: Colors.orange),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
