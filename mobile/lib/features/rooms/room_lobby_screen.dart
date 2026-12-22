import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/services/permission_service.dart';
import '../../core/theme/hearth_theme.dart';
import '../../core/widgets/config_notice_banner.dart';
import '../../core/widgets/hearth_button.dart';
import 'video_room_screen.dart';

/// Pre-join video room lobby.
///
/// Safety rule: microphone and camera ALWAYS default to OFF before the user
/// explicitly opts in and grants OS permissions.
class RoomLobbyScreen extends ConsumerStatefulWidget {
  const RoomLobbyScreen({
    required this.roomId,
    required this.roomTitle,
    super.key,
  });

  final String roomId;
  final String roomTitle;

  @override
  ConsumerState<RoomLobbyScreen> createState() => _RoomLobbyScreenState();
}

class _RoomLobbyScreenState extends ConsumerState<RoomLobbyScreen> {
  // Non-negotiable privacy default: mic and camera ALWAYS start OFF.
  bool _micEnabled = false;
  bool _cameraEnabled = false;
  bool _joining = false;
  bool _guidelinesReviewed = false;
  String? _error;
  MediaPermissionSnapshot _permissions = const MediaPermissionSnapshot(
    camera: MediaPermissionState.denied,
    microphone: MediaPermissionState.denied,
  );

  @override
  void initState() {
    super.initState();
    _checkPermissions();
  }

  Future<void> _checkPermissions() async {
    final snapshot =
        await ref.read(permissionServiceProvider).checkMediaPermissions();
    if (mounted) setState(() => _permissions = snapshot);
  }

  Future<void> _toggleMic() async {
    if (_micEnabled) {
      setState(() => _micEnabled = false);
      return;
    }
    final status =
        await ref.read(permissionServiceProvider).requestMicrophone();
    if (!mounted) return;
    setState(() {
      _permissions = MediaPermissionSnapshot(
        camera: _permissions.camera,
        microphone: status,
      );
      if (status == MediaPermissionState.granted) {
        _micEnabled = true;
        _error = null;
      } else {
        _micEnabled = false;
        _error = status == MediaPermissionState.permanentlyDenied
            ? 'Microphone permission is permanently denied. Enable it in system settings to unmute.'
            : 'Microphone permission was denied. You can still join muted.';
      }
    });
  }

  Future<void> _toggleCamera() async {
    if (_cameraEnabled) {
      setState(() => _cameraEnabled = false);
      return;
    }
    final status = await ref.read(permissionServiceProvider).requestCamera();
    if (!mounted) return;
    setState(() {
      _permissions = MediaPermissionSnapshot(
        camera: status,
        microphone: _permissions.microphone,
      );
      if (status == MediaPermissionState.granted) {
        _cameraEnabled = true;
        _error = null;
      } else {
        _cameraEnabled = false;
        _error = status == MediaPermissionState.permanentlyDenied
            ? 'Camera permission is permanently denied. Enable it in system settings to share video.'
            : 'Camera permission was denied. You can still join with video off.';
      }
    });
  }

  Future<void> _joinRoom() async {
    final repo = ref.read(hearthRepositoryProvider);
    if (!repo.isConfigured) {
      setState(() {
        _error =
            'Cannot join a live video room without SUPABASE_URL, SUPABASE_ANON_KEY, and server-minted LiveKit tokens.';
      });
      return;
    }

    setState(() {
      _joining = true;
      _error = null;
    });

    try {
      final grant = await repo.requestLiveKitToken(widget.roomId);
      if (!mounted) return;

      if (grant.blockedParticipantWarnings.isNotEmpty) {
        final proceed = await _confirmBlockedWarning(
          grant.blockedParticipantWarnings,
        );
        if (!proceed || !mounted) {
          setState(() => _joining = false);
          return;
        }
      }

      setState(() => _joining = false);
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => VideoRoomScreen(
            roomId: widget.roomId,
            roomTitle: widget.roomTitle,
            grant: grant,
            initialMicOn: _micEnabled,
            initialCameraOn: _cameraEnabled,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _joining = false;
        _error = e.toString().replaceFirst('HearthApiException', 'Error');
      });
    }
  }

  Future<bool> _confirmBlockedWarning(List<String> warnings) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Blocked participant notice'),
        content: Text(
          'A member you have blocked (or who blocked you) is currently in this room:\n\n${warnings.join('\n')}\n\nDo you still want to enter?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Go back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Enter anyway'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    final c = context.hearthColors;
    final canJoinLive =
        config.isSupabaseConfigured && widget.roomId != 'preview';

    return Scaffold(
      appBar: AppBar(title: const Text('Pre-join lobby')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(HearthSpacing.lg),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.roomTitle,
                    style: context.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Microphone and camera start OFF so you never enter unexpectedly.',
                    style: context.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: HearthSpacing.md),
                  if (!config.isSupabaseConfigured) ...[
                    ConfigNoticeBanner(
                      config: config,
                      onSetupTap: () => context.push('/setup'),
                    ),
                    const SizedBox(height: HearthSpacing.md),
                  ],
                  // Honest preview surface (never simulates fake video)
                  AspectRatio(
                    aspectRatio: 16 / 10,
                    child: Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: c.bgSubtle,
                        borderRadius: BorderRadius.circular(HearthRadius.modal),
                        border: Border.all(color: c.borderHairline),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            _cameraEnabled
                                ? Icons.videocam_outlined
                                : Icons.videocam_off_outlined,
                            size: 40,
                            color: _cameraEnabled
                                ? c.statusLive
                                : c.textTertiary,
                          ),
                          const SizedBox(height: HearthSpacing.sm),
                          Text(
                            _cameraEnabled
                                ? 'Camera ready (will publish on join)'
                                : 'Camera is off',
                            style: context.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _micEnabled
                                ? 'Microphone unmuted on join'
                                : 'Microphone muted on join',
                            style: context.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: HearthSpacing.md),
                  Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          button: true,
                          toggled: _micEnabled,
                          label: _micEnabled
                              ? 'Turn microphone off before joining'
                              : 'Turn microphone on before joining',
                          child: OutlinedButton.icon(
                            key: const Key('lobby_mic_toggle'),
                            onPressed: _toggleMic,
                            style: OutlinedButton.styleFrom(
                              backgroundColor:
                                  _micEnabled ? c.statusLiveSoft : c.bgSurface,
                              side: BorderSide(
                                color: _micEnabled
                                    ? c.statusLive
                                    : c.borderStrong,
                              ),
                            ),
                            icon: Icon(
                              _micEnabled
                                  ? Icons.mic_rounded
                                  : Icons.mic_off_rounded,
                              color:
                                  _micEnabled ? c.statusLive : c.textPrimary,
                            ),
                            label: Text(
                              _micEnabled ? 'Mic: ON' : 'Mic: OFF',
                              style: TextStyle(
                                color:
                                    _micEnabled ? c.statusLive : c.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: HearthSpacing.sm),
                      Expanded(
                        child: Semantics(
                          button: true,
                          toggled: _cameraEnabled,
                          label: _cameraEnabled
                              ? 'Turn camera off before joining'
                              : 'Turn camera on before joining',
                          child: OutlinedButton.icon(
                            key: const Key('lobby_camera_toggle'),
                            onPressed: _toggleCamera,
                            style: OutlinedButton.styleFrom(
                              backgroundColor: _cameraEnabled
                                  ? c.statusLiveSoft
                                  : c.bgSurface,
                              side: BorderSide(
                                color: _cameraEnabled
                                    ? c.statusLive
                                    : c.borderStrong,
                              ),
                            ),
                            icon: Icon(
                              _cameraEnabled
                                  ? Icons.videocam_rounded
                                  : Icons.videocam_off_rounded,
                              color:
                                  _cameraEnabled ? c.statusLive : c.textPrimary,
                            ),
                            label: Text(
                              _cameraEnabled ? 'Camera: ON' : 'Camera: OFF',
                              style: TextStyle(
                                color: _cameraEnabled
                                    ? c.statusLive
                                    : c.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_permissions.anyPermanentlyDenied) ...[
                    const SizedBox(height: HearthSpacing.md),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(HearthSpacing.sm),
                      decoration: BoxDecoration(
                        color: c.statusWarnSoft,
                        borderRadius: BorderRadius.circular(HearthRadius.card),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.settings_outlined,
                            color: c.statusWarn,
                            size: 20,
                          ),
                          const SizedBox(width: HearthSpacing.xs),
                          const Expanded(
                            child: Text(
                              'Some media permissions are permanently denied in OS settings.',
                              style: TextStyle(fontSize: 13),
                            ),
                          ),
                          TextButton(
                            onPressed: () => ref
                                .read(permissionServiceProvider)
                                .openSystemSettings(),
                            child: const Text('Settings'),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: HearthSpacing.md),
                  Card(
                    child: CheckboxListTile(
                      value: _guidelinesReviewed,
                      onChanged: (val) =>
                          setState(() => _guidelinesReviewed = val ?? false),
                      title: const Text('I will follow community guidelines'),
                      subtitle: Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(48, 32),
                          ),
                          onPressed: () => context.push('/guidelines'),
                          child: const Text('Read guidelines'),
                        ),
                      ),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: HearthSpacing.sm),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(HearthSpacing.sm),
                      decoration: BoxDecoration(
                        color: c.statusDangerSoft,
                        borderRadius: BorderRadius.circular(HearthRadius.card),
                      ),
                      child: Text(
                        _error!,
                        style: TextStyle(color: c.statusDanger, fontSize: 13),
                      ),
                    ),
                  ],
                  const SizedBox(height: HearthSpacing.lg),
                  HearthButton(
                    label: canJoinLive
                        ? 'Join moderated room'
                        : 'Configure backend to join live room',
                    icon: Icons.login_rounded,
                    expanded: true,
                    loading: _joining,
                    onPressed: (canJoinLive && _guidelinesReviewed)
                        ? _joinRoom
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
