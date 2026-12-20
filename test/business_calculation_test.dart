import 'package:aquara_mobile/models/business_calculation.dart';
import 'package:flutter_test/flutter_test.dart';

BusinessCalculation calculate({double seedPrice = 200}) => calculateBusiness(
  area: 50,
  seedCount: 1000,
  seedPrice: seedPrice,
  operatingCost: 100000,
  fcr: 1.5,
  survivalPercent: 80,
  feedPrice: 10000,
  salePrice: 25000,
  weightPerFishKg: 0.1,
);

void main() {
  test('calculates harvest, feed, costs, revenue and profit', () {
    expect(calculate(), (
      density: 20.0,
      harvestKg: 80.0,
      feedKg: 120.0,
      seedCost: 200000.0,
      feedCost: 1200000.0,
      capital: 1500000.0,
      revenue: 2000000.0,
      profit: 500000.0,
    ));
  });

  test('rejects non-finite results from finite inputs', () {
    expect(() => calculate(seedPrice: 1e308), throwsFormatException);
  });
}
