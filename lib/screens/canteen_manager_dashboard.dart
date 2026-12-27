import '../widgets/booking_notification_bar.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../widgets/back_nav_helper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:signature/signature.dart';

class CanteenManagerDashboard extends StatefulWidget {
  const CanteenManagerDashboard({super.key});

  @override
  State<CanteenManagerDashboard> createState() =>
      _CanteenManagerDashboardState();
}

class _CanteenManagerDashboardState extends State<CanteenManagerDashboard> {
  final BookingNotificationController _managerNotificationController = BookingNotificationController();
  static const Color _maroon = Color(0xFF7A001E);
  final NumberFormat _currencyFormat = NumberFormat('#,##0', 'en_US');
  final ImagePicker _picker = ImagePicker();

  String _formatUgx(num amount) => 'UGX ${_currencyFormat.format(amount)}';

  Map<String, dynamic> _docMap(DocumentSnapshot doc) {
    final raw = doc.data();
    return raw is Map ? Map<String, dynamic>.from(raw) : {};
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

    Future<void> pickDeliveryPhoto(
      ImageSource source,
      void Function(void Function()) setModalState,
    ) async {
      try {
        XFile? photo = await _picker.pickImage(
          source: source,
          maxWidth: 600,
          maxHeight: 600,
          imageQuality: 75,
        );
        if (photo == null) {
          final lost = await _picker.retrieveLostData();
          if (!lost.isEmpty && lost.file != null) {
            photo = lost.file;
          }
        }
        if (photo != null) {
          final bytes = await photo.readAsBytes();
          setModalState(() {
            deliveryPhotoBytes = bytes;
            deliveryPhotoBase64 = base64Encode(bytes);
          });
        }
      } catch (e) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Photo selection failed: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }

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
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ElevatedButton.icon(
                          onPressed: isSaving
                              ? null
                              : () => pickDeliveryPhoto(
                                    ImageSource.camera,
                                    setModalState,
                                  ),
                          icon: const Icon(Icons.camera_alt),
                          label: const Text('Camera'),
                        ),
                        OutlinedButton.icon(
                          onPressed: isSaving
                              ? null
                              : () => pickDeliveryPhoto(
                                    ImageSource.gallery,
                                    setModalState,
                                  ),
                          icon: const Icon(Icons.photo_library, color: _maroon),
                          label: const Text(
                            'Gallery',
                            style: TextStyle(color: _maroon),
                          ),
                        ),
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
                          const Text(
                            'No photo captured yet',
                            style: TextStyle(color: Colors.red, fontSize: 12),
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

                                await FirebaseFirestore.instance
                                    .collection('canteen_bookings')
                                    .doc(bookingDoc.id)
                                    .update({
                                  'fulfillmentStatus': 'DELIVERED',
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
                                  'recipientUid':
                                      (data['purchaserUid'] ?? '').toString(),
                                  'recipientPhone':
                                      (data['purchaserPhone'] ?? '').toString(),
                                  'bookingId': bookingDoc.id,
                                  'title': 'Canteen Items Delivered',
                                  'message':
                                      'Uganda Prisons Service: Booked items for $prisonerName ($inmateNo) have been signed for and delivered.',
                                  'read': false,
                                  'createdAt': FieldValue.serverTimestamp(),
                                });

                                if (!context.mounted) return;
                                Navigator.of(sheetContext).pop();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Delivery recorded and purchaser notified.',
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
        leading: BackNavHelper.leadingIconButton(context),
        title: const Text('Canteen Manager'),
        actions: [
          BookingNotificationBell(
            stream: FirebaseFirestore.instance.collection('canteen_bookings').snapshots(),
            controller: _managerNotificationController,
            role: NotificationRole.canteenManager,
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
            stream: FirebaseFirestore.instance.collection('canteen_bookings').snapshots(),
            controller: _managerNotificationController,
            role: NotificationRole.canteenManager,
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

                final docs = snapshot.data!.docs;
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