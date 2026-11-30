import 'package:flutter_test/flutter_test.dart';
import 'package:katisha/core/network/socket_service_impl.dart';

void main() {
  test('keeps the host intact when stripping the REST /api segment', () {
    expect(
      socketServerUrl('https://api.katisha.today/api'),
      'https://api.katisha.today',
    );
  });

  test('handles a trailing slash and a custom port', () {
    expect(
      socketServerUrl('http://localhost:3000/api/'),
      'http://localhost:3000',
    );
  });

  test('leaves a base URL without /api unchanged', () {
    expect(
      socketServerUrl('https://api.katisha.today'),
      'https://api.katisha.today',
    );
  });
}
