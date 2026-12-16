// SPDX-License-Identifier: GPL-2.0-or-later
import 'package:exponential_app/core/api/errors.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('status and code map to the kinds of spec 15', () {
    expect(ApiError.kindFor(401, null), ApiErrorKind.unauthorized);
    expect(ApiError.kindFor(403, null), ApiErrorKind.forbidden);
    expect(ApiError.kindFor(404, null), ApiErrorKind.notFound);
    expect(ApiError.kindFor(429, null), ApiErrorKind.rateLimited);
    expect(ApiError.kindFor(500, null), ApiErrorKind.server);
    expect(ApiError.kindFor(200, 'BAD_USER_INPUT'), ApiErrorKind.badInput);
    expect(ApiError.kindFor(200, 'CONFLICT'), ApiErrorKind.conflict);
    expect(ApiError.kindFor(404, 'DISABLED'), ApiErrorKind.disabled);
    expect(ApiError.kindFor(200, 'FORBIDDEN'), ApiErrorKind.forbidden);
  });

  test('the field of a validation message is found', () {
    expect(ApiError.fieldFromMessage('The field title is required.'), 'title');
  });
}
