import 'package:flutter_test/flutter_test.dart';

import 'package:delta_calls/format.dart';

void main() {
  test('price formatting', () {
    expect(fmtPrice(95123.456), '95123.5');
    expect(fmtPrice(142.356), '142.36');
    expect(fmtPrice(1.23456), '1.235');
    expect(fmtPrice(0.123456), '0.1235');
  });

  test('percent and usd formatting', () {
    expect(fmtPct(8), '+8.0%');
    expect(fmtPct(-3.25, digits: 2), '-3.25%');
    expect(fmtUsd(2500000), '\$2.5M');
    expect(fmtUsd(250000), '\$250K');
  });
}
