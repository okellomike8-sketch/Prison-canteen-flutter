import '../widgets/booking_notification_bar.dart';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../widgets/back_nav_helper.dart';
import 'package:intl/intl.dart';

import '../canteen_catalog.dart';

class VisitorDashboard extends StatefulWidget {
  final Map<String, dynamic> userData;
  final String uid;

  const VisitorDashboard({
    super.key,
    required this.userData,
    required this.uid,
  });

  @override
  State<VisitorDashboard> createState() => _VisitorDashboardState();
}

class _VisitorDashboardState extends State<VisitorDashboard> {
  final BookingNotificationController _visitorNotificationController = BookingNotificationController();
  static const Color _maroon = Color(0xFF7A001E);
  static const String _gazettedNumber = '0770001122';

  final _searchController = TextEditingController();
  final _currencyFormat = NumberFormat('#,##0', 'en_US');

  Map<String, dynamic>? _foundPrisoner;
  bool _hasSearched = false;
  bool _isSearching = false;
  bool _isPaying = false;

  final Map<String, int> _cart = {};
  String _selectedCategory = 'All';
  String _itemSearchQuery = '';

  final List<String> _categories = const [
    'All',
    'Food & Ingredients',
    'Personal Care',
    'Soaps & Cleaning',
    'Oral Care',
    'Clothing & Footwear',
    'Kitchenware & Household',
    'Stationery & Misc',
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  double get _totalAmount {
    double total = 0.0;
    for (final item in PrisonCanteenCatalog) {
      final name = item['name'] as String;
      final qty = _cart[name] ?? 0;
      total += ((item['price'] as num?)?.toDouble() ?? 0.0) * qty;
    }
    return total;
  }

  String _formatUgx(num amount) => 'UGX ${_currencyFormat.format(amount)}';

  Future<void> _searchPrisoner() async {
    final query = _searchController.text.trim().toUpperCase();
    if (query.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter an Inmate Number or ID to search.')),
      );
      return;
    }

    setState(() {
      _isSearching = true;
      _hasSearched = true;
      _foundPrisoner = null;
      _cart.clear();
    });

    final rawQuery = _searchController.text.trim();
    final candidates = <String>{
      query,
      if (rawQuery.isNotEmpty) rawQuery,
    };

    try {
      final inmatesCol = FirebaseFirestore.instance.collection('inmates');

      for (final candidate in candidates) {
        final byInmateNo = await inmatesCol
            .where('inmateNo', isEqualTo: candidate)
            .limit(1)
            .get();

        if (byInmateNo.docs.isNotEmpty) {
          setState(() {
            _foundPrisoner = {
              ...byInmateNo.docs.first.data(),
              'id': byInmateNo.docs.first.id,
            };
          });
          return;
        }

        final directDoc = await inmatesCol.doc(candidate).get();
        if (directDoc.exists && directDoc.data() != null) {
          setState(() {
            _foundPrisoner = {
              ...directDoc.data()!,
              'id': directDoc.id,
            };
          });
          return;
        }
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Search error: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSearching = false);
    }
  }

  Future<void> _processMobileMoneyPayment() async {
    if (_foundPrisoner == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Search and select a valid prisoner first.')),
      );
      return;
    }
    if (_totalAmount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one item from the catalogue.')),
      );
      return;
    }

    final phone = (widget.userData['phoneNumber'] ?? '').toString().trim();
    if (phone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No Mobile Money phone number found on your profile.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() => _isPaying = true);

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text(
          'Mobile Money Prompt',
          style: TextStyle(color: _maroon, fontWeight: FontWeight.bold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Center(
              child: CircularProgressIndicator(color: _maroon),
            ),
            const SizedBox(height: 16),
            Text('Phone: $phone'),
            Text('Amount: ${_formatUgx(_totalAmount)}'),
            Text('Gazetted Receiving No: $_gazettedNumber'),
            const SizedBox(height: 8),
            const Text(
              'Approve the Mobile Money deduction prompt on your phone...',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
        ),
      ),
    );

    try {
      await Future.delayed(const Duration(seconds: 2));

      final bookingItems = _cart.entries
          .where((e) => e.value > 0)
          .map((e) {
            final catalogItem = PrisonCanteenCatalog.firstWhere(
              (item) => item['name'] == e.key,
            );
            return {
              'name': e.key,
              'qty': e.value,
              'price': ((catalogItem['price'] as num?)?.toDouble() ?? 0.0),
            };
          })
          .toList();

      final inmateNo =
          (_foundPrisoner!['inmateNo'] ?? _foundPrisoner!['id'] ?? '').toString();
      final prisonerName =
          (_foundPrisoner!['fullName'] ?? 'Unknown Prisoner').toString();

      await FirebaseFirestore.instance.collection('canteen_bookings').add({
        'inmateId': (_foundPrisoner!['id'] ?? inmateNo).toString(),
        'inmateNo': inmateNo,
        'prisonerName': prisonerName,
        'purchaserUid': FirebaseAuth.instance.currentUser?.uid ?? widget.uid,
        'purchaserName': (widget.userData['fullName'] ?? 'Visitor').toString(),
        'purchaserPhone': phone,
        'momoPhone': phone,
        'gazettedNumber': _gazettedNumber,
        'items': bookingItems,
        'totalAmount': _totalAmount,
        'paymentStatus': 'PENDING_VERIFICATION',
        'fulfillmentStatus': 'PENDING_VERIFICATION',
        'createdAt': FieldValue.serverTimestamp(),
        'signatureBase64': '',
        'deliveryPhotoBase64': '',
      });

      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();

      await showDialog(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text(
            'Payment & Booking Confirmed',
            style: TextStyle(color: _maroon, fontWeight: FontWeight.bold),
          ),
          content: Text(
            '${_formatUgx(_totalAmount)} has been deducted from $phone to gazetted number $_gazettedNumber for $prisonerName ($inmateNo). You will be notified once the prisoner signs and receives the items.',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                setState(() {
                  _cart.clear();
                  _foundPrisoner = null;
                  _hasSearched = false;
                  _searchController.clear();
                });
              },
              child: const Text('DONE', style: TextStyle(color: _maroon)),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Payment error: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isPaying = false);
    }
  }

  Widget _buildPrisonerPhoto(Map<String, dynamic> prisoner) {
    final rawBase64 = (prisoner['photoBase64'] ?? '').toString();
    final photoUrl = (prisoner['photoUrl'] ?? '').toString();

    if (rawBase64.isNotEmpty) {
      try {
        return ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.memory(
            base64Decode(rawBase64),
            width: 92,
            height: 112,
            fit: BoxFit.cover,
          ),
        );
      } catch (_) {}
    }

    if (photoUrl.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.network(
          photoUrl,
          width: 92,
          height: 112,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _photoPlaceholder(),
        ),
      );
    }

    return _photoPlaceholder();
  }

  Widget _photoPlaceholder() {
    return Container(
      width: 92,
      height: 112,
      decoration: BoxDecoration(
        color: _maroon.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _maroon.withValues(alpha: 0.3)),
      ),
      child: const Icon(Icons.person, size: 42, color: _maroon),
    );
  }

  Widget _buildPrisonerPreviewCard(Map<String, dynamic> prisoner) {
    return Card(
      elevation: 3,
      color: const Color(0xFFFFF9FA),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: _maroon, width: 1.2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildPrisonerPhoto(prisoner),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (prisoner['fullName'] ?? 'Unknown Name').toString(),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: _maroon,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Inmate No: ${prisoner['inmateNo'] ?? prisoner['id'] ?? 'N/A'}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text('Age: ${prisoner['age'] ?? 'N/A'}'),
                  Text('Offence: ${prisoner['offence'] ?? 'N/A'}'),
                  Text('Origin: ${prisoner['origin'] ?? 'N/A'}'),
                  Text('Next of Kin: ${prisoner['nextOfKin'] ?? 'N/A'}'),
                  Text(
                    'Relative Contact: ${prisoner['relativeContact'] ?? 'N/A'}',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visitorName = (widget.userData['fullName'] ?? 'Visitor').toString();

    final filteredItems = PrisonCanteenCatalog.where((item) {
      final matchesCategory =
          _selectedCategory == 'All' || item['category'] == _selectedCategory;
      final matchesSearch = item['name']
          .toString()
          .toLowerCase()
          .contains(_itemSearchQuery.toLowerCase());
      return matchesCategory && matchesSearch;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        leading: BackNavHelper.leadingIconButton(context),
        title: const Text('Relative & Visitor Canteen'),
        actions: [
          BookingNotificationBell(
            stream: FirebaseFirestore.instance
                .collection('canteen_bookings')
                .where('purchaserUid', isEqualTo: widget.uid).snapshots(),
            controller: _visitorNotificationController,
            role: NotificationRole.visitor,
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Sign Out',
            onPressed: () => FirebaseAuth.instance.signOut(),
          ),
        ],
      ),
      body: Column(
        children: [
          BookingStatusBanner(
            stream: FirebaseFirestore.instance
                .collection('canteen_bookings')
                .where('purchaserUid', isEqualTo: widget.uid).snapshots(),
            controller: _visitorNotificationController,
            role: NotificationRole.visitor,
          ),
          Container(
            width: double.infinity,
            color: _maroon,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Image.asset(
                    'assets/images/uganda-prisons.png',
                    height: 36,
                    width: 36,
                    fit: BoxFit.contain,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Welcome, $visitorName',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Gazetted Receiving Line: $_gazettedNumber',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.85),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Search Prisoner (Inmate No / ID)',
                      prefixIcon: Icon(Icons.search, color: _maroon),
                      isDense: true,
                    ),
                    onSubmitted: (_) => _searchPrisoner(),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _isSearching ? null : _searchPrisoner,
                  child: const Text('SEARCH'),
                ),
              ],
            ),
          ),
          if (_isSearching)
            const LinearProgressIndicator(color: _maroon),
          if (_hasSearched && _foundPrisoner == null && !_isSearching)
            const Padding(
              padding: EdgeInsets.all(14.0),
              child: Text(
                'No prisoner found with that Inmate Number/ID.',
                style: TextStyle(
                  color: Colors.red,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          if (_foundPrisoner != null) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12.0),
              child: _buildPrisonerPreviewCard(_foundPrisoner!),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12.0),
              child: TextField(
                decoration: const InputDecoration(
                  labelText: 'Filter canteen items...',
                  prefixIcon: Icon(Icons.shopping_bag, color: _maroon),
                  isDense: true,
                ),
                onChanged: (value) =>
                    setState(() => _itemSearchQuery = value.trim()),
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 42,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                itemCount: _categories.length,
                itemBuilder: (context, index) {
                  final category = _categories[index];
                  final isSelected = _selectedCategory == category;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(
                        category,
                        style: TextStyle(
                          color: isSelected ? Colors.white : Colors.black87,
                          fontSize: 12,
                        ),
                      ),
                      selected: isSelected,
                      selectedColor: _maroon,
                      onSelected: (_) =>
                          setState(() => _selectedCategory = category),
                    ),
                  );
                },
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                itemCount: filteredItems.length,
                itemBuilder: (context, index) {
                  final item = filteredItems[index];
                  final name = item['name'] as String;
                  final price = ((item['price'] as num?)?.toDouble() ?? 0.0);
                  final qty = _cart[name] ?? 0;

                  return ListTile(
                    dense: true,
                    title: Text(
                      name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(_formatUgx(price)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: qty > 0
                              ? () => setState(() => _cart[name] = qty - 1)
                              : null,
                        ),
                        Text(
                          '$qty',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.add_circle, color: _maroon),
                          onPressed: () => setState(() => _cart[name] = qty + 1),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Container(
              padding: const EdgeInsets.all(14),
              color: _maroon.withValues(alpha: 0.08),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Total to Deduct:',
                        style: TextStyle(fontSize: 12),
                      ),
                      Text(
                        _formatUgx(_totalAmount),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: _maroon,
                        ),
                      ),
                    ],
                  ),
                  ElevatedButton.icon(
                    onPressed: (_totalAmount > 0 && !_isPaying)
                        ? _processMobileMoneyPayment
                        : null,
                    icon: const Icon(Icons.payments),
                    label: Text(_isPaying ? 'PAYING...' : 'PAY MOBILE MONEY'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
