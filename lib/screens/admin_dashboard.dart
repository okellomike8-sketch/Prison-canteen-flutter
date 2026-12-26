import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:signature/signature.dart';

import '../models/portal_models.dart';

class CanteenManagerDashboard extends StatefulWidget {
  const CanteenManagerDashboard({super.key});

  @override
  State<CanteenManagerDashboard> createState() =>
      _CanteenManagerDashboardState();
}

class _CanteenManagerDashboardState extends State<CanteenManagerDashboard> {
  static const Color _maroon = Color(0xFF7A001E);
  final NumberFormat _currencyFormat = NumberFormat('#,##0', 'en_US');
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _searchController = TextEditingController();

  String _selectedStation = 'All Stations';
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _formatUgx(num amount) => 'UGX ${_currencyFormat.format(amount)}';

  Map<String, dynamic> _docMap(DocumentSnapshot doc) {
    final raw = doc.data();
    return raw is Map ? Map<String, dynamic>.from(raw) : {};
  }

  bool _matchesStation(Map<String, dynamic> data) {
    if (_selectedStation == 'All Stations') return true;
    final station = (data['prisonStation'] ?? 'Luzira Upper Prison').toString();
    return station.toLowerCase() == _selectedStation.toLowerCase();
  }

  bool _matchesSearch(Map<String, dynamic> data, String fallbackId) {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    final name = (data['prisonerName'] ?? '').toString().toLowerCase();
    final buyer = (data['purchaserName'] ?? '').toString().toLowerCase();
    final inmateNo = '${data['inmateNo'] ?? ''} $fallbackId'.toLowerCase();
    final receiptRef = (data['receiptRef'] ?? '').toString().toLowerCase();
    return name.contains(q) ||
        buyer.contains(q) ||
        inmateNo.contains(q) ||
        receiptRef.contains(q);
  }

  Future<void> _openFulfillmentSheet(
    BuildContext context,
    DocumentSnapshot bookingDoc,
  ) async {
    final data = _docMap(bookingDoc);
    final signatureController = SignatureController(
      penStrokeWidth: 4,
      penColor: Colors.black,
      exportBackgroundColor: Colors.white,
    );

    Uint8List? deliveryPhotoBytes;
    String? deliveryPhotoBase64;
    bool isSaving = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                top: 20,
                left: 16,
                right: 16,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Confirm Item Receipt',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: _maroon,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Prisoner: ${data['prisonerName'] ?? 'N/A'} (${data['inmateNo'] ?? 'N/A'})',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      'Purchaser: ${data['purchaserName'] ?? 'N/A'} (${data['purchaserPhone'] ?? 'N/A'})',
                    ),
                    const Divider(height: 20),
                    const Text(
                      '1. Take Prisoner Photo on Receipt *',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        ElevatedButton.icon(
                          onPressed: isSaving
                              ? null
                              : () async {
                                  try {
                                    final XFile? photo = await _picker.pickImage(
                                      source: ImageSource.camera,
                                      maxWidth: 600,
                                      maxHeight: 600,
                                      imageQuality: 75,
                                    );
                                    if (photo != null) {
                                      final bytes = await photo.readAsBytes();
                                      setModalState(() {
                                        deliveryPhotoBytes = bytes;
                                        deliveryPhotoBase64 =
                                            base64Encode(bytes);
                                      });
                                    }
                                  } catch (e) {
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Camera capture failed: $e',
                                        ),
                                        backgroundColor: Colors.red,
                                      ),
                                    );
                                  }
                                },
                          icon: const Icon(Icons.camera_alt),
                          label: const Text('Capture Photo'),
                        ),
                        const SizedBox(width: 12),
                        if (deliveryPhotoBytes != null)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.memory(
                              deliveryPhotoBytes!,
                              width: 64,
                              height: 64,
                              fit: BoxFit.cover,
                            ),
                          )
                        else
                          const Expanded(
                            child: Text(
                              'No photo captured yet',
                              style: TextStyle(color: Colors.red, fontSize: 12),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      '2. Prisoner Signature *',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 150,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        border: Border.all(color: Colors.grey.shade400),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Signature(
                        controller: signatureController,
                        backgroundColor: Colors.white,
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: isSaving
                            ? null
                            : () => signatureController.clear(),
                        child: const Text(
                          'Clear Signature',
                          style: TextStyle(color: _maroon),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    isSaving
                        ? const Center(
                            child: CircularProgressIndicator(color: _maroon),
                          )
                        : ElevatedButton.icon(
                            onPressed: () async {
                              if (deliveryPhotoBase64 == null ||
                                  deliveryPhotoBase64!.isEmpty) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Prisoner delivery photo is required.',
                                    ),
                                    backgroundColor: Colors.red,
                                  ),
                                );
                                return;
                              }
                              if (signatureController.isEmpty) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Prisoner signature is required.',
                                    ),
                                    backgroundColor: Colors.red,
                                  ),
                                );
                                return;
                              }

                              setModalState(() => isSaving = true);
                              try {
                                final sigBytes =
                                    await signatureController.toPngBytes();
                                if (sigBytes == null || sigBytes.isEmpty) {
                                  throw Exception(
                                    'Could not export signature image.',
                                  );
                                }
                                final signatureBase64 = base64Encode(sigBytes);
                                final existingRef =
                                    (data['receiptRef'] ?? '').toString().trim();
                                final receiptRef = existingRef.isNotEmpty
                                    ? existingRef
                                    : PortalModels.generateReceiptRef(
                                        (data['inmateNo'] ?? bookingDoc.id)
                                            .toString(),
                                      );

                                await FirebaseFirestore.instance
                                    .collection('canteen_bookings')
                                    .doc(bookingDoc.id)
                                    .update({
                                  'fulfillmentStatus': 'DELIVERED',
                                  'receiptRef': receiptRef,
                                  'signatureBase64': signatureBase64,
                                  'deliveryPhotoBase64': deliveryPhotoBase64,
                                  'deliveredAt': FieldValue.serverTimestamp(),
                                });

                                final prisonerName =
                                    (data['prisonerName'] ?? 'Prisoner')
                                        .toString();
                                final inmateNo =
                                    (data['inmateNo'] ?? '').toString();

                                await FirebaseFirestore.instance
                                    .collection('notifications')
                                    .add({
                                  'recipientUid': data['purchaserUid'] ?? '',
                                  'recipientPhone':
                                      data['purchaserPhone'] ?? '',
                                  'bookingId': bookingDoc.id,
                                  'receiptRef': receiptRef,
                                  'title': 'Canteen Items Delivered',
                                  'message':
                                      'Uganda Prisons Service ($receiptRef): Booked items for $prisonerName ($inmateNo) have been signed for and delivered.',
                                  'read': false,
                                  'createdAt': FieldValue.serverTimestamp(),
                                });

                                if (!context.mounted) return;
                                Navigator.of(sheetContext).pop();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Delivery recorded ($receiptRef) and purchaser notified.',
                                    ),
                                    backgroundColor: Colors.green,
                                  ),
                                );
                              } catch (e) {
                                if (!context.mounted) return;
                                setModalState(() => isSaving = false);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Failed to save delivery: $e'),
                                    backgroundColor: Colors.red,
                                  ),
                                );
                              }
                            },
                            icon: const Icon(Icons.verified),
                            label: const Text('SAVE RECEIPT & NOTIFY BUYER'),
                          ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    signatureController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final itemsStream = FirebaseFirestore.instance
        .collection('canteen_bookings')
        .orderBy('createdAt', descending: true)
        .snapshots();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Canteen Manager'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Sign Out',
            onPressed: () => FirebaseAuth.instance.signOut(),
          ),
        ],
      ),
      body: Column(
        children: [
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
                    height: 34,
                    width: 34,
                    fit: BoxFit.contain,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'BOOKING RECORDS & DELIVERY CONFIRMATION',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _searchController,
                    onChanged: (val) => setState(() => _searchQuery = val),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Search prisoner, buyer, ID, ref...',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      suffixIcon: _searchQuery.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _selectedStation,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      isDense: true,
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    ),
                    items: PortalModels.prisonStations
                        .map(
                          (station) => DropdownMenuItem(
                            value: station,
                            child: Text(
                              station,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setState(() => _selectedStation = val);
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: itemsStream,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(child: Text('Error: ${snapshot.error}'));
                }
                if (!snapshot.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(color: _maroon),
                  );
                }

                final docs = snapshot.data!.docs.where((doc) {
                  final data = _docMap(doc);
                  return _matchesStation(data) && _matchesSearch(data, doc.id);
                }).toList();

                if (docs.isEmpty) {
                  return const Center(child: Text('No canteen bookings found.'));
                }

                return ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: docs.length,
                  itemBuilder: (context, index) {
                    final doc = docs[index];
                    final data = _docMap(doc);
                    final isDelivered = data['fulfillmentStatus'] == 'DELIVERED';
                    final rawItems = (data['items'] as List?) ?? const [];
                    final total =
                        ((data['totalAmount'] as num?)?.toDouble() ?? 0.0);
                    final receiptRef = (data['receiptRef'] ??
                            PortalModels.generateReceiptRef(
                              (data['inmateNo'] ?? doc.id).toString(),
                            ))
                        .toString();
                    final station =
                        (data['prisonStation'] ?? 'Luzira Upper Prison')
                            .toString();

                    return Card(
                      elevation: 3,
                      margin: const EdgeInsets.only(bottom: 12),
                      child: Padding(
                        padding: const EdgeInsets.all(14.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    '${data['prisonerName'] ?? 'Unknown'} (${data['inmateNo'] ?? ''})',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                      color: _maroon,
                                    ),
                                  ),
                                ),
                                Chip(
                                  label: Text(
                                    isDelivered ? 'DELIVERED' : 'BOOKED',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: isDelivered
                                          ? Colors.green.shade900
                                          : Colors.orange.shade900,
                                    ),
                                  ),
                                  backgroundColor: isDelivered
                                      ? Colors.green.shade100
                                      : Colors.orange.shade100,
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text('Ref: $receiptRef • $station'),
                            Text(
                              'Purchaser: ${data['purchaserName'] ?? 'N/A'} • ${data['purchaserPhone'] ?? 'N/A'}',
                            ),
                            Text(
                              'Paid: ${_formatUgx(total)} (${data['paymentStatus'] ?? 'PAID'})',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Items:',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            ...rawItems.map((entry) {
                              final map = entry is Map ? entry : const {};
                              return Text(
                                '• ${map['name'] ?? ''} x${map['qty'] ?? 1}',
                              );
                            }),
                            const SizedBox(height: 10),
                            if (!isDelivered)
                              Align(
                                alignment: Alignment.centerRight,
                                child: ElevatedButton.icon(
                                  onPressed: () =>
                                      _openFulfillmentSheet(context, doc),
                                  icon: const Icon(Icons.draw),
                                  label: const Text('Sign & Photo Receipt'),
                                ),
                              )
                            else
                              const Row(
                                children: [
                                  Icon(
                                    Icons.check_circle,
                                    color: Colors.green,
                                    size: 18,
                                  ),
                                  SizedBox(width: 6),
                                  Text(
                                    'Signed, photo captured & purchaser notified',
                                    style: TextStyle(
                                      color: Colors.green,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}