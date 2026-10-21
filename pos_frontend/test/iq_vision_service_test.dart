import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frontend/services/iq_vision_service.dart';

void main() {
  group('IqVisionService Unit Tests', () {
    test('IqVisionService singleton is instantiated properly', () {
      final instance = IqVisionService.instance;
      expect(instance, isNotNull);
    });

    test('generateCustomerId mints a valid C#### format id', () async {
      final customerId = await IqVisionService.instance.generateCustomerId();
      expect(customerId, startsWith('C'));
      expect(customerId.length, greaterThanOrEqualTo(5));
      expect(int.tryParse(customerId.substring(1)), isNotNull);
    });
  });
}
