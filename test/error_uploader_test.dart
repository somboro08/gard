import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:garde/net/api_exception.dart';
import 'package:garde/remote/error_uploader.dart';

void main() {
  test('les erreurs « normales » (réseau, refus du serveur) ne sont pas des défauts de l\'appli', () {
    expect(ErrorUploader.isExpected(const SocketException('x')), isTrue);
    expect(ErrorUploader.isExpected(const ApiException(ApiErrorKind.offline, 'x')), isTrue);
    expect(ErrorUploader.isExpected(StateError('bug')), isFalse);
    expect(ErrorUploader.isExpected(const FormatException('bug')), isFalse);
  });
}
