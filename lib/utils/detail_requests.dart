/// Tracks one visit to an image, including when the same ID is visited again.
class DetailRequests {
  int _visit = 0;
  int _details = 0;
  int _account = 0;
  int _favorites = 0;

  void changeImage() => _visit++;
  void changeAccount() => _account++;
  void invalidateFavorites() => _favorites++;

  bool Function() visit() {
    final visit = _visit;
    return () => visit == _visit;
  }

  bool Function() loadDetails() {
    final current = visit();
    final request = ++_details;
    return () => current() && request == _details;
  }

  bool Function() favoriteEdit() {
    final current = visit();
    final account = _account;
    return () => current() && account == _account;
  }

  bool Function() loadFavorites() {
    final current = favoriteEdit();
    final request = ++_favorites;
    return () => current() && request == _favorites;
  }
}
