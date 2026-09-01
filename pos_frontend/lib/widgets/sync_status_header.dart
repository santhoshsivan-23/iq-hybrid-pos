import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../services/sync/local_sync_server.dart';
import '../services/sync/peer_mesh_sync_service.dart';

/// Top header widget displaying local IP server and connected sub-terminals sync status,
/// with Sync ON/OFF toggle and Manual Sync Data action.
class PrimarySyncStatusWidget extends StatefulWidget {
  const PrimarySyncStatusWidget({super.key});

  @override
  State<PrimarySyncStatusWidget> createState() => _PrimarySyncStatusWidgetState();
}

class _PrimarySyncStatusWidgetState extends State<PrimarySyncStatusWidget> {
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([LocalSyncServer.instance, PeerMeshSyncService.instance]),
      builder: (context, _) {
        final server = LocalSyncServer.instance;
        final mesh = PeerMeshSyncService.instance;
        final isRunning = server.isRunning;
        final isSyncEnabled = server.isSyncEnabled;
        final peerCount = mesh.totalPeerCount;

        Color indicatorColor;
        String label;

        if (!isSyncEnabled) {
          indicatorColor = const Color(0xFF6B7280); // Gray
          label = 'Sync OFF';
        } else if (isRunning) {
          indicatorColor = const Color(0xFF10B981); // Emerald Green
          label = peerCount > 0
              ? 'Live Sync • $peerCount Device${peerCount > 1 ? 's' : ''}'
              : 'Live Sync • ${server.localIp}';
        } else {
          indicatorColor = const Color(0xFFEF4444); // Red
          label = 'Sync Error';
        }

        return InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _showSyncControlDialog(context),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: indicatorColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: indicatorColor.withValues(alpha: 0.35), width: 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: indicatorColor,
                    shape: BoxShape.circle,
                    boxShadow: isSyncEnabled && isRunning
                        ? [
                            BoxShadow(
                              color: indicatorColor.withValues(alpha: 0.5),
                              blurRadius: 6,
                              spreadRadius: 1,
                            ),
                          ]
                        : [],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: indicatorColor,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showSyncControlDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) {
        return const _SyncControlDialog();
      },
    );
  }
}

class _SyncControlDialog extends StatefulWidget {
  const _SyncControlDialog();

  @override
  State<_SyncControlDialog> createState() => _SyncControlDialogState();
}

class _SyncControlDialogState extends State<_SyncControlDialog> {
  bool _isSyncing = false;

  Future<void> _triggerManualSync() async {
    setState(() => _isSyncing = true);
    await PeerMeshSyncService.instance.connectToPeers();
    final success = await LocalSyncServer.instance.performManualDataSync();
    if (!mounted) return;
    setState(() => _isSyncing = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: success ? AppConstants.posGreenDark : AppConstants.posRed,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: const Duration(seconds: 2),
        content: Text(
          success
              ? 'Data synchronized with local database & connected devices!'
              : 'Failed to synchronize data.',
          style: GoogleFonts.inter(fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: LocalSyncServer.instance,
      builder: (context, _) {
        final server = LocalSyncServer.instance;

        return AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.sync_rounded, color: Color(0xFF2563EB), size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Multi-Device POS Sync',
                      style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    Text(
                      'Local Wi-Fi peer synchronization',
                      style: GoogleFonts.inter(fontSize: 12, color: AppConstants.posTextLight),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Sync ON / OFF Switch ──
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: server.isSyncEnabled ? const Color(0xFFECFDF5) : const Color(0xFFF3F4F6),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: server.isSyncEnabled ? const Color(0xFFA7F3D0) : const Color(0xFFE5E7EB),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            server.isSyncEnabled ? 'Live Sync Enabled' : 'Live Sync Disabled',
                            style: GoogleFonts.inter(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                              color: server.isSyncEnabled ? const Color(0xFF065F46) : const Color(0xFF374151),
                            ),
                          ),
                          Text(
                            server.isSyncEnabled
                                ? 'Changes sync live across all POS devices'
                                : 'Device operates in isolated offline mode',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              color: server.isSyncEnabled ? const Color(0xFF047857) : const Color(0xFF6B7280),
                            ),
                          ),
                        ],
                      ),
                      Switch.adaptive(
                        value: server.isSyncEnabled,
                        activeTrackColor: AppConstants.posGreen,
                        activeThumbColor: Colors.white,
                        onChanged: (val) async {
                          await server.setSyncEnabled(val);
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                // ── Server Details ──
                _infoRow('Local IP Address', server.localIp),
                _infoRow('WebSocket Port', server.port.toString()),
                _infoRow('Server Status', server.isRunning ? 'Active & Listening' : 'Stopped'),
                _infoRow('Connected Devices', server.clientCount.toString()),
                const SizedBox(height: 12),
                const Divider(height: 1, color: AppConstants.posBorder),
                const SizedBox(height: 14),

                // ── Active Peers List ──
                if (server.clients.isEmpty)
                  Text(
                    'No other POS devices or sub-terminals connected.\nConnect other devices to the same Wi-Fi network.',
                    style: GoogleFonts.inter(fontSize: 12, color: AppConstants.posTextMedium, height: 1.4),
                  )
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Connected Terminals (${server.clientCount}):',
                        style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 13, color: AppConstants.posTextDark),
                      ),
                      const SizedBox(height: 6),
                      ...server.clients.map((c) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(
                              children: [
                                const Icon(Icons.devices_rounded, size: 16, color: AppConstants.posGreenDark),
                                const SizedBox(width: 8),
                                Text(
                                  '${c.terminalCode} (${c.remoteAddress})',
                                  style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          )),
                    ],
                  ),
              ],
            ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
          actions: [
            // Sync Data Button
            ElevatedButton.icon(
              onPressed: (_isSyncing || !server.isSyncEnabled) ? null : _triggerManualSync,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              icon: _isSyncing
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : const Icon(Icons.cloud_sync_rounded, size: 18),
              label: Text(
                _isSyncing ? 'Syncing...' : 'Sync Data',
                style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                'Close',
                style: GoogleFonts.inter(fontWeight: FontWeight.w600, color: AppConstants.posTextMedium),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: GoogleFonts.inter(fontSize: 12.5, color: AppConstants.posTextMedium)),
          Text(value, style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppConstants.posTextDark)),
        ],
      ),
    );
  }
}
