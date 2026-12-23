import 'package:flutter_test/flutter_test.dart';
import 'package:guardian/cloud.dart';

void main() {
  test('Only accept Guardian email links for the intended action', () {
    const link = '${Cloud.root}/auth/v1/verify?type=signup&token=test';
    expect(verificationHash(link, recovery: false), 'test');
    expect(verificationHash(link, recovery: true), isNull);
    expect(
      verificationHash(link.replaceFirst('signup', 'recovery'), recovery: true),
      'test',
    );
    expect(
      verificationHash(
        link.replaceFirst(Cloud.root, 'https://example.com'),
        recovery: false,
      ),
      isNull,
    );
    expect(verificationHash('123456', recovery: false), isNull);
  });
}
