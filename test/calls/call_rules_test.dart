import 'package:flutter_test/flutter_test.dart';
import 'package:connectly/features/calls/domain/call_rules.dart';

void main() {
  group('CallRules', () {
    test('accepts only voice and video calls', () {
      expect(CallRules.validCallType('voice'), isTrue);
      expect(CallRules.validCallType('video'), isTrue);
      expect(CallRules.validCallType('screen'), isFalse);
    });
    test('group call capacity is four participants', () {
      expect(CallRules.validParticipantCount(2), isTrue);
      expect(CallRules.validParticipantCount(4), isTrue);
      expect(CallRules.validParticipantCount(5), isFalse);
    });
    test('labels network quality conservatively', () {
      expect(CallRules.qualityLabel(roundTripMs: 60, packetLossPercent: 0), 'Good connection');
      expect(CallRules.qualityLabel(roundTripMs: 250, packetLossPercent: 0), 'Unstable connection');
      expect(CallRules.qualityLabel(roundTripMs: 500, packetLossPercent: 10), 'Poor connection');
    });
    test('selects adaptive video tiers from measured network conditions', () {
      expect(CallRules.adaptiveVideoTier(roundTripMs: 60, packetLossPercent: 0, availableOutgoingBitrate: 1800000), 'good');
      expect(CallRules.adaptiveVideoTier(roundTripMs: 260, packetLossPercent: 1, availableOutgoingBitrate: 700000), 'balanced');
      expect(CallRules.adaptiveVideoTier(roundTripMs: 500, packetLossPercent: 9, availableOutgoingBitrate: 180000), 'poor');
    });
  });
}
