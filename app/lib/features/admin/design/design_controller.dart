import 'package:flutter/foundation.dart';
import 'admin_designs.dart';

/// Holds the active admin design. Unknown ids fall back to the first design,
/// so a stale/removed design id can never cause an error.
class AdminDesignController extends ChangeNotifier {
  AdminDesignController._();
  static final instance = AdminDesignController._();

  String _id = 'minimal'; // change this line to change the default design
  AdminDesign get current =>
      adminDesigns.firstWhere((d) => d.id == _id, orElse: () => adminDesigns.first);

  void select(String id) {
    if (id == _id) return;
    _id = id;
    notifyListeners();
  }
}
