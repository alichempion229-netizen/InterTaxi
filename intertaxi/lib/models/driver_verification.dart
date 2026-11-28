enum DriverVerificationStatus { notSubmitted, pending, approved, rejected, unknown }

DriverVerificationStatus parseDriverVerificationStatus(Object? value) =>
    switch (value?.toString()) {
      'pending' => DriverVerificationStatus.pending,
      'approved' => DriverVerificationStatus.approved,
      'rejected' => DriverVerificationStatus.rejected,
      'notSubmitted' || 'not_submitted' => DriverVerificationStatus.notSubmitted,
      _ => DriverVerificationStatus.unknown,
    };

class DriverVerification {
  const DriverVerification({required this.status, this.id, this.reason});

  final DriverVerificationStatus status;
  final String? id;
  final String? reason;

  factory DriverVerification.fromJson(Map<String, dynamic>? json) {
    if (json == null) {
      return const DriverVerification(status: DriverVerificationStatus.notSubmitted);
    }
    return DriverVerification(
      status: parseDriverVerificationStatus(json['status']),
      id: json['id']?.toString(),
      reason: json['reject_reason']?.toString(),
    );
  }
}
