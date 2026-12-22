import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/core/models/domain_models.dart';

void main() {
  group('Domain models serialization', () {
    test('Community round-trips JSON and exposes membership helpers', () {
      final json = {
        'id': 'comm-1',
        'slug': 'reading-room',
        'name': 'Evening Reading Room',
        'description': 'Calm weekly discussions on essays and fiction.',
        'primary_language': 'en',
        'visibility': 'request_to_join',
        'guidelines_version': '2.0',
        'max_room_size': 10,
        'member_count': 42,
        'live_room_count': 1,
        'topics': [
          {'name': 'Literature'},
          'Philosophy',
        ],
        'membership_role': 'moderator',
        'membership_status': 'active',
      };

      final community = Community.fromJson(json);
      expect(community.id, 'comm-1');
      expect(community.isMember, isTrue);
      expect(community.isModerator, isTrue);
      expect(community.topics, ['Literature', 'Philosophy']);
      expect(community.toJson()['max_room_size'], 10);
    });

    test('Room parses lifecycle and lock fields', () {
      final room = Room.fromJson({
        'id': 'room-1',
        'community_id': 'comm-1',
        'title': 'Chapter 3 Salon',
        'status': 'live',
        'is_locked': true,
        'max_participants': 8,
        'participant_count': 5,
      });

      expect(room.isLive, isTrue);
      expect(room.isEnded, isFalse);
      expect(room.isLocked, isTrue);
      expect(room.toJson()['title'], 'Chapter 3 Salon');
    });

    test('ChatMessage parses nested author profile safely', () {
      final msg = ChatMessage.fromJson({
        'id': 'msg-1',
        'community_id': 'comm-1',
        'author_id': 'user-1',
        'body': 'Looking forward to Sunday!',
        'profiles': {'display_name': 'Asha', 'avatar_url': null},
        'created_at': '2026-12-22T10:00:00.000Z',
      });

      expect(msg.authorName, 'Asha');
      expect(msg.isDeleted, isFalse);
      expect(msg.toJson()['body'], 'Looking forward to Sunday!');
    });

    test('Invitation parses pending state and community context', () {
      final inv = Invitation.fromJson({
        'id': 'inv-1',
        'inviter_id': 'u1',
        'invitee_id': 'u2',
        'type': 'community',
        'community_id': 'c1',
        'status': 'pending',
        'inviter': {'display_name': 'Kabir'},
        'communities': {'name': 'Design Critique'},
      });

      expect(inv.isPending, isTrue);
      expect(inv.otherDisplayName, 'Kabir');
      expect(inv.communityName, 'Design Critique');
    });

    test('UserProfile detects active vs expired suspension', () {
      final activeSuspended = UserProfile.fromJson({
        'id': 'u1',
        'display_name': 'Test',
        'users': {
          'account_status': 'suspended',
          'suspended_until':
              DateTime.now().toUtc().add(const Duration(hours: 6)).toIso8601String(),
          'platform_role': 'user',
        },
      });
      expect(activeSuspended.isCurrentlySuspended, isTrue);

      final expiredSuspension = UserProfile.fromJson({
        'id': 'u2',
        'display_name': 'Test 2',
        'users': {
          'account_status': 'suspended',
          'suspended_until': DateTime.now()
              .toUtc()
              .subtract(const Duration(hours: 1))
              .toIso8601String(),
          'platform_role': 'platform_moderator',
        },
      });
      expect(expiredSuspension.isCurrentlySuspended, isFalse);
      expect(expiredSuspension.platformRole.isModerator, isTrue);
    });

    test('PrivacySettings defaults mic and camera OFF', () {
      final settings = PrivacySettings.fromJson({'user_id': 'u1'});
      expect(settings.defaultMicOn, isFalse);
      expect(settings.defaultCameraOn, isFalse);
      expect(settings.discoverability, 'members');
      expect(settings.invitationPolicy, 'anyone_in_shared_community');
      expect(settings.toJson()['default_mic_on'], isFalse);
    });
  });
}
