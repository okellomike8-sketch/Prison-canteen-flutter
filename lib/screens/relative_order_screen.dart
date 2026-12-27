import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../widgets/back_nav_helper.dart';
import 'package:intl/intl.dart';

import '../canteen_catalog.dart';
import '../models/portal_models.dart';
import '../widgets/master_page.dart';

class RelativeOrderScreen extends StatefulWidget {
  const RelativeOrderScreen({super.key});

  @override
  State<RelativeOrderScreen> createState() => _RelativeOrderScreenState();
}

class _RelativeOrderScreenState extends State<RelativeOrderScreen> {
  static const Color _maroon = Color(0xFF7A001E);
  static final NumberFormat _currencyFormat = NumberFormat('#,##0', 'en_US');

  final TextEditingController _inmateNoCtrl = TextEditingController();
  final TextEditingController _purchaserNameCtrl = TextEditingController();
  final TextEditingController _purchaserPhoneCtrl = TextEditingController();
  final TextEditingController _paymentRefCtrl = TextEditingController();

  final Map<String, int> _quantities = <String, int>{};

  String _selectedStation = 'Luzira Upper Prison';
  Map<String, dynamic>? _verifiedInmate;
  String? _inmateStatusMessage;
  bool _isVerifyingInmate = false;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _inmateNoCtrl.dispose();
    _purchaserNameCtrl.dispose();
    _purchaserPhoneCtrl.dispose();
    _paymentRefCtrl.dispose();
    super.dispose();
  }

  String _formatUgx(num amount) => 'UGX ${_currencyFormat.format(amount)}';

  static const double _monthlyInmateSpendCapUgx = 150000.0;
  double _existing30DaySpendUgx = 0.0;
  double _remaining30DayAllowanceUgx = 150000.0;
  bool _isLoadingAllowance = false;

  Future<void> _refreshInmateAllowance(String inmateNo) async {
    if (inmateNo.trim().isEmpty) return;
    if (mounted) {
      setState(() => _isLoadingAllowance = true);
    }
    try {
      final windowStart = DateTime.now().subtract(const Duration(days: 30));
      final snapshot = await FirebaseFirestore.instance
          .collection('canteen_bookings')
          .where('inmateNo', isEqualTo: inmateNo.trim().toUpperCase())
          .get();

      double spend = 0.0;
      for (final doc in snapshot.docs) {
        final data = doc.data();
        final status =
            (data['fulfillmentStatus'] ?? '').toString().toUpperCase();
        if (status == 'REJECTED' || status == 'CANCELLED') continue;

        final ts = data['createdAt'];
        if (ts is Timestamp && ts.toDate().isBefore(windowStart)) continue;

        spend += ((data['totalAmount'] as num?)?.toDouble() ?? 0.0);
      }

      if (!mounted) return;
      setState(() {
        _existing30DaySpendUgx = spend;
        _remaining30DayAllowanceUgx = (_monthlyInmateSpendCapUgx - spend)
            .clamp(0.0, _monthlyInmateSpendCapUgx);
        _isLoadingAllowance = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingAllowance = false);
    }
  }

  Future<String?> _checkInmateSpendCap(
    String inmateNo,
    double newOrderAmount,
  ) async {
    final windowStart = DateTime.now().subtract(const Duration(days: 30));
    final snapshot = await FirebaseFirestore.instance
        .collection('canteen_bookings')
        .where('inmateNo', isEqualTo: inmateNo)
        .get();

    double existingSpend = 0.0;
    for (final doc in snapshot.docs) {
      final data = doc.data();
      final status = (data['fulfillmentStatus'] ?? '').toString().toUpperCase();
      if (status == 'REJECTED' || status == 'CANCELLED') continue;

      final ts = data['createdAt'];
      if (ts is Timestamp && ts.toDate().isBefore(windowStart)) continue;

      existingSpend += ((data['totalAmount'] as num?)?.toDouble() ?? 0.0);
    }

    final projectedTotal = existingSpend + newOrderAmount;
    if (projectedTotal > _monthlyInmateSpendCapUgx) {
      final remaining = (_monthlyInmateSpendCapUgx - existingSpend)
          .clamp(0.0, _monthlyInmateSpendCapUgx);
      return '30-day spend cap (${_formatUgx(_monthlyInmateSpendCapUgx)}) exceeded for $inmateNo. '
          'Already booked: ${_formatUgx(existingSpend)} • Remaining allowance: ${_formatUgx(remaining)}.';
    }
    return null;
  }
  Future<void> _verifyInmate() async {
    final inmateNo = _inmateNoCtrl.text.trim().toUpperCase();
    if (inmateNo.isEmpty) {
      setState(() async {
        _verifiedInmate = null;
      await _refreshInmateAllowance(
        (_verifiedInmate?['inmateNo'] ?? _inmateNoCtrl.text)
            .toString()
            .trim()
            .toUpperCase(),
      );
        _inmateStatusMessage = 'Enter an Inmate Number (e.g. P0012).';
      });
      return;
    }

    setState(() {
      _isVerifyingInmate = true;
      _inmateStatusMessage = null;
    });

    try {
      final doc = await FirebaseFirestore.instance
          .collection('inmates')
          .doc(inmateNo)
          .get();

      if (!mounted) return;
      if (!doc.exists || doc.data() == null) {
        setState(() {
          _verifiedInmate = null;
          _isVerifyingInmate = false;
          _inmateStatusMessage = 'No inmate found for ID $inmateNo.';
        });
        return;
      }

      final data = Map<String, dynamic>.from(doc.data()!);
      final inmateStation =
          (data['prisonStation'] ?? 'Luzira Upper Prison').toString();

      if (inmateStation.toLowerCase() != _selectedStation.toLowerCase()) {
        setState(() {
          _verifiedInmate = null;
          _isVerifyingInmate = false;
          _inmateStatusMessage =
              'Inmate $inmateNo is registered under $inmateStation, not $_selectedStation.';
        });
        return;
      }

      setState(() {
        _verifiedInmate = {
          ...data,
          'inmateNo': (data['inmateNo'] ?? doc.id).toString().toUpperCase(),
          'prisonStation': inmateStation,
        };
        _isVerifyingInmate = false;
        _inmateStatusMessage = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _verifiedInmate = null;
        _isVerifyingInmate = false;
        _inmateStatusMessage = 'Verification failed: $e';
      });
    }
  }

  List<Map<String, dynamic>> _mergeCatalogItems(
    List<QueryDocumentSnapshot> customDocs,
  ) {
    final byKey = <String, Map<String, dynamic>>{};

    for (final raw in PrisonCanteenCatalog) {
      final name = (raw['name'] ?? '').toString().trim();
      if (name.isEmpty) continue;
      byKey[name.toLowerCase()] = {
        'id': name.toLowerCase(),
        'name': name,
        'category': (raw['category'] ?? 'Food & Ingredients').toString(),
        'price': ((raw['price'] as num?)?.toDouble() ?? 0.0),
        'available': (raw['available'] ?? true) == true,
      };
    }

    for (final doc in customDocs) {
      final rawData = doc.data();
      if (rawData is! Map) continue;
      final data = Map<String, dynamic>.from(rawData);
      final name = (data['name'] ?? '').toString().trim();
      if (name.isEmpty) continue;
      byKey[name.toLowerCase()] = {
        'id': doc.id,
        'name': name,
        'category': (data['category'] ?? 'Food & Ingredients').toString(),
        'price': ((data['price'] as num?)?.toDouble() ?? 0.0),
        'available': (data['available'] ?? true) == true,
      };
    }

    return byKey.values
        .where((item) => item['available'] == true)
        .toList();
  }

  double _calculateTotal(List<Map<String, dynamic>> catalog) {
    double sum = 0.0;
    for (final item in catalog) {
      final key = item['id'].toString();
      final qty = _quantities[key] ?? 0;
      if (qty > 0) {
        sum += ((item['price'] as num?)?.toDouble() ?? 0.0) * qty;
      }
    }
    return sum;
  }

  Future<void> _submitOrder(List<Map<String, dynamic>> catalog) async {
    if (_verifiedInmate == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Verify the inmate ID and station first.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final purchaserName = _purchaserNameCtrl.text.trim();
    final purchaserPhone = _purchaserPhoneCtrl.text.trim();
    final paymentRef = _paymentRefCtrl.text.trim().toUpperCase();

    if (purchaserName.isEmpty ||
        purchaserPhone.isEmpty ||
        paymentRef.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Enter your name, phone number, and payment reference.',
          ),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final selectedItems = <Map<String, dynamic>>[];
    double totalAmount = 0.0;

    for (final item in catalog) {
      final key = item['id'].toString();
      final qty = _quantities[key] ?? 0;
      if (qty > 0) {
        final price = ((item['price'] as num?)?.toDouble() ?? 0.0);
        totalAmount += price * qty;
        selectedItems.add({
          'name': item['name'].toString(),
          'category': item['category'].toString(),
          'qty': qty,
          'price': price,
        });
      }
    }

    if (selectedItems.isEmpty || totalAmount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Select at least one canteen item.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final capError = await _checkInmateSpendCap(_verifiedInmate!['inmateNo'].toString(), totalAmount);
    if (!mounted) return;
    if (capError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(capError),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    setState(() => _isSubmitting = true);
    try {
      final inmateNo = _verifiedInmate!['inmateNo'].toString();
      final prisonerName =
          (_verifiedInmate!['fullName'] ?? 'Unknown').toString();
      final station =
          (_verifiedInmate!['prisonStation'] ?? _selectedStation).toString();
      final receiptRef = PortalModels.generateReceiptRef(inmateNo);
      final user = FirebaseAuth.instance.currentUser;

      await FirebaseFirestore.instance.collection('canteen_bookings').add({
        'orderChannel': 'REMOTE_RELATIVE',
        'receiptRef': receiptRef,
        'prisonStation': station,
        'inmateNo': inmateNo,
        'prisonerName': prisonerName,
        'purchaserName': purchaserName,
        'purchaserPhone': purchaserPhone,
        'purchaserEmail': user?.email ?? '',
        'purchaserUid': user?.uid ?? '',
        'gazettedNumber': 'N/A',
        'paymentMethod': 'PAYMENT_REF',
        'paymentReference': paymentRef,
        'paymentStatus': 'PENDING_VERIFICATION',
        'fulfillmentStatus': 'PENDING_VERIFICATION',
        'items': selectedItems,
        'totalAmount': totalAmount,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      /* REFRESH_ALLOWANCE_AFTER_SUBMIT */
      final submittedInmateNo =
          (_verifiedInmate?['inmateNo'] ?? _inmateNoCtrl.text)
              .toString()
              .trim()
              .toUpperCase();
      if (submittedInmateNo.isNotEmpty) {
        await _refreshInmateAllowance(submittedInmateNo);
      }

      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _quantities.clear();
        _paymentRefCtrl.clear();
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Order $receiptRef submitted for $prisonerName ($inmateNo) — Pending Verification.',
          ),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Order submission failed: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }
  @override
  Widget build(BuildContext context) {
    final stations = PortalModels.prisonStations
        .where((s) => s != 'All Stations')
        .toList();
    if (!stations.contains(_selectedStation)) {
      _selectedStation = stations.isNotEmpty
          ? stations.first
          : 'Luzira Upper Prison';
    }

    return MasterPage(
      title: 'Remote Canteen Order',
      subtitle: 'RELATIVE ORDERING & PAYMENT VERIFICATION',
      activeNavIndex: 0,
      showSubBanner: false,
      navItems: const [],
      body: Scaffold(
        appBar: AppBar(
          leading: BackNavHelper.leadingIconButton(context),
        title: const Text('Remote Canteen Order'),
        ),
        body: StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('canteen_items')
              .snapshots(),
          builder: (context, snap) {
            final items = _mergeCatalogItems(snap.data?.docs ?? const []);
            final total = _calculateTotal(items);

            return ListView(
              padding: const EdgeInsets.all(14),
              children: [
                const Text(
                  '1. Verify Inmate & Station',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: _maroon,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _selectedStation,
                  decoration: const InputDecoration(
                    labelText: 'Prison Station / Facility',
                  ),
                  items: stations
                      .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() {
                        _selectedStation = val;
                        _verifiedInmate = null;
                        _inmateStatusMessage = null;
                      });
                    }
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _inmateNoCtrl,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(
                          labelText: 'Inmate Number / ID (e.g. P0012)',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: _isVerifyingInmate ? null : _verifyInmate,
                      child: _isVerifyingInmate
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text('Verify'),
                    ),
                  ],
                ),
                if (_inmateStatusMessage != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _inmateStatusMessage!,
                    style: const TextStyle(color: Colors.red, fontSize: 12),
                  ),
                ],
                if (_verifiedInmate != null) ...[
                  const SizedBox(height: 8),
              /* 30_DAY_ALLOWANCE_CARD */
              if (_verifiedInmate != null)
                Card(
                  margin: const EdgeInsets.only(top: 10, bottom: 12),
                  color: const Color(0xFFFFF9FA),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(color: _maroon.withValues(alpha: 0.3)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: _isLoadingAllowance
                        ? const Row(
                            children: [
                              SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: _maroon,
                                ),
                              ),
                              SizedBox(width: 10),
                              Text('Checking 30-day UGX allowance...'),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                '30-DAY CANTEEN ALLOWANCE',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: _maroon,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Remaining: ${_formatUgx(_remaining30DayAllowanceUgx)}',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: _remaining30DayAllowanceUgx > 0
                                      ? Colors.green.shade800
                                      : Colors.red.shade800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Booked (30d): ${_formatUgx(_existing30DaySpendUgx)} • Cap: ${_formatUgx(_monthlyInmateSpendCapUgx)}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Colors.black87,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
                  Card(
                    color: const Color(0xFFFFF5F7),
                    child: ListTile(
                      leading: const Icon(
                        Icons.verified_user,
                        color: Colors.green,
                      ),
                      title: Text(
                        '${_verifiedInmate!['fullName'] ?? 'Inmate'} (${_verifiedInmate!['inmateNo']})',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: _maroon,
                        ),
                      ),
                      subtitle: Text(
                        'Station: ${_verifiedInmate!['prisonStation']}',
                      ),
                    ),
                  ),
                ],
                const Divider(height: 24),
                const Text(
                  '2. Relative & Payment Details',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: _maroon,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _purchaserNameCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Your Full Name *',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _purchaserPhoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Your Phone Number *',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _paymentRefCtrl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Payment Reference / Transaction ID *',
                  ),
                ),
                const Divider(height: 24),
                const Text(
                  '3. Select Canteen Items',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: _maroon,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 8),
                ...items.map((item) {
                  final key = item['id'].toString();
                  final qty = _quantities[key] ?? 0;
                  final price = ((item['price'] as num?)?.toDouble() ?? 0.0);

                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      title: Text(
                        item['name'].toString(),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        '${item['category']} • ${_formatUgx(price)}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: qty > 0
                                ? () => setState(() {
                                      if (qty == 1) {
                                        _quantities.remove(key);
                                      } else {
                                        _quantities[key] = qty - 1;
                                      }
                                    })
                                : null,
                          ),
                          Text(
                            '$qty',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.add_circle_outline,
                              color: _maroon,
                            ),
                            onPressed: () => setState(() {
                              _quantities[key] = qty + 1;
                            }),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _maroon,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Order Total',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      Text(
                        _formatUgx(total),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  onPressed:
                      _isSubmitting ? null : () => _submitOrder(items),
                  icon: const Icon(Icons.send),
                  label: Text(
                    _isSubmitting
                        ? 'SUBMITTING...'
                        : 'SUBMIT FOR PAYMENT VERIFICATION',
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  bool _canAddAmountToCart(double unitPrice, double currentCartTotal) {
    if (unitPrice <= 0) return false;
    return (currentCartTotal + unitPrice) <= _remaining30DayAllowanceUgx;
  }

  void _showAllowanceCapWarning(double unitPrice) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Cannot add UGX ${unitPrice.toStringAsFixed(0)}: remaining 30-day allowance is UGX ${_remaining30DayAllowanceUgx.toStringAsFixed(0)}.',
        ),
        backgroundColor: Colors.orange.shade800,
      ),
    );
  }

  bool canAddWithAllowance(double unitPrice, double currentCartTotal) => _tryIncrementCartItem(unitPrice, currentCartTotal);

  bool _tryIncrementCartItem(double unitPrice, double currentCartTotal) {
    if (!_canAddAmountToCart(unitPrice, currentCartTotal)) {
      _showAllowanceCapWarning(unitPrice);
      return false;
    }
    return true;
  }
}
