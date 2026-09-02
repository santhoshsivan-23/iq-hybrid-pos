import 'package:flutter/material.dart';
import '../services/sync/local_sync_client.dart';
import '../services/sync/offline_sync_queue.dart';

/// Top header widget in Sub Terminal displaying Wi-Fi connection and sync status.
class SubTerminalSyncStatusWidget extends StatelessWidget {
  const SubTerminalSyncStatusWidget({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([LocalSyncClient.instance, OfflineSyncQueue.instance]),
      builder: (context, _) {
        final client = LocalSyncClient.instance;
        final queue = OfflineSyncQueue.instance;
        final state = client.state;
        final pending = queue.pendingCount;

        Color indicatorColor;
        String label;

        switch (state) {
          case SyncConnectionState.connected:
          case SyncConnectionState.synced:
            indicatorColor = const Color(0xFF10B981);
            label = pending > 0 ? 'Syncing ($pending)' : 'Online • ${client.serverIp}';
            break;
          case SyncConnectionState.syncing:
            indicatorColor = const Color(0xFF3B82F6);
            label = 'Syncing...';
            break;
          case SyncConnectionState.connecting:
            indicatorColor = const Color(0xFFF59E0B);
            label = 'Connecting...';
            break;
          case SyncConnectionState.connectionLost:
            indicatorColor = const Color(0xFFEF4444);
            label = pending > 0 ? 'Offline ($pending Q)' : 'Connection Lost';
            break;
          case SyncConnectionState.offline:
            indicatorColor = const Color(0xFF6B7280);
            label = pending > 0 ? 'Offline ($pending Q)' : 'Offline';
            break;
        }

        return InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _showConnectionSettingsDialog(context),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: indicatorColor.withOpacity(0.12),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: indicatorColor.withOpacity(0.35), width: 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: indicatorColor,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: indicatorColor.withOpacity(0.5),
                        blurRadius: 4,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: indicatorColor,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.refresh, size: 14, color: indicatorColor),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showConnectionSettingsDialog(BuildContext context) {
    final client = LocalSyncClient.instance;
    final queue = OfflineSyncQueue.instance;
    final ipController = TextEditingController(text: client.serverIp);

    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(Icons.router, color: Color(0xFF2563EB)),
              const SizedBox(width: 8),
              const Text('Primary POS Connection', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _infoRow('Status', client.state.name.toUpperCase()),
              _infoRow('Terminal Code', client.terminalCode),
              _infoRow('Last Sync', client.lastSyncTime != null 
                  ? client.lastSyncTime!.toIso8601String().split('.').first.replaceAll('T', ' ')
                  : 'Never'),
              _infoRow('Offline Queue Backlog', '${queue.pendingCount} pending events'),
              const Divider(height: 20),
              const Text('Primary POS IP Address:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              TextField(
                controller: ipController,
                decoration: InputDecoration(
                  hintText: 'e.g. 192.168.1.100',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                LocalSyncClient.instance.syncNow();
                Navigator.pop(ctx);
              },
              child: const Text('Sync Now'),
            ),
            ElevatedButton(
              onPressed: () {
                LocalSyncClient.instance.setServerAddress(ipController.text);
                Navigator.pop(ctx);
              },
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB)),
              child: const Text('Save & Connect', style: TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 13, color: Colors.grey)),
          Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
