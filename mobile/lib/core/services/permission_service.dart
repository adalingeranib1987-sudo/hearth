import 'package:permission_handler/permission_handler.dart';

enum MediaPermissionState {
  granted,
  denied,
  permanentlyDenied,
}

class MediaPermissionSnapshot {
  const MediaPermissionSnapshot({
    required this.camera,
    required this.microphone,
  });

  final MediaPermissionState camera;
  final MediaPermissionState microphone;

  bool get hasCamera => camera == MediaPermissionState.granted;
  bool get hasMicrophone => microphone == MediaPermissionState.granted;
  bool get anyPermanentlyDenied =>
      camera == MediaPermissionState.permanentlyDenied ||
      microphone == MediaPermissionState.permanentlyDenied;
}

/// Centralized permission requests for camera, microphone, and notifications.
class PermissionService {
  const PermissionService();

  Future<MediaPermissionSnapshot> checkMediaPermissions() async {
    try {
      final cam = await Permission.camera.status;
      final mic = await Permission.microphone.status;
      return MediaPermissionSnapshot(
        camera: _map(cam),
        microphone: _map(mic),
      );
    } catch (_) {
      return const MediaPermissionSnapshot(
        camera: MediaPermissionState.denied,
        microphone: MediaPermissionState.denied,
      );
    }
  }

  Future<MediaPermissionState> requestMicrophone() async {
    try {
      final status = await Permission.microphone.request();
      return _map(status);
    } catch (_) {
      return MediaPermissionState.denied;
    }
  }

  Future<MediaPermissionState> requestCamera() async {
    try {
      final status = await Permission.camera.request();
      return _map(status);
    } catch (_) {
      return MediaPermissionState.denied;
    }
  }

  Future<MediaPermissionState> requestNotifications() async {
    try {
      final status = await Permission.notification.request();
      return _map(status);
    } catch (_) {
      return MediaPermissionState.denied;
    }
  }

  Future<bool> openSystemSettings() => openAppSettings();

  static MediaPermissionState _map(PermissionStatus status) {
    if (status.isGranted || status.isLimited || status.isProvisional) {
      return MediaPermissionState.granted;
    }
    if (status.isPermanentlyDenied || status.isRestricted) {
      return MediaPermissionState.permanentlyDenied;
    }
    return MediaPermissionState.denied;
  }
}
