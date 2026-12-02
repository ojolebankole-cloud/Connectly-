class CallRules {
  static const int maxGroupParticipants = 4;
  static const int maxSignalBytes = 65536;
  static bool validCallType(String value) => value == 'voice' || value == 'video';
  static bool validScope(String value) => value == 'conversation' || value == 'group';
  static bool validParticipantCount(int value) => value >= 2 && value <= maxGroupParticipants;
  static bool validSignalKind(String value) => const {'offer','answer','ice','renegotiate'}.contains(value);
  static String qualityLabel({required int roundTripMs, required int packetLossPercent, int availableOutgoingBitrate = 0}) {
    if (packetLossPercent >= 8 || roundTripMs >= 450 || (availableOutgoingBitrate > 0 && availableOutgoingBitrate < 350000)) return 'Poor connection';
    if (packetLossPercent >= 3 || roundTripMs >= 220 || (availableOutgoingBitrate > 0 && availableOutgoingBitrate < 850000)) return 'Unstable connection';
    return 'Good connection';
  }

  static String adaptiveVideoTier({
    required int roundTripMs,
    required int packetLossPercent,
    required int availableOutgoingBitrate,
  }) {
    if (packetLossPercent >= 8 ||
        roundTripMs >= 450 ||
        (availableOutgoingBitrate > 0 && availableOutgoingBitrate < 350000)) {
      return 'poor';
    }
    if (packetLossPercent >= 3 ||
        roundTripMs >= 220 ||
        (availableOutgoingBitrate > 0 && availableOutgoingBitrate < 850000)) {
      return 'balanced';
    }
    return 'good';
  }
}
