class UsedValuationResult {
  final double fairPriceLakh;
  final double minPriceLakh;
  final double maxPriceLakh;
  final double originalExShowroomLakh;
  final double depreciationPct;
  final double ageFactor;
  final double kmAdjustment;
  final double ownerAdjustment;
  final double fuelAdjustment;
  final double featuresBoost;
  final String summaryNote;

  const UsedValuationResult({
    required this.fairPriceLakh,
    required this.minPriceLakh,
    required this.maxPriceLakh,
    required this.originalExShowroomLakh,
    required this.depreciationPct,
    required this.ageFactor,
    required this.kmAdjustment,
    required this.ownerAdjustment,
    required this.fuelAdjustment,
    required this.featuresBoost,
    required this.summaryNote,
  });
}

class UsedValuationService {
  const UsedValuationService._();

  static UsedValuationResult calculate({
    required String category,
    required double exShowroomLakh,
    required int mfgYear,
    required int kmDriven,
    required int ownerNumber,
    required String fuelType,
    List<String> selectedFeatures = const [],
  }) {
    final bool isBike = category.trim().toLowerCase() == 'bike';
    final int age = (2026 - mfgYear).clamp(0, 40);

    final double ageFactor = _computeAgeFactor(isBike: isBike, age: age);

    final double expectedKm = age * (isBike ? 8000.0 : 12000.0);
    double kmAdjustment = 0.0;
    if (expectedKm > 0) {
      if (kmDriven < expectedKm * 0.70) {
        kmAdjustment = 0.04;
      } else if (kmDriven > expectedKm * 1.80) {
        kmAdjustment = -0.09;
      } else if (kmDriven > expectedKm * 1.30) {
        kmAdjustment = -0.05;
      }
    }

    final double ownerAdjustment = switch (ownerNumber) {
      <= 1 => 0.0,
      2 => -0.06,
      3 => -0.12,
      _ => -0.18,
    };

    final String fuelLower = fuelType.trim().toLowerCase();
    double fuelAdjustment = 0.0;
    if (!isBike && (fuelLower == 'diesel' || fuelLower == 'cng')) {
      fuelAdjustment = 0.03;
    } else if (fuelLower == 'electric' && age > 4) {
      fuelAdjustment = -0.05;
    }

    final double featuresBoost =
        (selectedFeatures.length * 0.005).clamp(0.0, 0.03);

    final double multiplier = (ageFactor +
            kmAdjustment +
            ownerAdjustment +
            fuelAdjustment +
            featuresBoost)
        .clamp(0.10, 0.96);

    final double basePrice = exShowroomLakh > 0 ? exShowroomLakh : 0.0;
    final double rawFairPriceLakh = basePrice * multiplier;
    final double fairPriceLakh =
        double.parse((rawFairPriceLakh * 0.90).toStringAsFixed(2));
    final double minPriceLakh =
        double.parse((fairPriceLakh * 0.96).toStringAsFixed(2));
    final double maxPriceLakh =
        double.parse((fairPriceLakh * 1.04).toStringAsFixed(2));
    final double depreciationPct = basePrice <= 0
        ? 0.0
        : double.parse(
            (((basePrice - fairPriceLakh) / basePrice) * 100)
                .clamp(0.0, 99.0)
                .toStringAsFixed(1),
          );

    final notes = <String>[
      '${age == 0 ? 'Current year' : '$age yr${age == 1 ? '' : 's'}'} depreciation',
      if (kmAdjustment > 0) 'low-mileage bonus (+4%)',
      if (kmAdjustment == -0.05) 'above-average km (-5%)',
      if (kmAdjustment == -0.09) 'high-mileage deduction (-9%)',
      if (ownerAdjustment < 0)
        '${ownerNumber}th-hand adjustment (${(ownerAdjustment * 100).round()}%)'
            .replaceFirst('2th', '2nd')
            .replaceFirst('3th', '3rd'),
      if (fuelAdjustment > 0) '${fuelType.trim()} demand (+3%)',
      if (fuelAdjustment < 0) 'EV battery age (-5%)',
      if (featuresBoost > 0)
        '${selectedFeatures.length} highlight${selectedFeatures.length == 1 ? '' : 's'} (+${(featuresBoost * 100).toStringAsFixed(1)}%)',
    ];

    return UsedValuationResult(
      fairPriceLakh: fairPriceLakh,
      minPriceLakh: minPriceLakh,
      maxPriceLakh: maxPriceLakh,
      originalExShowroomLakh: basePrice,
      depreciationPct: depreciationPct,
      ageFactor: ageFactor,
      kmAdjustment: kmAdjustment,
      ownerAdjustment: ownerAdjustment,
      fuelAdjustment: fuelAdjustment,
      featuresBoost: featuresBoost,
      summaryNote: 'Based on ${notes.join(', ')}.',
    );
  }

  static double _computeAgeFactor({required bool isBike, required int age}) {
    if (!isBike) {
      return switch (age) {
        0 => 0.90,
        1 => 0.83,
        2 => 0.75,
        3 => 0.68,
        4 => 0.61,
        5 => 0.55,
        <= 10 => 0.55 - (age - 5) * 0.05,
        _ => (0.30 - (age - 10) * 0.025).clamp(0.15, 0.30),
      };
    }
    return switch (age) {
      0 => 0.88,
      1 => 0.78,
      2 => 0.69,
      3 => 0.61,
      4 => 0.54,
      5 => 0.48,
      <= 10 => 0.48 - (age - 5) * 0.045,
      _ => (0.255 - (age - 10) * 0.02).clamp(0.15, 0.255),
    };
  }
}
