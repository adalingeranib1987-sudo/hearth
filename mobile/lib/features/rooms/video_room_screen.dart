import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

import '../../core/models/domain_models.dart';
import '../../core/providers.dart';
import '../../core/theme/hearth_theme.dart';
import '../../core/widgets/hearth_button.dart';
import '../../core/widgets/report_sheet.dart';

enum _RoomConnectionPhase {
  connecting,
  connected,
  reconnecting,
  disconnected,
  failed,
}

/// Real LiveKit WebRTC group video room powered strictly by `livekit_client`
/// and server-minted short-lived room tokens from `/functions/v1/livekit-token`.
class VideoRoomScreen extends ConsumerStatefulWidget {
  const VideoRoomScreen({
    required this.roomId,
    required this.roomTitle,
    required this.grant,
    this.initialMicOn = false,
    this.initialCameraOn = false,
    super.key,
  });

  final String roomId;
  final String roomTitle;
  final LiveKitTokenGrant grant;
  final bool initialMicOn;
  final bool initialCameraOn;

  @override
  ConsumerState<VideoRoomScreen> createState() => _VideoRoomScreenState();
}

class _VideoRoomScreenState extends ConsumerState<VideoRoomScreen> {
  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _listener;
  _RoomConnectionPhase _phase = _RoomConnectionPhase.connecting;
  String? _statusMessage;
  bool _micEnabled = false;
  bool _cameraEnabled = false;
  bool _speakerOn = true;
  bool _isLocked = false;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _micEnabled = widget.initialMicOn;
    _cameraEnabled = widget.initialCameraOn;
    _connect();
  }

  @override
  void dispose() {
    unawaited(_disconnectAndDispose());
    super.dispose();
  }

  Future<void> _connect() async {
    setState(() {
      _phase = _RoomConnectionPhase.connecting;
      _statusMessage = 'Connecting securely to ${widget.roomTitle}…';
    });

    final room = lk.Room(
      roomOptions: const lk.RoomOptions(
        adaptiveStream: true,
        dynacast: true,
        defaultAudioPublishOptions: lk.AudioPublishOptions(dtx: true),
      ),
    );

    final listener = room.createListener();
    listener
      ..on<lk.RoomDisconnectedEvent>((event) {
        if (!mounted || _leaving) return;
        setState(() {
          _phase = _RoomConnectionPhase.disconnected;
          _statusMessage =
              'Disconnected from room (${event.reason?.name ?? 'connection closed'}).';
        });
      })
      ..on<lk.RoomReconnectingEvent>((_) {
        if (!mounted) return;
        setState(() {
          _phase = _RoomConnectionPhase.reconnecting;
          _statusMessage = 'Connection unstable — reconnecting…';
        });
      })
      ..on<lk.RoomReconnectedEvent>((_) {
        if (!mounted) return;
        setState(() {
          _phase = _RoomConnectionPhase.connected;
          _statusMessage = null;
        });
      })
      ..on<lk.ParticipantConnectedEvent>((_) => _safeRefresh())
      ..on<lk.ParticipantDisconnectedEvent>((_) => _safeRefresh())
      ..on<lk.TrackSubscribedEvent>((_) => _safeRefresh())
      ..on<lk.TrackUnsubscribedEvent>((_) => _safeRefresh())
      ..on<lk.TrackMutedEvent>((_) => _safeRefresh())
      ..on<lk.TrackUnmutedEvent>((_) => _safeRefresh())
      ..on<lk.LocalTrackPublishedEvent>((_) => _safeRefresh())
      ..on<lk.LocalTrackUnpublishedEvent>((_) => _safeRefresh())
      ..on<lk.ActiveSpeakersChangedEvent>((_) => _safeRefresh())
      ..on<lk.ParticipantConnectionQualityUpdatedEvent>((_) => _safeRefresh());

    _room = room;
    _listener = listener;

    try {
      await room.connect(widget.grant.url, widget.grant.token);

      if (widget.grant.canPublish) {
        if (_micEnabled) {
          await room.localParticipant?.setMicrophoneEnabled(true);
        }
        if (_cameraEnabled) {
          await room.localParticipant?.setCameraEnabled(true);
        }
      } else {
        _micEnabled = false;
        _cameraEnabled = false;
      }

      if (!mounted) return;
      setState(() {
        _phase = _RoomConnectionPhase.connected;
        _statusMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _phase = _RoomConnectionPhase.failed;
        _statusMessage = 'Could not connect to LiveKit room: $error';
      });
    }
  }

  void _safeRefresh() {
    if (mounted) setState(() {});
  }

  Future<void> _toggleMic() async {
    final local = _room?.localParticipant;
    if (local == null || !widget.grant.canPublish) return;
    final next = !_micEnabled;
    if (next) {
      final perm =
          await ref.read(permissionServiceProvider).requestMicrophone();
      if (perm.name != 'granted') {
        _showSnack('Microphone permission is required to unmute.');
        return;
      }
    }
    try {
      await local.setMicrophoneEnabled(next);
      if (mounted) setState(() => _micEnabled = next);
    } catch (e) {
      _showSnack('Could not update microphone: $e');
    }
  }

  Future<void> _toggleCamera() async {
    final local = _room?.localParticipant;
    if (local == null || !widget.grant.canPublish) return;
    final next = !_cameraEnabled;
    if (next) {
      final perm = await ref.read(permissionServiceProvider).requestCamera();
      if (perm.name != 'granted') {
        _showSnack('Camera permission is required to share video.');
        return;
      }
    }
    try {
      await local.setCameraEnabled(next);
      if (mounted) setState(() => _cameraEnabled = next);
    } catch (e) {
      _showSnack('Could not update camera: $e');
    }
  }

  Future<void> _toggleSpeaker() async {
    final next = !_speakerOn;
    try {
      await lk.AudioManager.instance.setSpeakerOutputPreferred(next);
      if (mounted) setState(() => _speakerOn = next);
    } catch (_) {
      // Desktop/unsupported platforms silently ignore speakerphone routing.
      if (mounted) setState(() => _speakerOn = next);
    }
  }

  Future<void> _reconnect() async {
    await _disconnectAndDispose();
    if (!mounted) return;
    await _connect();
  }

  Future<void> _leave() async {
    _leaving = true;
    await _disconnectAndDispose();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _nextRoom() async {
    _leaving = true;
    await _disconnectAndDispose();
    if (!mounted) return;
    try {
      final repo = ref.read(hearthRepositoryProvider);
      final matches = await repo.findMatchingRooms(
        excludeRoomId: widget.roomId,
        limit: 1,
      );
      if (!mounted) return;
      if (matches.isNotEmpty) {
        final next = matches.first;
        if (!next.isMember && next.communityVisibility == 'public') {
          await repo.joinCommunity(next.communityId);
        }
        if (!mounted) return;
        final title = Uri.encodeComponent(next.roomTitle);
        context.go('/rooms/${next.roomId}/lobby?title=$title');
        return;
      }
    } catch (_) {
      // Fall back safely to the Live Lounge when no match is reachable
    }
    if (mounted) context.go('/lounge');
  }

  Future<void> _disconnectAndDispose() async {
    final listener = _listener;
    final room = _room;
    _listener = null;
    _room = null;
    try {
      await listener?.dispose();
    } catch (_) {}
    try {
      await room?.disconnect();
    } catch (_) {}
    try {
      await room?.dispose();
    } catch (_) {}
  }

  Future<void> _modAction(String action, {String? targetUserId}) async {
    try {
      await ref.read(hearthRepositoryProvider).sendRoomControl(
            roomId: widget.roomId,
            action: action,
            targetUserId: targetUserId,
          );
      if (action == 'lock_room') setState(() => _isLocked = true);
      if (action == 'unlock_room') setState(() => _isLocked = false);
      if (action == 'end_room') {
        _showSnack('Room ended.');
        await _leave();
        return;
      }
      _showSnack('Moderation action completed.');
    } catch (e) {
      _showSnack('Moderation action failed: $e');
    }
  }

  void _showSnack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _openParticipantsSheet() {
    final room = _room;
    if (room == null) return;
    final participants = <lk.Participant>[
      if (room.localParticipant != null) room.localParticipant!,
      ...room.remoteParticipants.values,
    ];

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) {
        final c = context.hearthColors;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              HearthSpacing.md,
              0,
              HearthSpacing.md,
              HearthSpacing.md,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'Participants (${participants.length})',
                      style: context.textTheme.titleLarge,
                    ),
                    const Spacer(),
                    if (widget.grant.isModerator)
                      PopupMenuButton<String>(
                        tooltip: 'Host room controls',
                        onSelected: (action) {
                          Navigator.pop(context);
                          _modAction(action);
                        },
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            value: _isLocked ? 'unlock_room' : 'lock_room',
                            child: Text(_isLocked ? 'Unlock room' : 'Lock room'),
                          ),
                          const PopupMenuItem(
                            value: 'end_room',
                            child: Text('End room for everyone'),
                          ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: HearthSpacing.xs),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: participants.length,
                    separatorBuilder: (_, _) => const Divider(),
                    itemBuilder: (context, index) {
                      final p = participants[index];
                      final isLocal = p is lk.LocalParticipant;
                      final displayName =
                          p.name.isNotEmpty ? p.name : p.identity;
                      final micOn = p.isMicrophoneEnabled();
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: c.accentPrimarySoft,
                          child: Text(
                            displayName.isNotEmpty
                                ? displayName[0].toUpperCase()
                                : '?',
                            style: TextStyle(color: c.accentPrimary),
                          ),
                        ),
                        title: Text(
                          isLocal ? '$displayName (You)' : displayName,
                        ),
                        subtitle: Text(micOn ? 'Mic on' : 'Muted'),
                        trailing: isLocal
                            ? null
                            : PopupMenuButton<String>(
                                tooltip: 'Participant actions',
                                onSelected: (action) {
                                  Navigator.pop(context);
                                  if (action == 'report') {
                                    showReportSheet(
                                      context,
                                      targetType: 'user',
                                      targetId: p.identity,
                                      targetLabel: displayName,
                                      blockableUserId: p.identity,
                                    );
                                  } else {
                                    _modAction(
                                      action,
                                      targetUserId: p.identity,
                                    );
                                  }
                                },
                                itemBuilder: (context) => [
                                  if (widget.grant.isModerator) ...const [
                                    PopupMenuItem(
                                      value: 'mute_participant',
                                      child: Text('Mute participant'),
                                    ),
                                    PopupMenuItem(
                                      value: 'remove_participant',
                                      child: Text('Remove from room'),
                                    ),
                                  ],
                                  const PopupMenuItem(
                                    value: 'report',
                                    child: Text('Report or block'),
                                  ),
                                ],
                              ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.hearthColors;
    final room = _room;
    final participants = room == null
        ? const <lk.Participant>[]
        : <lk.Participant>[
            if (room.localParticipant != null) room.localParticipant!,
            ...room.remoteParticipants.values,
          ];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.roomTitle),
          leading: IconButton(
            tooltip: 'Leave room',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: _leave,
          ),
          actions: [
            IconButton(
              tooltip: 'Participants',
              icon: const Icon(Icons.people_outline_rounded),
              onPressed: _openParticipantsSheet,
            ),
          ],
        ),
        body: Column(
          children: [
            if (_phase != _RoomConnectionPhase.connected || _isLocked)
              _ConnectionBanner(
                phase: _phase,
                isLocked: _isLocked,
                message: _statusMessage,
                onReconnect: _reconnect,
              ),
            Expanded(
              child: _phase == _RoomConnectionPhase.failed
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(HearthSpacing.xl),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.wifi_off_rounded,
                              size: 44,
                              color: c.statusDanger,
                            ),
                            const SizedBox(height: HearthSpacing.md),
                            Text(
                              _statusMessage ?? 'Connection failed.',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: HearthSpacing.lg),
                            HearthButton(
                              label: 'Retry connection',
                              onPressed: _reconnect,
                            ),
                          ],
                        ),
                      ),
                    )
                  : participants.isEmpty
                      ? const Center(child: CircularProgressIndicator())
                      : GridView.builder(
                          padding: const EdgeInsets.all(HearthSpacing.md),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: participants.length <= 1 ? 1 : 2,
                            crossAxisSpacing: HearthSpacing.sm,
                            mainAxisSpacing: HearthSpacing.sm,
                            childAspectRatio:
                                participants.length <= 1 ? 4 / 3 : 3 / 4,
                          ),
                          itemCount: participants.length,
                          itemBuilder: (context, index) => _ParticipantTile(
                            participant: participants[index],
                            isLocal:
                                participants[index] is lk.LocalParticipant,
                          ),
                        ),
            ),
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: HearthSpacing.md,
                  vertical: HearthSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: c.bgSurface,
                  border: Border(top: BorderSide(color: c.borderHairline)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _ControlDockButton(
                      icon: _micEnabled
                          ? Icons.mic_rounded
                          : Icons.mic_off_rounded,
                      label: _micEnabled ? 'Mute' : 'Unmute',
                      active: _micEnabled,
                      onPressed: widget.grant.canPublish ? _toggleMic : null,
                    ),
                    _ControlDockButton(
                      icon: _cameraEnabled
                          ? Icons.videocam_rounded
                          : Icons.videocam_off_rounded,
                      label: _cameraEnabled ? 'Stop Video' : 'Video',
                      active: _cameraEnabled,
                      onPressed: widget.grant.canPublish ? _toggleCamera : null,
                    ),
                    _ControlDockButton(
                      icon: _speakerOn
                          ? Icons.volume_up_rounded
                          : Icons.hearing_rounded,
                      label: _speakerOn ? 'Speaker' : 'Earpiece',
                      active: _speakerOn,
                      onPressed: _toggleSpeaker,
                    ),
                    _ControlDockButton(
                      icon: Icons.skip_next_rounded,
                      label: 'Next',
                      onPressed: _nextRoom,
                    ),
                    _ControlDockButton(
                      icon: Icons.call_end_rounded,
                      label: 'Leave',
                      destructive: true,
                      onPressed: _leave,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConnectionBanner extends StatelessWidget {
  const _ConnectionBanner({
    required this.phase,
    required this.isLocked,
    required this.onReconnect,
    this.message,
  });

  final _RoomConnectionPhase phase;
  final bool isLocked;
  final String? message;
  final VoidCallback onReconnect;

  @override
  Widget build(BuildContext context) {
    final c = context.hearthColors;
    final bg = switch (phase) {
      _RoomConnectionPhase.failed ||
      _RoomConnectionPhase.disconnected =>
        c.statusDangerSoft,
      _ => c.statusWarnSoft,
    };
    final fg = switch (phase) {
      _RoomConnectionPhase.failed ||
      _RoomConnectionPhase.disconnected =>
        c.statusDanger,
      _ => c.statusWarn,
    };
    final text = message ?? (isLocked ? 'Room is locked by a moderator.' : '');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: HearthSpacing.md,
        vertical: HearthSpacing.xs,
      ),
      color: bg,
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 18, color: fg),
          const SizedBox(width: HearthSpacing.xs),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: fg,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (phase == _RoomConnectionPhase.disconnected)
            TextButton(
              onPressed: onReconnect,
              child: const Text('Reconnect'),
            ),
        ],
      ),
    );
  }
}

class _ParticipantTile extends StatelessWidget {
  const _ParticipantTile({
    required this.participant,
    required this.isLocal,
  });

  final lk.Participant participant;
  final bool isLocal;

  @override
  Widget build(BuildContext context) {
    final c = context.hearthColors;
    final videoPub = participant.videoTrackPublications
        .where(
          (pub) =>
              pub.source == lk.TrackSource.camera &&
              pub.subscribed &&
              !pub.muted &&
              pub.track != null,
        )
        .firstOrNull;
    final videoTrack = videoPub?.track as lk.VideoTrack?;
    final displayName =
        participant.name.isNotEmpty ? participant.name : participant.identity;
    final isSpeaking = participant.isSpeaking;
    final micOn = participant.isMicrophoneEnabled();

    return Semantics(
      label:
          '${isLocal ? 'You' : displayName}, ${micOn ? 'microphone on' : 'muted'}',
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: c.bgSubtle,
          borderRadius: BorderRadius.circular(HearthRadius.modal),
          border: Border.all(
            color: isSpeaking ? c.statusLive : c.borderHairline,
            width: isSpeaking ? 2.5 : 1,
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (videoTrack != null)
              lk.VideoTrackRenderer(
                videoTrack,
                fit: lk.VideoViewFit.cover,
              )
            else
              Center(
                child: CircleAvatar(
                  radius: 30,
                  backgroundColor: c.accentPrimarySoft,
                  child: Text(
                    displayName.isNotEmpty
                        ? displayName[0].toUpperCase()
                        : '?',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: c.accentPrimary,
                    ),
                  ),
                ),
              ),
            Positioned(
              left: HearthSpacing.xs,
              right: HearthSpacing.xs,
              bottom: HearthSpacing.xs,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.62),
                  borderRadius: BorderRadius.circular(HearthRadius.pill),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      micOn ? Icons.mic_rounded : Icons.mic_off_rounded,
                      size: 14,
                      color: micOn ? Colors.white : const Color(0xFFFFB4AB),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        isLocal ? '$displayName (You)' : displayName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ControlDockButton extends StatelessWidget {
  const _ControlDockButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.active = false,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool active;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final c = context.hearthColors;
    final bg = destructive
        ? c.statusDanger
        : active
            ? c.accentPrimarySoft
            : c.bgSubtle;
    final fg = destructive
        ? Colors.white
        : active
            ? c.accentPrimary
            : c.textPrimary;

    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(HearthRadius.card),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 64, minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: bg,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: fg, size: 22),
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
