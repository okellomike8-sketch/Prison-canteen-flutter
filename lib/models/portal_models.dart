import 'package:cloud_firestore/cloud_firestore.dart';

class PortalModels {
  static const List<String> prisonStations = [
    'All Stations',
    'Luzira Upper Prison',
    'Murchison Bay Prison',
    'Kitalya Mini Max Prison',
    'Jinja Main Prison',
    'Gulu Main Prison',
    'Mbarara Main Prison',
  ];

  static String generateReceiptRef(String inmateNo) {
    final now = DateTime.now();
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    final h = now.hour.toString().padLeft(2, '0');
    final min = now.minute.toString().padLeft(2, '0');
    final cleanId = inmateNo.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    final suffix = cleanId.isEmpty
        ? 'INM'
        : cleanId.substring(0, cleanId.length > 5 ? 5 : cleanId.length);
    return 'BK-$y$m$d-$h$min-$suffix';
  }

  static String formatTimestamp(dynamic ts) {
    if (ts is Timestamp) {
      final dt = ts.toDate();
      final d = dt.day.toString().padLeft(2, '0');
      final m = dt.month.toString().padLeft(2, '0');
      final y = dt.year.toString();
      final h = dt.hour.toString().padLeft(2, '0');
      final min = dt.minute.toString().padLeft(2, '0');
      return '$d/$m/$y $h:$min';
    }
    return 'Just now';
  }
}
