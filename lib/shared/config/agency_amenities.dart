import 'package:flutter/material.dart';

/// Canonical comfort tags an admin can attach to a bus agency.
///
/// The stored value is [key], so new amenities can be added here without a
/// database migration. Unknown keys are ignored by the renderers, mirroring
/// `frontend/src/config/agencyAmenities.ts` on the web.
class AgencyAmenity {
  final String key;
  final IconData icon;

  /// Localisation key resolved with `AppLocalizations.translate`.
  final String labelKey;

  const AgencyAmenity({
    required this.key,
    required this.icon,
    required this.labelKey,
  });
}

const List<AgencyAmenity> kAgencyAmenities = [
  AgencyAmenity(
    key: 'wifi',
    icon: Icons.wifi_rounded,
    labelKey: 'amenity_wifi',
  ),
  AgencyAmenity(
    key: 'clean',
    icon: Icons.auto_awesome_rounded,
    labelKey: 'amenity_clean',
  ),
  AgencyAmenity(
    key: 'charging',
    icon: Icons.battery_charging_full_rounded,
    labelKey: 'amenity_charging',
  ),
  AgencyAmenity(
    key: 'water',
    icon: Icons.water_drop_rounded,
    labelKey: 'amenity_water',
  ),
  AgencyAmenity(key: 'ac', icon: Icons.ac_unit_rounded, labelKey: 'amenity_ac'),
  AgencyAmenity(key: 'tv', icon: Icons.tv_rounded, labelKey: 'amenity_tv'),
  AgencyAmenity(
    key: 'reclining',
    icon: Icons.chair_rounded,
    labelKey: 'amenity_reclining',
  ),
  AgencyAmenity(
    key: 'toilet',
    icon: Icons.wc_rounded,
    labelKey: 'amenity_toilet',
  ),
  AgencyAmenity(
    key: 'refreshments',
    icon: Icons.local_cafe_rounded,
    labelKey: 'amenity_refreshments',
  ),
  AgencyAmenity(
    key: 'luggage',
    icon: Icons.luggage_rounded,
    labelKey: 'amenity_luggage',
  ),
];

/// Returns the definition for a stored amenity key, or null when unknown.
AgencyAmenity? agencyAmenity(String key) {
  for (final amenity in kAgencyAmenities) {
    if (amenity.key == key) return amenity;
  }
  return null;
}
