import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/utils/detail_requests.dart';

void main() {
  test('refresh supersedes older details, even for the same ID', () {
    final requests = DetailRequests();
    final old = requests.loadDetails();
    final refresh = requests.loadDetails();
    expect(old(), isFalse);
    expect(refresh(), isTrue);
  });

  test('switch to preloaded image and back invalidates old results', () {
    final requests = DetailRequests();
    final old = [
      requests.visit(),
      requests.loadDetails(),
      requests.loadFavorites(),
      requests.favoriteEdit(),
    ];
    requests.changeImage();
    requests.changeImage();
    expect(old.any((active) => active()), isFalse);
    expect(requests.visit()(), isTrue);
  });

  test('account switch invalidates pending favorite reads and rollbacks', () {
    final requests = DetailRequests();
    final details = requests.loadDetails();
    final edit = requests.favoriteEdit();
    final status = requests.loadFavorites();
    requests.changeAccount();
    requests.changeAccount();
    expect(edit(), isFalse);
    expect(status(), isFalse);
    expect(details(), isTrue);
  });

  test(
    'finishing one edit discards stale status but keeps concurrent edits',
    () {
      final requests = DetailRequests();
      final status = requests.loadFavorites();
      final edit = requests.favoriteEdit();
      requests.invalidateFavorites();
      expect(status(), isFalse);
      expect(edit(), isTrue);
      expect(requests.loadFavorites()(), isTrue);
    },
  );
}
