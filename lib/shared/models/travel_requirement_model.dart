/// Nationality/destination travel-requirement models.
///
/// Mirrors the server's `/travel-requirements/options` and `/lookup` payloads.
class NationalityOption {
  final String code;
  final String name;
  final String flag;
  final List<String> groups;

  const NationalityOption({
    required this.code,
    required this.name,
    required this.flag,
    this.groups = const [],
  });

  factory NationalityOption.fromJson(Map<String, dynamic> json) {
    return NationalityOption(
      code: json['code'] as String? ?? '',
      name: json['name'] as String? ?? '',
      flag: json['flag'] as String? ?? '🌍',
      groups: (json['groups'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
    );
  }
}

class TravelRequirementsResult {
  final String nationalityCode;
  final String nationalityName;
  final String nationalityFlag;
  final String destinationCode;
  final String destinationName;
  final String destinationFlag;
  final String groupUsedLabel;
  final bool isException;
  final bool verify;
  final String passport;
  final String passportNote;
  final String visaNeeded;
  final String howToGet;
  final String amount;
  final String yellowFever;
  final String notes;
  final String officialUrl;
  final List<String> alsoCarry;
  final String disclaimer;
  final String yellowFeverAdvice;
  final String lastReviewedAt;
  final String reviewNote;

  const TravelRequirementsResult({
    required this.nationalityCode,
    required this.nationalityName,
    required this.nationalityFlag,
    required this.destinationCode,
    required this.destinationName,
    required this.destinationFlag,
    required this.groupUsedLabel,
    required this.isException,
    required this.verify,
    required this.passport,
    required this.passportNote,
    required this.visaNeeded,
    required this.howToGet,
    required this.amount,
    required this.yellowFever,
    required this.notes,
    required this.officialUrl,
    required this.alsoCarry,
    required this.disclaimer,
    required this.yellowFeverAdvice,
    required this.lastReviewedAt,
    required this.reviewNote,
  });

  factory TravelRequirementsResult.fromJson(Map<String, dynamic> json) {
    final nat = (json['nationality'] as Map<String, dynamic>?) ?? const {};
    final dest = (json['destination'] as Map<String, dynamic>?) ?? const {};
    final req = (json['requirement'] as Map<String, dynamic>?) ?? const {};
    return TravelRequirementsResult(
      nationalityCode: nat['code'] as String? ?? '',
      nationalityName: nat['name'] as String? ?? '',
      nationalityFlag: nat['flag'] as String? ?? '🌍',
      destinationCode: dest['code'] as String? ?? '',
      destinationName: dest['name'] as String? ?? '',
      destinationFlag: dest['flag'] as String? ?? '🌍',
      groupUsedLabel: json['groupUsedLabel'] as String? ??
          ((nat['groupLabels'] as List<dynamic>?)?.join(' · ') ?? ''),
      isException: json['isException'] as bool? ?? false,
      verify: req['verify'] as bool? ?? false,
      passport: req['passport'] as String? ?? '',
      passportNote: json['passportNote'] as String? ?? '',
      visaNeeded: req['visaNeeded'] as String? ?? 'Yes',
      howToGet: req['howToGet'] as String? ?? '',
      amount: req['amount'] as String? ?? '',
      yellowFever: req['yellowFever'] as String? ?? 'Recommended',
      notes: req['notes'] as String? ?? '',
      officialUrl: req['officialUrl'] as String? ??
          dest['officialUrl'] as String? ??
          '',
      alsoCarry: (req['alsoCarry'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      disclaimer: json['disclaimer'] as String? ?? '',
      yellowFeverAdvice: json['yellowFeverAdvice'] as String? ?? '',
      lastReviewedAt: json['lastReviewedAt'] as String? ?? '',
      reviewNote: json['reviewNote'] as String? ?? '',
    );
  }
}
