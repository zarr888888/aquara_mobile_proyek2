typedef BusinessCalculation = ({
  double density,
  double harvestKg,
  double feedKg,
  double seedCost,
  double feedCost,
  double capital,
  double revenue,
  double profit,
});

/// Calculates from inputs already validated by the form. Keep the operation
/// order in sync with the saved analysis snapshot.
BusinessCalculation calculateBusiness({
  required double area,
  required double seedCount,
  required double seedPrice,
  required double operatingCost,
  required double fcr,
  required double survivalPercent,
  required double feedPrice,
  required double salePrice,
  required double weightPerFishKg,
}) {
  final density = seedCount / area;
  final survivingFish = seedCount * (survivalPercent / 100);
  final harvestKg = survivingFish * weightPerFishKg;
  final feedKg = harvestKg * fcr;
  final seedCost = seedCount * seedPrice;
  final feedCost = feedKg * feedPrice;
  final capital = seedCost + feedCost + operatingCost;
  final revenue = harvestKg * salePrice;
  final profit = revenue - capital;

  if (![
    density,
    harvestKg,
    feedKg,
    seedCost,
    feedCost,
    capital,
    revenue,
    profit,
  ].every((value) => value.isFinite)) {
    throw const FormatException(
      'Nilai terlalu besar untuk dihitung. Kurangi input atau periksa parameter komoditas.',
    );
  }

  return (
    density: density,
    harvestKg: harvestKg,
    feedKg: feedKg,
    seedCost: seedCost,
    feedCost: feedCost,
    capital: capital,
    revenue: revenue,
    profit: profit,
  );
}
