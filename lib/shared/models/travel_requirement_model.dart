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
  final bool payOnArrival;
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
    required this.payOnArrival,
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
    final howToGet = req['howToGet'] as String? ?? '';
    final howLower = howToGet.toLowerCase();
    final payOnArrival =
        req['payOnArrival'] as bool? ??
        ((howLower.contains('pay on arrival') ||
                howLower.contains('visa on arrival') ||
                howLower.contains('entry pass issued on arrival') ||
                howLower.contains('entry pass on arrival')) &&
            !howLower.contains('no visa on arrival') &&
            !howLower.contains('not available') &&
            !howLower.contains('not offered'));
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
      payOnArrival: payOnArrival,
      howToGet: howToGet,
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

/// One requirement rule (five items + notes) in the destination view.
class TravelRequirementRule {
  final String passport;
  final String visaNeeded;
  final bool payOnArrival;
  final String howToGet;
  final String amount;
  final String yellowFever;
  final String notes;
  final bool verify;

  const TravelRequirementRule({
    required this.passport,
    required this.visaNeeded,
    required this.payOnArrival,
    required this.howToGet,
    required this.amount,
    required this.yellowFever,
    required this.notes,
    required this.verify,
  });

  factory TravelRequirementRule.fromJson(Map<String, dynamic> json) {
    final howToGet = json['howToGet'] as String? ?? '';
    final howLower = howToGet.toLowerCase();
    final payOnArrival =
        json['payOnArrival'] as bool? ??
        ((howLower.contains('pay on arrival') ||
                howLower.contains('visa on arrival') ||
                howLower.contains('entry pass issued on arrival') ||
                howLower.contains('entry pass on arrival')) &&
            !howLower.contains('no visa on arrival') &&
            !howLower.contains('not available') &&
            !howLower.contains('not offered'));
    return TravelRequirementRule(
      passport: json['passport'] as String? ?? '',
      visaNeeded: json['visaNeeded'] as String? ?? 'Yes',
      payOnArrival: payOnArrival,
      howToGet: howToGet,
      amount: json['amount'] as String? ?? '',
      yellowFever: json['yellowFever'] as String? ?? 'Recommended',
      notes: json['notes'] as String? ?? '',
      verify: json['verify'] as bool? ?? false,
    );
  }
}

class TravelGroupRequirement {
  final String group;
  final String label;
  final String description;
  final bool isOverridden;
  final TravelRequirementRule requirement;

  const TravelGroupRequirement({
    required this.group,
    required this.label,
    required this.description,
    required this.isOverridden,
    required this.requirement,
  });

  factory TravelGroupRequirement.fromJson(Map<String, dynamic> json) {
    return TravelGroupRequirement(
      group: json['group'] as String? ?? '',
      label: json['label'] as String? ?? '',
      description: json['description'] as String? ?? '',
      isOverridden: json['isOverridden'] as bool? ?? false,
      requirement: TravelRequirementRule.fromJson(
        (json['requirement'] as Map<String, dynamic>?) ?? const {},
      ),
    );
  }
}

class TravelExceptionRequirement {
  final List<String> nationalityCodes;
  final String nationalityNames;
  final TravelRequirementRule requirement;

  const TravelExceptionRequirement({
    required this.nationalityCodes,
    required this.nationalityNames,
    required this.requirement,
  });

  factory TravelExceptionRequirement.fromJson(Map<String, dynamic> json) {
    return TravelExceptionRequirement(
      nationalityCodes:
          (json['nationalityCodes'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      nationalityNames: json['nationalityNames'] as String? ?? '',
      requirement: TravelRequirementRule.fromJson(
        (json['requirement'] as Map<String, dynamic>?) ?? const {},
      ),
    );
  }
}

/// All nationality-group requirements for one destination.
class DestinationTravelRequirements {
  final String destinationCode;
  final String destinationName;
  final String destinationFlag;
  final String officialUrl;
  final List<TravelGroupRequirement> groups;
  final List<TravelExceptionRequirement> exceptions;
  final List<String> alsoCarry;
  final String disclaimer;
  final String yellowFeverAdvice;
  final String lastReviewedAt;
  final String reviewNote;

  const DestinationTravelRequirements({
    required this.destinationCode,
    required this.destinationName,
    required this.destinationFlag,
    required this.officialUrl,
    required this.groups,
    required this.exceptions,
    required this.alsoCarry,
    required this.disclaimer,
    required this.yellowFeverAdvice,
    required this.lastReviewedAt,
    required this.reviewNote,
  });

  bool get hasVerify => groups.any((g) => g.requirement.verify);

  factory DestinationTravelRequirements.fromJson(Map<String, dynamic> json) {
    final dest = (json['destination'] as Map<String, dynamic>?) ?? const {};
    return DestinationTravelRequirements(
      destinationCode: dest['code'] as String? ?? '',
      destinationName: dest['name'] as String? ?? '',
      destinationFlag: dest['flag'] as String? ?? '🌍',
      officialUrl: dest['officialUrl'] as String? ?? '',
      groups:
          (json['groups'] as List<dynamic>?)
              ?.whereType<Map>()
              .map(
                (e) => TravelGroupRequirement.fromJson(
                  Map<String, dynamic>.from(e),
                ),
              )
              .toList() ??
          const [],
      exceptions:
          (json['exceptions'] as List<dynamic>?)
              ?.whereType<Map>()
              .map(
                (e) => TravelExceptionRequirement.fromJson(
                  Map<String, dynamic>.from(e),
                ),
              )
              .toList() ??
          const [],
      alsoCarry:
          (json['alsoCarry'] as List<dynamic>?)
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
